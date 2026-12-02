<!--
SPDX-FileCopyrightText: 2026 BaseLabs Holdings LLC
SPDX-License-Identifier: Apache-2.0
-->

# Charter lifecycle example

Use this project to follow a bilateral charter from descriptor signing
through termination. The example uses two demo keys and a counterparty
that verifies every artifact with CAP. `CharterLifecycle.Exchange` passes
the artifacts in process.

```bash
mix deps.get
mix run -e 'IO.inspect(CharterLifecycle.run(), label: "lifecycle")'
mix test
```

`CharterLifecycle.run/0` signs both descriptors, creates the genesis
revision, signs and verifies both acceptances, then signs a receipt against
the verified chain facts and signs a mutual termination. It also shows the refusal for a signature from the
wrong key. The exchange returns closed errors at its boundary. See
[When the counterparty also signs](../../documentation/topics/integration/consumer-integration.md#3-when-the-counterparty-also-signs).

## Module map

| Module | Role | May depend on |
|---|---|---|
| `CharterLifecycle` | runs both signing flows | the signer and CAP |
| `CharterLifecycle.Charter` | constructs and verifies charter artifacts | CAP |
| `CharterLifecycle.Counterparty` | the receiving side: verifies everything | **CAP only** (test-enforced) |
| `CharterLifecycle.Exchange` | the inter-host boundary; closed-atom error collapse | stdlib |
| `CharterLifecycle.Keys` | DEMO-ONLY in-process custodies (incl. the rogue probe) | :crypto |

The demo key handles contain in-memory keys. For deployed applications,
use the [custody recipes](../../documentation/how-to/recipes.md).
