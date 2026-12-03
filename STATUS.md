# Status

- **Current milestone:** M1
- **Last done:** M0 — package skeleton, CI, vendored vectors + SOURCE.md, conformance harness. `scripts/check.sh` green locally (5/5) and on CI (`ubuntu-24.04` + `macos-latest`, run 46998373176).
- **Next step:** M1 — see ROADMAP.
- **Blocked on:** nothing.

## Notes

- `appendix_a.json` vendored byte-identical to upstream `cbor/test-vectors` @ `aba89b653e484bc8573c22f3ff35641d79dfd8c1` (2014-01-21); provenance in `Tests/CBORTests/Conformance/test-vectors/SOURCE.md`.
- 82 vectors total; 57 have a constructable `decoded` value (the two bignum vectors `c249010000000000000000` = 2^64 and `c349010000000000000000` = -(2^64+1) overflow the CBOR integer range and are excluded from the decode set, covered by the diagnostic field in M4). 47 are `roundtrip: true` with a constructable value.
- Decoder/Encoder are stubs (throw), so the harness asserts the full expected-failure sets rather than skipping.
- CI pins Linux to `ubuntu-24.04` (setup-swift@v2 does not support the OS behind `ubuntu-latest`) and declares `platforms: [.macOS(.v13), .iOS(.v16)]` so `Float16` compiles on the macOS floor. See `docs/decisions/0001`.
- Tests use XCTest, not Swift Testing: Swift Testing ships with Swift 6, but the Linux CI leg installs Swift 5.10 (no `Testing` module). See `docs/decisions/0002`.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-02: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-12-02: M0 built — package, CI, vendored vectors + SOURCE.md, harness; `scripts/check.sh` green locally (5/5).
- 2026-12-02: pushed M0 (`52793ab`); CI red — macOS Float16 availability + Linux setup-swift unsupported Ubuntu. Fixed: pinned `ubuntu-24.04`, declared platform floors (`689683f`).
- 2026-12-02: macOS leg green; Linux leg failed on `no such module 'Testing'` (Swift 5.10 has no Swift Testing). Switched tests to XCTest (`bb5428b`).
- 2026-12-02: CI green on both legs (run 46998373176). M0 done. Moving to M1.
