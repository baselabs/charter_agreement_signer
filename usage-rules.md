<!--
SPDX-FileCopyrightText: 2026 BaseLabs Holdings LLC
SPDX-License-Identifier: Apache-2.0
-->

# Usage rules

Follow these rules when writing code that signs charter artifacts or accepts
them from another party. Check [Compatibility](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/reference/compatibility.md)
before choosing dependencies and a runtime.

## Keep private keys in custody

Pass a `{module, ref}` handle. Implement `key_identity/1` to return
`{:ok, {kid, public_key}}` from one observation of the key version used by
`sign/2`. Implement `sign(request, ref)` with CAP's `SigningRequest` and sign
its `transcript`. Keep key bytes out of claims and handle references. See the
[custody recipes](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/how-to/recipes.md).

```elixir
# Correct: the handle names an immutable custody key version.
handle = {MyApp.Custody, key_version_ref}

# Incorrect: the handle carries raw private key material.
handle = {MyApp.Custody, raw_private_key}
```

## Use the entry point for the artifact

Call `sign_descriptor/3` for a descriptor, `sign_acceptance/4` for an
acceptance, `sign_party_replacement/4` for a departing party's marked
acceptance, `sign_termination/4` for a termination notice, and
`sign_receipt/4` for a receipt. Give the call the verified context for
that artifact. Pass verified predecessor facts in `:predecessor` when
signing a successor descriptor. For revision 9, pass `:possession_handles`
as a map from each active key ID to its handle. Supply the continuity
handle separately and leave `possession_proofs` out of the claims. Pass
verified `ChainFacts` containing the accepted named revision for a receipt.

Choose the algorithm and claims revision together. Match `:profile` and
`:limits` to the artifacts you expect to read and produce. See the
[signer API](https://hexdocs.pm/charter_agreement_signer/CharterAgreementSigner.html)
for options and the
[integration guide](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/topics/integration/consumer-integration.md)
for emission pairs.

## Stop on refusals and custody failures

Correct the claims or retained view when signing is refused. For a receipt
naming an absent revision, handle `{:refused, :signing_refused}` when the
view recognizes the charter and both roles from accepted revisions. With
no accepted revision in the view, handle
`{:invalid_input, :receipt_claims_mismatch}`.

Check custody and the key snapshot when signing fails. Return only
[documented error reasons](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/reference/errors.md) across trust boundaries.

```elixir
# In your application's result handler, return the closed reason.
def handle_result({:error, {:refused, :signing_key_mismatch}}),
  do: {:error, :signing_key_mismatch}

# Incorrect: bypass the refusal and ask custody to sign alternate bytes.
def handle_result({:error, {:refused, :signing_key_mismatch}}),
  do: sign_alternate_bytes()
```

## Verify incoming artifacts with CAP

Use `charter_agreement_protocol` on the receiving side. Verify the received
bytes against the recipient's retained context before using the facts.
Follow the [counterparty guide](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/topics/integration/consumer-integration.md).
