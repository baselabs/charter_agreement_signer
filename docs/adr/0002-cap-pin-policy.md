<!--
SPDX-FileCopyrightText: 2026 BaseLabs Holdings LLC
SPDX-License-Identifier: Apache-2.0
-->

# 2. The CAP dependency pin: three-part, double-pinned, deliberate

This record explains the protocol dependency policy for maintainers choosing
a CAP release.

Date: 2026-08-26

## Status

Accepted. Reverses the scaffold's two-part pin — a real correction, not a
formalization. Found by the release-readiness adversarial review (2026-08-26)
on three authorities at once.

Amended 2026-11-09: 1.0.0 requires `~> 1.0.0`, with CAP 1.0.0 locked in
both projects. CAP's 1.x public API now follows Semantic Versioning; the
historical pre-1.0 rationale below remains a record of that decision. We
retain the tested patch-line requirement and lock-parity gates. Verification
semantics and corpus identities remain separate from package semver.

Signer 1.4.0 requires CAP `~> 1.3`, which admits CAP 1.3.0 and later 1.x
releases. The library and example lock exactly CAP 1.3.0 for qualification.

Amended 2026-10-14: use `~> 0.6.0` from Hex, locked to CAP 0.6.0 in
both projects. This replaces the prior source-checkout arrangement. The
library requirement, wall test, example requirement and both locks move
together. CI resolves the published Hex package. Signing paths use
`prepare_signing/5` and `finish_signing/2`; the wrong-key guard stays between
the custody callback and CAP finish.

Amended 2026-10-13: use `~> 0.5.0`, locked to CAP 0.5.0. The library
requirement, wall test, example requirement and both locks move together.
CAP 0.5.0 requires distinct parties and rejects any held descriptor history
that no revision names. Stored views need re-verification; the producer
failures remain `{:invalid_input, code}` in the signer.

Amended 2026-09-24: use `~> 0.4.0`, locked to CAP 0.4.1, in the library
and example. CAP added consumer capability profiles and substrate reports;
the signer's producer calls and public function shapes stayed unchanged.

Amended 2026-09-14: the second deliberate line move — `~> 0.2.1` →
`~> 0.3.0` for CAP's revision-3 ML-DSA registry act (RFC 9964). This move
carries a real `lib/` delta: the signer is algorithm-aware — the emission
pair is caller-selected (`:algorithm` opt, closed to CAP's mint set
"Ed25519"/"ML-DSA-65"), the handle-signature length and the wrong-key guard
follow the registry row, and the key-identity snapshot accepts any registry
key length. Released as 0.3.0.

Amended 2026-08-29: the first deliberate line move under decision 3 —
`~> 0.1.0` → `~> 0.2.1` for CAP's revision-2 RFC 9864 alg-name bundle,
classified against CAP's changelog (minting-side change: producers emit
exactly ("Ed25519", 2) and refuse revision-1 claims; verification stays
backward compatible). No signer `lib/` delta; released as 0.2.0.

## Context

The scaffold shipped `{:charter_agreement_protocol, "~> 0.1"}`. In Hex's
semantics that admits every future pre-1.0 CAP — but CAP's own governance
says its package semver carries NO compatibility promise (`spec/evolution.md`:
the `protocol_revision` claim is the sole wire identity, and evolution never
happens via parallel artifact family, media type, or header shape), and
CAP's README instructs dependents to pin `"~> 0.1.0"`. A 0.2.0 CAP with
verdict-flipping producer/verify changes would be auto-resolved by every
fresh consumer while this repo's gates stay green against the locked 0.1.0 —
the published metadata vouching for a span no gate ever tested. Hex metadata
is unfixable after publication (yank is the only remedy), so this had to be
corrected BEFORE the first release.

## Decision

1. The requirement is the three-part `"~> 0.1.0"` — exactly CAP's own
   dependent guidance, admitting only the tested 0.1.x line.
2. The pin is double-pinned BARA-style (ADR-0010 there): the wall test
   asserts the exact requirement string AND the exact locked version; drift
   in either reds the suite. A silent `mix deps.update` cannot pass.
3. Every bump is a deliberate, reviewed release of THIS library: the
   requirement, the library lock, and the example lock move in ONE commit,
   with the `lib/` delta classified against CAP's changelog
   (verdict-flipping changes are never absorbed silently).

## Consequences

Consumers wanting a newer CAP must wait for (or PR) a reviewed signer
release — the conservative cost of deliberately testing one CAP patch line. The example project carries a lock-parity test so the
integration canary never drifts from the library's tested span.
