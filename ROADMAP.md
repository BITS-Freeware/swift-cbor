# Roadmap

Goal: `swift-cbor` 0.1.0, a dependency-free Swift library (5.10+, macOS 13+, iOS 16+, Linux) that encodes and decodes CBOR exactly as RFC 8949 defines it, produces deterministic encoding (RFC 8949 section 4.2) on request, reads and writes diagnostic notation, and maps Swift types to and from CBOR through `Codable`.

Fixed choices: Swift Package Manager only; one library product, `CBOR`; no dependencies outside the Swift standard library and Foundation; MIT license; `scripts/check.sh` runs exactly what CI runs (`ubuntu-latest` and `macos-latest`, free on public repositories). The decoder never trusts a length: it checks every declared length against the bytes left before allocating, and has configurable limits on nesting depth and total size.

Oracles:
- The CBOR test vectors (github.com/cbor/test-vectors: `appendix_a.json`, the examples of RFC 8949 Appendix A with hex, decoded value and diagnostic form), vendored under `Tests/Conformance/test-vectors/` with a `SOURCE.md` naming the upstream commit and license.
- Every example in RFC 8949 Appendix A and the well-formedness examples of Appendix F, written into tests with the section number in each test name.
- Round trips: for seeded random values, `decode(encode(value)) == value`, and deterministic encoding gives identical bytes for equal values.

## M0: Skeleton and CI
Package `CBOR`, `scripts/check.sh` (swift build, swift test), `.github/workflows/ci.yml` on `ubuntu-latest` and `macos-latest`, and the vendored vectors with their `SOURCE.md`. A test harness that loads every vector and runs it (vectors expected to fail for now are listed, not skipped silently).
Done when: `scripts/check.sh` passes locally and on CI.

## M1: Data model
`CBOR.Value`: unsigned and negative integers (the full 64-bit range, and negative values below `Int64.min`), byte and text strings, arrays, maps that keep their key order, tags, simple values, `false`, `true`, `null`, `undefined`, and half, single and double floats. Equality and hashing follow RFC 8949's data model.
Done when: unit tests cover every major type and the integer and float edge cases.

## M2: Decoder
Decode from `[UInt8]` or `Data`: definite and indefinite lengths, every additional-information value, and UTF-8 checking on text strings. Errors (truncated input, reserved additional information, a break outside an indefinite item, invalid UTF-8, a length past the end, depth or size over the limit) carry the byte offset.
Done when: every vector in `appendix_a.json` decodes to its expected value and every not-well-formed example in RFC 8949 Appendix F is rejected with the right error.

## M3: Encoder
Encode with preferred serialization (shortest integer and length forms, and the shortest float that keeps the value), plus deterministic encoding (section 4.2.1: preferred serialization, definite lengths only, map keys sorted by their encoded bytes) as an option.
Done when: every vector with `roundtrip: true` encodes back to its exact hex, and 1,000 seeded random values round-trip in both modes.

## M4: Diagnostic notation
Write and read RFC 8949 section 8 diagnostic notation (including `h'...'`, tags, `_` for indefinite lengths, and the float spellings `NaN` and `Infinity`).
Done when: every vector's `diagnostic` field matches what the writer produces, and the reader parses it back to the same value.

## M5: Common tags
Typed helpers for the tags RFC 8949 defines: date/time strings (0) and epoch times (1), bignums (2, 3), decimal fractions and bigfloats (4, 5), expected encodings (21–23), encoded CBOR (24), URIs (32), base64 (33, 34), and the self-described CBOR prefix (55799). Unknown tags pass through untouched.
Done when: unit tests cover each tag both ways, including a bignum beyond 64 bits.

## M6: Codable
`CBOREncoder` and `CBORDecoder`: structs, enums, optionals, arrays, dictionaries with string or integer keys, `Data` as a byte string, `Date` (configurable: tag 0, tag 1, or plain number), `Decimal`, and nested containers. Key strategy: by name, or integer keys from `CodingKeys` raw values (as COSE and CWT use).
Done when: unit tests cover each supported type and each error, and a nested model round-trips in both key strategies.

## M7: Streaming and performance
Decode from a `FileHandle` or an `AsyncSequence` of bytes, item by item, without loading the whole input; a benchmark (encode and decode 1,000,000 small maps; record the times in `docs/PERF.md`) with a quick mode in `scripts/check.sh`.
Done when: a test feeds every vector split at every byte boundary and gets the same values, and the benchmark runs in `scripts/check.sh`.

## M8: Documentation and 0.1.0
README API guide with examples verified against the real API, `CHANGELOG.md`, and tag `v0.1.0`.
Done when: the tag is pushed with CI green. Then list "Move to BITS-Freeware" under Needs the Maintainer.
