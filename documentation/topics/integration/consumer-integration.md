<!--
SPDX-FileCopyrightText: 2026 BaseLabs Holdings LLC
SPDX-License-Identifier: Apache-2.0
-->

# Consuming charter artifacts from this signer

Use this guide if your application receives artifacts from a charter
party. It shows how to verify them using only `charter_agreement_protocol`
(CAP). See the [lifecycle example](https://github.com/baselabs/charter_agreement_signer/tree/master/examples/charter_lifecycle)
for the same verification flow in a working application.

## 1. What the signer produces

Each successful call returns one attached compact JWS in a result map.
`sign_party_replacement/4` returns `{:ok, %{acceptance: compact}}`
with the departing party's marked acceptance.

| Artifact | Compact `typ` | Verify with |
|---|---|---|
| Party descriptor | `cap+party` | `CAP.verify_descriptor/3` (genesis: predecessor `nil`; successors: the prior descriptor's facts) |
| Acceptance | `cap+acceptance` | `CAP.verify_acceptance/4` |
| Termination notice | `cap+termination` | `CAP.verify_termination/4` |
| Receipt | `cap+receipt` | `CAP.verify_receipt/3` |

The signer verifies each artifact before returning it. The receiving
application must verify the bytes again with its own retained context.

### Emission pairs

Legacy artifacts, including receipts, use `"Ed25519"` at protocol revision 2
or `"ML-DSA-65"` or `"ML-DSA-87"` at revision 3. Use any of these algorithms for
revision-8 descriptors, acceptances (including the assignor's marked
acceptance), and termination notices, or for revision-9 descriptors.
Revision-9 descriptors carry a fresh possession proof for each active key.
The full profile verifies retained artifacts that use a verify-only
algorithm, including revision-1 JWS headers with `alg: "EdDSA"`.

Verification composes across supported revisions when the retained context,
profile, and runtime admit every required algorithm. Upgrade a verifier that lacks a newly selected
emission identity before exchanging artifacts that use it.

## 2. The counterparty's verify kit (CAP only)

```elixir
alias CharterAgreementProtocol, as: CAP
limits = CAP.Limits.default()

# Descriptors: verify each party's chain (genesis first), retain the facts.
{:ok, issuer_facts} = CAP.verify_descriptor(issuer_descriptor_compact, nil, limits)

# Decode the unsigned canonical revision bytes. Its digest binds the content.
{:ok, revision} = CAP.decode_charter_revision(revision_bytes, limits)

# The descriptor chain view the set-aware verifies need:
{:ok, chain} = CAP.verify_descriptor_chain([issuer_descriptor_compact], limits)

# An acceptance the counterparty received:
{:ok, acceptance_facts} =
  CAP.verify_acceptance(acceptance_compact, revision, chain, limits)

# Authenticate a receipt using the revisions and signed evidence you hold.
{:ok, view} = CAP.verify_chain(revisions, acceptances, descriptors, terminations, limits)
{:ok, receipt_facts} = CAP.verify_receipt(receipt_compact, view, limits)
```

Read `receipt_facts.named_revision` for whether the named revision is accepted,
proposed or absent, and `receipt_facts.view_fork` for fork evidence in the view.
`governing_match` describes the held chain at the receipt's issuer-authored
`occurred_at`. Use `envelope_digest` when tracking the exact compact. Use
`CAP.decode_receipt/2` for a claims-only read.

## 3. When the counterparty also signs

A charter party that also signs can use the library with its own custody
handle. These obligations apply to any signing application:

1. **Atomic key custody.** `kid` and the public key resolve in one
   `key_identity/1` snapshot; the party descriptor's `verification_keys`
   pins exactly the key the handle signs with.
2. **Post-sign verification.** Verify what you signed, through CAP, before
   releasing the artifact (this library does it on every path; a host that
   signs by hand owes the same).
3. **Closed, value-free failures.** A signing host never echoes claims
   content, raw protocol errors, or key material into logs, HTTP bodies, or
   other cross-boundary channels. CAP's failures are value-free precisely so
   they are safe to relay; collapse raw errors to closed atoms at your
   boundary. `examples/charter_lifecycle`'s exchange module shows the
   collapse in code.

## 4. Trust decisions

CAP verifies the supplied view. Your application owns identity, legal effect,
freshness, and authority decisions. See [Security boundaries](security.md).

## Refuse an unauthorized public key before calling the handle

Pass `key_identity: {kid, public_key}` when the caller already knows the
public identity. CAP prepares with that identity before either handle
callback for receipts, acceptances, terminations and descriptors through
revision 8. An identity absent from the required descriptor history returns
`{:error, {:refused, :signing_key_mismatch}}` without a snapshot or signature
request.

After successful preparation, a different handle snapshot returns the
same refusal and leaves the signing callback uncalled.

For revision-9 descriptors, the declared identity applies to continuity.
CAS compares it against the continuity snapshot before custody signs any
possession proof. CAP prepares continuity once every proof is assembled.
