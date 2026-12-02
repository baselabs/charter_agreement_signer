defmodule CharterAgreementSigner.MixProject do
  use Mix.Project

  @version "2.0.0"
  @source_url "https://github.com/baselabs/charter_agreement_signer"

  def project do
    [
      app: :charter_agreement_signer,
      version: @version,
      # SUPPORTED RANGE, not a single-version pin: the tested 1.19.x–1.20.x
      # lines on OTP 28/29 (1.19.x rides the OTP-28 lane; the protocol
      # package's source compiles and its suite passes there — probed before
      # this range moved). Anything outside the range refuses at compile — a
      # foreign toolchain never compiles silently (mixing toolchains poisons
      # shared _build/PLT state) — while every 1.19.x/1.20.x stays admitted.
      # LOCKSTEP: this range, config/config.exs's supported-OTP set,
      # .tool-versions (the dev lane), and CI's matrix lanes move together in
      # ONE commit — divergence between them is a defect. The OTP BUILD is
      # asserted separately in config/config.exs — System.version/0 does not
      # encode it.
      elixir: "~> 1.19",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      # The 100% floor gates merged coverage from the standard and limited
      # runtimes. Each lane exports its coverage before the merged report.
      test_coverage: [summary: [threshold: 100.0]],
      # PLT lives under _build (gitignored, cache-friendly) — the BARA
      # sibling's shape.
      dialyzer: [
        plt_core_path: "_build/plts",
        plt_local_path: "_build/plts"
      ],
      deps: deps(),
      package: package(),
      docs: docs(),
      name: "Charter Agreement Signer",
      description:
        "Holder-side companion signer for the Charter Agreement Protocol — signs charter " <>
          "artifacts (party descriptors, acceptances, terminations, receipts) through a local " <>
          "key handle over the protocol's deterministic RFC 7515 signing inputs. The private " <>
          "key never enters the library.",
      source_url: @source_url,
      homepage_url: @source_url,
      aliases: aliases()
    ]
  end

  def application do
    [
      extra_applications: [:crypto]
    ]
  end

  # `mix ci` runs the library and example batteries plus the pinned
  # TypeScript signer suite and the pinned verifier build. CI runs these
  # in separate Linux jobs. Local merged coverage needs CAS_LIMITED_PATH;
  # qualification supplies CAS_LIMITED_COVERAGE from its limited job.
  # Setup and matrix breadth remain CI-specific. The first step requires MIX_ENV=test;
  # every later step shares that environment and aborts on failure.
  defp aliases do
    [
      "typescript.sources": "run --no-start scripts/materialize_typescript_sources.exs",
      "typescript.check": "run --no-start scripts/check_typescript_sources.exs",
      ci: [
        &enforce_test_env!/1,
        "deps.get --check-locked",
        "format --check-formatted",
        "deps.compile",
        "compile --warnings-as-errors",
        "credo --strict",
        "run --no-start scripts/check_merged_coverage.exs",
        "dialyzer",
        "docs --warnings-as-errors",
        "hex.audit",
        "deps.audit",
        "run --no-start scripts/check_deps_current.exs",
        # Public source pins and the TypeScript signer's own test suite.
        "typescript.sources",
        "typescript.check",
        # Exercise signing through a consumer of the unpacked package.
        "run --no-start scripts/check_packaged_signing.exs",
        # Two cache-isolated builds of the exact archive must agree byte for
        # byte (the release reproducibility gate).
        "run --no-start scripts/check_reproducible.exs",
        # job: example (the workflow's working-directory: examples/charter_lifecycle)
        "cmd --cd examples/charter_lifecycle mix deps.get --check-locked",
        "cmd --cd examples/charter_lifecycle mix hex.audit",
        "cmd --cd examples/charter_lifecycle mix deps.audit",
        "cmd --cd examples/charter_lifecycle mix run --no-start ../../scripts/check_deps_current.exs",
        "cmd --cd examples/charter_lifecycle mix format --check-formatted",
        "cmd --cd examples/charter_lifecycle mix deps.compile",
        "cmd --cd examples/charter_lifecycle mix compile --warnings-as-errors",
        "cmd --cd examples/charter_lifecycle mix credo --strict",
        "cmd --cd examples/charter_lifecycle mix test"
      ]
    ]
  end

  # The replacement for the former `env MIX_ENV=test` re-exec: fail fast on a
  # :dev boot, with the invocation in the message. (The guard runs as the
  # first alias step, so every later step in the SAME mix process already
  # boots under :test.)
  defp enforce_test_env!(_args) do
    if Mix.env() != :test do
      Mix.raise("""
      `mix ci` runs under MIX_ENV=test — a :dev boot skips test/support and
      hides its warnings. Re-run as:

        MIX_ENV=test mix ci
      """)
    end
  end

  # test/support/ holds the reference key-handle impl (Keys.RawKey, the rogue
  # wrong-key probe Keys.RogueKey) + the charter-artifact fixtures — compiled
  # ONLY in :test so no key material or fixture builder ships in the artifact
  # (the BARA ADR-0014 posture: a key-in-process-memory impl in lib/ would
  # pave a road to the failure the separate repo exists to prevent).
  defp elixirc_paths(:test), do: ["lib/", "test/support/"]
  defp elixirc_paths(_env), do: ["lib/"]

  # CAP owns the protocol checks; telemetry is the value-free span seam.
  defp deps do
    [
      {:charter_agreement_protocol, "~> 2.0"},
      {:telemetry, "~> 1.4"},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.40", only: [:dev, :test], runtime: false},
      {:mix_audit, "~> 2.1", only: [:dev, :test], runtime: false},
      # CycloneDX SBOM generation for the maintainers' release process.
      # At sbom 0.12.0 (latest), its own transitive requirements
      # (hex_core ~> 0.19.0 or ~> 0.20.0, protobuf ~> 0.17.0, purl ~> 0.5.0) resolve
      # the previously-rejected rows; any residual resolver-rejected pin
      # the currency gate prints is sbom's own, recorded here.
      {:sbom, "~> 0.12", only: [:dev, :test], runtime: false}
    ]
  end

  defp package do
    [
      maintainers: ["rjpalermo"],
      files: [
        "lib",
        "priv/conformance",
        "priv/signer-source.json",
        "priv/verifier-source.json",
        ".formatter.exs",
        "mix.exs",
        "README.md",
        "CHANGELOG.md",
        "CODE_OF_CONDUCT.md",
        "CONTRIBUTING.md",
        "IPR.md",
        "LICENSE",
        "NOTICE",
        "SECURITY.md",
        "usage-rules.md",
        "documentation/topics/integration/consumer-integration.md",
        "documentation/reference/compatibility.md",
        "documentation/reference/errors.md",
        "documentation/tutorials/getting-started.md",
        "documentation/how-to/recipes.md",
        "documentation/topics/integration/security.md",
        "documentation/topics/integration/telemetry.md",
        "documentation/how-to/upgrading.md"
      ],
      licenses: ["Apache-2.0"],
      links: %{
        "GitHub" => @source_url,
        "Changelog" => "#{@source_url}/blob/master/CHANGELOG.md"
      }
    ]
  end

  defp docs do
    [
      formatters: ["html", "markdown"],
      main: "readme",
      source_ref: "baselabs_charter_agreement_signer-v#{@version}",
      source_url: @source_url,
      extras: [
        {"README.md", title: "Home"},
        "usage-rules.md",
        "CHANGELOG.md",
        "CODE_OF_CONDUCT.md",
        "CONTRIBUTING.md",
        "IPR.md",
        "LICENSE",
        "NOTICE",
        {"SECURITY.md", filename: "security-policy"},
        "documentation/topics/integration/consumer-integration.md",
        "documentation/reference/compatibility.md",
        "documentation/reference/errors.md",
        "documentation/tutorials/getting-started.md",
        "documentation/how-to/recipes.md",
        "documentation/topics/integration/security.md",
        "documentation/topics/integration/telemetry.md",
        "documentation/how-to/upgrading.md"
      ],
      groups_for_extras: [
        Tutorials: ~r"/tutorials/",
        Topics: ~r"/topics/",
        "How-to": ~r"/how-to/",
        Reference: ~r"/reference/",
        "Project information":
          ~r"^(CHANGELOG|CODE_OF_CONDUCT|CONTRIBUTING|IPR|LICENSE|NOTICE|SECURITY)",
        "Agent guidance": ["usage-rules.md"]
      ],
      groups_for_modules: [
        Signing: [CharterAgreementSigner],
        Telemetry: [CharterAgreementSigner.Telemetry]
      ]
    ]
  end
end
