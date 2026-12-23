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
    mutating func parseValue() throws -> CBORValue {
        depth += 1
        defer { depth -= 1 }
        guard depth <= maxDepth else { throw DiagnosticError.depthLimitExceeded(maxDepth) }
        skipWS()
        let value = try parseItem()
        skipEncodingIndicator()
        return value
    }

    /// Skip an underscore and the letters, digits, and underscores after it,
    /// which say how an item was encoded (RFC 8949 section 8.1).
    mutating func skipEncodingIndicator() {
        guard peek() == "_" else { return }
        while let c = peek(), c == "_" || c.isASCIIDigit || c.isASCIILetter { pos += 1 }
    }

    private mutating func parseItem() throws -> CBORValue {
        guard let c = peek() else { throw DiagnosticError.unexpectedEnd }
        switch c {
        case "[": return try parseArray()
        case "(": return try parseIndefinite()
        case "{": return try parseMap()
        case "h", "b", "'": return try parseBytes()
        case "\"": return try parseText()
        case "-": return try parseNegative()
        case "0"..."9": return try parseNumberOrTag()
        default:
            return try parseKeyword()
        }
    }

    mutating func parseArray() throws -> CBORValue {
        try expect("[")
        var items: [CBORValue] = []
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

    /// After `[` or `{`, skip an optional `_` for an indefinite-length
    /// array or map, or another indicator (RFC 8949 section 8.1). The `CBORValue` data model does not
    /// record the length form, so the result is the same as without it.
    mutating func skipIndefiniteMarker() {
        skipWS()
        skipEncodingIndicator()
        skipWS()
    }

    /// Parse an indefinite-length string: `(_ chunk, chunk, ...)`. RFC 8949
    /// section 8.1 writes an indefinite-length byte or text string as its
    /// chunks inside `(_` ... `)`. The chunks must all be byte strings or all
    /// text strings, and the value is their concatenation (`(_ )` with no
    /// chunks is read as an empty byte string).
    mutating func parseIndefinite() throws -> CBORValue {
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

    mutating func parseMap() throws -> CBORValue {
        try expect("{")
        var entries: [(key: CBORValue, value: CBORValue)] = []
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

    mutating func parseText() throws -> CBORValue {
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

    /// Parse a keyword or identifier-based form: `true`, `false`, `null`,
    /// `undefined`, `NaN`, `Infinity`, or `simple(N)`.
    mutating func parseKeyword() throws -> CBORValue {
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

extension Unicode.Scalar {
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
