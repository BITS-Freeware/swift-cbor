# Changelog

All notable changes to this project are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project
adheres to [Semantic Versioning](https://semver.org/).

## [0.1.0] - 2026-12-03

First release. A dependency-free Swift library for CBOR (RFC 8949).

### Added

- **Value model** — `Value`, an enum mirroring the full CBOR data model
  (unsigned/negative integers, bytes, text, arrays, maps, tags, simple values,
  booleans, null/undefined, and half/single/double floats). `Equatable` and
  `Hashable`, with cross-precision floating-point equality per RFC 8949 §3.3.2.
- **Decoder** — `CBORValueDecoder` reads one item from a byte buffer and reports
  the bytes consumed. Enforces `limits` (max depth, max input bytes, max
  container length) and rejects the RFC 8949 Appendix F non-conforming examples.
  Errors carry a `kind` and the byte `offset` of the problem.
- **Encoder** — `CBORValueEncoder` with two modes: `.preferred` (shortest) and
  `.deterministic` (the canonical form from RFC 8949 §4.2). All 66 round-trip
  test vectors re-encode to their exact bytes.
- **Diagnostic notation** — `Diagnostic.write` and `Diagnostic.read` for the
  human-readable notation from RFC 8949 §8.
- **Common tags** — `Tags` helpers for the well-known tags (0–5, 21–24, 32,
  55799). Unknown tags pass through untouched.
- **Codable** — `CBOREncoder` and `CBORDecoder` bridge Swift's `Codable` to
  CBOR, with strategies for `Date` (`.tag0`, `.tag1`, `.plain`) and map keys
  (`.byName`, `.byIntegerCodingKeys`). Supports structs, enums, optionals,
  arrays, dictionaries, `Data`, `Date`, `Decimal`, and nested containers.
- **Streaming** — `CBORStreamDecoder` decodes item by item from chunked sources
  (`FileHandle` or any `AsyncSequence` of `Data`) without buffering the whole
  input. Reuses the bulk decoder's item path, so it accepts the same input and
  enforces the same limits.
- **Benchmark** — `CBORBenchmark` executable (encode/decode N maps, with a
  `--quick` mode used by CI).
- **Conformance** — held to the public CBOR test vectors (RFC 8949 Appendix A),
  vendored under `Tests/CBORTests/Conformance/test-vectors/`.

### Notes

- Swift 5.10 or later; macOS 13+, iOS 16+. Builds on Linux.
- MIT licensed.

[0.1.0]: https://github.com/BITS-Freeware/swift-cbor/releases/tag/v0.1.0
