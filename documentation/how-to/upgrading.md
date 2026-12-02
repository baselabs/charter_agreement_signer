<!--
SPDX-FileCopyrightText: 2026 BaseLabs Holdings LLC
SPDX-License-Identifier: Apache-2.0
-->

# Upgrading

Use this guide to update a signer integration and reverify artifacts it
retains. Check [Compatibility](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/reference/compatibility.md) for supported
versions and security advisories. See the [changelog](https://github.com/baselabs/charter_agreement_signer/blob/master/CHANGELOG.md)
for release history.

## From 1.4.x to 2.0.0

Update the signer and the verifier together. See [Compatibility](../reference/compatibility.md)
for supported requirements. Rebuild retained facts from the original
artifacts with CAP 2.x.

1. Change the custody callback to `sign(request, ref)`. Match on
   `%CharterAgreementProtocol.SigningRequest{}` and sign `request.transcript`
   with the key named by `request.kid` and `request.alg`. Use
   `request.purpose` to distinguish continuity and possession from each
   other and from acceptance, party replacement, termination, and receipt
   signing. Keep returning the raw signature and keep `key_identity/1`
   atomic. See the [custody recipes](recipes.md) for implementations.
2. Replace the decoded revision argument to `sign_receipt/4` with the
   result of `CAP.verify_chain/5` over the revisions, acceptances,
   descriptors, and terminations you hold. The receipt must name an
   accepted revision in that view. Handle `{:error, {:refused, :signing_refused}}`
   for a bare revision, a matching proposal, or an absent revision whose
   charter and roles are recognized by the accepted revisions in the view.
   For an absent revision in a view with no accepted revision, handle
   `{:error, {:invalid_input, :receipt_claims_mismatch}}`.
3. Use the same verified chain facts with `CAP.verify_receipt/3`. Replace
   reads of `chain_conflict` with `view_fork` and `named_revision`.
   Use `CAP.decode_receipt/2` when you only need the claims. Use
   `envelope_digest` for exact compact identity.
4. Upgrade receiving verifiers before issuing revision-9 descriptors.
   Keep the positional continuity handle and pass
   `possession_handles: %{kid => handle}` with every active declaration
   represented. Supply claims without `possession_proofs`. A revision-8
   commitment can open at revision 9 with the same active key set. Keep
   revision-8 artifacts and their existing identities. Use only
   issuance-eligible algorithms in revision-9 key declarations, including
   retired entries.

## Update a 1.0 integration

1. Update the signer and CAP together using the requirements on the
   compatibility page. Record CAP's verification identity alongside the
   evaluated corpus identity.
2. Reverify retained artifacts with the CAP version you deploy. If a
   signing call returns `{:error, {:refused, :signer_outside_scope}}`,
   select a key scoped for the operation. A successor descriptor requires
   a key in the predecessor's descriptor scope.
3. Handle additive error codes. The 1.x stability contract requires a major
   release to remove or rename a public function, option, error shape, or
   telemetry axis. Compatible fixes may change validation of malformed
   input.

## Update a pre-1.0 integration

Reverify views last verified with CAP 0.4.x. A revision that repeats a
descriptor digest fails with `:revision_invalid`. Roles that resolve to
the same history, or a held history that no revision names, fail with
`:chain_invalid`.

Match the current [error reasons](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/reference/errors.md). Treat an
identity mismatch as `{:refused, :signing_key_mismatch}` and a key with
an invalid shape or encoding as `:invalid_key_handle`. Handle malformed
fields in retained context as `{:invalid_input, :invalid_type}`. A
`:verification_failed` result is a post-sign verification failure.

Pass a map or keyword list with documented atom keys and no duplicates.
Replace any non-string algorithm sentinel with `nil` or omit `:algorithm`
to select Ed25519. When you add `:profile` or adjust `:limits`, use the
defaults and scope documented in the
[signer API](https://hexdocs.pm/charter_agreement_signer/CharterAgreementSigner.html).

For signing failures recorded through Telemetry, classify key mismatches as
`:refused` and unsupported runtime outcomes as `:unsupported_substrate`.
See the [telemetry table](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/topics/integration/telemetry.md) for the current
classes.

## Update revision-1 producers

Set the claims' `"protocol_revision"` to 2 for Ed25519 emissions. Choose
`algorithm: "ML-DSA-65"` and revision 3 when required for a legacy emission
and supported by the runtime. See
[emission pairs](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/topics/integration/consumer-integration.md#emission-pairs)
for the supported combinations. Retain existing revision-1 artifacts and
reverify them with CAP when rebuilding your view.
