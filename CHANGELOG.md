# Changelog

All notable changes to this project are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project
adheres to [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.2.0] - 2026-12-23

**Data written by 0.1.0 may read back differently.** 0.1.0 wrote decimal
fractions (`Decimal`, `CBORTags.decimalFraction`) and bigfloats with the exponent
and the mantissa in the wrong order. No other CBOR reader understood them, and
this version, which follows RFC 8949, reads them with the two swapped. Write
such data again, or swap the two elements of tags 4 and 5 when reading it.

### Fixed

- Decimal fractions (tag 4) and bigfloats (tag 5) are `[exponent, mantissa]`, as
  RFC 8949 section 3.4.4 defines them. They were written and read as
  `[mantissa, exponent]`.
- `CBORDecoder` reads every RFC 3339 date in tag 0: any number of fractional
  digits or none, and any offset. It only read dates with exactly three
  fractional digits and `Z`, and so refused the example in the RFC. Dates before
  1582 are written in the Gregorian calendar, dates keep fractions of a
  millisecond, and one outside the years 0 to 9999 is an error.
- A `Date` or `Decimal` that is itself the encoded value uses the strategies of
  the encoder. It was written as `Codable` does for JSON, and the decoder then
  refused it.
- `Decimal` values of every size round-trip; those of more than 64 bits were
  refused, and very small or large ones too. Plain integers and bignums are
  read as `Decimal`.
- Classes whose super class uses `superEncoder()` round-trip: it was written
  under the key `""` and not read from there. It now has the key `"super"`.
- `decodeNil()` and `decodeIfPresent` in an array skipped a value that was not
  nil. A decode that throws no longer moves on either.
- Deterministic encoding takes linear time for maps in keys of maps. It doubled
  with every level, so that a message of 100 bytes could keep it busy for ever.
- With `.byIntegerCodingKeys`, dictionary keys such as `"007"` stay text (`"7"`
  and `"007"` became one key). Integer keys of a dictionary are found whether
  the data has them as integers or as text.
- A key that is encoded twice is written once, with its last value.
- Tags 21, 22, and 23 say that byte strings become base64url, base64, and base16
  in JSON. `CBORTags.expectedBytes`, `expectedText`, and `expectedArray` took them for
  types of content; use `expectedBase64URL`, `expectedBase64`, and
  `expectedBase16` instead.
- Text is compared byte by byte, and maps are equal in any order of their
  entries (RFC 8949 section 5.6.1). `.simple(20)` to `.simple(23)` equal
  `.falseValue`, `.trueValue`, `.null`, and `.undefined`.
- `CBORDiagnostic.write` writes negative zero as `-0.0`. `CBORDiagnostic.read` reads
  integers of any size (as bignums), `b64''`, `b32''`, and `h32''`, and skips
  encoding indicators such as `_1`. It refuses `1.`, `01`, and `1e999`.
- `codingPath` in errors names the value that is wrong, also in arrays and
  nested containers.
- Offsets in errors of `CBORStreamDecoder` count from the first byte fed.

- `CBORTags.encodedCBOR(_:)` no longer writes an empty byte string (`24(h'')`) when the value cannot be encoded; the result then fails to encode with the original error. New `CBORTags.encodedCBORChecked(_:)` throws it directly.
- Nested tags now count against `maxDepth`; 200,000 stacked tag headers used to
  overflow the stack and now throw `depthLimitExceeded`.
- `CBORDecoder` no longer traps in `allKeys` on a negative-integer map key of
  2^63 or more.
- `CBORDecoder` map decoding is linear instead of quadratic (keys are indexed
  once per container).
- `CBORStreamDecoder` enforces `limits.maxInputBytes` on each item: an item
  larger than it, or still incomplete with that many bytes buffered, throws
  `sizeLimitExceeded`.
- `CBORValueEncoder.encode` throws `CBOREncodingError` for values nested deeper
  than `maxDepth` (default 256) instead of overflowing the stack; deterministic
  mode encodes map keys once instead of once per comparison.
- `CBORDiagnostic.read` is depth-limited (`maxDepth`, default 256). `CBORDiagnostic.write`
  prints `...` beyond `maxDepth`; new `CBORDiagnostic.writeChecked` throws instead.
- Both encoder modes write a NaN in the shortest form that keeps its sign and
  payload, so the default NaN is `f97e00` (RFC 8949 section 4.1; Appendix A
  lists only `f97e00` as preferred). The rule works on the bits, so a
  signalling NaN keeps its value.
- `CBORTags.epoch(from:)`, `CBORTags.decimalFraction(from:)` and `CBORTags.bigfloat(from:)`
  no longer trap on the negative integer -2^64, and building a decimal fraction
  or bigfloat with an `Int.min` exponent no longer traps.
- `CBORDecoder` decodes `Int.min` and `Int64.min` (they were refused, so they
  did not round-trip).
- Text strings keep a leading U+FEFF (it was silently dropped), and each chunk
  of an indefinite-length text string must be valid UTF-8 on its own (RFC 8949
  section 3.2.3).
- `CBORStreamDecoder` does linear work however the input is chunked: a partial
  item is scanned incrementally instead of re-parsed on every `next()`, and
  draining a buffer of many small items no longer shifts the buffer per item.
- `CBORDiagnostic.read` reads `(_ chunk, ...)` as an indefinite-length byte or text
  string (it returned an array), accepts `[_ ]` and `{_ }`, refuses a stray `_`,
  reads its input by Unicode scalar (a combining mark after a quote or escape no
  longer breaks parsing), and accepts surrogate-pair escapes.
- README: correct error kind names, document the Intel Mac (`Float16`) limit and
  the stream decoder's limits.

### Added

- `CBOREncoder(mode: .deterministic)`: the same bytes for equal values, also for
  dictionaries.
- `CBORValueDecoder.Limits.rejectsDuplicateKeys`.
- `CBORTags.mimeMessage` (tag 36).
- `CBORDecoder` skips tag 55799 (self-described CBOR) and reads `undefined` as
  nil.
- `CBORDecoder(limits:)`; `CBORValueEncoder(maxDepth:)`; `CBOREncodingError`
  (kinds `depthLimitExceeded` and `reservedSimpleValue`).
- `Sendable` on the error types, strategy enums and `CBORValueEncoder`.

### Changed

- **Public types have new names**: use `CBORValue` for `Value`,
  `CBORDiagnostic` for `Diagnostic`, and `CBORTags` for `Tags`, which are
  names that apps and other libraries have too. The old names still work,
  with a warning.
- `CBORDecoder` refuses bytes after the item, which it ignored, with an error of
  the kind `trailingBytes`. Use `CBORStreamDecoder` for items in a row.
- `CBORDecodingError.Kind` has the new cases `duplicateKey` and `trailingBytes`.
- `CBORStreamDecoder` refuses a string that is declared to be longer than
  `maxInputBytes` at once, and not when that many bytes have arrived.
- `CBORDiagnostic.DiagnosticError` gained a case, `depthLimitExceeded`; exhaustive
  switches over it need updating.
- Tags now consume nesting depth, so input with more than `maxDepth` (100)
  nested tags is rejected.
- Two-byte simple values below 32 (`f8 00` to `f8 1f`) are refused as not
  well-formed (RFC 8949 section 3.3); `f8 02` to `f8 1e` (simple(2) to simple(30)) used to be accepted.
  `CBORValueEncoder` throws `CBOREncodingError.reservedSimpleValue` for
  `.simple(24...31)` instead of writing those bytes.
- Preferred serialization now shortens NaN too (see Fixed).
- The `CBORBenchmark` executable is no longer a public product (the target and
  `swift build --product CBORBenchmark` still work).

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

[0.2.0]: https://github.com/BITS-Freeware/swift-cbor/releases/tag/v0.2.0
[0.1.0]: https://github.com/BITS-Freeware/swift-cbor/releases/tag/v0.1.0
