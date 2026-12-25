# swift-cbor

CBOR (RFC 8949) for Swift: encode and decode the full data model, deterministic
encoding, diagnostic notation, and `Codable` support. No dependencies. Works on
macOS (Apple Silicon), iOS, and Linux. `CBORValue.half` uses `Float16`, which Swift
does not provide on Intel Macs (x86_64 macOS), so the package does not build there.

License: MIT.

## Requirements

- Swift 5.10 or later (macOS 13+, iOS 16+).

## Installing

Add the package to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/BITS-Freeware/swift-cbor.git", from: "0.2.0"),
],
targets: [
    .target(name: "MyTarget", dependencies: [.product(name: "CBOR", package: "swift-cbor")]),
]
```

## The value model

Everything is built on one enum, `CBORValue`, which mirrors the CBOR data model:

```swift
enum CBORValue {
    case uint(UInt64)          // 0 ..< 2^64
    case negint(UInt64)        // -1 ..< -2^64 (the magnitude)
    case bytes([UInt8])
    case text(String)
    case array([CBORValue])
    case map([(key: CBORValue, value: CBORValue)])
    case tag(UInt64, CBORValue)
    case simple(UInt8)
    case falseValue, trueValue, null, undefined
    case half(Float16)
    case single(Float32)
    case double(Double)
}
```

`CBORValue` is `Equatable` and `Hashable`, as RFC 8949 §5.6.1 defines equality: a
half equals a double with the same number but no integer does, text is compared
byte by byte, and the order of the entries of a map does not count.

## Encoding

`CBORValueEncoder` turns a `CBORValue` into CBOR bytes. Two modes:

- `.preferred` — the shortest, most natural encoding.
- `.deterministic` — the canonical form from RFC 8949 §4.2, so the same value
  always produces the same bytes.

```swift
import CBOR

let value = CBORValue.map([
    (key: .text("name"), value: .text("alice")),
    (key: .text("age"),  value: .uint(30)),
])

let encoder = CBORValueEncoder(mode: .deterministic)
let bytes = try encoder.encode(value)   // [UInt8]
```

## Decoding

`CBORValueDecoder` reads one item from a byte buffer and reports how many bytes
it consumed, so you can decode a stream of items from a single buffer.

```swift
let decoder = CBORValueDecoder()
let (value, end) = try decoder.decode(bytes)
// `value` is the decoded item; `end` is the offset just past it.
```

Limits guard against hostile input (deep nesting of arrays, maps, and tags,
absurd declared lengths). `maxDepth` defaults to 100:

```swift
let strict = CBORValueDecoder(limits: .init(maxDepth: 32, maxInputBytes: 1 << 20))
```

A map with two equal keys is well-formed but not valid. By default all its
entries are kept; `Limits(rejectsDuplicateKeys: true)` refuses it, which is the
safer choice when several programs must read a message in the same way.

Errors are `CBORDecodingError`, with a `kind` (`.truncated`, `.lengthPastEnd`,
`.invalidUTF8`, `.depthLimitExceeded`, …) and the byte `offset` where the problem was
found.

## Diagnostic notation

`CBORDiagnostic` reads and writes the human-readable notation from RFC 8949 §8.

```swift
let text = CBORDiagnostic.write(value)      // e.g. "123" or "h'010203'"
let back = try CBORDiagnostic.read(text)    // round-trips to the same Value
```

The reader also knows `b64''`, `b32''`, and `h32''`, integers of any size, and
the encoding indicators of §8.1, which it skips.

Both directions are depth-limited (`maxDepth`, default 256): `read` throws
`DiagnosticError.depthLimitExceeded`, `write` prints `...` for anything deeper
and `writeChecked` throws instead. `CBORValueEncoder` likewise throws
`CBOREncodingError` for values nested deeper than its `maxDepth` (default 256).
`CBORDecoder` takes the same `limits` as `CBORValueDecoder`.

## Codable

`CBOREncoder` and `CBORDecoder` bridge Swift's `Codable` to CBOR.

```swift
struct Point: Codable {
    var x: Int
    var y: Int
}

let encoder = CBOREncoder()
let data = try encoder.encode(Point(x: 3, y: 4))   // Data

let decoder = CBORDecoder()
let point = try decoder.decode(Point.self, from: data)
```

Both support strategies for `Date` and for map keys:

```swift
// Date: .tag0 (RFC 3339 text, any offset and precision), .tag1 (epoch seconds), or .plain (seconds
// since 2001-01-01). Default is .tag0.
CBOREncoder(dateEncodingStrategy: .tag1)

// Keys: .byName (CodingKeys names, the default) or .byIntegerCodingKeys
// (integer raw values, COSE/CWT style).
CBORDecoder(keyStrategy: .byIntegerCodingKeys)
```

For output that is the same every time, also for dictionaries, use
`CBOREncoder(mode: .deterministic)`.

`Decimal` is a decimal fraction (tag 4) and keeps its exact value. `Data` is a
byte string. `undefined` reads as nil, and tag 55799, which marks data as CBOR,
is skipped. The decoder expects one item and refuses bytes after it.

Supported types: structs, enums (simple and with associated values), optionals,
arrays, dictionaries (string and integer keys), `Data`, `Date`, `Decimal`, and
nested containers of these.

## Common tags

`CBORTags` provides typed helpers for the well-known tags from RFC 8949 §3.4.2:

```swift
let dt = CBORTags.dateTime("2026-12-03T12:00:00Z")      // tag 0
let seconds = CBORTags.dateTime(from: dt)               // String?

let big = CBORTags.bignumPositive([0x01, 0x00, 0x00])   // tag 2
let uri = CBORTags.uri("https://example.com")           // tag 32
```

Unknown tags pass through untouched as `CBORValue.tag(_, _)`.

## Streaming

`CBORStreamDecoder` decodes item by item from a source that delivers bytes in
chunks, without loading the whole input into memory. Feed bytes with `feed(_:)`,
pull items with `next()`, and call `finish()` when the source is exhausted.

```swift
var decoder = CBORStreamDecoder()
var items: [CBORValue] = []
for chunk in chunks {                    // [Data]
    decoder.feed(chunk)
    while let value = try decoder.next() {
        items.append(value)
    }
}
try decoder.finish()                     // throws if an item was left half-fed
```

Convenience entry points:

```swift
// From a file, read in 64 KiB chunks.
let items = try CBORStreamDecoder.decodeItems(fromFile: url)

// From any AsyncSequence of Data chunks.
for try await value in CBORStreamDecoder.items(from: asyncChunks) {
    // ...
}
```

The streaming decoder reuses the bulk decoder's item path, so it accepts exactly
the same input and enforces the same `limits`. `maxInputBytes` bounds the size of
each item, as it bounds the whole input in the bulk decoder: an item larger
than that, or still incomplete once that many of its bytes are buffered,
makes `next()` throw `.sizeLimitExceeded`. A partial item is scanned incrementally
and decoded once complete, so the work is linear in the bytes fed however they
are chunked.

## Performance

A benchmark encodes and decodes 1,000,000 small maps in release mode. See
`docs/PERF.md` for the recorded numbers and how to run it.

## Conformance

The package is held to the public CBOR test vectors (RFC 8949 Appendix A),
vendored under `Tests/CBORTests/Conformance/test-vectors/`. Every vector decodes
to its expected value, every round-trip vector re-encodes to the exact bytes, and
every vector's diagnostic field matches the writer. The one exception is `f818`
(simple(24)): the vectors date from RFC 7049, and RFC 8949 section 3.3 makes a
two-byte simple value below 32 not well-formed, so the decoder refuses it.

## Roadmap

See `ROADMAP.md` for milestones and `STATUS.md` for current progress.

## Web Pages

- [swift-cbor on bristleconeit.com](https://bristleconeit.com/freeware/swift-cbor/): what it does, how to install it, and the release notes
