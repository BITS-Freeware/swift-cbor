/// Finds where the first CBOR item in a growing buffer ends, looking only at
/// bytes it has not seen before.
///
/// `CBORStreamDecoder` uses it so that an item arriving a few bytes at a time
/// is not re-parsed from its first byte on every `next()`: the scanner keeps
/// its place (the open arrays, maps, tags and string chunks) between calls,
/// and the real decoder runs once, when the item is complete.
///
/// The scanner checks what decides where an item ends (heads, lengths,
/// nesting, break codes) and every error the decoder can report inside a
/// partial item: reserved additional information, misplaced breaks, bad
/// string chunks, two-byte simple values below 32, nesting past `maxDepth`
/// and invalid UTF-8 in a complete text string. On any of those it answers
/// `.decodeNow`, so the caller runs the decoder, which reports the error at
/// the same point it always did.
struct ItemScanner: Sendable {
    enum Result: Equatable {
        /// More bytes are needed.
        case incomplete
        /// The item is complete; decode it.
        case complete
        /// The bytes seen so far are not well-formed; decode to get the error.
        case decodeNow
        /// The item holds a string longer than an item may be.
        case tooLong
    }

    private enum Frame: Sendable {
        /// A definite-length array or map: items still due (two per map entry).
        case definite(remaining: Int)
        /// A tag: its content is due.
        case tag
        /// An indefinite-length array or map, open until a break. For a map,
        /// `keyRead` means a key has been read and its value is due.
        case indefinite(isMap: Bool, keyRead: Bool)
        /// An indefinite-length string of `major` type 2 or 3, open until a break.
        case chunks(major: UInt8)
    }

    /// Bytes of the item scanned so far, from the item's first byte.
    private var offset = 0
    private var frames: [Frame] = []
    /// Open frames that count toward `maxDepth` (all but string chunks).
    private var depth = 0

    /// Continue scanning the item that starts at `base` in `buffer`.
    mutating func scan(_ buffer: [UInt8], from base: Int, maxDepth: Int, maxBytes: Int) -> Result {
        while true {
            let at = base + offset
            guard at < buffer.count else { return .incomplete }
            let head = buffer[at]
            let major = head >> 5
            let ai = head & 0x1F

            if head == 0xFF {
                switch frames.last {
                case .indefinite(_, let keyRead)? where !keyRead:
                    depth -= 1
                case .chunks?:
                    break
                default:
                    return .decodeNow
                }
                frames.removeLast()
                offset += 1
                if itemEnded() { return .complete }
                continue
            }
            if case .chunks(let m)? = frames.last, major != m || ai == 31 {
                return .decodeNow
            }
            let indefinite = ai == 31 && (2...5).contains(major)
            if ai >= 28 && !indefinite { return .decodeNow }

            let argumentSize = (ai < 24 || indefinite) ? 0 : 1 << Int(ai - 24)
            guard argumentSize < buffer.count - at else { return .incomplete }
            var argument = UInt64(ai < 24 ? ai : 0)
            for i in 0..<argumentSize {
                argument = argument << 8 | UInt64(buffer[at + 1 + i])
            }
            let next = offset + 1 + argumentSize

            switch major {
            case 0, 1:
                offset = next
            case 2, 3:
                if indefinite {
                    offset = next
                    frames.append(.chunks(major: major))
                    continue
                }
                let start = base + next
                guard let length = Int(exactly: argument), length <= maxBytes else { return .tooLong }
                guard length <= buffer.count - start else { return .incomplete }
                if major == 3 && !UTF8Text.isValid(buffer[start..<start + length]) {
                    return .decodeNow
                }
                offset = next + length
            case 4, 5:
                if indefinite {
                    guard depth < maxDepth else { return .decodeNow }
                    offset = next
                    frames.append(.indefinite(isMap: major == 5, keyRead: false))
                    depth += 1
                    continue
                }
                // A count that does not fit in Int can never be satisfied;
                // the decoder calls it lengthPastEnd, which means "wait".
                guard let count = Int(exactly: argument) else { return .incomplete }
                guard depth < maxDepth else { return .decodeNow }
                offset = next
                let (items, overflow) = count.multipliedReportingOverflow(by: major == 5 ? 2 : 1)
                if items > 0 || overflow {
                    frames.append(.definite(remaining: overflow ? Int.max : items))
                    depth += 1
                    continue
                }
            case 6:
                guard depth < maxDepth else { return .decodeNow }
                offset = next
                frames.append(.tag)
                depth += 1
                continue
            default:
                if ai == 24 && argument < 32 { return .decodeNow }
                offset = next
            }
            if itemEnded() { return .complete }
        }
    }

    /// An item just ended at `offset`: close every frame it completes.
    /// Returns true when that finishes the top-level item.
    private mutating func itemEnded() -> Bool {
        while let top = frames.last {
            switch top {
            case .definite(let remaining) where remaining > 1:
                frames[frames.count - 1] = .definite(remaining: remaining - 1)
                return false
            case .definite, .tag:
                frames.removeLast()
                depth -= 1
            case .indefinite(let isMap, let keyRead):
                frames[frames.count - 1] = .indefinite(isMap: isMap, keyRead: isMap && !keyRead)
                return false
            case .chunks:
                return false
            }
        }
        return true
    }
}
