<!--
SPDX-FileCopyrightText: 2026 BaseLabs Holdings LLC
SPDX-License-Identifier: Apache-2.0
-->

# 5. The closed error vocabulary and the CAP-code mapping

This record explains the error mapping for maintainers changing signing
failures.

Date: 2026-08-26

## Status

Accepted. Records decisions in force since the scaffold; the mapping table
was tightened by the 2026-08-26 alignment audit's fix pass.

Amended 2026-09-15: the 0.3.0 release made the signer algorithm-aware, so
the signature-length check below reads against the selected algorithm's
registry row (64 bytes for `Ed25519`, 3309 for `ML-DSA-65`) instead of the
literal 64 bytes, and the key-identity snapshot accepts any registry key
length. The closed-vocabulary decision itself is unchanged.

Amended 2026-10-13: telemetry recognizes these seven classes: `:ok`,
`:invalid_input`, `:invalid_key_handle`, `:signing_failed`,
`:verification_failed`, `:refused`, `:unsupported_substrate`. At the public
span seam, `:algorithm_unsupported_on_substrate` maps to
`:unsupported_substrate`, and `{:refused, :signing_key_mismatch}` maps to
`:refused`. The classes carry no error code or value. The signing entry
points' current return shapes remain documented in `documentation/reference/errors.md`.

Amended 2026-10-13 for CAP 0.6.0: preparation maps `signing_refused`
and `signing_key_mismatch` to the refusal shape, `signing_key_invalid` to
`invalid_key_handle`, and `algorithm_unsupported_on_substrate` to the
same top-level atom. Every other preparation code uses `invalid_input`.
Every finish error uses `verification_failed`, meaning CAP rejected what
preparation approved after the custody signature passed the raw guard.
The signer retains no context derivation or public verifier routing.

## Context

CAP returns typed, value-free failures (`%CharterAgreementProtocol.Error{}`).
A companion signer must decide what ITS callers see: CAP's structs (rich but
coupled to another package's closed vocabulary), free-form terms (leaky), or
its own closed set. The scaffold chose its own closed set; the audit and the
release pass hardened it.

## Decision

1. **Five shapes, closed and value-free:** `:invalid_key_handle`,
   `:signing_failed`, `:verification_failed`,
   `{:refused, :signing_refused}`, and `{:invalid_input, code}` where
   `code` is drawn from CAP's closed, architecture-gated code vocabulary.
   No key material, message bytes, or claims content in any error — ever.
2. **The refusal is its own shape.** `{:refused, :signing_refused}` (CAP's
   R1–R3 honest-signer rules firing BEFORE the key is used) is operationally
   distinct from `:signing_failed` (custody) and `:invalid_input` (shape);
   collapsing any two misroutes the operator. The telemetry class axis
   (ADR-0003) mirrors this exactly.
3. **The mapping is total by construction.** Every branch of every public
   path was escape-analyzed (the audit's branch trace): raw CAP errors are
   destructured and re-wrapped; no `%Error{}` escapes. `:invalid_type`
   covers a malformed opts argument (maps and keyword lists are both
   accepted); `:signature_invalid` is documented as defensively unreachable
   through this library (a wrong-length signature is `:signing_failed`
   before assembly).
4. **Additive-only within the 0.x line**; a removal or rename is a breaking
   change (per `documentation/how-to/upgrading.md`).

## Consequences

Callers pattern-match on exactly the documented set. The cost — dropping
CAP's `subject` detail at this boundary — is deliberate: the signer's
boundary is a custody boundary, and value-free failures are what make it
safe to log and relay. Diagnosing a specific `{:invalid_input, code}` means
reproducing against CAP directly, which the errors doc points to.
