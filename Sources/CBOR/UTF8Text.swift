/// Strict UTF-8 handling for text strings.
///
/// `String(bytes:encoding: .utf8)` drops a leading U+FEFF, so it cannot be
/// used for CBOR text, whose code points must come back unchanged. These
/// helpers validate with the standard library's UTF-8 parser (which refuses
/// surrogates, overlong forms and values past U+10FFFF) and then build the
/// string without any byte-order-mark handling.
enum UTF8Text {
    /// Whether `bytes` is well-formed UTF-8.
    static func isValid(_ bytes: ArraySlice<UInt8>) -> Bool {
        if bytes.allSatisfy({ $0 < 0x80 }) { return true }
        var iterator = bytes.makeIterator()
        var parser = Unicode.UTF8()
        while true {
            switch parser.decode(&iterator) {
            case .scalarValue: continue
            case .emptyInput: return true
            case .error: return false
            }
        }
    }

    /// The string for `bytes`, or nil if they are not well-formed UTF-8.
    static func string(_ bytes: ArraySlice<UInt8>) -> String? {
        guard isValid(bytes) else { return nil }
        return String(decoding: bytes, as: Unicode.UTF8.self)
    }
}
