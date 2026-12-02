import Foundation
@testable import CBOR

/// A JSON value parsed with exact integer handling.
///
/// `JSONSerialization` rounds integers past 2^63 to `Double`, which loses
/// the CBOR test vectors' 64-bit values. This parser keeps integer literals
/// exact.
enum JSONValue {
    case int(Int)
    case uint(UInt64)
    case negint(UInt64)   // -(magnitude), magnitude > Int64.max
    case bigInt(String)   // integer literal that overflows Int and UInt64
    case double(Double)
    case string(String)
    case array([JSONValue])
    case map([(key: JSONValue, value: JSONValue)])
    case bool(Bool)
    case null

    /// The CBOR value this JSON value denotes, or nil if it cannot be
    /// represented in the CBOR data model.
    var cborValue: CBOR.Value? {
        switch self {
        case .int(let i) where i >= 0:
            return .uint(UInt64(i))
        case .int(let i):
            return .negint(UInt64(-i) - 1)
        case .uint(let u):
            return .uint(u)
        case .negint(let n):
            return .negint(n)
        case .bigInt(let s):
            // -2^64 is the only out-of-Int-range value that still fits the
            // CBOR model: negint(2^64 - 1) = -(2^64). Everything else
            // (e.g. 2^64, -(2^64 + 1)) needs a bignum tag the JSON oracle
            // does not provide, so it is not constructable here.
            if s == "-18446744073709551616" { return .negint(UInt64.max) }
            return nil
        case .double(let d):
            return .double(d)
        case .string(let s):
            return .text(s)
        case .array(let a):
            var out: [CBOR.Value] = []
            for v in a {
                guard let c = v.cborValue else { return nil }
                out.append(c)
            }
            return .array(out)
        case .map(let m):
            var out: [(key: CBOR.Value, value: CBOR.Value)] = []
            for e in m {
                guard let k = e.key.cborValue, let v = e.value.cborValue else { return nil }
                out.append((key: k, value: v))
            }
            return .map(out)
        case .bool(let b):
            return b ? .trueValue : .falseValue
        case .null:
            return .null
        }
    }
}

extension JSONValue: Equatable {
    static func == (lhs: JSONValue, rhs: JSONValue) -> Bool {
        switch (lhs, rhs) {
        case (.int(let a), .int(let b)): return a == b
        case (.uint(let a), .uint(let b)): return a == b
        case (.negint(let a), .negint(let b)): return a == b
        case (.bigInt(let a), .bigInt(let b)): return a == b
        case (.double(let a), .double(let b)): return a == b
        case (.string(let a), .string(let b)): return a == b
        case (.array(let a), .array(let b)): return a == b
        case (.map(let a), .map(let b)):
            guard a.count == b.count else { return false }
            for (x, y) in zip(a, b) where x.key != y.key || x.value != y.value { return false }
            return true
        case (.bool(let a), .bool(let b)): return a == b
        case (.null, .null): return true
        default: return false
        }
    }
}

/// A minimal exact JSON parser for the subset used by the test vectors:
/// objects, arrays, strings, numbers, booleans and null.
final class ExactJSONParser {
    private let bytes: [UInt8]
    private var i = 0

    init(_ text: String) {
        self.bytes = Array(text.utf8)
    }

    static func parse(_ text: String) throws -> JSONValue {
        var p = ExactJSONParser(text)
        p.skipWS()
        let v = try p.parseValue()
        p.skipWS()
        guard p.i == p.bytes.count else { throw ParseError.trailing }
        return v
    }

    enum ParseError: Error {
        case trailing
        case unexpected
        case badString
        case badNumber
    }

    private func skipWS() {
        while i < bytes.count, [UInt8(0x20), 0x09, 0x0a, 0x0d].contains(bytes[i]) { i += 1 }
    }

    private func parseValue() throws -> JSONValue {
        guard i < bytes.count else { throw ParseError.unexpected }
        switch bytes[i] {
        case UInt8(ascii: "{"): return try parseObject()
        case UInt8(ascii: "["): return try parseArray()
        case UInt8(ascii: "\""): return .string(try parseString())
        case UInt8(ascii: "t"): return try parseLit("true", .bool(true))
        case UInt8(ascii: "f"): return try parseLit("false", .bool(false))
        case UInt8(ascii: "n"): return try parseLit("null", .null)
        default: return try parseNumber()
        }
    }

    private func parseLit(_ lit: String, _ v: JSONValue) throws -> JSONValue {
        for c in lit.utf8 {
            guard i < bytes.count, bytes[i] == c else { throw ParseError.unexpected }
            i += 1
        }
        return v
    }

    private func parseObject() throws -> JSONValue {
        i += 1 // {
        var out: [(key: JSONValue, value: JSONValue)] = []
        skipWS()
        if i < bytes.count, bytes[i] == UInt8(ascii: "}") { i += 1; return .map(out) }
        while true {
            skipWS()
            guard i < bytes.count, bytes[i] == UInt8(ascii: "\"") else { throw ParseError.unexpected }
            let key = try parseString()
            skipWS()
            guard i < bytes.count, bytes[i] == UInt8(ascii: ":") else { throw ParseError.unexpected }
            i += 1
            skipWS()
            let v = try parseValue()
            out.append((key: .string(key), value: v))
            skipWS()
            if i < bytes.count, bytes[i] == UInt8(ascii: ",") { i += 1; continue }
            if i < bytes.count, bytes[i] == UInt8(ascii: "}") { i += 1; break }
            throw ParseError.unexpected
        }
        return .map(out)
    }

    private func parseArray() throws -> JSONValue {
        i += 1 // [
        var out: [JSONValue] = []
        skipWS()
        if i < bytes.count, bytes[i] == UInt8(ascii: "]") { i += 1; return .array(out) }
        while true {
            skipWS()
            out.append(try parseValue())
            skipWS()
            if i < bytes.count, bytes[i] == UInt8(ascii: ",") { i += 1; continue }
            if i < bytes.count, bytes[i] == UInt8(ascii: "]") { i += 1; break }
            throw ParseError.unexpected
        }
        return .array(out)
    }

    private func parseString() throws -> String {
        i += 1 // opening quote
        var out = ""
        while true {
            guard i < bytes.count else { throw ParseError.badString }
            let c = bytes[i]
            if c == UInt8(ascii: "\"") { i += 1; return out }
            if c == UInt8(ascii: "\\") {
                i += 1
                guard i < bytes.count else { throw ParseError.badString }
                switch bytes[i] {
                case UInt8(ascii: "\""): out.append("\"")
                case UInt8(ascii: "\\"): out.append("\\")
                case UInt8(ascii: "/"): out.append("/")
                case UInt8(ascii: "b"): out.append("\u{08}")
                case UInt8(ascii: "f"): out.append("\u{0C}")
                case UInt8(ascii: "n"): out.append("\n")
                case UInt8(ascii: "r"): out.append("\r")
                case UInt8(ascii: "t"): out.append("\t")
                case UInt8(ascii: "u"):
                    i += 1
                    guard i + 4 <= bytes.count else { throw ParseError.badString }
                    let hex = String(bytes: Array(bytes[i..<i+4]), encoding: .ascii)!
                    guard let code = UInt32(hex, radix: 16) else { throw ParseError.badString }
                    i += 4
                    out.unicodeScalars.append(UnicodeScalar(code)!)
                default: throw ParseError.badString
                }
                i += 1
            } else {
                // Copy a UTF-8 sequence as-is.
                var seq: [UInt8] = [c]
                i += 1
                if c >= 0xC0 {
                    let extra = c >= 0xF0 ? 3 : (c >= 0xE0 ? 2 : 1)
                    for _ in 0..<extra {
                        guard i < bytes.count, (bytes[i] & 0xC0) == 0x80 else { throw ParseError.badString }
                        seq.append(bytes[i])
                        i += 1
                    }
                }
                guard let s = String(bytes: seq, encoding: .utf8) else { throw ParseError.badString }
                out += s
            }
        }
    }

    private func parseNumber() throws -> JSONValue {
        let start = i
        if i < bytes.count, bytes[i] == UInt8(ascii: "-") { i += 1 }
        while i < bytes.count, (bytes[i] >= 0x30 && bytes[i] <= 0x39) { i += 1 }
        var isFloat = false
        if i < bytes.count, bytes[i] == UInt8(ascii: ".") { isFloat = true; i += 1
            while i < bytes.count, (bytes[i] >= 0x30 && bytes[i] <= 0x39) { i += 1 } }
        if i < bytes.count, bytes[i] == UInt8(ascii: "e") || bytes[i] == UInt8(ascii: "E") {
            isFloat = true; i += 1
            if i < bytes.count, bytes[i] == UInt8(ascii: "-") || bytes[i] == UInt8(ascii: "+") { i += 1 }
            while i < bytes.count, (bytes[i] >= 0x30 && bytes[i] <= 0x39) { i += 1 }
        }
        let raw = String(bytes: Array(bytes[start..<i]), encoding: .ascii)!
        if isFloat {
            guard let d = Double(raw) else { throw ParseError.badNumber }
            return .double(d)
        }
        if raw.hasPrefix("-") {
            if let n = Int(raw) { return .int(n) }
            // Out of Int range (magnitude > 2^63). The encoded magnitude is
            // n = m - 1 where m = -value. It fits UInt64 for m <= 2^64,
            // i.e. value >= -2^64.
            let magStr = String(raw.dropFirst())
            if magStr == "18446744073709551616" {
                return .negint(UInt64.max)   // -2^64
            }
            if let m = UInt64(magStr) {
                return .negint(m - 1)
            }
            return .bigInt(raw)
        }
        if let u = UInt64(raw) { return .uint(u) }
        if let n = Int(raw) { return .int(n) }
        return .bigInt(raw)
    }
}
