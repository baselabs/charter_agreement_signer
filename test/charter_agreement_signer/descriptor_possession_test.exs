defmodule CharterAgreementSigner.DescriptorPossessionTest do
  use ExUnit.Case, async: true

  alias CharterAgreementProtocol, as: CAP
  alias CharterAgreementProtocol.{Capability.Profile, Limits, SigningRequest}
  alias CharterAgreementSigner, as: Signer
  alias CharterAgreementSigner.{DescriptorFixture, Keys.RawKey, Keys.RogueKey}

  defmodule ObservedKey do
    @behaviour CharterAgreementSigner

    @impl true
    def key_identity({key, _purposes}), do: RawKey.key_identity(key)

    @impl true
    def sign(%SigningRequest{} = request, {key, purposes}) do
      send(self(), {:custody, request})

      if request.purpose in purposes do
        RawKey.sign(request, key)
      else
        {:error, :unsupported_purpose}
      end
    end
  end

  defmodule MLDSA87Key do
    @behaviour CharterAgreementSigner

    @impl true
    def key_identity({kid, public, _private}), do: {:ok, {kid, public}}

    @impl true
    def sign(%SigningRequest{alg: "ML-DSA-87", transcript: transcript}, {_, _, private}) do
      {:ok, :crypto.sign(:mldsa87, :none, transcript, private)}
    end
  end

  setup do
    first = RawKey.generate("first", <<31::256>>)
    second = RawKey.generate("second", <<32::256>>)
    keys = Enum.map([first, second], &DescriptorFixture.key/1)

    claims = %{
      "protocol_revision" => 9,
      "descriptor_number" => 1,
      "verification_keys" => keys,
      "attestation_hints" => [],
      "extensions" => %{"critical" => %{}, "optional" => %{}},
      "effective_from" => "2026-08-25T10:00:00Z"
    }

    %{first: first, second: second, claims: claims, handles: handles([first, second])}
  end

  test "every active key signs in CAP's order before the continuity request", data do
    limits = Limits.default()
    {:ok, requests} = CAP.descriptor_possession_signing_inputs(data.claims, limits)
    assert length(requests) == 2

    assert {:ok, %{descriptor: compact}} =
             Signer.sign_descriptor(data.claims, observed(data.first),
               possession_handles: data.handles
             )

    for request <- requests do
      assert_receive {:custody, actual}
      assert actual == request
    end

    assert_receive {:custody,
                    %SigningRequest{
                      purpose: :descriptor_continuity,
                      kind: :party_descriptor,
                      protocol_revision: 9,
                      kid: "first",
                      alg: "Ed25519",
                      transcript: transcript
                    }}

    assert {:ok, facts} = CAP.verify_descriptor(compact, nil, limits)
    assert transcript == facts.descriptor.envelope.message
    assert length(facts.descriptor.possession_proofs) == 2
    refute_received {:custody, _}
  end

  test "an uncommitted successor can omit or retire a lost key", data do
    {:ok, predecessor} = predecessor(data)
    [first, second] = data.claims["verification_keys"]

    for declarations <- [[first], [first, %{second | "status" => "retired"}]] do
      claims = successor(data.claims, predecessor, declarations)
      assert {:ok, [request]} = CAP.descriptor_possession_signing_inputs(claims, Limits.default())

      assert {:ok, %{descriptor: compact}} =
               Signer.sign_descriptor(claims, observed(data.first),
                 predecessor: predecessor,
                 possession_handles: handles([data.first])
               )

      assert_receive {:custody, ^request}
      assert_receive {:custody, %SigningRequest{purpose: :descriptor_continuity}}
      refute_received {:custody, _}

      assert {:ok, facts} = CAP.verify_descriptor(compact, predecessor, Limits.default())
      assert [{thumbprint, proof}] = facts.descriptor.possession_proofs
      assert {:ok, ^proof} = RawKey.sign(request, data.first)
      prior = List.keyfind(predecessor.descriptor.possession_proofs, thumbprint, 0)
      assert {^thumbprint, prior_proof} = prior
      refute proof == prior_proof
    end
  end

  test "a revision-8 commitment opens at revision 9 with all promised keys", data do
    limits = Limits.default()
    keys = data.claims["verification_keys"]
    {:ok, commitment} = CAP.descriptor_next_key_commitment(keys, limits)

    parent =
      Map.merge(data.claims, %{"protocol_revision" => 8, "next_key_commitment" => commitment})

    assert {:ok, %{descriptor: compact}} = Signer.sign_descriptor(parent, {RawKey, data.first})
    assert {:ok, predecessor} = CAP.verify_descriptor(compact, nil, limits)
    [first, _second] = keys
    shortened = successor(data.claims, predecessor, [first])

    assert {:error, {:invalid_input, :descriptor_commitment_mismatch}} =
             Signer.sign_descriptor(shortened, observed(data.first),
               predecessor: predecessor,
               possession_handles: handles([data.first])
             )

    assert_receive {:custody, %SigningRequest{purpose: :descriptor_possession, kid: "first"}}
    refute_received {:custody, _}

    complete = successor(data.claims, predecessor, keys)

    assert {:ok, %{descriptor: compact}} =
             Signer.sign_descriptor(complete, {RawKey, data.first},
               predecessor: predecessor,
               possession_handles: data.handles
             )

    assert {:ok, %{protocol_revision: 9}} = CAP.verify_descriptor(compact, predecessor, limits)
  end

  test "missing, extra and wrong key IDs fail before the continuity signature", data do
    for handles <- [
          nil,
          %{"first" => observed(data.first)},
          Map.put(data.handles, "extra", observed(data.first)),
          Map.put(Map.delete(data.handles, "second"), "wrong", observed(data.second))
        ] do
      assert {:error, :invalid_key_handle} =
               Signer.sign_descriptor(data.claims, observed(data.first),
                 possession_handles: handles
               )
    end

    refute_received {:custody, _}

    legacy = %{data.claims | "protocol_revision" => 8}

    assert {:error, {:invalid_input, :invalid_type}} =
             Signer.sign_descriptor(legacy, observed(data.first),
               possession_handles: data.handles
             )

    refute_received {:custody, _}
  end

  test "revision 9 refuses caller-supplied proofs", data do
    claims = Map.put(data.claims, "possession_proofs", [])

    assert {:error, {:invalid_input, :signing_input_invalid}} =
             Signer.sign_descriptor(claims, observed(data.first),
               possession_handles: data.handles
             )

    refute_received {:custody, _}
  end

  test "a declared continuity identity must match before any proof signs", data do
    {kid, public, _private} = data.first
    identity = {kid, public}

    assert {:error, {:invalid_input, :invalid_type}} =
             Signer.sign_descriptor(data.claims, observed(data.first),
               key_identity: :invalid,
               possession_handles: data.handles
             )

    assert {:error, {:refused, :signing_key_mismatch}} =
             Signer.sign_descriptor(data.claims, observed(data.second),
               key_identity: identity,
               possession_handles: data.handles
             )

    refute_received {:custody, _}

    assert {:ok, %{descriptor: _}} =
             Signer.sign_descriptor(data.claims, observed(data.first),
               key_identity: identity,
               possession_handles: data.handles
             )
  end

  test "a continuity-only provider returns no descriptor when possession is required", data do
    continuity_only = {ObservedKey, {data.first, [:descriptor_continuity]}}
    legacy = %{data.claims | "protocol_revision" => 8}
    assert {:ok, %{descriptor: _}} = Signer.sign_descriptor(legacy, continuity_only)
    assert_receive {:custody, %SigningRequest{purpose: :descriptor_continuity, kid: "first"}}

    assert {:error, :signing_failed} =
             Signer.sign_descriptor(data.claims, continuity_only,
               possession_handles: %{data.handles | "first" => continuity_only}
             )

    assert_receive {:custody, %SigningRequest{purpose: :descriptor_possession, kid: "first"}}
    refute_received {:custody, %SigningRequest{purpose: :descriptor_continuity}}
  end

  test "possession checks the snapshot and the actual signing key", data do
    mismatched = %{data.handles | "first" => observed(data.second)}

    assert {:error, {:refused, :signing_key_mismatch}} =
             Signer.sign_descriptor(data.claims, observed(data.first),
               possession_handles: mismatched
             )

    {kid, public, _private} = data.first
    rogue = {RogueKey, {kid, public, elem(data.second, 2)}}

    assert {:error, :signing_failed} =
             Signer.sign_descriptor(data.claims, observed(data.first),
               possession_handles: %{data.handles | "first" => rogue}
             )

    refute_received {:custody, %SigningRequest{purpose: :descriptor_continuity}}
  end

  test "caller profiles apply to possession before custody", data do
    {:ok, other_algorithm} = Profile.new(algorithms: ["ML-DSA-65"])
    {:ok, older_revisions} = Profile.new(revisions: {1, 8})

    for {profile, code} <- [
          {other_algorithm, :algorithm_outside_profile},
          {older_revisions, :revision_outside_profile}
        ] do
      assert {:error, {:invalid_input, ^code}} =
               Signer.sign_descriptor(data.claims, observed(data.first),
                 possession_handles: data.handles,
                 profile: profile
               )
    end

    refute_received {:custody, _}
  end

  @tag :requires_mldsa_substrate
  test "possession can use a different issuance algorithm from continuity", data do
    {public, private} = :crypto.generate_key(:mldsa87, [])
    kid = "ml-possession"

    declaration = %{
      "algorithm" => "ML-DSA-87",
      "key_id" => kid,
      "public_key" => Base.url_encode64(public, padding: false),
      "status" => "active"
    }

    [first, _second] = data.claims["verification_keys"]
    claims = %{data.claims | "verification_keys" => [first, declaration]}

    possession_handles = %{
      kid => {MLDSA87Key, {kid, public, private}},
      "first" => observed(data.first)
    }

    assert {:ok, %{descriptor: compact}} =
             Signer.sign_descriptor(claims, observed(data.first),
               possession_handles: possession_handles
             )

    limits = Limits.default()
    assert {:ok, %{descriptor: descriptor}} = CAP.verify_descriptor(compact, nil, limits)
    assert descriptor.envelope.alg == "Ed25519"
    assert {:ok, thumbprint} = CAP.signer_thumbprint(declaration)
    assert {^thumbprint, proof} = List.keyfind(descriptor.possession_proofs, thumbprint, 0)
    assert byte_size(proof) == 4627
  end

  @tag :requires_mldsa_substrate
  test "a verify-only declaration refuses whether active or retired", data do
    [active, _] = data.claims["verification_keys"]
    {public, _private} = :crypto.generate_key(:mldsa44, [])

    for status <- ["active", "retired"] do
      legacy = %{
        "algorithm" => "ML-DSA-44",
        "key_id" => "historical",
        "public_key" => Base.url_encode64(public, padding: false),
        "status" => status
      }

      claims = %{data.claims | "verification_keys" => [active, legacy]}

      assert {:error, {:invalid_input, :descriptor_invalid}} =
               Signer.sign_descriptor(claims, observed(data.first),
                 possession_handles: handles([data.first])
               )
    end

    refute_received {:custody, _}
  end

  defp predecessor(data) do
    {:ok, thumbprint} = CAP.signer_thumbprint(DescriptorFixture.key(data.first))

    claims =
      Map.put(data.claims, "signing_scopes", [
        %{
          "role" => "issuer",
          "signers" => [%{"key_thumbprint" => thumbprint, "artifact_kinds" => ["descriptor"]}]
        }
      ])

    {:ok, %{descriptor: compact}} =
      Signer.sign_descriptor(claims, {RawKey, data.first},
        possession_handles: Map.new([data.first, data.second], &{elem(&1, 0), {RawKey, &1}})
      )

    CAP.verify_descriptor(compact, nil, Limits.default())
  end

  defp successor(claims, predecessor, keys) do
    Map.merge(claims, %{
      "descriptor_number" => predecessor.descriptor_number + 1,
      "party_id" => predecessor.party_id,
      "prev_descriptor_digest" => predecessor.descriptor_digest,
      "effective_from" => "2026-08-26T10:00:00Z",
      "verification_keys" => keys
    })
  end

  defp handles(keys), do: Map.new(keys, &{elem(&1, 0), observed(&1)})
  defp observed(key), do: {ObservedKey, {key, [:descriptor_possession, :descriptor_continuity]}}
end
