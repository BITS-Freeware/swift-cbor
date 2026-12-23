import Foundation

/// Errors from decoding CBOR. Every case carries the byte offset where the
/// problem was found.
public struct CBORDecodingError: Error, Sendable, CustomStringConvertible {
    public enum Kind: Equatable, Sendable {
        case truncated
        case reservedAdditionalInfo
        case breakOutsideIndefinite
        case invalidUTF8
        case lengthPastEnd
        case depthLimitExceeded
        case sizeLimitExceeded
        /// Two keys of a map are equal, and the limits do not allow that.
        case duplicateKey
        /// Bytes follow the item where only one item is expected.
        case trailingBytes
    }

    public let kind: Kind
    public let offset: Int

    public var description: String {
        "CBOR decoding error \(kind) at byte offset \(offset)"
    }
}

/// Decodes CBOR from bytes.
///
/// The decoder never trusts a declared length: every length is checked
/// against the bytes that remain before anything is allocated. Nesting
/// depth and total size are bounded by `limits`.
public struct CBORValueDecoder: Sendable {
    /// Limits on the decoded data.
    public struct Limits: Sendable {
        /// Maximum nesting depth of arrays, maps, and tags.
        public var maxDepth: Int
        /// Maximum total size in bytes of the input.
        public var maxInputBytes: Int

        /// Whether a map with two equal keys is refused, with an error of the
        /// kind `duplicateKey`. Such a map is well-formed but not valid (RFC
        /// 8949 section 5.6), and which entry counts is up to each reader.
        public var rejectsDuplicateKeys: Bool

        public init(maxDepth: Int = 100, maxInputBytes: Int = 1 << 30, rejectsDuplicateKeys: Bool = false) {
            self.maxDepth = maxDepth
            self.maxInputBytes = maxInputBytes
            self.rejectsDuplicateKeys = rejectsDuplicateKeys
        }
    }

    public var limits: Limits

    public init(limits: Limits = Limits()) {
        self.limits = limits
    }

    /// Decode a single CBOR item from `bytes`.
    ///
    /// - Returns: the decoded value and the offset just past the item.
    /// - Throws: `CBORDecodingError` with the failing byte offset.
    public func decode(_ bytes: [UInt8]) throws -> (value: CBORValue, end: Int) {
        guard bytes.count <= limits.maxInputBytes else {
            throw CBORDecodingError(kind: .sizeLimitExceeded, offset: 0)
        }
        var pos = 0
        let value = try decodeItem(&pos, bytes, depth: 0)
        return (value, pos)
    }

    /// Decode a single CBOR item that is all of `bytes`.
    func decodeOnly(_ bytes: [UInt8]) throws -> CBORValue {
        let (value, end) = try decode(bytes)
        guard end == bytes.count else { throw CBORDecodingError(kind: .trailingBytes, offset: end) }
        return value
    }

    /// Decode a single CBOR item from `data`.
    public func decode(_ data: Data) throws -> (value: CBORValue, end: Int) {
        try decode(Array(data))
    }

    // MARK: - Core decode

    /// Decode one CBOR item starting at `pos` in `bytes`.
    ///
    /// This is the same routine the bulk `decode` uses, exposed so a
    /// streaming decoder can decode item by item from a buffer that is
    /// refilled as more data arrives. On success `pos` is advanced just past
    /// the item. If the item is not yet complete (the buffer ends mid-item)
    /// it throws `CBORDecodingError(kind: .truncated)`.
    public func decodeItem(_ pos: inout Int, _ bytes: [UInt8], depth: Int) throws -> CBORValue {
        guard pos < bytes.count else {
            throw CBORDecodingError(kind: .truncated, offset: pos)
        }
        let initial = bytes[pos]
        let major = initial >> 5
        let ai = initial & 0x1F
        pos += 1 // consume the header byte

        switch major {
        case 0:
            return .uint(try readUIntPayload(&pos, bytes, ai))
        case 1:
            return .negint(try readUIntPayload(&pos, bytes, ai))
        case 2:
            return try readByteString(&pos, bytes, ai)
        case 3:
            return try readTextString(&pos, bytes, ai)
        case 4:
            return try readArray(&pos, bytes, ai, depth: depth)
        case 5:
            return try readMap(&pos, bytes, ai, depth: depth)
        case 6:
            // A tag: read the tag number, then decode the tagged item.
            let tag = try readUIntPayload(&pos, bytes, ai)
            // A tag nests its content one level deeper, like an array does,
            // so a long run of tag headers cannot exhaust the stack.
            guard depth + 1 <= limits.maxDepth else {
                throw CBORDecodingError(kind: .depthLimitExceeded, offset: pos)
            }
            let content = try decodeItem(&pos, bytes, depth: depth + 1)
            return .tag(tag, content)
        case 7:
            return try readSimple(&pos, bytes, ai)
        default:
            throw CBORDecodingError(kind: .truncated, offset: pos)
        }
    }

    // MARK: - Unsigned integer payload

    /// Read the unsigned integer payload that follows a major-type 0/1/6
    /// header. `pos` points at the first payload byte (or at the next item
    /// when `ai < 24` and there is no payload).
    private func readUIntPayload(_ pos: inout Int, _ bytes: [UInt8], _ ai: UInt8) throws -> UInt64 {
        if ai < 24 {
            return UInt64(ai)
        }
        let n = ai - 24
        let count: Int
        switch n {
        case 0: count = 1
        case 1: count = 2
        case 2: count = 4
        case 3: count = 8
        default:
            throw CBORDecodingError(kind: .reservedAdditionalInfo, offset: pos)
        }
        guard pos + count <= bytes.count else {
            throw CBORDecodingError(kind: .truncated, offset: pos)
        }
        var result: UInt64 = 0
        for i in 0..<count {
            result = (result << 8) | UInt64(bytes[pos + i])
        }
        pos += count
        return result
    }

    /// Read a length or count payload and convert it to `Int`. A value that
    /// cannot be represented as `Int` (for example `UInt64.max`) is reported
    /// as `lengthPastEnd`: it can never fit in the remaining input.
    private func readLength(_ pos: inout Int, _ bytes: [UInt8], _ ai: UInt8) throws -> Int {
        let raw = try readUIntPayload(&pos, bytes, ai)
        guard let length = Int(exactly: raw) else {
            throw CBORDecodingError(kind: .lengthPastEnd, offset: pos)
        }
        return length
    }

    // MARK: - Byte string

    private func readByteString(_ pos: inout Int, _ bytes: [UInt8], _ ai: UInt8) throws -> CBORValue {
        if ai == 31 {
            var parts: [UInt8] = []
            while true {
                guard pos < bytes.count else {
                    throw CBORDecodingError(kind: .truncated, offset: pos)
                }
                let b = bytes[pos]
                if b == 0xFF {
                    pos += 1
                    break
                }
                // Each chunk must be a definite-length byte string (major
                // type 2). A chunk of any other major type, or an
                // indefinite-length chunk, is a syntax error.
                guard b >> 5 == 2, b & 0x1F != 31 else {
                    throw CBORDecodingError(kind: .reservedAdditionalInfo, offset: pos)
                }
                pos += 1 // consume the chunk header byte
                let chunk = try readDefiniteByteString(&pos, bytes, b & 0x1F)
                parts.append(contentsOf: chunk)
            }
            return .bytes(parts)
        }
        let chunk = try readDefiniteByteString(&pos, bytes, ai)
        return .bytes(chunk)
    }

    private func readDefiniteByteString(_ pos: inout Int, _ bytes: [UInt8], _ ai: UInt8) throws -> [UInt8] {
        let length = try readLength(&pos, bytes, ai)
        guard length <= bytes.count - pos else {
            throw CBORDecodingError(kind: .lengthPastEnd, offset: pos)
        }
        let chunk = Array(bytes[pos..<pos + length])
        pos += length
        return chunk
    }

    // MARK: - Text string

    private func readTextString(_ pos: inout Int, _ bytes: [UInt8], _ ai: UInt8) throws -> CBORValue {
        if ai == 31 {
            var parts: [UInt8] = []
            while true {
                guard pos < bytes.count else {
                    throw CBORDecodingError(kind: .truncated, offset: pos)
                }
                let b = bytes[pos]
                if b == 0xFF {
                    pos += 1
                    break
                }
                // Each chunk must be a definite-length text string (major
                // type 3). A chunk of any other major type, or an
                // indefinite-length chunk, is a syntax error.
                guard b >> 5 == 3, b & 0x1F != 31 else {
                    throw CBORDecodingError(kind: .reservedAdditionalInfo, offset: pos)
                }
                pos += 1 // consume the chunk header byte
                // Each chunk must be valid UTF-8 on its own (RFC 8949
                // section 3.2.3): a chunk cannot split a code point.
                let chunk = try readDefiniteTextString(&pos, bytes, b & 0x1F)
                guard UTF8Text.isValid(chunk[...]) else {
                    throw CBORDecodingError(kind: .invalidUTF8, offset: pos)
                }
                parts.append(contentsOf: chunk)
            }
            return .text(String(decoding: parts, as: Unicode.UTF8.self))
        }
        let chunk = try readDefiniteTextString(&pos, bytes, ai)
        guard let s = UTF8Text.string(chunk[...]) else {
            throw CBORDecodingError(kind: .invalidUTF8, offset: pos)
        }
        return .text(s)
    }

    private func readDefiniteTextString(_ pos: inout Int, _ bytes: [UInt8], _ ai: UInt8) throws -> [UInt8] {
        let length = try readLength(&pos, bytes, ai)
        guard length <= bytes.count - pos else {
            throw CBORDecodingError(kind: .lengthPastEnd, offset: pos)
        }
        let chunk = Array(bytes[pos..<pos + length])
        pos += length
        return chunk
    }

    // MARK: - Array

    private func readArray(_ pos: inout Int, _ bytes: [UInt8], _ ai: UInt8, depth: Int) throws -> CBORValue {
        if ai == 31 {
            guard depth + 1 <= limits.maxDepth else {
                throw CBORDecodingError(kind: .depthLimitExceeded, offset: pos)
            }
            var items: [CBORValue] = []
            while true {
                guard pos < bytes.count else {
                    throw CBORDecodingError(kind: .truncated, offset: pos)
                }
                if bytes[pos] == 0xFF {
                    pos += 1
                    break
                }
                items.append(try decodeItem(&pos, bytes, depth: depth + 1))
            }
            return .array(items)
        }
        let count = try readLength(&pos, bytes, ai)
        guard depth + 1 <= limits.maxDepth else {
            throw CBORDecodingError(kind: .depthLimitExceeded, offset: pos)
        }
        var items: [CBORValue] = []
        for _ in 0..<count {
            items.append(try decodeItem(&pos, bytes, depth: depth + 1))
        }
        return .array(items)
    }

    // MARK: - Map

    private func readMap(_ pos: inout Int, _ bytes: [UInt8], _ ai: UInt8, depth: Int) throws -> CBORValue {
        if ai == 31 {
            guard depth + 1 <= limits.maxDepth else {
                throw CBORDecodingError(kind: .depthLimitExceeded, offset: pos)
            }
            var entries: [(key: CBORValue, value: CBORValue)] = []
            var keys: Set<CBORValue> = []
            while true {
                guard pos < bytes.count else {
                    throw CBORDecodingError(kind: .truncated, offset: pos)
                }
                if bytes[pos] == 0xFF {
                    pos += 1
                    break
                }
                entries.append(try readEntry(&pos, bytes, depth: depth + 1, keys: &keys))
            }
            return .map(entries)
        }
        let count = try readLength(&pos, bytes, ai)
        guard depth + 1 <= limits.maxDepth else {
            throw CBORDecodingError(kind: .depthLimitExceeded, offset: pos)
        }
        var entries: [(key: CBORValue, value: CBORValue)] = []
        var keys: Set<CBORValue> = []
        for _ in 0..<count {
            entries.append(try readEntry(&pos, bytes, depth: depth + 1, keys: &keys))
        }
        return .map(entries)
    }

    /// Read a key and its value. `keys` holds the keys so far if equal keys
    /// are refused.
    private func readEntry(_ pos: inout Int, _ bytes: [UInt8], depth: Int, keys: inout Set<CBORValue>) throws -> (key: CBORValue, value: CBORValue) {
        let start = pos
        let key = try decodeItem(&pos, bytes, depth: depth)
        if limits.rejectsDuplicateKeys, !keys.insert(key).inserted {
            throw CBORDecodingError(kind: .duplicateKey, offset: start)
        }
        return (key, try decodeItem(&pos, bytes, depth: depth))
    }

    // MARK: - Simple / float / bool / null

    private func readSimple(_ pos: inout Int, _ bytes: [UInt8], _ ai: UInt8) throws -> CBORValue {
        switch ai {
        case 0...19:
            // Simple values 0...19 are encoded with ai 0...19 (head byte
            // 0xe0...0xed). They are part of the CBOR data model.
            return .simple(UInt8(ai))
        case 20: return .falseValue
        case 21: return .trueValue
        case 22: return .null
        case 23: return .undefined
        case 24:
            // A 1-byte simple value (head 0xf8 + payload). RFC 8949
            // section 3.3: a payload below 32 is not well-formed (values
            // 0...23 have a one-byte form and 24...31 are reserved), so
            // every simple value has exactly one encoding.
            guard pos + 1 <= bytes.count else {
                throw CBORDecodingError(kind: .truncated, offset: pos)
            }
            let s = bytes[pos]
            pos += 1
            if s < 0x20 {
                throw CBORDecodingError(kind: .reservedAdditionalInfo, offset: pos)
            }
            return .simple(s)
        case 25:
            guard pos + 2 <= bytes.count else {
                throw CBORDecodingError(kind: .truncated, offset: pos)
            }
            let bits = (UInt16(bytes[pos]) << 8) | UInt16(bytes[pos + 1])
            pos += 2
            return .half(Float16(bitPattern: bits))
        case 26:
            guard pos + 4 <= bytes.count else {
                throw CBORDecodingError(kind: .truncated, offset: pos)
            }
            var bits: UInt32 = 0
            for i in 0..<4 {
                bits = (bits << 8) | UInt32(bytes[pos + i])
            }
            pos += 4
            return .single(Float32(bitPattern: bits))
        case 27:
            guard pos + 8 <= bytes.count else {
                throw CBORDecodingError(kind: .truncated, offset: pos)
            }
            var bits: UInt64 = 0
            for i in 0..<8 {
                bits = (bits << 8) | UInt64(bytes[pos + i])
            }
            pos += 8
            return .double(Double(bitPattern: bits))
        case 31:
            // A break stop code is only valid inside an indefinite-length
            // item; the indefinite loops consume it there. Reaching it here
            // means it appears at the top level or inside a definite-length
            // container, which is a syntax error.
            throw CBORDecodingError(kind: .breakOutsideIndefinite, offset: pos)
        default:
            throw CBORDecodingError(kind: .reservedAdditionalInfo, offset: pos)
        }
    }
}
