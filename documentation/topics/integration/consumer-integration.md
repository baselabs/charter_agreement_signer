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

Legacy artifacts, including receipts, use `"Ed25519"` at protocol
revision 2 by default or `"ML-DSA-65"` at revision 3. Revision-8 party descriptors, acceptances (including the
assignor's marked acceptance), and termination notices can use either
algorithm with `protocol_revision` 8. Retained revision-1 artifacts
(`alg: "EdDSA"`) remain verifiable under the full profile on a capable runtime,
subject to strict encoding rules and published security corrections.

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

# A revision-only receipt check: structure and bindings, NOT its signature.
{:ok, receipt_facts} = CAP.verify_receipt(receipt_compact, revision, limits)
```

A receipt checked against only an unsigned revision reports `:signature` in
`not_verified`: no descriptor key or governing view is available. For an
authenticated receipt, pass full verified `ChainFacts` to `verify_receipt/3`
and inspect its signature, governance and conflict facts.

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
callback. Where the context supplies descriptor membership evidence, an
identity absent from that history returns
`{:error, {:refused, :signing_key_mismatch}}` without a snapshot or signature
request.

After successful preparation, a different handle snapshot returns the
same refusal and leaves the signing callback uncalled.

For receipts against a bare legacy revision, CAP checks key shape and runtime
support during preparation. The signer then compares the declared identity
to the handle snapshot before signing. Revision 8 requires verified chain
context for receipt signing.
