defmodule CharterAgreementSigner.DocumentationTest do
  use ExUnit.Case, async: false

  alias Mix.Dep.Lock

  @moduletag timeout: :timer.minutes(10)
  @root Path.expand("..", __DIR__)
  @quickstart Path.join(@root, "documentation/tutorials/getting-started.md")

  test "the README and quickstart run with real Ed25519 signatures" do
    [install | blocks] = cells(File.read!(@quickstart))
    assert install =~ ~s({:charter_agreement_signer, "~> 1.4.0"})
    [_install | readme] = cells(File.read!(Path.join(@root, "README.md")))
    assert_roundtrip!(run!(readme ++ blocks))
  end

  test "the Livebook has a current setup cell and executes from top to bottom" do
    source = File.read!(Path.join(@root, "examples/charter_signing_roundtrip.livemd"))
    [intro | _] = String.split(source, ~r/^## /m, parts: 2)
    [setup | blocks] = cells(source)
    assert String.starts_with?(source, "# Charter signing round-trip\n")
    assert intro =~ setup
    assert setup =~ ~s({:charter_agreement_protocol, "~> 1.3"})
    assert setup =~ ~s({:charter_agreement_signer, "~> 1.4.0"})
    assert_roundtrip!(run!(blocks))
  end

  test "custody adapter templates compile without undefined integration calls" do
    blocks = cells(File.read!(Path.join(@root, "documentation/how-to/recipes.md")))
    assert run!(blocks) =~ "MyApp.Counterparty"
  end

  test "the telemetry recipe observes real signing spans without claim values" do
    [_install | quickstart] = cells(File.read!(@quickstart))

    telemetry =
      cells(File.read!(Path.join(@root, "documentation/topics/integration/telemetry.md")))

    output = run!(telemetry ++ quickstart)
    assert output =~ "charter_signer [:charter_agreement_signer, :sign, :stop]"
    assert output =~ "result_class: :signing_failed"
  end

  defp assert_roundtrip!(output) do
    assert output =~ ~s(["issuer-demo", "acceptor-demo"])
    assert output =~ "DescriptorFacts<redacted>"
    assert output =~ "{:error, :signing_failed}"
  end

  defp run!(blocks) do
    work = Path.join(System.tmp_dir!(), "cas-docs-#{System.unique_integer([:positive])}")
    File.mkdir_p!(work)
    on_exit(fn -> File.rm_rf!(work) end)
    cap = Mix.Project.deps_paths()[:charter_agreement_protocol]

    versions = [
      charter_agreement_protocol: protocol_version!(),
      charter_agreement_signer: Mix.Project.config()[:version]
    ]

    setup = """
    Mix.install([
      {:charter_agreement_protocol, path: #{inspect(cap)}, override: true},
      {:charter_agreement_signer, path: #{inspect(@root)}}
    ])
    for {app, expected} <- #{inspect(versions)} do
      actual = to_string(Application.spec(app, :vsn))

      unless actual == expected do
        raise("documentation dependency version drift for \#{app}: expected \#{expected}, got \#{actual}")
      end
    end
    """

    script = Path.join(work, "run.exs")

    File.write!(script, """
    #{setup}
    blocks = #{inspect(blocks, limit: :infinity)}
    Enum.reduce(blocks, {[], Code.env_for_eval([])}, fn block, {binding, env} ->
      quoted = Code.string_to_quoted!(block)
      {value, binding, env} = Code.eval_quoted_with_env(quoted, binding, env)
      IO.inspect(value, limit: :infinity, width: 120)
      {binding, env}
    end)
    """)

    {output, status} =
      System.cmd("elixir", [script], stderr_to_stdout: true, env: [{"MIX_ENV", nil}])

    assert status == 0, output
    refute output =~ "warning:", output
    output
  end

  defp protocol_version! do
    dependency =
      Enum.find(Mix.Project.config()[:deps], &(elem(&1, 0) == :charter_agreement_protocol))

    case dependency do
      {:charter_agreement_protocol, "== " <> version, opts} ->
        assert Keyword.has_key?(opts, :path)
        version

      {:charter_agreement_protocol, _requirement} ->
        {:hex, :charter_agreement_protocol, version, _, _, _, _, _} =
          Lock.read()[:charter_agreement_protocol]

        version
    end
  end

  defp cells(source) do
    Regex.scan(~r/^```elixir\n(.*?)^```$/ms, source, capture: :all_but_first)
    |> List.flatten()
  end
end
