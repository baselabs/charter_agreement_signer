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

Supply a client module for the network HSM. Return `{:ok, binary}` or
`{:error, term}` from `sign/2`. If the callback exits, the signer returns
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

  @impl true
  def sign(message, hsm_key_ref) when is_binary(message) do
    client().sign_ed25519(hsm_key_ref, message)
  end

  def sign(_message, _ref), do: {:error, :invalid_handle}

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

  # ref names an immutable Ed25519 key version, never a mutable rotation alias.
  # Configure :my_app, :kms_client with your client module.
  @impl true
  def sign(message, kms_ref) when is_binary(message) do
    case client().sign(kms_ref, message) do
      {:ok, <<sig::binary-size(64)>>} -> {:ok, sig}
      {:ok, _wrong_size} -> {:error, :kms_bad_signature_size}
      {:error, reason} -> {:error, reason}
    end
  end

  def sign(_message, _ref), do: {:error, :invalid_handle}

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

Use `sign_descriptor/3` with `"protocol_revision" => 8`
for a committed descriptor or its successor. Compute the successor's complete
active key commitment with CAP's `descriptor_next_key_commitment/2`
and put it in the current descriptor's `next_key_commitment` field. To sign
the successor, supply the current descriptor's verified facts in
`:predecessor` and use a handle for one of its active signing keys.

CAP checks the opening before the handle signs. A failed opening returns
`descriptor_commitment_mismatch` as an invalid-input code. After signing,
include the complete signed history in the unsigned distribution document.
Encode the document with `CAP.encode_descriptor_publication/2`, then
verify the bytes with `CAP.verify_descriptor_publication/2`.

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
