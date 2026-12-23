// Numbers, tags, and byte strings in diagnostic notation.

extension DiagnosticParser {
    /// Parse a value starting with `-`: `-Infinity`, or a negative number.
    mutating func parseNegative() throws -> CBORValue {
        try expect("-")
        guard peek() == "I" else { return try parseNumber(isNegative: true) }
        let start = pos
        guard case .double(.infinity) = try parseKeyword() else { throw DiagnosticError.badCharacter(start) }
        return .double(-.infinity)
    }

    /// Parse a value starting with a digit: a number, or a tag `N(...)`.
    mutating func parseNumberOrTag() throws -> CBORValue {
        let start = pos
        while let c = peek(), c.isASCIIDigit { pos += 1 }
        skipEncodingIndicator()
        let isTag = peek() == "("
        pos = start
        guard isTag else { return try parseNumber(isNegative: false) }
        let number = try parseUInt()
        skipEncodingIndicator()
        try expect("(")
        let content = try parseValue()
        skipWS()
        try expect(")")
        return .tag(number, content)
    }

    /// Returns the number of digits skipped.
    private mutating func skipDigits() -> Int {
        let start = pos
        while let c = peek(), c.isASCIIDigit { pos += 1 }
        return pos - start
    }

    /// Parse a number as JSON writes it, without its sign. An integer that
    /// takes more than 64 bits is a bignum.
    private mutating func parseNumber(isNegative: Bool) throws -> CBORValue {
        let start = pos
        let whole = skipDigits()
        guard whole > 0, whole == 1 || chars[start] != "0" else { throw DiagnosticError.badNumber(start) }
        var isFloat = false
        if peek() == "." {
            isFloat = true
            pos += 1
            guard skipDigits() > 0 else { throw DiagnosticError.badNumber(start) }
        }
        if peek() == "e" || peek() == "E" {
            isFloat = true
            pos += 1
            if peek() == "-" || peek() == "+" { pos += 1 }
            guard skipDigits() > 0 else { throw DiagnosticError.badNumber(start) }
        }
        let text = String(String.UnicodeScalarView(chars[start..<pos]))
        if isFloat {
            guard let number = Double(text), number.isFinite else { throw DiagnosticError.badNumber(start) }
            return .double(isNegative ? -number : number)
        }
        if let number = UInt64(text) {
            guard isNegative else { return .uint(number) }
            // An integer has no negative zero.
            guard number > 0 else { throw DiagnosticError.badNumber(start) }
            return .negint(number - 1)
        }
        // The time this takes grows with the square of the digits.
        guard whole <= 10_000 else { throw DiagnosticError.badNumber(start) }
        let magnitude = Magnitude.bytes(ofDigits: Array(text.utf8))
        guard isNegative else { return CBORTags.bignumPositive(magnitude) }
        let argument = Array(Magnitude.adding(-1, to: magnitude).drop { $0 == 0 })
        // -2^64 is the last integer that takes no bignum.
        return argument.count <= 8 ? .negint(UInt64.max) : CBORTags.bignumNegative(argument)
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

    /// A byte string: `h'...'`, `b64'...'` (either alphabet), `b32'...'`,
    /// `h32'...'`, or `''`, which is only used for an empty one.
    mutating func parseBytes() throws -> CBORValue {
        let start = pos
        while let c = peek(), c.isASCIILetter || c.isASCIIDigit { pos += 1 }
        let prefix = String(String.UnicodeScalarView(chars[start..<pos]))
        try expect("'")
        let alphabets: [String: (bits: Int, digits: String)] = [
            "": (8, ""),
            "h": (4, "0123456789abcdef"),
            "b32": (5, "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"),
            "h32": (5, "0123456789ABCDEFGHIJKLMNOPQRSTUV"),
            "b64": (6, "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"),
        ]
        guard let (bits, digits) = alphabets[prefix] else { throw DiagnosticError.badCharacter(start) }
        var values: [Unicode.Scalar: Int] = [:]
        for (value, digit) in digits.unicodeScalars.enumerated() { values[digit] = value }
        if bits == 4 { for (value, digit) in "ABCDEF".unicodeScalars.enumerated() { values[digit] = 10 + value } }
        if bits == 6 { (values["-"], values["_"]) = (62, 63) }

        var bytes: [UInt8] = []
        var (pending, pendingBits, count) = (0, 0, 0)
        while let c = peek(), c != "'" {
            guard let value = values[c] else { throw DiagnosticError.badHex(pos) }
            pos += 1
            count += 1
            pending = pending << bits | value
            pendingBits += bits
            if pendingBits >= 8 {
                pendingBits -= 8
                bytes.append(UInt8(pending >> pendingBits))
                pending &= 1 << pendingBits - 1
            }
        }
        try expectEnd("'")
        // What is left over is less than one digit, and zero.
        guard pendingBits < bits, pending == 0 else { throw DiagnosticError.badHex(pos) }
        return .bytes(bytes)
    }

    private mutating func expectEnd(_ c: Unicode.Scalar) throws {
        guard peek() == c else { throw DiagnosticError.unexpectedEnd }
        pos += 1
    }
}
