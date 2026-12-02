defmodule CharterAgreementSigner.TypeScriptInterop do
  @moduledoc false

  alias CharterAgreementProtocol, as: CAP
  alias CharterAgreementProtocol.Limits
  alias CharterAgreementSigner.Keys.{RawKey, RawMLDSA65}

  @table Path.expand("../priv/conformance/signer_cases.json", __DIR__)

  def run!(signer, verifier) do
    unless Mix.env() == :test, do: raise("typescript interop requires MIX_ENV=test")
    table = @table |> File.read!() |> :json.decode()

    cases = [{"ed-descriptor-ok", RawKey}, {"ml-descriptor-ok", RawMLDSA65}]

    checks =
      for {id, module} <- cases, revision <- [:legacy, :possession], reduce: [] do
        checks ->
          row = Enum.find(table["cases"], &(&1["id"] == id))
          key = Map.fetch!(table["keys"], row["key"])
          claims = row["claims"]

          claims =
            if revision == :possession, do: %{claims | "protocol_revision" => 9}, else: claims

          [
            typescript_to_cap!(signer, claims, key),
            elixir_to_typescript!(verifier, claims, key, module)
            | checks
          ]
      end

    required =
      for direction <- [:typescript_to_cap, :elixir_to_typescript],
          {algorithm, revisions} <- [{"Ed25519", [2, 9]}, {"ML-DSA-65", [3, 9]}],
          revision <- revisions,
          do: {direction, algorithm, revision}

    unless Enum.sort(checks) == Enum.sort(required) do
      raise("typescript interop: expected #{length(required)} checks; got #{inspect(checks)}")
    end

    IO.puts("typescript interop: all #{length(required)} checks passed")
  end

  defp typescript_to_cap!(signer, claims, key) do
    compact =
      node!(signer, sign_script(), [
        {"CAS_INTEROP_KEY", JSON.encode!(key)},
        {"CAS_INTEROP_CLAIMS", JSON.encode!(claims)}
      ])

    algorithm = key["algorithm"]
    public = Base.url_decode64!(key["public_key"], padding: false)
    {:ok, facts} = CAP.verify_descriptor(compact, nil, Limits.default())
    true = facts.descriptor.envelope.alg == algorithm
    revision = claims["protocol_revision"]
    true = facts.descriptor.protocol_revision == revision
    declared = Enum.find(facts.descriptor.verification_keys, &(&1.key_id == key["kid"]))
    true = declared.public_key == public
    IO.puts("typescript interop: TS -> CAP #{algorithm} revision #{revision} verified")
    {:typescript_to_cap, algorithm, revision}
  end

  defp elixir_to_typescript!(verifier, claims, key, module) do
    algorithm = key["algorithm"]
    public = Base.url_decode64!(key["public_key"], padding: false)
    seed = Base.url_decode64!(key["seed"], padding: false)
    private = if module == RawKey, do: seed, else: {:seed, seed}
    handle = {module, {key["kid"], public, private}}

    revision = claims["protocol_revision"]
    options = [algorithm: algorithm]

    options =
      if revision == 9,
        do: Keyword.put(options, :possession_handles, %{key["kid"] => handle}),
        else: options

    {:ok, %{descriptor: compact}} =
      CharterAgreementSigner.sign_descriptor(claims, handle, options)

    "verified" =
      node!(verifier, verify_script(), [
        {"CAS_INTEROP_COMPACT", compact},
        {"CAS_INTEROP_ALGORITHM", algorithm},
        {"CAS_INTEROP_REVISION", Integer.to_string(revision)}
      ])

    IO.puts("typescript interop: Elixir -> TS #{algorithm} revision #{revision} verified")
    {:elixir_to_typescript, algorithm, revision}
  end

  defp node!(directory, script, env) do
    case System.cmd("node", ["--input-type=module", "-e", script],
           cd: directory,
           env: env,
           stderr_to_stdout: true
         ) do
      {output, 0} -> String.trim(output)
      {output, status} -> raise("typescript interop: node failed (#{status})\n#{output}")
    end
  end

  defp sign_script do
    """
    import { createPrivateKey, createPublicKey, sign } from "node:crypto";
    const { signDescriptor } = await import("./dist/index.js");
    const key = JSON.parse(process.env.CAS_INTEROP_KEY);
    const claims = JSON.parse(process.env.CAS_INTEROP_CLAIMS);
    const prefix = key.algorithm === "Ed25519"
      ? "302e020100300506032b657004220420"
      : "3034020100300b060960864801650304031204228020";
    const priv = createPrivateKey({
      key: Buffer.concat([Buffer.from(prefix, "hex"), Buffer.from(key.seed, "base64url")]),
      format: "der", type: "pkcs8",
    });
    const length = key.algorithm === "Ed25519" ? 32 : 1952;
    const pub = createPublicKey(priv).export({ format: "der", type: "spki" })
      .subarray(-length).toString("base64url");
    if (pub !== key.public_key) throw new Error("interop public key differs from the seed");
    const handle = {
      keyIdentity: () => ({ kid: key.kid, publicKey: pub }),
      sign: ({ transcript }) => new Uint8Array(sign(null, Buffer.from(transcript), priv)),
    };
    const options = { algorithm: key.algorithm };
    if (claims.protocol_revision === 9) options.possessionHandles = { [key.kid]: handle };
    const result = await signDescriptor(claims, handle, options);
    if (!result.ok) throw new Error(JSON.stringify(result));
    process.stdout.write(result.result.descriptor);
    """
  end

  defp verify_script do
    """
    const { verifyDescriptor } = await import("./dist/index.js");
    const compact = process.env.CAS_INTEROP_COMPACT;
    const result = verifyDescriptor(compact, null);
    if (!result.ok) throw new Error(JSON.stringify(result));
    const [header, payload] = compact.split(".").slice(0, 2)
      .map((segment) => JSON.parse(Buffer.from(segment, "base64url").toString("utf8")));
    if (header.alg !== process.env.CAS_INTEROP_ALGORITHM ||
        payload.protocol_revision !== Number(process.env.CAS_INTEROP_REVISION)) {
      throw new Error("interop emission differs from the selected algorithm and revision");
    }
    process.stdout.write("verified");
    """
  end
end
