<!--
SPDX-FileCopyrightText: 2026 BaseLabs Holdings LLC
SPDX-License-Identifier: Apache-2.0
-->

# Contributing

Read this page before contributing to the signer or cutting a release. It
covers the toolchain, qualification jobs, and release procedure.

## Toolchain

See [Compatibility](https://github.com/baselabs/charter_agreement_signer/blob/master/documentation/reference/compatibility.md) for the
runtime requirements. Keep the Elixir range in `mix.exs`, the OTP majors in
`config/config.exs`, and the matrix pins in `.tool-versions` aligned in the
same commit. CI reads the pinned matrix from `.tool-versions`.

`mix ci` requires `python3` (Python 3.11 or newer) with PyYAML installed.

The developer platforms are macOS and Linux. On Windows, use WSL2, clone
inside the Linux filesystem, and follow the Linux setup. Qualification jobs
run on Linux. The TypeScript checks also require Node (pinned in
`.tool-versions`), Git, tar, and access to Hex, GitHub, and npm.

## Qualification

Run qualification for this public repository in GitHub CI. The gate checks
formatting, package declarations, dependency locks and advisories, archive
reproducibility, workflow syntax, and commit history before the signer and
example builds.

On the qualification toolchain, `MIX_ENV=test mix ci <test files or directories>`
runs the same gate followed by the selected signer tests.

CI compiles and tests the supported Elixir and OTP lanes, including the
lifecycle example and pinned TypeScript interop. It runs Dialyzer, builds the
docs and release archives, and exercises signing from an unpacked package.

The coverage job merges exports from the standard and capability-limited
lanes before enforcing the 100.0% floor. The standard runtime supports ML-DSA.
The limited runtime links against OpenSSL without ML-DSA support.

Keep dependency constraints and locks aligned. `scripts/check_deps_current.exs`
checks for resolvable `mix hex.outdated` drift. Document deliberate pins
in `mix.exs`. A CAP bump updates the requirement and locks in the same
commit. Classify signing and verification changes against the protocol
changelog before changing the dependency.

### TypeScript and conformance

The pinned [signer](https://github.com/baselabs/charter_agreement_signer/blob/master/priv/signer-source.json)
and [verifier](https://github.com/baselabs/charter_agreement_signer/blob/master/priv/verifier-source.json)
sources use detached checkouts under `_build/`. `mix typescript.sources`
requires full Git history and checks that each pin stays on public `main`
and advances along its first-parent history.

`mix typescript.sources --cached` uses previously fetched refs.
`mix typescript.sources --check` checks detached heads and stamps.
`mix typescript.check` builds the pinned verifier, runs its typecheck and
tests, then installs that build into the signer checkout for its tests.

The Elixir and TypeScript suites exercise the shared
[signer cases](https://github.com/baselabs/charter_agreement_signer/blob/master/priv/conformance/README.md).
Qualification checks callback counts and refusal codes, exact Ed25519
compacts, and verified ML-DSA successes. It also verifies Ed25519 and
ML-DSA-65 descriptors in both directions between the implementations.

## Changes and commits

Keep the dependency direction, atomic key snapshot, and closed errors intact.
Keep test handles under `test/support/`. For a behavior change, write a test
and confirm it fails on the old behavior. For a new check, demonstrate the
violation it catches.

Update documentation with the API it describes. CI executes the quickstart,
custody templates, telemetry example, and the Livebook. Keep the shipped
examples aligned with the public API.

Stage files by name. Sign off commits per the [contribution terms](https://github.com/baselabs/charter_agreement_signer/blob/master/IPR.md).
Changes land on `master` after qualification.

## Release process

Qualify the release in CI, land the qualified commit, then dispatch publication.

1. Prepare the version commit and stamp its changelog entry with the version and
   publication date. Keep the root, lifecycle and generated-consumer fixture locks
   aligned with the intended dependency graph. Protocol dependencies must already
   be published before the signer is published.
2. Run qualification in CI. It checks the supported runtime matrix, capability-limited
   lane, merged coverage, dependency audits, TypeScript sources, signing from the
   packaged archive and package reproducibility. CI also builds the package and
   HTML documentation with locked dependencies, stamps `release.json` and retains
   the two archives and their manifest for seven days.
3. Land the commit after `qualified` succeeds and obtain publication authorization.
   Dispatch `publish.yml` on the default branch using the full qualified SHA as
   `release_commit`.
4. The upload job verifies the exact qualification run and archives. It requires
   the package to exist and checks the version tag, stamped changelog, registry
   state and OTP application version collisions. The `publish` environment
   authorizes the shared action to exchange its workload identity for a short-lived,
   package-scoped token when an archive needs uploading.
5. After approval for a held release or docs upload, dispatch again with the same
   `release_commit` and pass the original CI run ID as `qualification_run`.
   Read-back requires the qualified package bytes and a readable docs
   archive with `index.html` and `release.json`. The record names the
   package, version, and a commit equal to the dispatched commit or an
   ancestor. For an ancestor, the workflow requires matching SBOM inputs
   (`mix.exs`, `mix.lock` and `scripts/build_release_sbom.sh`).

   The workflow exports the SBOM for the served commit, both archives,
   and `SHA256SUMS` in `release-assets`.
6. Compare the package archive with Hex's checksum. Create the scoped tag
   `baselabs_charter_agreement_signer-v<version>` and GitHub release from
   `release-assets` on the commit named by the served docs. The docs archive
   in that artifact is the archive read back from Hex.
   Dispatch `pages.yml` on the default branch to deploy the static site.

### Verify the published release

Download the published assets and check their digests. Compare the package
archive's SHA-256 with the checksum on its Hex version page. Use the tag on
the GitHub release in place of `<release-tag>`. Releases before 2.0.0 use
`v<version>`.

```sh
gh release download "<release-tag>" --repo baselabs/charter_agreement_signer
sha256sum -c SHA256SUMS
```

Verify the CycloneDX SBOM attestation against the package archive with
`gh attestation verify <archive> --repo baselabs/charter_agreement_signer --predicate-type https://cyclonedx.org/bom`.

### Release source attestation

After verifying the served archives, the workflow signs the package archive
digest with a predicate containing the commit from `release.json`. It verifies
the signed commit against the served record and attests the CycloneDX SBOM
against the same package digest. The runner's own provenance describes the
default-branch workflow revision.

Download the bundle first because GitHub's attestation API does not filter on
custom predicate types.

```sh
published_commit=$(gh api \
  "repos/baselabs/charter_agreement_signer/commits/<release-tag>" -q .sha)
archive="charter_agreement_signer-<version>.tar"
# Use the original predicate identifier for both current and earlier attestations.
predicate=$(printf '%s/%s/%s' \
  'https://github.com/baselabs/charter_agreement_signer/blob/master' \
  'docs' 'release.md#release-source-attestation')
digest=$(sha256sum < "$archive")
gh attestation download "$archive" --repo baselabs/charter_agreement_signer &&
gh attestation verify "$archive" \
  --repo baselabs/charter_agreement_signer \
  --bundle "sha256:${digest%% *}.jsonl" \
  --signer-workflow baselabs/charter_agreement_signer/.github/workflows/publish.yml \
  --source-ref refs/heads/master \
  --predicate-type "$predicate" \
  --format json |
  jq -e --arg commit "$published_commit" \
    'any(.[]; .verificationResult.statement.predicate.release_commit == $commit)'
```
