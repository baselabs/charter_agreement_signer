<!--
SPDX-FileCopyrightText: 2026 BaseLabs Holdings LLC
SPDX-License-Identifier: Apache-2.0
-->

# Security boundaries

Use this page when integrating the signer with your application's key custody.
It covers the checks that surround each signature and the trust decisions
your application makes.

## Custody and verification

Supply a handle that references an immutable key version in your custody
service. The library calls `key_identity/1` to take one snapshot of the
public key and key ID. The protected header uses the key ID from that
snapshot. Keep private key material inside custody.

With `:key_identity`, the handle's snapshot must match the supplied
identity. For revision-9 descriptors, the identity applies to continuity
and is checked before custody signs any possession proof. The custody
callback receives CAP's `SigningRequest` with the exact transcript and
its purpose, kind, revision, key ID, and algorithm.

The signer checks the returned signature against the snapshot public key
before assembly. A key mismatch at this step, a custody error, or an
invalid signature shape returns `:signing_failed`. CAP's
`finish_signing/2` assembles and verifies the compact. See
[Errors](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/reference/errors.md) for the full return contract.

## Application decisions

- Your application decides which callers can ask custody for a signature.
- CAP's R1-R3 checks apply to the view you supply. A verifier checks
  received artifacts for equivocation using its own retained context.
- Your application decides whether to trust a key's identity and
  freshness, how to interpret charter terms, and whether to act.
- CAP supplies artifact verification without a network lookup. Your
  application obtains the artifacts and chooses where to retain them.

See the [security policy](https://github.com/baselabs/charter_agreement_signer/blob/master/SECURITY.md) to report a vulnerability
or verify a release.
