# Charter Agreement Signer

Holder-side companion signer for the [Charter Agreement
Protocol](https://hex.pm/packages/charter_agreement_protocol) (CAP).
CAP checks claims, context, limits, profile and the holder's own descriptor
key before this library calls the custody handle. The handle signs CAP's
canonical bytes; the signer verifies the raw signature against its atomic
snapshot, then CAP assembles and publicly verifies the compact.

**The private key never enters the library.** Callers supply a
`{module(), term()}` handle backed by their own custody. Verifiers depend
only on CAP. Runtime dependencies are CAP and the value-free `:telemetry`
signing span.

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

```elixir
def deps do
  [
    {:charter_agreement_signer, "~> 1.4.0"}
  ]
end
```

## What it is

A charter party signs descriptors, acceptances, termination notices and
receipts with a key its descriptor pins. A host calls this signer to
produce those signatures. Every path runs
the same shared tail:

| Function | Artifact | Post-sign verify |
|---|---|---|
| `sign_descriptor/3` | party descriptor (`typ cap+party`) | `CAP.verify_descriptor/4` |
| `sign_acceptance/4` | acceptance (`cap+acceptance`) | `CAP.verify_acceptance/5` |
| `sign_party_replacement/4` | departing party's marked acceptance (`cap+acceptance`) | `CAP.verify_acceptance/5` |
| `sign_termination/4` | termination notice (`cap+termination`) | `CAP.verify_termination/5` |
| `sign_receipt/4` | effect receipt (`cap+receipt`) | `CAP.verify_receipt/4` |

Every call resolves limits, profile and algorithm before taking one atomic
`key_identity/1` snapshot. When the caller passes
`key_identity: {kid, public_key}`, CAP checks the declared identity before
either callback runs. The handle snapshot must then equal that identity
before the custody callback can run.
`CAP.prepare_signing/5` checks the public key and context, including R1-R3
for acceptance and termination, before `sign/2`. Key mismatches return
`{:error, {:refused, :signing_key_mismatch}}`; contradictory claims return
`{:error, {:refused, :signing_refused}}`.

The wrong-key guard remains between custody and `CAP.finish_signing/2`.
A signature from another key returns `{:error, :signing_failed}`. CAP's finish step
assembles under the caller's limits and runs the matching public verifier
with CAP's retained context and profile before a success returns.

All five functions accept `:algorithm`, `:limits` and `:profile` in a map
or keyword list. Only descriptors accept `:predecessor`. A successor must
supply verified predecessor facts. For acceptance and termination, the caller's profile covers the revision,
the signing party's own descriptor chain and the new artifact. CAP checks
the rest of the set under the full profile. A receipt's profile covers the
whole retained set; a descriptor's covers its predecessor history and new
artifact. Limits bound the whole set read and the final compact.
Malformed profiles return `{:error, {:invalid_input, :invalid_profile}}`.

```elixir
{:ok, profile} = CharterAgreementProtocol.Capability.Profile.new(
  algorithms: ["Ed25519"], revisions: {1, 2})
{:ok, %{descriptor: compact}} = CharterAgreementSigner.sign_descriptor(
  claims, {MyCustody.Handle, ref}, profile: profile,
  limits: CharterAgreementProtocol.Limits.default())
```

Legacy artifacts, including receipts, use `"Ed25519"` at protocol revision 2
or `"ML-DSA-65"` at revision 3. Revision-8 party
descriptors, acceptances (including marked assignor acceptances), and termination
notices can use either algorithm with `"protocol_revision" => 8`. The
`:algorithm` option defaults to `"Ed25519"`. Retained legacy artifacts remain
verifiable. See [documentation/how-to/upgrading.md](documentation/how-to/upgrading.md).

## Descriptor rotation

Use `sign_descriptor/3` with `"protocol_revision" => 8`
for a committed descriptor or its successor. Compute the successor's complete
active key commitment with CAP's `descriptor_next_key_commitment/2`
and put it in the current descriptor's `next_key_commitment` field. To sign
the successor, supply the current descriptor's verified facts in
`:predecessor` and use a handle for one of its active signing keys.

CAP checks the opening before the handle signs. A failed opening returns
`descriptor_commitment_mismatch` as an invalid-input code. After signing,
assemble the unsigned distribution document through CAP and pass it to
`verify_descriptor_publication/3` with the complete signed history.

## Signer scopes and receipt inspection

A revision-8 descriptor can declare `signing_scopes` by role, active key
thumbprint, and artifact kind. CAP checks the relevant pinned descriptor
before custody signs. Acceptance, assignment acceptance, termination and
receipt signing return `{:error, {:refused, :signer_outside_scope}}` if the
selected key falls outside that scope. A successor signed by a key outside
the predecessor's descriptor scope returns
`{:error, {:invalid_input, :descriptor_chain_invalid}}`.

Keep the signed receipt and raw chain artifacts. CAP's
`inspect_receipt/4` returns the signed segments, claims, signature provenance
including scope, and separate grant and governing revision comparisons.
See the [receipt inspection recipe](documentation/how-to/recipes.md#recipe-inspect-a-signed-receipt).

## Key custody

The library never holds a key. A caller passes a `{module, ref}` handle; the
module implements `sign/2` and `key_identity/1` (required; every CAP header
carries the signing `kid`) plus optional `public_key/1` / `thumbprint/1` for
caller-side self-checks, against its own key store. A production party points
the handle at an HSM or KMS; the in-memory reference handle used in tests
compiles only in the test environment and never ships.

## Telemetry

The five signing entry points emit a closed, value-free two-event surface,
`[:charter_agreement_signer, :sign, :start|:stop]`, whose class axis mirrors
the error vocabulary exactly (a refusal is `:refused`, a post-sign verify
failure is `:verification_failed`; neither ever wears the `:signing_failed`
custody label). No handler is attached by default. See
[documentation/topics/integration/telemetry.md](documentation/topics/integration/telemetry.md).

## Examples

- [`examples/charter_lifecycle`](https://github.com/baselabs/charter_agreement_signer/tree/master/examples/charter_lifecycle):
  a complete bilateral charter (descriptors → genesis revision → dual
  acceptances → receipt → mutual termination) with a CAP-only counterparty
  verifying every artifact, the wrong-key rejection, and its own CI lane. No
  transport; CAP defines none and this repo invents none ([transport decision](https://github.com/baselabs/charter_agreement_signer/blob/master/docs/adr/0004-no-invented-transport.md)).
- [`examples/charter_signing_roundtrip.livemd`](https://github.com/baselabs/charter_agreement_signer/blob/master/examples/charter_signing_roundtrip.livemd):
  the Livebook walkthrough.

## Development

```bash
mix deps.get
MIX_ENV=test mix ci
```

A bare `mix ci` refuses with the fix in hand (a `:dev` boot skips
`test/support/`; the warnings trap). The developer platforms are macOS and
Linux. Windows developers use WSL2 (clone inside the WSL filesystem, not under
`/mnt/c`), which is the Linux path; no native-Windows developer path is
maintained. Developer portability across macOS and Linux is a property of the
developer setup, proven on a developer machine, not a CI leg: CI runs on Linux
only.

`MIX_ENV=test mix ci` runs the library checks (format, warnings as errors,
Credo, tests, 100.0% coverage, Dialyzer, docs, dependency audits and currency,
package census and consumer smoke, and archive reproducibility), the
`examples/charter_lifecycle` battery, and the pinned TypeScript signer's own
suite, plus the pinned verifier's typecheck and full test suite. It needs Node 24.8 or newer, Git,
tar, and network access to Hex, GitHub and npm. CI runs these checks in
separate Linux jobs and merges coverage exports from the standard and
capability-limited jobs before enforcing the 100.0% floor. Local `mix ci`
also runs both coverage lanes. Set `CAS_LIMITED_PATH` to the PATH for a
second Elixir/OTP toolchain linked to OpenSSL without ML-DSA support; the
script confirms that runtime is limited, uses `_build_limited` for its
build, and merges both exports with `mix test.coverage`. The main toolchain
must support ML-DSA. Qualification runs the limited lane in a separate
Ubuntu 24.04 job and passes its export through `CAS_LIMITED_COVERAGE` to
the full gate on Ubuntu 26.04. Setup and the Elixir/OTP matrix are
additional CI checks.

The TypeScript repositories and full commit hashes are in
[`priv/signer-source.json`](https://github.com/baselabs/charter_agreement_signer/blob/master/priv/signer-source.json) and
[`priv/verifier-source.json`](https://github.com/baselabs/charter_agreement_signer/blob/master/priv/verifier-source.json).
`MIX_ENV=test mix typescript.sources` fetches public `main`, refuses a pin
outside that branch, refuses a newest pin change that moves backward on the
first-parent history (so it needs a full git clone), and installs detached Git
checkouts under `_build/` after verifying their files against the pinned blobs.
`mix typescript.sources --cached` uses the last fetched public refs without a
network fetch and still checks reachability and forward movement.
`mix typescript.sources --check` checks the stamps and detached HEADs.
`mix typescript.check` requires both, then builds the pinned sources. It runs
the pinned verifier's typecheck and test suite, then installs that
local verifier build into the signer checkout. Other npm dependencies come
from the committed lockfile. It runs the signer's own tests and requires
at least 377 tests, as recorded in the pin's `minimum_tests`, all passing. It then requires
four descriptor interop checks to run and pass: TypeScript signer to CAP
verification and Elixir signer to the pinned TypeScript verifier, each with
Ed25519 at revision 2 and ML-DSA-65 at revision 3. The Elixir suite also runs the
language-neutral [signer case table](priv/conformance/README.md), checking
callback counts, refusal codes, exact Ed25519 compacts and verified ML-DSA
successes. Qualification requires the pinned TypeScript suite to execute
all 137 rows from the same table, check its source hash and allow no
excluded rows.

Supported toolchain, enforced in code before anything compiles: the tested
Elixir 1.19.x–1.20.x lines (`~> 1.19`; anything outside the range refuses
with `Mix.ElixirVersionError`; 1.19.x rides the OTP-28 lane) on Erlang/OTP
28 or 29 (config/config.exs asserts the OTP build; a same-Elixir binary
built on an unsupported OTP would otherwise compile incompatible BEAMs
silently). `.tool-versions` pins the dev lane, CI's matrix covers the
supported lanes, and all of it moves in ONE commit. Selecting the ML-DSA-65
emission pair additionally needs the OTP runtime linked against
OpenSSL ≥ 3.5; FIPS 204 reached OpenSSL in 3.5.0, and a runtime linked
against OpenSSL 3.0.x cannot generate or verify ML-DSA keys.

## Scope

Verifiers use the protocol package. This signer produces artifacts through
a caller's key handle. It has no transport or persistence layer and does
not evaluate charter terms or authorize operations.

## Protocol dependency

Signer 1.4.0 requires CAP `~> 1.3` from Hex. CAP owns pre-sign checks, context
derivation and final verification. CAP 0.5.0's distinct-party checks also apply: re-verify views
stored under CAP 0.4.x. [documentation/how-to/upgrading.md](documentation/how-to/upgrading.md) lists the
changed outcomes and migration requirements.

Release preparation and publication follow [the maintainers' release process](CONTRIBUTING.md#release-process).

## License

Apache-2.0, maintained by BaseLabs Holdings LLC. See LICENSE and NOTICE, and IPR.md
for contributions.
