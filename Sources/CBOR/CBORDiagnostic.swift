import Foundation

/// RFC 8949 section 8 diagnostic notation: a human-readable text form of a
/// `CBORValue`.
///
/// The writer produces the canonical form (the same form the RFC's test
/// vectors use in their `diagnostic` field). The reader parses that form
/// back to a `CBORValue`.
///
/// One documented exception: the writer always emits definite-length
/// containers, because the `CBORValue` data model normalizes indefinite-length
/// items to definite length (RFC 8949 section 3 treats them as the same
/// data-model value). The reader still accepts the indefinite-length form
/// (the `_` marker), so a diagnostic such as `(_ h'0102', h'030405')`
/// parses to the same value as `h'0102030405'`. For the same reason it skips
/// encoding indicators such as `_1` (section 8.1).
///
/// The writer shows a bignum as the tagged byte string it is,
/// `2(h'010000000000000000')`. The reader also takes the plain number.
public enum CBORDiagnostic {
    // MARK: - Writer

    /// Render a `CBORValue` in diagnostic notation.
    ///
    /// Nesting deeper than `maxDepth` (default 256) is rendered as `...`
    /// so that a hostile, deeply nested value cannot overflow the stack.
    /// Use `writeChecked(_:maxDepth:)` to get an error instead.
    public static func write(_ value: CBORValue, maxDepth: Int = 256) -> String {
        write(value, depth: 0, maxDepth: maxDepth, truncate: true) ?? "..."
    }

    /// Render a `CBORValue` in diagnostic notation, throwing
    /// `DiagnosticError.depthLimitExceeded` if it nests deeper than `maxDepth`.
    public static func writeChecked(_ value: CBORValue, maxDepth: Int = 256) throws -> String {
        guard let s = write(value, depth: 0, maxDepth: maxDepth, truncate: false) else {
            throw DiagnosticError.depthLimitExceeded(maxDepth)
        }
        return s
    }

    /// Returns nil when the depth limit is hit and `truncate` is false.
    private static func write(_ value: CBORValue, depth: Int, maxDepth: Int, truncate: Bool) -> String? {
        func child(_ v: CBORValue) -> String? {
            if depth + 1 > maxDepth { return truncate ? "..." : nil }
            return write(v, depth: depth + 1, maxDepth: maxDepth, truncate: truncate)
        }
        switch value {
        case .uint(let u):
            return String(u)
        case .negint(let n):
            // The mathematical value is -(n + 1). n + 1 overflows when
            // n == UInt64.max (value -2^64), so handle that explicitly.
            if n == UInt64.max {
                return "-18446744073709551616"
            }
            return "-\(n + 1)"
        case .bytes(let b):
            var text = Array("h'".utf8)
            text.reserveCapacity(b.count * 2 + 3)
            let digits = Array("0123456789abcdef".utf8)
            for byte in b {
                text.append(digits[Int(byte >> 4)])
                text.append(digits[Int(byte & 0xF)])
            }
            text.append(UInt8(ascii: "'"))
            return String(decoding: text, as: UTF8.self)
        case .text(let s):
            return "\"" + escapeText(s) + "\""
        case .array(let items):
            var parts: [String] = []
            for item in items {
                guard let p = child(item) else { return nil }
                parts.append(p)
            }
            return "[" + parts.joined(separator: ", ") + "]"
        case .map(let entries):
            var parts: [String] = []
            for e in entries {
                guard let k = child(e.key), let v = child(e.value) else { return nil }
                parts.append(k + ": " + v)
            }
            return "{" + parts.joined(separator: ", ") + "}"
        case .tag(let n, let content):
            guard let c = child(content) else { return nil }
            return "\(n)(\(c))"
        case .simple(let s):
            return "simple(\(s))"
        case .falseValue:
            return "false"
        case .trueValue:
            return "true"
        case .null:
            return "null"
        case .undefined:
            return "undefined"
        case .half(let h):
            return formatFloat(Double(h))
        case .single(let f):
            return formatFloat(Double(f))
        case .double(let d):
            return formatFloat(d)
        }
    }

    /// Escape a text string for use inside double quotes, following the
    /// JSON-style rules the RFC's diagnostic examples use.
    private static func escapeText(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            case "\u{08}": out += "\\b"
            case "\u{0C}": out += "\\f"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out
    }

    /// Format a finite or special Double in the RFC's float spellings.
    /// `String(Double)` yields the shortest decimal that round-trips to the
    /// same value, which is what the diagnostic examples use.
    private static func formatFloat(_ d: Double) -> String {
        if d.isNaN { return "NaN" }
        if d == .infinity { return "Infinity" }
        if d == -.infinity { return "-Infinity" }
        return String(d)
    }

    // MARK: - Reader

    /// Parse a diagnostic string into a `CBORValue`.
    ///
    /// - Throws: `DiagnosticError` on malformed input.
    ///
    /// Nesting deeper than `maxDepth` (default 256) throws
    /// `DiagnosticError.depthLimitExceeded`.
    public static func read(_ text: String, maxDepth: Int = 256) throws -> CBORValue {
        var p = DiagnosticParser(text: text, maxDepth: maxDepth)
        let v = try p.parseValue()
        p.skipWS()
        guard p.atEnd else { throw DiagnosticError.trailing(p.pos) }
        return v
    }

    // MARK: - Errors

    public enum DiagnosticError: Error, Equatable, Sendable {
        case unexpectedEnd
        case badCharacter(Int)
        case badNumber(Int)
        case badHex(Int)
        case badEscape(Int)
        case expected(String, Int)
        case trailing(Int)
        /// The text nests deeper than the allowed maximum depth.
        case depthLimitExceeded(Int)
    }
}

/// File-scope alias so the private `Parser` (which lives outside the
/// `CBORDiagnostic` enum) can name the error type without qualification.
typealias DiagnosticError = CBORDiagnostic.DiagnosticError

