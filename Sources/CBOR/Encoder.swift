import Foundation

/// Encodes a `Value` to CBOR bytes (RFC 8949).
///
/// Two modes are supported:
/// - `.preferred`: preferred serialization (RFC 8949 §4.1) — shortest integer
///   and float forms, definite-length containers, map keys in insertion order.
/// - `.deterministic`: deterministic encoding (RFC 8949 §4.2.1) — preferred
///   serialization plus map keys sorted by their encoded bytes.
///
/// Both modes write a NaN in the shortest form that keeps its sign and
/// payload (`f97e00` for the default quiet NaN), as RFC 8949 section 4.1
/// prefers.
///
/// Nesting deeper than `maxDepth` (default 256) throws `CBOREncodingError`.
public struct CBORValueEncoder: Sendable {
    public enum Mode: Sendable {
        case preferred
        case deterministic
    }

    private let mode: Mode
    /// Maximum nesting depth of arrays, maps and tags. A deeper value makes
    /// `encode` throw `CBOREncodingError(kind: .depthLimitExceeded)` instead
    /// of overflowing the stack.
    public let maxDepth: Int

    public init(mode: Mode = .preferred, maxDepth: Int = 256) {
        self.mode = mode
        self.maxDepth = maxDepth
    }

    /// Encode a value to CBOR bytes.
    public func encode(_ value: Value) throws -> [UInt8] {
        var out: [UInt8] = []
        try encodeValue(value, depth: 0, into: &out)
        return out
    }

    // MARK: - Value dispatch

    private func encodeValue(_ value: Value, depth: Int, into out: inout [UInt8]) throws {
        switch value {
        case .uint(let u):
            try writeHead(major: 0, n: u, into: &out)
        case .negint(let n):
            // -1 - n
            try writeHead(major: 1, n: n, into: &out)
        case .bytes(let b):
            try writeHead(major: 2, n: UInt64(b.count), into: &out)
            out.append(contentsOf: b)
        case .text(let s):
            let utf8 = Array(s.utf8)
            try writeHead(major: 3, n: UInt64(utf8.count), into: &out)
            out.append(contentsOf: utf8)
        case .array(let items):
            try checkDepth(depth)
            try writeHead(major: 4, n: UInt64(items.count), into: &out)
            for item in items {
                try encodeValue(item, depth: depth + 1, into: &out)
            }
        case .map(let entries):
            try checkDepth(depth)
            let ordered = try orderedEntries(entries, depth: depth + 1)
            try writeHead(major: 5, n: UInt64(ordered.count), into: &out)
            for (key, val) in ordered {
                try encodeValue(key, depth: depth + 1, into: &out)
                try encodeValue(val, depth: depth + 1, into: &out)
            }
        case .tag(let n, let content):
            try checkDepth(depth)
            try writeHead(major: 6, n: n, into: &out)
            try encodeValue(content, depth: depth + 1, into: &out)
        case .simple(let s):
            try writeSimple(s, into: &out)
        case .falseValue:
            out.append(0xf4)
        case .trueValue:
            out.append(0xf5)
        case .null:
            out.append(0xf6)
        case .undefined:
            out.append(0xf7)
        case .half(let h):
            out.append(0xf9)
            appendBE(UInt64(h.bitPattern), width: 2, into: &out)
        case .single(let f):
            // Prefer half if the value is exactly representable.
            if let h = shortestHalf(for: f) {
                out.append(0xf9)
                appendBE(UInt64(h), width: 2, into: &out)
            } else {
                out.append(0xfa)
                appendBE(UInt64(f.bitPattern), width: 4, into: &out)
            }
        case .double(let d):
            // Prefer the shortest float that keeps the value exactly.
            if let h = shortestHalf(for: d) {
                out.append(0xf9)
                appendBE(UInt64(h), width: 2, into: &out)
            } else if let s = shortestSingle(for: d) {
                out.append(0xfa)
                appendBE(UInt64(s), width: 4, into: &out)
            } else {
                out.append(0xfb)
                appendBE(d.bitPattern, width: 8, into: &out)
            }
        }
    }

    // MARK: - Map key ordering

    /// Return the map entries in the order the encoder writes them.
    /// `.preferred` keeps insertion order; `.deterministic` sorts by the
    /// encoded bytes of each key (RFC 8949 §4.2.1).
    private func orderedEntries(_ entries: [(key: Value, value: Value)],
                                depth: Int) throws -> [(key: Value, value: Value)] {
        guard mode == .deterministic else { return entries }
        // Encode each key once, then sort on the cached bytes.
        var keyed: [(bytes: [UInt8], entry: (key: Value, value: Value))] = []
        keyed.reserveCapacity(entries.count)
        for entry in entries {
            var bytes: [UInt8] = []
            try encodeValue(entry.key, depth: depth, into: &bytes)
            keyed.append((bytes, entry))
        }
        keyed.sort { lexicographicallyLess($0.bytes, $1.bytes) }
        return keyed.map { $0.entry }
    }

    private func checkDepth(_ depth: Int) throws {
        guard depth < maxDepth else {
            throw CBOREncodingError(kind: .depthLimitExceeded)
        }
    }

    /// Lexicographic byte comparison (RFC 8949 §4.2.1 sorts map keys by their
    /// encoded bytes). Swift's `[UInt8]` is not `Comparable`, so compare
    /// manually: shorter prefix sorts first.
    private func lexicographicallyLess(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        let n = min(a.count, b.count)
        for i in 0..<n where a[i] != b[i] {
            return a[i] < b[i]
        }
        return a.count < b.count
    }

    // MARK: - Head and length encoding

    /// Write a major-type head for the non-negative integer `n`: the head
    /// byte plus, when the additional info is 24 or greater, the length
    /// payload (RFC 8949 section 3.1). This is the shortest form, which is
    /// the preferred serialization (section 4.2).
    private func writeHead(major: UInt8, n: UInt64, into out: inout [UInt8]) throws {
        let ai: UInt8
        switch n {
        case ...23: ai = UInt8(n)
        case ...0xff: ai = 24
        case ...0xffff: ai = 25
        case ...0xffffffff: ai = 26
        default: ai = 27
        }
        out.append(major << 5 | ai)
        switch ai {
        case 24: out.append(UInt8(n))
        case 25: appendBE(n, width: 2, into: &out)
        case 26: appendBE(n, width: 4, into: &out)
        case 27: appendBE(n, width: 8, into: &out)
        default: break // ai 0...23: value is in the head byte, no payload
        }
    }

    /// Append `value` to `out` as `width` big-endian (network) bytes.
    /// Explicit shifts avoid any dependence on host endianness.
    private func appendBE(_ value: UInt64, width: Int, into out: inout [UInt8]) {
        for i in stride(from: width - 1, through: 0, by: -1) {
            out.append(UInt8((value >> (i * 8)) & 0xff))
        }
    }

    // MARK: - Simple values

    private func writeSimple(_ s: UInt8, into out: inout [UInt8]) throws {
        if s <= 23 {
            out.append(0xe0 | s)
        } else if s < 32 {
            // RFC 8949 section 3.3: simple values 24...31 are reserved and
            // f8 followed by a byte below 32 is not well-formed.
            throw CBOREncodingError(kind: .reservedSimpleValue(s))
        } else {
            out.append(0xf8)
            out.append(s)
        }
    }

    // MARK: - Shortest float selection

    /// If `d` is exactly representable as a Float16, return it; else nil.
    private func shortestHalf(for d: Double) -> UInt16? {
        if d.isNaN {
            // RFC 8949 section 4.1: a NaN takes a shorter form only when
            // zero-padding its significand gives back the same NaN (sign and
            // payload kept); the default quiet NaN becomes f97e00. Done on
            // the bits: converting a signalling NaN would set its quiet bit.
            let b = d.bitPattern
            guard b & (1 << 42 - 1) == 0 else { return nil }
            return UInt16(b >> 63) << 15 | 0x7C00 | UInt16(b >> 42 & 0x3FF)
        }
        let h = Float16(d)
        guard Double(h) == d else { return nil }
        // Preserve -0.0: Float16(-0.0) == -0.0, and Double(-0.0) == -0.0, so
        // the equality above holds and the sign is kept in h's bit pattern.
        return h.bitPattern
    }

    /// If `d` is exactly representable as a Float32, return it; else nil.
    private func shortestSingle(for d: Double) -> UInt32? {
        if d.isNaN {
            let b = d.bitPattern
            guard b & (1 << 29 - 1) == 0 else { return nil }
            return UInt32(b >> 63) << 31 | 0x7F80_0000 | UInt32(b >> 29 & 0x7F_FFFF)
        }
        let s = Float32(d)
        guard Double(s) == d else { return nil }
        return s.bitPattern
    }

    /// If `f` is exactly representable as a Float16, return its bits; else nil.
    private func shortestHalf(for f: Float32) -> UInt16? {
        if f.isNaN {
            let b = f.bitPattern
            guard b & (1 << 13 - 1) == 0 else { return nil }
            return UInt16(b >> 31) << 15 | 0x7C00 | UInt16(b >> 13 & 0x3FF)
        }
        let h = Float16(f)
        guard Double(h) == Double(f) else { return nil }
        return h.bitPattern
    }
}


/// Errors from encoding a `Value` to CBOR.
public struct CBOREncodingError: Error, Equatable, CustomStringConvertible {
    public enum Kind: Equatable, Sendable {
        /// The value nests deeper than the encoder's `maxDepth`.
        case depthLimitExceeded
        /// A simple value in 24...31, which has no well-formed encoding.
        case reservedSimpleValue(UInt8)
    }

    public let kind: Kind

    public init(kind: Kind) {
        self.kind = kind
    }

    public var description: String {
        "CBOR encoding error \(kind)"
    }
}
