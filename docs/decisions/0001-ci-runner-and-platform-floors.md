# 0001 — CI runner and platform floors

## Context

M0's CI runs `scripts/check.sh` on a matrix of `ubuntu-latest` and
`macos-latest`. Two failures surfaced on the first push:

- `swift-actions/setup-swift@v2` does not support the OS behind
  `ubuntu-latest` (Ubuntu 26.04), so the Linux leg aborts before any Swift
  runs.
- The package declared no `platforms`, so the macOS deployment floor
  defaulted below 11.0. `Value` uses `Float16` (available macOS 11.0+), so
  the macOS leg fails to compile. Local builds passed only because the
  developer machine is newer than the floor.

## Decision

- Pin the Linux CI leg to `ubuntu-24.04`, which `setup-swift@v2` supports.
  Revisit if a supported `ubuntu-latest` arrives.
- Declare `platforms: [.macOS(.v13), .iOS(.v16)]` in `Package.swift`,
  matching the roadmap's stated targets. This lifts the floor above
  `Float16`'s availability and makes the macOS leg compile.

## Consequences

- CI is reproducible on a fixed Ubuntu release rather than tracking
  `ubuntu-latest`.
- The package's minimum OS is now explicit; consumers on older OSes are
  rejected at the manifest level rather than at compile time.
