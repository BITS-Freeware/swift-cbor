// Equality and hashing as RFC 8949 section 5.6.1 defines them.

extension CBORValue: Equatable {
    public static func == (lhs: CBORValue, rhs: CBORValue) -> Bool {
        switch compare(lhs, rhs) {
        case .equal: return true
        case .different: return false
        case .reordered:
            // Some map has other entries or the same ones in another order.
            // Putting both sides in one order first keeps this from comparing
            // nested maps again at every level.
            var (a, b): ([UInt8], [UInt8]) = ([], [])
            lhs.appendCanonicalForm(to: &a)
            rhs.appendCanonicalForm(to: &b)
            return a == b
        }
    }

    private enum Comparison { case equal, different, reordered }

    /// Compares position by position; `reordered` if only maps of the same
    /// size stand in the way of an answer.
    private static func compare(_ lhs: CBORValue, _ rhs: CBORValue) -> Comparison {
        switch (lhs, rhs) {
        case (.uint(let a), .uint(let b)): return a == b ? .equal : .different
        case (.negint(let a), .negint(let b)): return a == b ? .equal : .different
        case (.bytes(let a), .bytes(let b)): return a == b ? .equal : .different
        case (.text(let a), .text(let b)):
            // Not `a == b`, which holds for text that only looks the same.
            return a.utf8.count == b.utf8.count && a.utf8.elementsEqual(b.utf8) ? .equal : .different
        case (.array(let a), .array(let b)):
            guard a.count == b.count else { return .different }
            var result = Comparison.equal
            for (x, y) in zip(a, b) {
                switch compare(x, y) {
                case .equal: continue
                case .different: return .different
                case .reordered: result = .reordered
                }
            }
            return result
        case (.map(let a), .map(let b)):
            guard a.count == b.count else { return .different }
            for (x, y) in zip(a, b) where compare(x.key, y.key) != .equal || compare(x.value, y.value) != .equal {
                return .reordered
            }
            return .equal
        case (.tag(let ta, let va), .tag(let tb, let vb)):
            return ta == tb ? compare(va, vb) : .different
        default:
            if let a = lhs.simpleNumber, let b = rhs.simpleNumber { return a == b ? .equal : .different }
            if let a = lhs.floatBits, let b = rhs.floatBits { return a == b ? .equal : .different }
            return .different
        }
    }

    /// The number of a simple value, also for those with a case of their own.
    private var simpleNumber: UInt8? {
        switch self {
        case .simple(let number): return number
        case .falseValue: return 20
        case .trueValue: return 21
        case .null: return 22
        case .undefined: return 23
        default: return nil
        }
    }

    /// The bits of a float as a `Double`, the same for all floats that are
    /// equal: both zeros, and NaNs with the same significand.
    private var floatBits: UInt64? {
        let quietNaN: UInt64 = 0x7FF0_0000_0000_0000
        switch self {
        case .half(let value):
            return value.isNaN ? quietNaN | UInt64(value.bitPattern & 0x3FF) << 42 : (Double(value) + 0).bitPattern
        case .single(let value):
            return value.isNaN ? quietNaN | UInt64(value.bitPattern & 0x7F_FFFF) << 29 : (Double(value) + 0).bitPattern
        case .double(let value):
            return value.isNaN ? quietNaN | value.bitPattern & 0xF_FFFF_FFFF_FFFF : (value + 0).bitPattern
        default: return nil
        }
    }

    /// Appends bytes that two values share exactly if they are equal.
    private func appendCanonicalForm(to out: inout [UInt8]) {
        func number(_ kind: UInt8, _ value: UInt64) {
            out.append(kind)
            withUnsafeBytes(of: value) { out.append(contentsOf: $0) }
        }
        switch self {
        case .uint(let value): number(0, value)
        case .negint(let value): number(1, value)
        case .bytes(let bytes):
            number(2, UInt64(bytes.count))
            out.append(contentsOf: bytes)
        case .text(let text):
            number(3, UInt64(text.utf8.count))
            out.append(contentsOf: text.utf8)
        case .array(let items):
            number(4, UInt64(items.count))
            for item in items { item.appendCanonicalForm(to: &out) }
        case .map(let entries):
            number(5, UInt64(entries.count))
            let forms = entries.map { entry in
                var form: [UInt8] = []
                entry.key.appendCanonicalForm(to: &form)
                entry.value.appendCanonicalForm(to: &form)
                return form
            }
            for form in forms.sorted(by: { $0.lexicographicallyPrecedes($1) }) { out.append(contentsOf: form) }
        case .tag(let tag, let content):
            number(6, tag)
            content.appendCanonicalForm(to: &out)
        default:
            if let simple = simpleNumber { number(7, UInt64(simple)) } else { number(8, floatBits ?? 0) }
        }
    }
}

extension CBORValue: Hashable {
    public func hash(into hasher: inout Hasher) {
        switch self {
        case .uint(let value): hasher.combine(0); hasher.combine(value)
        case .negint(let value): hasher.combine(1); hasher.combine(value)
        case .bytes(let bytes): hasher.combine(2); hasher.combine(bytes)
        case .text(var text):
            hasher.combine(3)
            hasher.combine(text.utf8.count)
            text.withUTF8 { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
        case .array(let items): hasher.combine(4); hasher.combine(items)
        case .map(let entries):
            // A sum, so that the order of the entries does not count.
            var sum = 0
            for entry in entries {
                var entryHasher = Hasher()
                entryHasher.combine(entry.key)
                entryHasher.combine(entry.value)
                sum &+= entryHasher.finalize()
            }
            hasher.combine(5)
            hasher.combine(entries.count)
            hasher.combine(sum)
        case .tag(let tag, let content): hasher.combine(6); hasher.combine(tag); hasher.combine(content)
        default:
            if let simple = simpleNumber { hasher.combine(7); hasher.combine(simple) } else { hasher.combine(8); hasher.combine(floatBits) }
        }
    }
}
