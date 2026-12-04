import Foundation

// MARK: - Reader implementation

/// Works on Unicode scalars, not `Character`s: a combining mark after a quote
/// or a hex digit would otherwise merge with it into one grapheme and hide it.
struct DiagnosticParser {
    let chars: [Unicode.Scalar]
    var pos: Int
    let maxDepth: Int
    var depth = 0

    init(text: String, maxDepth: Int) {
        self.chars = Array(text.unicodeScalars)
        self.pos = 0
        self.maxDepth = maxDepth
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

    mutating func peek() -> Unicode.Scalar? { atEnd ? nil : chars[pos] }

    /// Parse a value starting at the current position (after whitespace).
    mutating func parseValue() throws -> Value {
        depth += 1
        defer { depth -= 1 }
        guard depth <= maxDepth else { throw DiagnosticError.depthLimitExceeded(maxDepth) }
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
        default:
            return try parseKeyword()
        }
    }

    mutating func parseArray() throws -> Value {
        try expect("[")
        var items: [Value] = []
        skipIndefiniteMarker()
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

    /// After `[` or `{`, skip an optional `_` marking an indefinite-length
    /// array or map (RFC 8949 section 8.1). The `Value` data model does not
    /// record the length form, so the result is the same as without it.
    mutating func skipIndefiniteMarker() {
        skipWS()
        if peek() == "_" {
            pos += 1
            skipWS()
        }
    }

    /// Parse an indefinite-length string: `(_ chunk, chunk, ...)`. RFC 8949
    /// section 8.1 writes an indefinite-length byte or text string as its
    /// chunks inside `(_` ... `)`. The chunks must all be byte strings or all
    /// text strings, and the value is their concatenation (`(_ )` with no
    /// chunks is read as an empty byte string).
    mutating func parseIndefinite() throws -> Value {
        try expect("(")
        try expect("_")
        var bytes: [UInt8] = []
        var text = ""
        var isText: Bool?
        skipWS()
        if peek() == ")" {
            pos += 1
            return .bytes(bytes)
        }
        while true {
            let chunkStart = pos
            // A chunk is a definite-length string, never a nested `(_`.
            guard peek() != "(" else { throw DiagnosticError.expected("string chunk", chunkStart) }
            switch try parseValue() {
            case .bytes(let b) where isText != true:
                isText = false
                bytes.append(contentsOf: b)
            case .text(let s) where isText != false:
                isText = true
                text += s
            default:
                throw DiagnosticError.expected("string chunk", chunkStart)
            }
            skipWS()
            guard let c = peek() else { throw DiagnosticError.unexpectedEnd }
            if c == "," {
                pos += 1
                skipWS()
            } else if c == ")" {
                pos += 1
                return isText == true ? .text(text) : .bytes(bytes)
            } else {
                throw DiagnosticError.expected(") or ,", pos)
            }
        }
    }

    mutating func parseMap() throws -> Value {
        try expect("{")
        var entries: [(key: Value, value: Value)] = []
        skipIndefiniteMarker()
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
        var nibbles: [Int] = []
        while let c = peek(), c != "'" {
            guard let d = c.hexValue else { throw DiagnosticError.badHex(pos) }
            nibbles.append(d)
            pos += 1
        }
        guard let q = peek(), q == "'" else { throw DiagnosticError.unexpectedEnd }
        pos += 1
        if nibbles.count % 2 != 0 { throw DiagnosticError.badHex(pos) }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(nibbles.count / 2)
        for i in stride(from: 0, to: nibbles.count, by: 2) {
            bytes.append(UInt8(nibbles[i] << 4 | nibbles[i + 1]))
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
                    out.unicodeScalars.append(try parseUnicodeEscape())
                default:
                    throw DiagnosticError.badEscape(pos)
                }
            } else {
                out.unicodeScalars.append(c)
                pos += 1
            }
        }
    }

    /// After `\u`, read one code point: four hex digits, or a JSON-style
    /// surrogate pair such as `\uD83D\uDE00`. A lone surrogate is an error.
    mutating func parseUnicodeEscape() throws -> Unicode.Scalar {
        let code = try parseHex4()
        if (0xD800...0xDBFF).contains(code), pos + 1 < chars.count,
           chars[pos] == "\\", chars[pos + 1] == "u" {
            let save = pos
            pos += 2
            let low = try parseHex4()
            if (0xDC00...0xDFFF).contains(low),
               let scalar = Unicode.Scalar(UInt32(0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00))) {
                return scalar
            }
            pos = save
        }
        guard let scalar = Unicode.Scalar(UInt32(code)) else {
            throw DiagnosticError.badEscape(pos)
        }
        return scalar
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
            while let c = peek(), c.isASCIILetter { pos += 1 }
            let word = String(String.UnicodeScalarView(chars[start..<pos]))
            guard word == "Infinity" else { throw DiagnosticError.badCharacter(start) }
            return .double(-.infinity)
        }
        guard let c = peek(), c.isASCIIDigit else { throw DiagnosticError.badNumber(pos) }
        let numStart = pos
        // Parse the magnitude as a string so the 2^64 edge case (which
        // overflows UInt64) is handled explicitly.
        var digits = ""
        while let c = peek(), c.isASCIIDigit { digits.unicodeScalars.append(c); pos += 1 }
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
            while let c = peek(), c.isASCIIDigit { s.unicodeScalars.append(c); pos += 1 }
        }
        if let e = peek(), e == "e" || e == "E" {
            isFloat = true
            s.unicodeScalars.append(e)
            pos += 1
            if let s2 = peek(), s2 == "-" || s2 == "+" { s.unicodeScalars.append(s2); pos += 1 }
            while let c = peek(), c.isASCIIDigit { s.unicodeScalars.append(c); pos += 1 }
        }
        return (s, isFloat)
    }

    /// Parse a run of decimal digits as a UInt64.
    mutating func parseUInt() throws -> UInt64 {
        let start = pos
        var s = ""
        while let c = peek(), c.isASCIIDigit {
            s.unicodeScalars.append(c); pos += 1
        }
        guard !s.isEmpty, let u = UInt64(s) else { throw DiagnosticError.badNumber(start) }
        return u
    }

    /// Parse a keyword or identifier-based form: `true`, `false`, `null`,
    /// `undefined`, `NaN`, `Infinity`, or `simple(N)`.
    mutating func parseKeyword() throws -> Value {
        let start = pos
        while let c = peek(), c.isASCIILetter || c == "_" {
            pos += 1
        }
        let ident = String(String.UnicodeScalarView(chars[start..<pos]))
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

    mutating func expect(_ c: Unicode.Scalar) throws {
        guard let p = peek(), p == c else {
            throw DiagnosticError.expected(String(c), pos)
        }
        pos += 1
    }
}

// MARK: - Scalar helpers

private extension Unicode.Scalar {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
    var isASCIILetter: Bool { ("a"..."z").contains(self) || ("A"..."Z").contains(self) }
    var hexValue: Int? {
        switch value {
        case 0x30...0x39: return Int(value - 0x30)
        case 0x61...0x66: return Int(value - 0x61) + 10
        case 0x41...0x46: return Int(value - 0x41) + 10
        default: return nil
        }
    }
}
