# Status

- **Current milestone:** M0
- **Last done:** M0 — package skeleton, CI, vendored vectors + SOURCE.md, conformance harness. `scripts/check.sh` passes locally (5/5 tests).
- **Next step:** push M0 and confirm CI is green on `ubuntu-latest` and `macos-latest`.
- **Blocked on:** nothing.

## Notes

- `appendix_a.json` vendored byte-identical to upstream `cbor/test-vectors` @ `aba89b653e484bc8573c22f3ff35641d79dfd8c1` (2014-01-21); provenance in `Tests/CBORTests/Conformance/test-vectors/SOURCE.md`.
- 82 vectors total; 57 have a constructable `decoded` value (the two bignum vectors `c249010000000000000000` = 2^64 and `c349010000000000000000` = -(2^64+1) overflow the CBOR integer range and are excluded from the decode set, covered by the diagnostic field in M4). 47 are `roundtrip: true` with a constructable value.
- Decoder/Encoder are stubs (throw), so the harness asserts the full expected-failure sets rather than skipping.

## Needs the Maintainer

- Nothing yet.

## Log

- 2026-12-02: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-12-02: M0 built — package, CI, vendored vectors + SOURCE.md, harness; `scripts/check.sh` green locally (5/5).
