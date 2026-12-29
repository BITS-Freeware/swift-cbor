# Status

- **Current milestone:** maintenance after 0.2.0 (all milestones are done).
- **Last done:** review against RFC 8949 and an independent implementation (2026-12-23).
- **Next step:** none open.
- **Blocked on:** nothing.

## Notes

- `appendix_a.json` vendored byte-identical to upstream `cbor/test-vectors` @ `aba89b653e484bc8573c22f3ff35641d79dfd8c1` (2014-01-21); provenance in `Tests/CBORTests/Conformance/test-vectors/SOURCE.md`.
- 82 vectors total; 57 have a constructable `decoded` value (the two bignum vectors `c249010000000000000000` = 2^64 and `c349010000000000000000` = -(2^64+1) overflow the CBOR integer range and are excluded from the decode set, covered by the diagnostic field in M4). 47 are `roundtrip: true` with a constructable value.
- The decoder is complete for M2. The encoder is complete for M3 (preferred + deterministic modes).
- Decoder never traps on a huge declared length: `readLength` uses `Int(exactly:)` and throws `.lengthPastEnd`; byte/text length guards are overflow-safe (`length <= bytes.count - pos`).
- Tests use XCTest, not Swift Testing: Swift Testing ships with Swift 6, but the Linux CI leg installs Swift 5.10 (no `Testing` module). See `docs/decisions/0002`.

## Needs the Maintainer

- Decide how to support Intel Macs: `CBORValue.half(Float16)` is unavailable on x86_64 macOS (breaking to change the case).
- `appendix_a.json` has no upstream license file next to it, and upstream has none; decide whether that is fine.

## Log

Older entries are in `docs/LOG.md`.

- 2026-12-04: verification pass — fixed tag-helper and Int.min integer traps, U+FEFF loss in text, two-byte simple values below 32, diagnostic `(_ ...)` and Unicode handling, quadratic streaming, signalling-NaN shortening; NaN now shortened in preferred mode too. Added Appendix A both-ways, deterministic-rule, property and fuzz tests (205 total).
- 2026-12-23: second review: decimal fractions, dates, `Decimal`, super classes, map equality, duplicate keys, deterministic `Codable`, expected-encoding tags, diagnostic notation, and CI with a pinned action (232 tests).
- 2026-12-23: `Value`, `Diagnostic`, and `Tags` renamed to `CBORValue`, `CBORDiagnostic`, and `CBORTags` (decision 0006).
- 2026-12-23: version 0.2.0.
- 2026-12-24: releases come from a workflow once CI passes on `main`.
- 2026-12-25: the README lists the web pages to keep current with each release.
- 2026-12-29: the working guide says which cryptography may be added.
