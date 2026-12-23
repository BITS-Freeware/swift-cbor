# 0001 — CI Runners and Platform Floors

## Context

`scripts/check.sh` runs on Linux and macOS. The package declares Swift 5.10 as
its floor. `Value` uses `Float16`, which needs macOS 11, so a package without
`platforms` does not compile on macOS. `swift-actions/setup-swift` did not
support the Ubuntu release behind `ubuntu-latest`, so the Linux job was pinned to
an older one, and it is code of a third party in every run.

## Decision

- Use the Swift that the hosted `ubuntu-latest` and `macos-latest` images have,
  and test 5.10 in a job of its own in the official `swift:5.10` container.
- Pin `actions/checkout` to a commit, give the workflow read-only permissions,
  and limit the time of each job.
- Declare `platforms: [.macOS(.v13), .iOS(.v16)]` in `Package.swift`.

## Consequences

- Both the current Swift and the declared floor are tested, with no action but
  the one of GitHub.
- Consumers on older systems are refused by the manifest and not by a compiler
  error.
