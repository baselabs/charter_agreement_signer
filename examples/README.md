<!--
SPDX-FileCopyrightText: 2026 BaseLabs Holdings LLC
SPDX-License-Identifier: Apache-2.0
-->

# Signer examples

Use these examples to exercise charter signing and verification with demo
keys. The lifecycle project covers a whole charter. The Livebook walks
through the descriptor check interactively.

- [Charter lifecycle](charter_lifecycle/README.md) signs both parties'
  descriptors, dual acceptances, a receipt, and a mutual termination.
  The `Counterparty` module verifies the artifacts using CAP.
- [Charter signing round-trip](charter_signing_roundtrip.livemd) signs and
  verifies descriptors in Livebook and demonstrates wrong-key rejection.

The lifecycle example uses an in-process exchange. Your application chooses
how to deliver artifacts. See the [transport decision](../docs/adr/0004-no-invented-transport.md).
