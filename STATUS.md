# Status

- **Current milestone:** M8 (done) — all milestones complete.
- **Last done:** M8 documentation + 0.1.0. README API guide (value model, encode/decode, diagnostic, Codable, tags, streaming, performance, conformance) with every example verified against the real API; `CHANGELOG.md` for 0.1.0; `READMEExampleTests` (9 tests) locks each README example to the public surface. Tagged and pushed `v0.1.0` at `c1e6d2c` (main HEAD); CI green on both legs for that commit (run 47164372869). 154 unit tests green locally.
- **Next step:** none — swift-cbor is done. Remaining item is maintainer-only (see below).
- **Blocked on:** nothing.

## Notes

- `appendix_a.json` vendored byte-identical to upstream `cbor/test-vectors` @ `aba89b653e484bc8573c22f3ff35641d79dfd8c1` (2014-01-21); provenance in `Tests/CBORTests/Conformance/test-vectors/SOURCE.md`.
- 82 vectors total; 57 have a constructable `decoded` value (the two bignum vectors `c249010000000000000000` = 2^64 and `c349010000000000000000` = -(2^64+1) overflow the CBOR integer range and are excluded from the decode set, covered by the diagnostic field in M4). 47 are `roundtrip: true` with a constructable value.
- The decoder is complete for M2. The encoder is complete for M3 (preferred + deterministic modes).
- Decoder never traps on a huge declared length: `readLength` uses `Int(exactly:)` and throws `.lengthPastEnd`; byte/text length guards are overflow-safe (`length <= bytes.count - pos`).
- CI pins Linux to `ubuntu-24.04` (setup-swift@v2 does not support the OS behind `ubuntu-latest`) and declares `platforms: [.macOS(.v13), .iOS(.v16)]` so `Float16` compiles on the macOS floor. See `docs/decisions/0001`.
- Tests use XCTest, not Swift Testing: Swift Testing ships with Swift 6, but the Linux CI leg installs Swift 5.10 (no `Testing` module). See `docs/decisions/0002`.

## Needs the Maintainer

- Decide on renaming `Value` (generic name that collides with client types) to e.g. `CBORValue` (breaking).
- Decide how to support Intel Macs: `Value.half(Float16)` is unavailable on x86_64 macOS (breaking to change the case).
- Duplicate map keys are accepted silently; decide whether to add a strict mode.
- `appendix_a.json` has no upstream license/notice file next to it; add the upstream project's license text.
- `appendix_a.json` (from RFC 7049) lists `f818` as valid; RFC 8949 makes it not well-formed and the tests assert it is refused. Consider updating the vendored vectors if upstream publishes an RFC 8949 set.
- `Value` equality compares text with `String` semantics, so canonically equivalent text (NFC vs NFD) counts as equal (and as the same Codable map key); decide whether it should compare bytes.

## Log

- 2026-12-02: repository set up with README, AGENTS, ROADMAP and STATUS.
- 2026-12-02: M0 built — package, CI, vendored vectors + SOURCE.md, harness; `scripts/check.sh` green locally (5/5).
- 2026-12-02: pushed M0 (`52793ab`); CI red — macOS Float16 availability + Linux setup-swift unsupported Ubuntu. Fixed: pinned `ubuntu-24.04`, declared platform floors (`689683f`).
- 2026-12-02: macOS leg green; Linux leg failed on `no such module 'Testing'` (Swift 5.10 has no Swift Testing). Switched tests to XCTest (`bb5428b`).
- 2026-12-02: CI green on both legs (run 46998373176). M0 done. Moving to M1.
- 2026-12-02: M1 done — cross-precision float equality/hashing per RFC 8949 §3.3.2 + 36 unit tests (36/36 local). Pushed `717dfa3`; CI green on both legs (run 47005320235).
- 2026-12-02: M2 decoder core — `Decoder` decodes every major type, definite and indefinite lengths, all additional-information values, with UTF-8 checking and byte-offset errors. All 82 `appendix_a.json` vectors decode to their expected values. Pushed `af19dce`.
- 2026-12-02: M2 done — fixed decoder crash on huge declared lengths (`Int(exactly:)` via `readLength`, overflow-safe guards) and added `WellFormednessTests` covering every RFC 8949 Appendix F not-well-formed example (subkinds 1–5 + all "too little data" cases). 75 unit tests green locally.
- 2026-12-03: M3 done — full `Encoder` (preferred + deterministic), decoder preserves tags, fixed stale test expectations (simple 21 = true, tag 0xffffffff = ai 26, simple 0 representable, inverted conformance assertion). 85 unit tests green locally. Pushed `0f763f0`.
- 2026-12-03: M3 Done-when fully evidenced — added `testNonOracleRoundtripVectorsEncodeToExactHex` covering the 19 non-oracle `roundtrip: true` vectors (bignums, special floats, simple values, tags, empty/short bytes, integer-keyed and byte-value maps). All 66 roundtrip vectors now byte-match. 85 unit tests green. Pushed `cbb0c96`.
- 2026-12-03: M4 done — `Diagnostic.write` + `Diagnostic.read` (RFC 8949 §8). All 82 vectors' `diagnostic` field matches the writer and reads back to the same value. Fixed writer negint overflow at -2^64 and -0.0 normalization. 103 unit tests green locally.
- 2026-12-03: M5 done — `Tags` typed helpers for tags 0, 1, 2, 3, 4, 5, 21–23, 24, 32, 33, 34, 55799 (construct + extract), unknown tags pass through. 16 `TagTests` both ways incl. bignum beyond 64 bits. 119 unit tests green locally.
- 2026-12-03: M6 done — `CBOREncoder`/`CBORDecoder` (structs, enums, optionals, arrays, dicts string+int keys, `Data`, `Date` tag0/tag1/plain, `Decimal` tag4, nested, both key strategies). Fixed `valueAsDecimal` underflow trap (`0 - UInt64` → `0 &-`) that crashed on negative mantissas. Added nested-model-in-both-key-strategies test. 138 unit tests green locally.
- 2026-12-03: M7 done — `CBORStreamDecoder` (item-by-item from `FileHandle`/`AsyncSequence`, reuses bulk `decodeItem`), 7 stream tests incl. every vector split at every byte boundary, `CBORBenchmark` (1,000,000 maps: encode 0.192s / decode 0.320s) with quick mode in `scripts/check.sh`. 145 unit tests green locally. Pushed `cae7303`; Linux leg failed (Swift 5.10 won't infer `AsyncSequence`/`AsyncIteratorProtocol` nested types) — added explicit `Element`/`AsyncIterator` typealiases to `CBORAsyncItems`/`CBORAsyncItemsIterator` (`78f3229`) and the test helper `ArrayAsyncSequence`/`ArrayAsyncIterator` (`957fa86`). CI green on both legs (run 47162671818).
- 2026-12-03: M8 done — README API guide (all examples verified against the real API), `CHANGELOG.md` for 0.1.0, `READMEExampleTests` (9 tests) locking the README examples to the public surface. 154 unit tests green locally. Pushed docs (`5d23e78`, `c1e6d2c`); CI green on both legs for `c1e6d2c` (run 47164372869). Tagged and pushed `v0.1.0` at `c1e6d2c`. All milestones complete; "Move to BITS-Freeware" listed under Needs the Maintainer.
- 2026-12-03: moved to BITS-Freeware/swift-cbor.
- 2026-12-04: audit fixes — tag depth limit, allKeys trap, linear Codable maps, stream maxInputBytes, encoder/diagnostic depth limits, deterministic NaN, non-product benchmark, Sendable; 14 new hostile-input tests (168 total).
- 2026-12-04: verification pass — fixed tag-helper and Int.min integer traps, U+FEFF loss in text, two-byte simple values below 32, diagnostic `(_ ...)` and Unicode handling, quadratic streaming, signalling-NaN shortening; NaN now shortened in preferred mode too. Added Appendix A both-ways, deterministic-rule, property and fuzz tests (205 total).
