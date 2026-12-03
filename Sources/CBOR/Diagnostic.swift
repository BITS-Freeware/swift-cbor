import Foundation

/// RFC 8949 section 8 diagnostic notation: a human-readable text form of a
/// `Value`.
///
/// The writer produces the canonical form (the same form the RFC's test
/// vectors use in their `diagnostic` field). The reader parses that form
/// back to a `Value`.
///
/// One documented exception: the writer always emits definite-length
/// containers, because the `Value` data model normalizes indefinite-length
/// items to definite length (RFC 8949 section 3 treats them as the same
/// data-model value). The reader still accepts the indefinite-length form
/// (the `_` marker), so a diagnostic such as `(_ h'0102', h'030405')`
/// parses to the same value as `[h'0102', h'030405']`.
public enum Diagnostic {
    // MARK: - Writer

    /// Render a `Value` in diagnostic notation.
    public static func write(_ value: Value) -> String {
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
            return "h'\(b.map { String(format: "%02x", $0) }.joined())'"
        case .text(let s):
            return "\"" + escapeText(s) + "\""
        case .array(let items):
            return "[" + items.map { write($0) }.joined(separator: ", ") + "]"
        case .map(let entries):
            return "{" + entries.map { write($0.key) + ": " + write($0.value) }
                .joined(separator: ", ") + "}"
        case .tag(let n, let content):
            return "\(n)(\(write(content)))"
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
        // Normalize -0.0 to 0.0: they are the same value (RFC 8949 §3.3.2),
        // and the canonical diagnostic form uses 0.0.
        if d == 0 { return "0.0" }
        return String(d)
    }

    // MARK: - Reader

    /// Parse a diagnostic string into a `Value`.
    ///
    /// - Throws: `DiagnosticError` on malformed input.
    public static func read(_ text: String) throws -> Value {
        var p = Parser(text: text)
        let v = try p.parseValue()
        p.skipWS()
        guard p.atEnd else { throw DiagnosticError.trailing(p.pos) }
        return v
    }

    // MARK: - Errors

    public enum DiagnosticError: Error, Equatable {
        case unexpectedEnd
        case badCharacter(Int)
        case badNumber(Int)
        case badHex(Int)
        case badEscape(Int)
        case expected(String, Int)
        case trailing(Int)
    }
}

/// File-scope alias so the private `Parser` (which lives outside the
/// `Diagnostic` enum) can name the error type without qualification.
typealias DiagnosticError = Diagnostic.DiagnosticError

// MARK: - Reader implementation

private struct Parser {
    let chars: [Character]
    var pos: Int

    init(text: String) {
        self.chars = Array(text)
        self.pos = 0
    }

    var atEnd: Bool { pos >= chars.count }

    mutating func skipWS() {
        while pos < chars.count {
            let c = chars[pos]
            if c == " " || c == "\t" || c == "\n" || c == "\r" {
                pos += 1
            } else {
                break
            }
        }
    }

    mutating func peek() -> Character? { atEnd ? nil : chars[pos] }

    /// Parse a value starting at the current position (after whitespace).
    mutating func parseValue() throws -> Value {
        skipWS()
        guard let c = peek() else { throw DiagnosticError.unexpectedEnd }
        switch c {
        case "[": return try parseArray()
        case "(": return try parseIndefinite()
        case "{": return try parseMap()
        case "h": return try parseBytes()
        case "\"": return try parseText()
        case "-": return try parseNegative()
        case "0"..."9": return try parseNumberOrTag()
        case "_":
            // Indefinite-length marker (RFC 8949 section 8). The `Value`
            // data model normalizes indefinite-length items to definite
            // length, so skip the marker and parse the item as definite.
            pos += 1
            return try parseValue()
        default:
            return try parseKeyword()
        }
    }

    mutating func parseArray() throws -> Value {
        try expect("[")
        var items: [Value] = []
        skipWS()
        if peek() == "]" {
            pos += 1
            return .array(items)
        }
        while true {
            items.append(try parseValue())
            skipWS()
            guard let c = peek() else { throw DiagnosticError.unexpectedEnd }
            if c == "," {
                pos += 1
                skipWS()
            } else if c == "]" {
                pos += 1
                return .array(items)
            } else {
                throw DiagnosticError.expected("] or ,", pos)
            }
        }
    }

    /// Parse an indefinite-length array: `(_ item, item, ...)`. RFC 8949
    /// section 8 writes indefinite-length arrays with a `(` ... `)` wrapper
    /// and a leading `_` marker. The `Value` data model normalizes
    /// indefinite-length items to definite length, so this returns a plain
    /// `.array`.
    mutating func parseIndefinite() throws -> Value {
        try expect("(")
        try expect("_")
        var items: [Value] = []
        skipWS()
        if peek() == ")" {
            pos += 1
            return .array(items)
        }
        while true {
            items.append(try parseValue())
            skipWS()
            guard let c = peek() else { throw DiagnosticError.unexpectedEnd }
            if c == "," {
                pos += 1
                skipWS()
            } else if c == ")" {
                pos += 1
                return .array(items)
            } else {
                throw DiagnosticError.expected(") or ,", pos)
            }
        }
    }

    mutating func parseMap() throws -> Value {
        try expect("{")
        var entries: [(key: Value, value: Value)] = []
        skipWS()
        if peek() == "}" {
            pos += 1
            return .map(entries)
        }
        while true {
            let key = try parseValue()
            skipWS()
            try expect(":")
            let value = try parseValue()
            entries.append((key: key, value: value))
            skipWS()
            guard let c = peek() else { throw DiagnosticError.unexpectedEnd }
            if c == "," {
                pos += 1
                skipWS()
            } else if c == "}" {
                pos += 1
                return .map(entries)
            } else {
                throw DiagnosticError.expected("} or ,", pos)
            }
        }
    }

    mutating func parseBytes() throws -> Value {
        // h'...'
        guard let h = peek(), h == "h" else { throw DiagnosticError.expected("h", pos) }
        pos += 1
        try expect("'")
        var hex = ""
        while let c = peek(), c != "'" {
            guard c.isHexDigit else { throw DiagnosticError.badHex(pos) }
            hex.append(c)
            pos += 1
        }
        guard let q = peek(), q == "'" else { throw DiagnosticError.unexpectedEnd }
        pos += 1
        if hex.count % 2 != 0 { throw DiagnosticError.badHex(pos) }
        var bytes: [UInt8] = []
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 1)
            guard j < hex.endIndex,
                  let hi = hex[i].hexValue,
                  let lo = hex[j].hexValue else {
                throw DiagnosticError.badHex(pos)
            }
            bytes.append(UInt8(hi << 4 | lo))
            i = hex.index(j, offsetBy: 1)
        }
        return .bytes(bytes)
    }

    mutating func parseText() throws -> Value {
        try expect("\"")
        var out = ""
        while true {
            guard let c = peek() else { throw DiagnosticError.unexpectedEnd }
            if c == "\"" {
                pos += 1
                return .text(out)
            }
            if c == "\\" {
                pos += 1
                guard let e = peek() else { throw DiagnosticError.unexpectedEnd }
                switch e {
                case "\"": out.append("\""); pos += 1
                case "\\": out.append("\\"); pos += 1
                case "/": out.append("/"); pos += 1
                case "n": out.append("\n"); pos += 1
                case "r": out.append("\r"); pos += 1
                case "t": out.append("\t"); pos += 1
                case "b": out.append("\u{08}"); pos += 1
                case "f": out.append("\u{0C}"); pos += 1
                case "u":
                    pos += 1
                    let code = try parseHex4()
                    guard let scalar = Unicode.Scalar(UInt32(code)) else {
                        throw DiagnosticError.badEscape(pos)
                    }
                    out.unicodeScalars.append(scalar)
                default:
                    throw DiagnosticError.badEscape(pos)
                }
            } else {
                out.append(c)
                pos += 1
            }
        }
    }

    /// Parse four hex digits after a `\u` escape; returns the code point.
    mutating func parseHex4() throws -> Int {
        var v = 0
        for _ in 0..<4 {
            guard let c = peek(), let d = c.hexValue else {
                throw DiagnosticError.badEscape(pos)
            }
            v = v * 16 + d
            pos += 1
        }
        return v
    }

    /// Parse a value starting with `-`: either `-Infinity`, a negative
    /// integer `-N` (N >= 1) stored as `negint(N - 1)`, or a negative float
    /// such as `-1.5e-2`.
    mutating func parseNegative() throws -> Value {
        try expect("-")
        if peek() == "I" {
            let start = pos
            while let c = peek(), c.isLetter { pos += 1 }
            let word = String(chars[start..<pos])
            guard word == "Infinity" else { throw DiagnosticError.badCharacter(start) }
            return .double(-.infinity)
        }
        guard let c = peek(), c.isNumber else { throw DiagnosticError.badNumber(pos) }
        let numStart = pos
        // Parse the magnitude as a string so the 2^64 edge case (which
        // overflows UInt64) is handled explicitly.
        var digits = ""
        while let c = peek(), c.isNumber { digits.append(c); pos += 1 }
        let (s, isFloat) = parseNumberTail(intPart: digits)
        if isFloat {
            guard let d = Double(s) else { throw DiagnosticError.badNumber(numStart) }
            return .double(-d)
        }
        // Integer magnitude. Value is -(N); negint stores N - 1.
        if let n = UInt64(digits) {
            guard n >= 1 else { throw DiagnosticError.badNumber(numStart) }
            return .negint(n - 1)
        }
        // Overflow: the only representable magnitude that overflows UInt64
        // is exactly 2^64, whose negint magnitude is UInt64.max.
        if digits == "18446744073709551616" {
            return .negint(UInt64.max)
        }
        throw DiagnosticError.badNumber(numStart)
    }

    /// Parse a value starting with a digit: a plain number, a float, or a
    /// tag `N(...)`. A run of digits immediately followed by `(` is a tag.
    mutating func parseNumberOrTag() throws -> Value {
        let start = pos
        let n = try parseUInt()
        if peek() == "(" {
            pos += 1
            let content = try parseValue()
            skipWS()
            try expect(")")
            return .tag(n, content)
        }
        let (s, isFloat) = parseNumberTail(intPart: String(n))
        if isFloat {
            guard let d = Double(s) else { throw DiagnosticError.badNumber(start) }
            return .double(d)
        }
        return .uint(n)
    }

    /// After the integer part of a number, consume an optional `.` fraction
    /// and an optional `e`/`E` exponent. Returns the full numeric string and
    /// whether a float suffix was present.
    mutating func parseNumberTail(intPart: String) -> (text: String, isFloat: Bool) {
        var s = intPart
        var isFloat = false
        if peek() == "." {
            isFloat = true
            pos += 1
            s.append(".")
            while let c = peek(), c.isNumber { s.append(c); pos += 1 }
        }
        if let e = peek(), e == "e" || e == "E" {
            isFloat = true
            s.append(e)
            pos += 1
            if let s2 = peek(), s2 == "-" || s2 == "+" { s.append(s2); pos += 1 }
            while let c = peek(), c.isNumber { s.append(c); pos += 1 }
        }
        return (s, isFloat)
    }

    /// Parse a run of decimal digits as a UInt64.
    mutating func parseUInt() throws -> UInt64 {
        let start = pos
        var s = ""
        while let c = peek(), c.isNumber {
            s.append(c); pos += 1
        }
        guard !s.isEmpty, let u = UInt64(s) else { throw DiagnosticError.badNumber(start) }
        return u
    }

    /// Parse a keyword or identifier-based form: `true`, `false`, `null`,
    /// `undefined`, `NaN`, `Infinity`, or `simple(N)`.
    mutating func parseKeyword() throws -> Value {
        let start = pos
        while let c = peek(), c.isLetter || c == "_" {
            pos += 1
        }
        let ident = String(chars[start..<pos])
        switch ident {
        case "true": return .trueValue
        case "false": return .falseValue
        case "null": return .null
        case "undefined": return .undefined
        case "NaN": return .double(.nan)
        case "Infinity": return .double(.infinity)
        case "simple":
            try expect("(")
            let numStart = pos
            let n = try parseUInt()
            skipWS()
            try expect(")")
            guard n <= 255 else { throw DiagnosticError.badNumber(numStart) }
            return .simple(UInt8(n))
        default:
            throw DiagnosticError.badCharacter(start)
        }
    }

    // MARK: - Small helpers

    mutating func expect(_ c: Character) throws {
        guard let p = peek(), p == c else {
            throw DiagnosticError.expected(String(c), pos)
        }
        pos += 1
    }
}

// MARK: - Character helpers

private extension Character {
    var isHexDigit: Bool {
        switch self {
        case "0"..."9", "a"..."f", "A"..."F": return true
        default: return false
        }
    }
    var hexValue: Int? {
        switch self {
        case "0"..."9": return Int(self.asciiValue! - 0x30)
        case "a"..."f": return Int(self.asciiValue! - 0x61) + 10
        case "A"..."F": return Int(self.asciiValue! - 0x41) + 10
        default: return nil
        }
    }
}
