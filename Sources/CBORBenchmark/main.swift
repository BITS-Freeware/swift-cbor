import Foundation
import CBOR

/// Benchmark: encode and decode 1,000,000 small maps.
///
/// Usage:
///   CBORBenchmark            full run (1,000,000 maps)
///   CBORBenchmark --quick    quick run (10,000 maps) for CI
///
/// Prints one line per phase with the wall-clock time and the per-item
/// throughput, so the numbers can be recorded in `docs/PERF.md`.

let quick = CommandLine.arguments.contains("--quick")
let count = quick ? 10_000 : 1_000_000

// A small map: three string keys with mixed value types.
let smallMap: CBOR.Value = .map([
    (key: .text("id"), value: .uint(42)),
    (key: .text("name"), value: .text("alice")),
    (key: .text("active"), value: .trueValue),
])

// --- Encode phase: actually encode the map `count` times ------------------
let encoder = CBORValueEncoder(mode: .preferred)
let one = try encoder.encode(smallMap)
var encodeStart = Date()
var encoded: [UInt8] = []
encoded.reserveCapacity(one.count * count)
for _ in 0..<count {
    encoded.append(contentsOf: try encoder.encode(smallMap))
}
let encodeSeconds = Date().timeIntervalSince(encodeStart)

// --- Decode phase (streaming, item by item) -------------------------------
var decodeStart = Date()
var decoder = CBORStreamDecoder()
var decoded = 0
var i = 0
while i < encoded.count {
    let end = min(i + 4096, encoded.count)
    decoder.feed(Array(encoded[i..<end]))
    i = end
    while let _ = try decoder.next() {
        decoded += 1
    }
}
try decoder.finish()
let decodeSeconds = Date().timeIntervalSince(decodeStart)

precondition(decoded == count, "decoded \(decoded) != \(count)")

func fmt(_ s: Double) -> String {
    String(format: "%.3f", s)
}
func perSec(_ total: Int, _ s: Double) -> Int {
    s > 0 ? Int(Double(total) / s) : 0
}

print("maps: \(count)")
print("encode: \(fmt(encodeSeconds))s  (\(perSec(count, encodeSeconds)) maps/s)")
print("decode: \(fmt(decodeSeconds))s  (\(perSec(count, decodeSeconds)) maps/s)")
