defmodule CharterAgreementSigner.TelemetryTest do
  @moduledoc """
  The telemetry surface suite: the closed event pair, the value-free metadata
  invariant (exact-key assertions + the shape validator's refusal), the
  full class × object coverage driven through the REAL signing entry points,
  and bidirectional parity with the telemetry guide.

  The real-entry-point drivers are the load-bearing half: a docs-table tie
  proves docs == module, never module == truth — only driving each failure
  class through an actual sign path proves the classify axis matches the
  signer's real vocabulary (the adversarial finding this suite exists for).
  """

  # async: false — the capture handler observes EVERY emission in the VM, so
  # concurrent suites' sign calls would land in the capture (indistinguishable
  # by design: the surface is value-free). Serializing the module scopes the
  # capture to this suite's own calls.
  use ExUnit.Case, async: false

  alias CharterAgreementSigner.{ChainFixture, Keys.RawKey, Keys.RogueKey, Telemetry}

  @prefix [:charter_agreement_signer, :sign]

  # --- capture handler ---------------------------------------------------------

  defp capture_events(fun) do
    handler_id = "telemetry-test-#{System.unique_integer([:positive])}"
    me = self()

    :ok =
      :telemetry.attach_many(
        handler_id,
        [@prefix ++ [:start], @prefix ++ [:stop]],
        fn event, measurements, metadata, _config ->
          send(me, {:telemetry_event, event, measurements, metadata})
        end,
        nil
      )

    try do
      result = fun.()
      {result, drain_events([])}
    after
      :telemetry.detach(handler_id)
    end
  end

  defp drain_events(acc) do
    receive do
      {:telemetry_event, event, measurements, metadata} ->
        drain_events([{event, measurements, metadata} | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  # --- the happy path ----------------------------------------------------------

  test "a successful descriptor span emits the closed start/stop pair" do
    setup = ChainFixture.base()

    {result, events} =
      capture_events(fn ->
        CharterAgreementSigner.sign_descriptor(
          ChainFixture.mint(setup.issuer.claims),
          {RawKey, setup.issuer_handle}
        )
      end)

    assert {:ok, %{descriptor: _compact}} = result

    assert [
             {@prefix ++ [:start], %{count: 1}, %{object: :descriptor}},
             {@prefix ++ [:stop], %{duration: duration},
              %{object: :descriptor, result_class: :ok}}
           ] = events

    assert is_integer(duration) and duration >= 0
  end

  # --- failure classes driven through the REAL entry points --------------------
  #
  # Each public error shape gets a driver that produces it for real; the stop
  # event's class is asserted against the shape the docs promise. This is the
  # axis-proof: a wrong classify clause reds HERE, not merely in the docs tie.

  test ":invalid_input class fires for malformed opts through the real entry point" do
    setup = ChainFixture.base()

    {_result, events} =
      capture_events(fn ->
        CharterAgreementSigner.sign_descriptor(
          ChainFixture.mint(setup.issuer.claims),
          {RawKey, setup.issuer_handle},
          :bad_opts
        )
      end)

    assert [{_start, _, _}, {@prefix ++ [:stop], _, %{result_class: :invalid_input}}] = events
  end

  test ":invalid_key_handle class fires for a crashing handle through the real entry point" do
    setup = ChainFixture.base()

    {_result, events} =
      capture_events(fn ->
        CharterAgreementSigner.sign_descriptor(
          ChainFixture.mint(setup.issuer.claims),
          {:NoSuchCustodyModule, :ref}
        )
      end)

    assert [{_start, _, _}, {@prefix ++ [:stop], _, %{result_class: :invalid_key_handle}}] =
             events
  end

  test ":signing_failed class fires for a wrong-key handle through the real entry point" do
    setup = ChainFixture.base()
    rogue_private = :crypto.generate_key(:eddsa, :ed25519, <<9::256>>) |> elem(1)
    rogue = {elem(setup.issuer_handle, 0), elem(setup.issuer_handle, 1), rogue_private}

    {_result, events} =
      capture_events(fn ->
        CharterAgreementSigner.sign_descriptor(
          ChainFixture.mint(setup.issuer.claims),
          {RogueKey, rogue}
        )
      end)

    assert [{_start, _, _}, {@prefix ++ [:stop], _, %{result_class: :signing_failed}}] = events
  end

  test ":refused class fires for an unpinned snapshot key through the real entry point" do
    Code.ensure_loaded!(RawKey)
    :erlang.trace_pattern({RawKey, :sign, 2}, true, [:call_count])
    on_exit(fn -> :erlang.trace_pattern({RawKey, :sign, 2}, false, [:call_count]) end)
    setup = ChainFixture.base()
    stranger = RawKey.generate("stranger-key-001", <<7::256>>)

    {result, events} =
      capture_events(fn ->
        CharterAgreementSigner.sign_descriptor(
          ChainFixture.mint(setup.issuer.claims),
          {RawKey, stranger}
        )
      end)

    assert result == {:error, {:refused, :signing_key_mismatch}}
    assert {:call_count, 0} = :erlang.trace_info({RawKey, :sign, 2}, :call_count)

    assert [{_start, _, _}, {@prefix ++ [:stop], _, %{result_class: :refused}}] =
             events
  end

  test ":refused class fires for false revision coordinates through the real entry point" do
    setup = ChainFixture.base()
    {:ok, set} = ChainFixture.raw_set(setup, [setup.genesis], [], [])

    false_claims =
      CharterAgreementSigner.ChainFixture.mint(
        CharterAgreementSigner.AcceptanceFixture.claims(setup.genesis, setup.issuer, "issuer", %{
          "revision_digest" =>
            CharterAgreementSigner.CharterRevisionFixture.tagged(
              :charter_revision_content,
              "not-retained"
            )
        })
      )

    {_result, events} =
      capture_events(fn ->
        CharterAgreementSigner.sign_acceptance(false_claims, {RawKey, setup.issuer_handle}, set)
      end)

    assert [
             {_start, _, %{object: :acceptance}},
             {@prefix ++ [:stop], _, %{result_class: :refused}}
           ] =
             events
  end

  # --- the value-free invariant ------------------------------------------------

  test "the value-free invariant holds on every real emission" do
    setup = ChainFixture.base()

    {_result, events} =
      capture_events(fn ->
        CharterAgreementSigner.sign_descriptor(
          ChainFixture.mint(setup.issuer.claims),
          {RawKey, setup.issuer_handle}
        )
      end)

    private = elem(setup.issuer_handle, 2)

    for {_event, measurements, metadata} <- events do
      assert map_size(metadata) <= 2
      assert Map.keys(metadata) |> Enum.all?(&(&1 in [:object, :result_class]))
      assert Map.keys(measurements) |> Enum.all?(&(&1 in [:count, :duration]))

      refute inspect(metadata) =~ inspect(private)
      refute inspect(measurements) =~ inspect(setup.issuer.claims)
    end
  end

  test "the shape validators refuse anything outside the closed axes" do
    assert {:error, :telemetry_invalid} = Telemetry.emit_start(:not_an_object)
    assert {:error, :telemetry_invalid} = Telemetry.emit_stop(:descriptor, -1, :ok)
    assert {:error, :telemetry_invalid} = Telemetry.emit_stop(:descriptor, 1, :not_a_class)
    assert {:error, :telemetry_invalid} = Telemetry.emit_stop(:not_an_object, 1, :ok)
    assert {:error, :telemetry_invalid} = Telemetry.emit_stop(:descriptor, :not_integer, :ok)
  end

  # --- emission fault tolerance --------------------------------------------------
  #
  # A real :telemetry dispatch into a REALLY faulting attached handler.
  # telemetry 1.4 contains handler faults itself (the handler is removed and
  # re-reported on [telemetry, handler, failure]), so the emitters carry no
  # dispatch rescue — these tests pin that containment end-to-end and the
  # property it exists for: telemetry never outranks the signature.

  test "a raising attached handler never reaches the signer's result" do
    # :telemetry detaches a handler on its FIRST fault, so each phase below
    # attaches a FRESH faulting handler — every assert stays load-bearing.
    :ok =
      :telemetry.attach(
        "telemetry-crash-raise-1",
        @prefix ++ [:start],
        fn _e, _m, _md, _c -> raise "handler boom" end,
        nil
      )

    # :telemetry contains the raise (the emitter still returns :ok) ...
    assert :ok = Telemetry.emit_start(:descriptor)
  after
    :telemetry.detach("telemetry-crash-raise-1")
  end

  test "an exiting attached handler never reaches the emitter" do
    # The :exit fault shape (what a GenServer call timeout inside a handler
    # takes), contained the same way — fresh handler per emission.
    :ok =
      :telemetry.attach(
        "telemetry-crash-exit-1",
        @prefix ++ [:start],
        fn _e, _m, _md, _c -> exit(:handler_exit) end,
        nil
      )

    assert :ok = Telemetry.emit_start(:descriptor)

    :ok =
      :telemetry.attach(
        "telemetry-crash-exit-2",
        @prefix ++ [:stop],
        fn _e, _m, _md, _c -> exit(:handler_exit) end,
        nil
      )

    assert :ok = Telemetry.emit_stop(:descriptor, 1, :ok)
  after
    :telemetry.detach("telemetry-crash-exit-1")
    :telemetry.detach("telemetry-crash-exit-2")
  end

  test "a faulting handler attached across a real sign leaves the artifact unchanged" do
    # The end-to-end property the containment exists for: telemetry never
    # outranks the signature. The handler faults on the sign's OWN start
    # emission, mid-span — the artifact still returns.
    setup = ChainFixture.base()

    :ok =
      :telemetry.attach_many(
        "telemetry-crash-sign",
        [@prefix ++ [:start], @prefix ++ [:stop]],
        fn _e, _m, _md, _c -> raise "handler boom" end,
        nil
      )

    assert {:ok, %{descriptor: _compact}} =
             CharterAgreementSigner.sign_descriptor(
               ChainFixture.mint(setup.issuer.claims),
               {RawKey, setup.issuer_handle}
             )
  after
    :telemetry.detach("telemetry-crash-sign")
  end

  test "the finish failure class remains available for a CAP contract failure" do
    outcome = {:error, :verification_failed}

    {result, events} =
      capture_events(fn -> Telemetry.sign_span(:descriptor, fn -> outcome end) end)

    assert result == outcome

    assert [{_start, _, _}, {@prefix ++ [:stop], _, %{result_class: :verification_failed}}] =
             events
  end

  test "an off-spec span result classifies as :signing_failed, never success" do
    # sign_span/2 is the public seam: a fun returning outside the signer's
    # closed vocabulary is a signing-path anomaly — the classify catch-all
    # must label it :signing_failed (the loud operator signal), never :ok.
    {result, events} =
      capture_events(fn -> Telemetry.sign_span(:descriptor, fn -> :off_spec end) end)

    assert :off_spec == result

    assert [
             {@prefix ++ [:start], _, _},
             {@prefix ++ [:stop], _, %{result_class: :signing_failed}}
           ] = events
  end

  test "an out-of-scope key is classified as a refusal" do
    outcome = {:error, {:refused, :signer_outside_scope}}

    {result, events} =
      capture_events(fn -> Telemetry.sign_span(:receipt, fn -> outcome end) end)

    assert result == outcome

    assert [{_start, _, _}, {@prefix ++ [:stop], _, %{object: :receipt, result_class: :refused}}] =
             events
  end

  test "the closed axes are exactly the four objects and seven classes" do
    assert Telemetry.objects() == [:descriptor, :receipt, :acceptance, :termination]

    assert Telemetry.classes() == [
             :ok,
             :invalid_input,
             :invalid_key_handle,
             :signing_failed,
             :verification_failed,
             :refused,
             :unsupported_substrate
           ]
  end

  # --- the docs-table acceptance tie (bidirectional) ----------------------------

  test "the telemetry guide documents exactly the closed axes and events" do
    path = Path.expand("../../documentation/topics/integration/telemetry.md", __DIR__)
    docs = File.read!(path)

    for object <- Telemetry.objects() do
      assert docs =~ ":#{object}", "#{path} misses the object :#{object}"
    end

    for class <- Telemetry.classes() do
      assert docs =~ ":#{class}", "#{path} misses the class :#{class}"
    end

    assert docs =~ "[:charter_agreement_signer, :sign, :start]"
    assert docs =~ "[:charter_agreement_signer, :sign, :stop]"

    # The phantom direction: a documented axis value the module does not emit
    # (docs naming e.g. :invalid_report would tie-green one-way). Scoped to
    # the doc's "## The closed axes" section — every backticked atom THERE
    # must be a live axis member, while prose elsewhere may mention
    # :telemetry.attach and friends freely.
    [_, axis_section_and_rest] = String.split(docs, "## The closed axes", parts: 2)
    axis_section = axis_section_and_rest |> String.split("\n## ") |> List.first()

    for match <- Regex.scan(~r/`:(\w+)`/, axis_section) do
      atom = match |> Enum.at(1) |> String.to_atom()

      assert atom in (Telemetry.objects() ++ Telemetry.classes()),
             "docs name :#{atom} outside the closed axes"
    end
  end
end
