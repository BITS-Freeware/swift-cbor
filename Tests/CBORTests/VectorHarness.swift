import Foundation
import Testing
@testable import CBOR

/// One row of the vendored CBOR test vectors (appendix_a.json).
struct Vector {
    let hex: String
    let roundtrip: Bool
    let decoded: JSONValue?
    let diagnostic: String?
}

enum VectorHarness {
    /// Load every vector from the vendored `appendix_a.json`.
    static func loadVectors() throws -> [Vector] {
        guard let url = Bundle.module.url(forResource: "appendix_a", withExtension: "json") else {
            throw HarnessError.missingResource
        }
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else {
            throw HarnessError.badEncoding
        }
        let root = try ExactJSONParser.parse(text)
        guard case .array(let rows) = root else { throw HarnessError.badShape }
        var out: [Vector] = []
        for row in rows {
            guard case .map(let fields) = row else { continue }
            var hex = ""
            var roundtrip = false
            var decoded: JSONValue?
            var diagnostic: String?
            for (key, val) in fields {
                switch (key, val) {
                case (.string("hex"), .string(let s)): hex = s
                case (.string("roundtrip"), .bool(let b)): roundtrip = b
                case (.string("decoded"), let v): decoded = v
                case (.string("diagnostic"), .string(let s)): diagnostic = s
                default: break
                }
            }
            out.append(Vector(hex: hex, roundtrip: roundtrip, decoded: decoded, diagnostic: diagnostic))
        }
        return out
    }

    /// Decode a hex string to bytes.
    static func hexToBytes(_ hex: String) -> [UInt8] {
        func digit(_ c: Character) -> Int? {
            switch c {
            case "0"..."9": return Int(c.asciiValue! - 0x30)
            case "a"..."f": return Int(c.asciiValue! - 0x61) + 10
            case "A"..."F": return Int(c.asciiValue! - 0x41) + 10
            default: return nil
            }
        }
        var out: [UInt8] = []
        var i = hex.startIndex
        while i < hex.endIndex {
            let j = hex.index(i, offsetBy: 1)
            guard j < hex.endIndex,
                  let hi = digit(hex[i]),
                  let lo = digit(hex[j]) else { break }
            out.append(UInt8(hi << 4 | lo))
            i = hex.index(j, offsetBy: 1)
        }
        return out
    }

    /// Bytes to lowercase hex.
    static func bytesToHex(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    enum HarnessError: Error, Equatable {
        case missingResource
        case badEncoding
        case badShape
    }
}
