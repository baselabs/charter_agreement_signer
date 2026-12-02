defmodule CharterAgreementSignerTest do
  @moduledoc """
  Round-trips for all four signing surfaces: each sign path produces a
  compact that CAP's own public verify functions accept, the protected
  header's kid is ALWAYS the handle snapshot's, and the post-sign verify
  catches a snapshot key the party descriptor does not pin.
  """

  use ExUnit.Case, async: false

  alias CharterAgreementProtocol, as: CAP
  alias CharterAgreementProtocol.{ArtifactSet, Error, Limits}
  alias CharterAgreementSigner.Keys.{RawKey, RawMLDSA65}

  alias CharterAgreementSigner.{
    AcceptanceFixture,
    ChainFixture,
    CharterRevisionFixture,
    DescriptorFixture,
    ReceiptFixture,
    TerminationFixture
  }

  setup do
    Code.ensure_loaded!(RawKey)
    :erlang.trace_pattern({RawKey, :sign, 2}, true, [:call_count])
    on_exit(fn -> :erlang.trace_pattern({RawKey, :sign, 2}, false, [:call_count]) end)
  end

  defp refute_signed do
    assert {:call_count, 0} = :erlang.trace_info({RawKey, :sign, 2}, :call_count)
  end

  # Substrate note: minting ML-DSA-65 keys needs the OTP runtime linked
  # against OpenSSL >= 3.5 (Ubuntu 24.04's system OpenSSL is 3.0.x). Each
  # capable Linux CI lane runs it. The capability-limited lane and local
  # OTP builds linked against an older OpenSSL exclude the tag.
  @tag :requires_mldsa_substrate
  test "sign_descriptor mints ML-DSA-65 at revision 3 end-to-end" do
    {kid, mldsa_public, mldsa_private} = RawMLDSA65.generate("mldsa-key-001")
    handle = {RawMLDSA65, {kid, mldsa_public, mldsa_private}}

    claims = %{
      "protocol_revision" => 3,
      "descriptor_number" => 1,
      "verification_keys" => [
        %{
          "key_id" => kid,
          "algorithm" => "ML-DSA-65",
          "public_key" => Base.url_encode64(mldsa_public, padding: false),
          "status" => "active"
        }
      ],
      "attestation_hints" => [],
      "extensions" => %{"critical" => %{}, "optional" => %{}},
      "effective_from" => "2026-08-25T10:00:00Z"
    }

    assert {:ok, %{descriptor: compact}} =
             CharterAgreementSigner.sign_descriptor(claims, handle, %{algorithm: "ML-DSA-65"})

    assert {:ok, facts} = CAP.verify_descriptor(compact, nil, Limits.default())
    assert facts.descriptor.protocol_revision == 3
    assert header_kid(compact) == "mldsa-key-001"

    assert {:error, :invalid_key_handle} =
             CharterAgreementSigner.sign_descriptor(claims, handle, %{algorithm: "ML-DSA-87"})

    # CAP checks the snapshot against the selected key algorithm.
    classical = {RawKey, RawKey.generate("classical", :binary.copy(<<1>>, 32))}

    assert {:error, :invalid_key_handle} =
             CharterAgreementSigner.sign_descriptor(claims, classical, %{algorithm: "ML-DSA-65"})
  end

  test "sign_descriptor round-trips through CAP verify with the snapshot kid" do
    setup = ChainFixture.base()
    handle = {RawKey, setup.issuer_handle}

    assert {:ok, %{descriptor: compact}} =
             CharterAgreementSigner.sign_descriptor(
               ChainFixture.mint(setup.issuer.claims),
               handle
             )

    assert {:ok, _facts} = CAP.verify_descriptor(compact, nil, Limits.default())

    assert header_kid(compact) == "issuer-key-001"
  end

  test "sign_acceptance round-trips through CAP verify against the retained view" do
    setup = ChainFixture.base()
    {:ok, set} = ChainFixture.raw_set(setup, [setup.genesis], [], [])
    claims = ChainFixture.mint(AcceptanceFixture.claims(setup.genesis, setup.issuer, "issuer"))

    assert {:ok, %{acceptance: compact}} =
             CharterAgreementSigner.sign_acceptance(claims, {RawKey, setup.issuer_handle}, set)

    {:ok, revision} = CAP.decode_charter_revision(setup.genesis.bytes, Limits.default())
    {:ok, chain} = CAP.verify_descriptor_chain([setup.issuer.compact], Limits.default())

    assert {:ok, _facts} = CAP.verify_acceptance(compact, revision, chain, Limits.default())
  end

  test "sign_termination round-trips through CAP verify against the accepted view" do
    setup = ChainFixture.base()
    acceptances = ChainFixture.dual_acceptances(setup.genesis, setup)
    {:ok, set} = ChainFixture.raw_set(setup, [setup.genesis], acceptances, [])
    claims = ChainFixture.mint(TerminationFixture.claims(setup.genesis, setup.issuer, "issuer"))

    assert {:ok, %{termination: compact}} =
             CharterAgreementSigner.sign_termination(claims, {RawKey, setup.issuer_handle}, set)

    {:ok, revision} = CAP.decode_charter_revision(setup.genesis.bytes, Limits.default())
    {:ok, chain} = CAP.verify_descriptor_chain([setup.issuer.compact], Limits.default())

    assert {:ok, _facts} = CAP.verify_termination(compact, revision, chain, Limits.default())
  end

  test "sign_receipt round-trips against an accepted revision in chain facts" do
    setup = ChainFixture.base()
    {:ok, chain} = ChainFixture.accepted_chain(setup)
    claims = ChainFixture.mint(ReceiptFixture.claims(setup.genesis))

    assert {:ok, %{receipt: compact}} =
             CharterAgreementSigner.sign_receipt(claims, {RawKey, setup.issuer_handle}, chain)

    assert {:ok, %{named_revision: :accepted, view_fork: :none} = facts} =
             CAP.verify_receipt(compact, chain, Limits.default())

    assert {:ok, receipt} = CAP.decode_receipt(compact, Limits.default())
    assert facts.envelope_digest == CAP.CompactJws.envelope_digest(receipt.envelope)
  end

  @tag :requires_mldsa_substrate
  test "ML-DSA receipt signs against an active key in an accepted chain" do
    {kid, public, _private} = key = RawMLDSA65.generate("issuer-ml-key")

    declaration = %{
      "key_id" => kid,
      "algorithm" => "ML-DSA-65",
      "public_key" => Base.url_encode64(public, padding: false),
      "status" => "active"
    }

    setup = ChainFixture.base([declaration])
    {:ok, chain} = ChainFixture.accepted_chain(setup)
    claims = ReceiptFixture.claims(setup.genesis, %{"protocol_revision" => 3})

    assert {:ok, %{receipt: compact}} =
             CharterAgreementSigner.sign_receipt(claims, {RawMLDSA65, key}, chain,
               algorithm: "ML-DSA-65"
             )

    assert {:ok, %{named_revision: :accepted, signing_key_id: ^kid}} =
             CAP.verify_receipt(compact, chain, Limits.default())
  end

  test "a snapshot key absent from the descriptor is refused before signing" do
    setup = ChainFixture.base()
    stranger = RawKey.generate("stranger-key-001", <<7::256>>)

    assert {:error, {:refused, :signing_key_mismatch}} =
             CharterAgreementSigner.sign_descriptor(
               ChainFixture.mint(setup.issuer.claims),
               {RawKey, stranger}
             )

    refute_signed()
  end

  test "a successor without predecessor facts is rejected before signing" do
    setup = ChainFixture.base()

    successor_claims =
      Map.merge(ChainFixture.mint(setup.issuer.claims), %{
        "descriptor_number" => 2,
        "party_id" => setup.issuer.party_id,
        "prev_descriptor_digest" => setup.issuer.digest
      })

    assert {:error, {:invalid_input, :descriptor_chain_invalid}} =
             CharterAgreementSigner.sign_descriptor(
               successor_claims,
               {RawKey, setup.issuer_handle}
             )

    refute_signed()
  end

  test "invalid limits are rejected as input, not as verification failures" do
    setup = ChainFixture.base()

    assert {:error, {:invalid_input, :invalid_limits}} =
             CharterAgreementSigner.sign_descriptor(
               ChainFixture.mint(setup.issuer.claims),
               {RawKey, setup.issuer_handle},
               %{
                 limits: :not_limits
               }
             )
  end

  test "limits too small for the final acceptance reject before signing" do
    setup = ChainFixture.base()
    {:ok, set} = ChainFixture.raw_set(setup, [setup.genesis], [], [])
    claims = ChainFixture.mint(AcceptanceFixture.claims(setup.genesis, setup.issuer, "issuer"))

    assert {:error, {:invalid_input, :signing_input_invalid}} =
             CharterAgreementSigner.sign_acceptance(claims, {RawKey, setup.issuer_handle}, set, %{
               limits: %{Limits.default() | max_bytes: 200}
             })

    refute_signed()
  end

  test "limits too small for a context descriptor reject before signing" do
    setup = ChainFixture.base()
    {kid, _public, private} = setup.issuer_handle

    fat_claims =
      Map.merge(setup.issuer.claims, %{
        "extensions" => %{
          "critical" => %{},
          "optional" => %{
            "com.example/pad" => String.duplicate("x", 3_000),
            "com.example/flags" => %{"ratio" => 0.5, "enabled" => true}
          }
        }
      })

    fat = DescriptorFixture.compact(fat_claims, kid, private)

    genesis =
      CharterRevisionFixture.genesis(
        claims: %{
          "parties" => [
            %{"party_descriptor_digest" => fat.digest, "role" => "issuer"},
            %{"party_descriptor_digest" => setup.acceptor.digest, "role" => "acceptor"}
          ],
          "extensions" => %{"critical" => %{}, "optional" => %{"com.example/flags" => true}}
        }
      )

    mid = div(byte_size(genesis.bytes) + byte_size(fat.compact), 2)

    {:ok, set} =
      ArtifactSet.build([genesis.bytes], [], [], [fat.compact, setup.acceptor.compact])

    claims = ChainFixture.mint(AcceptanceFixture.claims(genesis, fat, "issuer"))

    assert {:error, {:invalid_input, :limit_exceeded}} =
             CharterAgreementSigner.sign_acceptance(claims, {RawKey, setup.issuer_handle}, set, %{
               limits: %{Limits.default() | max_bytes: mid}
             })

    refute_signed()
  end

  test "a termination over an already-terminated charter is refused before the key is used" do
    # The bilateral endgame is ONE notice per charter: the acceptor's notice
    # in the retained set terminates it, and CAP's honest-signer rules refuse
    # the issuer's own second notice (an equivocation over a settled
    # charter) BEFORE the key is touched.
    setup = ChainFixture.base()
    acceptances = ChainFixture.dual_acceptances(setup.genesis, setup)

    {_, acceptor_termination} =
      ChainFixture.termination(setup.genesis, setup.acceptor, setup.acceptor_handle, "acceptor")

    {:ok, set} = ChainFixture.raw_set(setup, [setup.genesis], acceptances, [acceptor_termination])
    claims = ChainFixture.mint(TerminationFixture.claims(setup.genesis, setup.issuer, "issuer"))

    assert {:error, {:refused, :signing_refused}} =
             CharterAgreementSigner.sign_termination(claims, {RawKey, setup.issuer_handle}, set)

    refute_signed()
  end

  test "successor acceptance checks the accepted predecessor before descriptor history" do
    setup = ChainFixture.base()
    second_handle = RawKey.generate("issuer-key-002", <<3::256>>)
    third_handle = RawKey.generate("issuer-key-003", <<4::256>>)

    second_claims =
      Map.merge(setup.issuer.claims, %{
        "descriptor_number" => 2,
        "party_id" => setup.issuer.digest,
        "prev_descriptor_digest" => setup.issuer.digest,
        "verification_keys" => [DescriptorFixture.key(second_handle)],
        "effective_from" => "2026-08-25T10:01:00Z"
      })

    second =
      DescriptorFixture.compact(second_claims, setup.issuer.kid, elem(setup.issuer_handle, 2))

    third_claims =
      Map.merge(second_claims, %{
        "descriptor_number" => 3,
        "prev_descriptor_digest" => second.digest,
        "verification_keys" => [DescriptorFixture.key(third_handle)],
        "effective_from" => "2026-08-25T10:02:00Z"
      })

    third =
      DescriptorFixture.compact(third_claims, elem(second_handle, 0), elem(second_handle, 2))

    revision_claims =
      Map.merge(setup.genesis.claims, %{
        "revision_number" => 2,
        "charter_id" => setup.genesis.charter_id,
        "prev_revision_digest" => setup.genesis.digest,
        "effective_from" => "2026-08-25T12:01:00Z",
        "parties" => [
          %{"party_descriptor_digest" => third.digest, "role" => "issuer"},
          %{"party_descriptor_digest" => setup.acceptor.digest, "role" => "acceptor"}
        ]
      })

    revision =
      CharterRevisionFixture.from_claims(revision_claims, setup.genesis.legal_text,
        charter_id: setup.genesis.charter_id
      )

    # The genesis names both held histories. Revision 2 names descriptor 3,
    # while the issuer history in this view stops at descriptor 2.
    descriptors = [setup.issuer.compact, second.compact, setup.acceptor.compact]
    revisions = [setup.genesis.bytes, revision.bytes]
    {:ok, set} = ArtifactSet.build(revisions, [], [], descriptors)
    claims = ChainFixture.mint(AcceptanceFixture.claims(revision, third, "issuer"))
    handle = {RawKey, third_handle}
    input = %{"kid" => elem(third_handle, 0), "claims" => claims}

    assert {:error, %Error{code: :signing_refused, subject: ["signing_input", "claims"]}} =
             CAP.acceptance_signing_input(input, set)

    assert {:error, {:refused, :signing_refused}} =
             CharterAgreementSigner.sign_acceptance(claims, handle, set)

    refute_signed()

    acceptances = ChainFixture.dual_acceptances(setup.genesis, setup)
    {:ok, unheld} = ArtifactSet.build(revisions, acceptances, [], descriptors)

    assert {:ok, _input} = CAP.acceptance_signing_input(input, unheld)

    assert {:error, {:invalid_input, :acceptance_claims_mismatch}} =
             CharterAgreementSigner.sign_acceptance(claims, handle, unheld)

    refute_signed()

    # Holding descriptor 3 makes the same request succeed.
    {:ok, complete} =
      ArtifactSet.build(revisions, acceptances, [], descriptors ++ [third.compact])

    assert {:ok, %{acceptance: _compact}} =
             CharterAgreementSigner.sign_acceptance(claims, handle, complete)
  end

  test "keyword-list options work and malformed options return the closed error" do
    setup = ChainFixture.base()
    handle = {RawKey, setup.issuer_handle}

    assert {:ok, %{descriptor: _compact}} =
             CharterAgreementSigner.sign_descriptor(
               ChainFixture.mint(setup.issuer.claims),
               handle,
               []
             )

    for bad_opts <- [:atom, "string", {1, 2}, 42] do
      assert {:error, {:invalid_input, :invalid_type}} =
               CharterAgreementSigner.sign_descriptor(
                 ChainFixture.mint(setup.issuer.claims),
                 handle,
                 bad_opts
               )
    end
  end

  test "unknown option keys are invalid_type, so a typo never falls back to the default" do
    setup = ChainFixture.base()
    handle = {RawKey, setup.issuer_handle}
    claims = ChainFixture.mint(setup.issuer.claims)

    for bad_opts <- [
          %{algoritm: "ML-DSA-65"},
          [algorithm: "Ed25519", extra: true],
          CAP.Limits.default(),
          %{nil => 1}
        ] do
      assert {:error, {:invalid_input, :invalid_type}} =
               CharterAgreementSigner.sign_descriptor(claims, handle, bad_opts),
             inspect(bad_opts)
    end

    # :predecessor belongs to descriptors only
    assert {:error, {:invalid_input, :invalid_type}} =
             CharterAgreementSigner.sign_receipt(%{}, handle, nil, predecessor: nil)
  end

  test "options that are not a keyword list or an atom-keyed map are invalid_type, never a raise" do
    setup = ChainFixture.base()
    handle = {RawKey, setup.issuer_handle}
    claims = ChainFixture.mint(setup.issuer.claims)

    # a list that is not a keyword list; a repeated key; string keys, which
    # would otherwise be ignored and fall back to the default algorithm
    for bad_opts <- [
          [:x],
          [{"algorithm", "Ed25519"}],
          [algorithm: "bogus", algorithm: "Ed25519"],
          %{"algorithm" => "bogus"}
        ] do
      assert {:error, {:invalid_input, :invalid_type}} =
               CharterAgreementSigner.sign_descriptor(claims, handle, bad_opts),
             inspect(bad_opts)
    end
  end

  defp header_kid(compact) do
    [protected_segment, _payload_segment, _signature] = String.split(compact, ".")

    {:ok, protected_bytes} = CharterAgreementProtocol.Base64Url.decode(protected_segment)
    %{"kid" => kid} = JSON.decode!(protected_bytes)
    kid
  end
end
