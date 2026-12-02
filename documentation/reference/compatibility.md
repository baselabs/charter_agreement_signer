<!--
SPDX-FileCopyrightText: 2026 BaseLabs Holdings LLC
SPDX-License-Identifier: Apache-2.0
-->

# Compatibility

Use this page to choose a runtime and dependency versions for the signer,
or to find advisories that affect an existing installation.

| Dependency | Supported range | Floor | Reason and advisories |
|---|---|---|---|
| Charter Agreement Signer | `1.4.x` is the current line. `1.0.x` remains supported. | `1.0.0` | See the [signer advisories](https://github.com/baselabs/charter_agreement_signer/security/advisories). |
| Charter Agreement Protocol (CAP) | `~> 1.3` with signer `1.4.x` | `1.3.0` | CAP owns artifact checks and verification. This range includes the fixes for [Ed25519 key validation](https://github.com/baselabs/charter_agreement_protocol/security/advisories/GHSA-xr83-9hrm-7hpm), [context capability profiles](https://github.com/baselabs/charter_agreement_protocol/security/advisories/GHSA-9f97-rxvc-rfvf), and [distinct parties](https://github.com/baselabs/charter_agreement_protocol/security/advisories/GHSA-p5gm-q9j8-g4q6). |
| CAP for signer `1.0.x` | `~> 1.0.0` | `1.0.0` | See the [versioned signer dependency](https://github.com/baselabs/charter_agreement_signer/blob/v1.0.0/mix.exs). |
| Elixir | `~> 1.19`. The tested lines are `1.19.x` and `1.20.x`. | `1.19.0` | Match the Elixir build to your OTP major. See [Elixir advisories](https://github.com/elixir-lang/elixir/security/advisories). |
| Erlang/OTP | `28.x` and `29.x` | `28.1` | The source checkout checks the OTP major before compiling. See [Erlang/OTP advisories](https://github.com/erlang/otp/security/advisories). |
| OpenSSL linked to OTP `:crypto` | `3.5` or newer for ML-DSA-65 | `3.5.0` for ML-DSA-65 | Ed25519 does not need the ML-DSA substrate. See [OpenSSL advisories](https://openssl-library.org/news/vulnerabilities/). |
| Telemetry | `~> 1.4` | `1.4.0` | The signer emits spans and relies on Telemetry to isolate handler failures. See [Telemetry advisories](https://github.com/beam-telemetry/telemetry/security/advisories). |

CAP governs artifact compatibility. Check the supported
[emission pairs](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/topics/integration/consumer-integration.md#emission-pairs)
before changing a producer. For migration steps, see
[Upgrading](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/how-to/upgrading.md).
