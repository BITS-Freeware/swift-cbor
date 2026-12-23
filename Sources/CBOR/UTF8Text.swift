import Foundation

/// Strict UTF-8 handling for text strings.
///
/// `String(bytes:encoding: .utf8)` drops a leading U+FEFF, so it cannot be
/// used for CBOR text, whose code points must come back unchanged.
enum UTF8Text {
    /// The string for `bytes`, or nil if they are not well-formed UTF-8.
    static func string(_ bytes: ArraySlice<UInt8>) -> String? {
        bytes.withUnsafeBufferPointer { source in
            // Decoding repairs what is not well-formed, and so changes it.
            var text = String(decoding: source, as: Unicode.UTF8.self)
            let isUnchanged = text.withUTF8 { copy in
                copy.count == source.count && (copy.isEmpty || memcmp(copy.baseAddress!, source.baseAddress!, copy.count) == 0)
            }
            return isUnchanged ? text : nil
        }
    }

    /// Whether `bytes` is well-formed UTF-8.
    static func isValid(_ bytes: ArraySlice<UInt8>) -> Bool { string(bytes) != nil }
}
