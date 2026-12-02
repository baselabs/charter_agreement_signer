<!--
SPDX-FileCopyrightText: 2026 BaseLabs Holdings LLC
SPDX-License-Identifier: Apache-2.0
-->

# Recipes

Use these recipes to connect an application to key custody, rotate a key,
or handle artifacts from another party. The HSM and KMS templates require
your own client and custody service. For an in-memory signing example, see
[Getting started](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/tutorials/getting-started.md).

## Recipe: a network-HSM key handle

Supply a client module for the network HSM. Implement `sign(request, ref)` and sign the request's exact `transcript`.
Return `{:ok, binary}` or `{:error, term}`. If the callback exits, the signer returns
`:signing_failed`. An exit in `key_identity/1` returns
`:invalid_key_handle`.

```elixir
defmodule MyApp.HsmHandle do
  @moduledoc """
  Key handle backed by a network HSM. The handle term is the HSM's key
  reference (never key material). The client module is injected:

      config :my_app, :hsm_client, MyApp.HsmClient

  The client implements sign_ed25519/2 and key_identity/1. Its identity
  call returns {:ok, {kid, public_key}} from one atomic observation of the
  same immutable key version used for signing. It never exports private keys.

  The signer catches client exits. A sign/2 timeout maps to
  :signing_failed, and a key_identity/1 timeout maps to :invalid_key_handle.
  """

  @behaviour CharterAgreementSigner

  alias CharterAgreementProtocol.SigningRequest

  @impl true
  def sign(%SigningRequest{alg: "Ed25519", transcript: message}, hsm_key_ref) do
    client().sign_ed25519(hsm_key_ref, message)
  end

  def sign(_request, _ref), do: {:error, :invalid_handle}

  @impl true
  def key_identity(hsm_key_ref) do
    client().key_identity(hsm_key_ref)
  end

  # Resolve the key ID and public key from the same immutable key version.
  defp client, do: Application.fetch_env!(:my_app, :hsm_client)
end
```

## Recipe: a KMS key-identity handle

Supply a client that implements `sign/2` and `describe_signing_key/1`.
The describe call returns `{:ok, %{kid: binary, public_key: binary}}`
for the immutable key version the client signs with.

```elixir
defmodule MyApp.KmsHandle do
  @behaviour CharterAgreementSigner

  alias CharterAgreementProtocol.SigningRequest

  # ref names an immutable Ed25519 key version, never a mutable rotation alias.
  # Configure :my_app, :kms_client with your client module.
  @impl true
  def sign(%SigningRequest{alg: "Ed25519", transcript: message}, kms_ref) do
    case client().sign(kms_ref, message) do
      {:ok, <<sig::binary-size(64)>>} -> {:ok, sig}
      {:ok, _wrong_size} -> {:error, :kms_bad_signature_size}
      {:error, reason} -> {:error, reason}
    end
  end

  def sign(_request, _ref), do: {:error, :invalid_handle}

  @impl true
  def key_identity(kms_ref) do
    # Resolve both values in one describe call.
    with {:ok, %{kid: kid, public_key: <<_::256>> = public}} <-
           client().describe_signing_key(kms_ref) do
      {:ok, {kid, public}}
    end
  end

  # Optional caller self-check. CAP also checks the snapshot against the
  # holder's own descriptor before the custody callback runs.
  @impl true
  def public_key(kms_ref), do: key_identity(kms_ref) |> then(fn
    {:ok, {_kid, public}} -> {:ok, public}
    error -> error
  end)

  defp client, do: Application.fetch_env!(:my_app, :kms_client)
end
```

This template expects a 64-byte Ed25519 signature and a 32-byte Ed25519
public key. Adjust both lengths if you use a different supported algorithm.
A raw signature with the wrong length returns `:signing_failed`.

## Recipe: the counterparty verifier (no signer dependency)

The receiving side of any artifact this library signs depends only on CAP:

```elixir
defmodule MyApp.Counterparty do
  alias CharterAgreementProtocol, as: CAP

  # Return closed atoms at the application boundary.
  def verify_acceptance(acceptance_compact, revision, issuer_descriptor_compact) do
    limits = CAP.Limits.default()

    with {:ok, chain} <- CAP.verify_descriptor_chain([issuer_descriptor_compact], limits),
         {:ok, _facts} <- CAP.verify_acceptance(acceptance_compact, revision, chain, limits) do
      :ok
    else
      {:error, %CAP.Error{code: :signature_invalid}} -> {:error, :bad_signature}
      {:error, %CAP.Error{}} -> {:error, :bad_artifact}
    end
  end
end
```

Full walkthrough: [consumer-integration.md](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/topics/integration/consumer-integration.md).

## Rotate a descriptor key

Pass the current descriptor's verified facts in `:predecessor` and use
an in-scope active predecessor key for continuity. For a revision-9
successor, also pass `:possession_handles` with one entry per active
successor key ID, including any keys carried over from the predecessor.
Leave `possession_proofs` out of the claims.

You can commit to the successor's active key set by setting the current
descriptor's `next_key_commitment` to the result of
`CAP.descriptor_next_key_commitment/2`. To open a commitment, the
successor must retain every promised active key. If the current descriptor
has no commitment, an available in-scope continuity key can sign a
successor that omits or retires a lost key. Retired keys carry no proofs.
If continuity or a required proof is unavailable, re-anchoring needs a
new genesis and a host-controlled party replacement. Replacement still
requires assent from the departing party.

After signing, include the complete signed history in the unsigned
distribution document. Use the final descriptor's revision for a history
that ends at revision 9. Encode with `CAP.encode_descriptor_publication/2`
and verify with `CAP.verify_descriptor_publication/2`.

## Recipe: inspect a signed receipt

Retain the raw revision, acceptance, termination and descriptor bytes used to
build the signing view. Build the artifact set with `CAP.build_set/4`, then use
its arrays to obtain `CAP.ChainFacts` with `CAP.verify_chain/5`. Pass those facts
to `CharterAgreementSigner.sign_receipt/4` with the holder's custody handle.

Pass the returned compact, the raw artifact set, the tagged grant digest from
your own retained reference (or `nil`), and the same limits to
`CAP.inspect_receipt/4`. Use the five-argument form for a restricted profile.

Inspection returns CAP's typed error when verification fails. A successful
inspection contains independent `grant` and `agreement` comparisons. Read
`provenance.scope_status` and `provenance.signer_thumbprint` for the issuer's
scope evidence.

You can encode the whole record with `JSON.encode!/1` and
reconstruct the receipt by joining its three signed segments with periods.
Handle the exported inspection as receipt evidence.

## Porting note: a non-Elixir signer

Follow CAP's specification when producing artifacts in another language.
Build the RFC 7515 signing input from the protected header and canonical
payload. Sign with the key for the selected algorithm and attach the raw
signature at that algorithm's required length.

1. Resolve the key ID and public key from one atomic snapshot. Check each
   signature against that public key before returning it.
2. Use one of the
   [supported emission pairs](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/topics/integration/consumer-integration.md#emission-pairs).
3. Check the port against the [CAP verifier corpus](https://hexdocs.pm/charter_agreement_protocol/conformance.html)
   and the [signer cases](https://github.com/baselabs/charter_agreement_signer/blob/master/priv/conformance/README.md).
   The signer cases cover callback counts, pre-custody refusals, exact
   Ed25519 compacts, and verified ML-DSA-65 successes.
