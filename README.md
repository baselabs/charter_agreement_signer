<!--
SPDX-FileCopyrightText: 2026 BaseLabs Holdings LLC
SPDX-License-Identifier: Apache-2.0
-->

# Charter Agreement Signer

[![CI](https://github.com/baselabs/charter_agreement_signer/actions/workflows/ci.yml/badge.svg)](https://github.com/baselabs/charter_agreement_signer/actions/workflows/ci.yml)
[![Hex version](https://img.shields.io/hexpm/v/charter_agreement_signer.svg)](https://hex.pm/packages/charter_agreement_signer)
[![HexDocs](https://img.shields.io/badge/docs-HexDocs-blue.svg)](https://hexdocs.pm/charter_agreement_signer/)
[![REUSE: SPDX headers on docs](https://img.shields.io/badge/REUSE-SPDX%20docs-blue.svg)](https://reuse.software/spec-3.3/)
[![License: Apache-2.0](https://img.shields.io/badge/License-Apache--2.0-blue.svg)](https://github.com/baselabs/charter_agreement_signer/blob/master/LICENSE)

Charter Agreement Signer is an Elixir library for applications that sign
[Charter Agreement Protocol](https://hex.pm/packages/charter_agreement_protocol)
(CAP) artifacts. It uses a caller-supplied custody handle to sign CAP's canonical
bytes, checks the signature against the handle's public key, then returns
the compact after CAP verifies it.

## Why use the CAP signer with the agents you already run

An agent that signs agreements for your company needs a signing key. Common setups put the key in
the agent's environment, or give the agent an API that signs whatever bytes it sends. The signer
sits between your agent and your key store and adds checks before and after each signature.

| | Signing without the library | With the CAP signer added |
|---|---|---|
| Where is the private key? | Often in the agent's environment, or behind an API that signs anything | In your HSM, cloud key service or other custody; the library calls a handle and never sees the key |
| What gets signed? | Whatever bytes the agent builds | CAP's exact bytes for one of five record types, built from checked fields |
| Something that would not check out | Found later, by the other party | Refused before the key is used: wrong key, contradictory fields, size limits, unsupported algorithm |
| A key used for the wrong job | Depends on the agent following its instructions | A party's published key history can limit each key to roles and record types; a key outside its limit is refused before the key store signs |
| Is the result good? | A separate check, if someone wrote one | Each signature is checked against the key, and the finished record is checked by CAP before the call returns |

**In everyday terms.** After a key change, the agent that renews supplier agreements is still
pointed at the old key. Without the library, the key store signs and the supplier's systems reject
the acceptance days later. With the signer, the call returns `signing_key_mismatch` before the key
store is touched. The signer caught the wrong key; whether the renewal should happen at all stays
with your code.

**Where the CAP signer adds little**

If you already sign through your own key-store code and run CAP's verifier on every result, the
signer mainly saves you writing and maintaining those checks.

**Where the CAP signer earns its place**

- An agent signs for your company and must never hold the private key.
- A record the other party will reject should fail on your side, before the key is used.
- Different keys sign different kinds of records, and that split should hold whatever the agent does.

**What the CAP signer does not do**

It does not decide whether your agent should be signing. Anyone your code lets call it can ask it
to sign; keep that choice in your own code. It does not evaluate the terms it signs.

**Related open protocols.** Each does one job and can be used without the others. [ABP](https://github.com/baselabs/agent_blueprint_protocol) describes an agent and its declared limits so a host can check them. [CAP](https://github.com/baselabs/charter_agreement_protocol) records what the parties agreed and which version is in force. [BAP](https://github.com/baselabs/bounded_authority_protocol) lets a service check a signed grant for each action an agent attempts. [RequestSeal](https://github.com/baselabs/request_seal) lets a receiver check which key signed each HTTP request or response and that the signed parts arrived unchanged.

## Installation

Add the dependency to `mix.exs` and run `mix deps.get`.

```elixir
{:charter_agreement_signer, "~> 2.0"}
```

## Sign and verify a descriptor

In `iex -S mix`, generate a demo key and keep the private bytes inside the
demo handle. The [custody recipes](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/how-to/recipes.md) show
how to use a key service for deployed applications.

```elixir
defmodule Readme.Keys do
  @behaviour CharterAgreementSigner

  @impl true
  def sign(%CharterAgreementProtocol.SigningRequest{transcript: message}, {_kid, _public, private}),
    do: {:ok, :crypto.sign(:eddsa, :none, message, [private, :ed25519])}

  @impl true
  def key_identity({kid, public, _key_bytes}), do: {:ok, {kid, public}}
end

{public, private} = :crypto.generate_key(:eddsa, :ed25519)
handle = {Readme.Keys, {"demo-key", public, private}}

claims = %{
  "protocol_revision" => 2,
  "descriptor_number" => 1,
  "verification_keys" => [
    %{
      "key_id" => "demo-key",
      "algorithm" => "Ed25519",
      "public_key" => Base.url_encode64(public, padding: false),
      "status" => "active"
    }
  ],
  "attestation_hints" => [],
  "extensions" => %{"critical" => %{}, "optional" => %{}},
  "effective_from" => "2026-08-26T10:00:00Z"
}

{:ok, %{descriptor: compact}} = CharterAgreementSigner.sign_descriptor(claims, handle, [])
limits = CharterAgreementProtocol.Limits.default()
{:ok, _facts} = CharterAgreementProtocol.verify_descriptor(compact, nil, limits)
```

## Documentation

- Tutorials: [Getting started](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/tutorials/getting-started.md).
- Topics: [Counterparty verification](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/topics/integration/consumer-integration.md),
  [security](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/topics/integration/security.md), and
  [telemetry](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/topics/integration/telemetry.md).
- How-to: [Custody and signing recipes](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/how-to/recipes.md) and
  [upgrading](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/how-to/upgrading.md).
- Reference: [API](https://hexdocs.pm/charter_agreement_signer/CharterAgreementSigner.html)
  for `sign_descriptor/3`, `sign_acceptance/4`, `sign_party_replacement/4`,
  `sign_termination/4`, and `sign_receipt/4`, plus [errors](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/reference/errors.md).
- Project: [Changelog](https://github.com/baselabs/charter_agreement_signer/blob/master/CHANGELOG.md), [contributing](https://github.com/baselabs/charter_agreement_signer/blob/master/CONTRIBUTING.md), and
  [vulnerability reporting](https://github.com/baselabs/charter_agreement_signer/blob/master/SECURITY.md).

See [Compatibility](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/reference/compatibility.md) for supported runtimes, dependencies, and advisories.

## License

[Apache-2.0](https://github.com/baselabs/charter_agreement_signer/blob/master/LICENSE). See [NOTICE](https://github.com/baselabs/charter_agreement_signer/blob/master/NOTICE) and [contribution terms](https://github.com/baselabs/charter_agreement_signer/blob/master/IPR.md).
