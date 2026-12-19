# clickhouse-ivybridge

Automated Ivy Bridge-compatible ClickHouse builds. Every upstream **stable** release is
built with `-march=ivybridge` (x86-64-v2 + AVX + F16C + PCLMULQDQ, no AVX2/FMA/BMI) and
published as a Docker image to `ghcr.io/slydetector/clickhouse-ivybridge`.

## How it works

This `ci` branch (the default branch) holds the automation; `master` is a depth-1 mirror of
upstream master, and upstream tags are mirrored as they appear.

`.github/workflows/release.yml` runs every 30 minutes (and manually):

1. **sync** — mirrors upstream master/tags, detects new `v*-stable` tags that are not yet on
   GHCR and not below the `FLOOR` constant, emits a build matrix.
2. **build** (per tag) — shallow clone of the tag, applies `patches/ivybridge-cpu.patch`,
   installs the toolchain (clang 22, LLD, the tag's pinned rust nightly + musl target,
   qemu-user), configures with `-DX86_ARCH=ivybridge`, builds, verifies
   (`verify-ivybridge.sh`: static-link check + qemu `-cpu IvyBridge` workload gate +
   per-object ISA scan), publishes the binary as a GitHub Release asset, builds the
   **unmodified upstream** `docker/server/Dockerfile` around it
   (`--build-arg single_binary_location_url=...`), pushes
   `ghcr.io/slydetector/clickhouse-ivybridge:<version>` + `:latest`, and smoke-tests the
   pushed image.

"Already built" is defined purely by GHCR tag existence — no state files. A failed build is
retried on the next scheduled run.

## The patch

`patches/ivybridge-cpu.patch` (4 files, ~55 lines):

- `cmake/cpu_features.cmake` — new `X86_ARCH` cache variable (explicit `-march` target);
  pins `X86_ARCH_LEVEL=2` so level-based gates see a v2 baseline.
- `src/Common/TargetSpecific.h`, `contrib/libllvmlibc-cmake/string/{x86_cpu_dispatch.h,memmem.cpp}`
  — convert clang `target("arch=...")` function attributes to explicit feature lists:
  `arch=` replacement drops global features that are arch-derived under a non-level
  `-march` (pclmul, xsaveopt, fsgsbase), breaking `always_inline` intrinsics.

The patch is applied at build time over the tag checkout; upstream tags stay pure.
If an upstream refactor breaks it, the build fails loudly and the patch is regenerated
once against the new tag.

## Known constraints

- **Disk**: a full build needs ~28 GB (checkout 16 GB + build dir 11 GB + ccache 1 GB).
  Standard GitHub-hosted runners have 14 GB. Until this is resolved (larger runner class,
  self-hosted runner, or footprint reduction), build jobs fail with "No space left on
  device" — the pipeline is otherwise complete.
- **GHCR visibility**: the package is private by default. After the first successful push,
  set it to public (repo → Packages → clickhouse-ivybridge → Package settings → Change
  visibility) so the server can pull without credentials.

## Manual operations

- Force-build a specific tag: Actions → release-pipeline → Run workflow → `tag`
  (e.g. `v26.11.25.11-stable`).
- Change what counts as "new": edit `FLOOR` in the workflow.
