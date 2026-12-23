/// Whole numbers of any size, as the big-endian bytes that a bignum holds.
enum Magnitude {
    /// The big-endian bytes of a number written in decimal.
    static func bytes(ofDigits digits: [UInt8]) -> [UInt8] {
        var bytes: [UInt8] = []
        for digit in digits {
            var carry = Int(digit - 0x30)
            for i in bytes.indices.reversed() {
                carry += Int(bytes[i]) * 10
                bytes[i] = UInt8(carry & 0xFF)
                carry >>= 8
            }
            if carry > 0 { bytes.insert(UInt8(carry), at: 0) }
        }
        return bytes
    }

    static func digits(of bytes: [UInt8]) -> String {
        var rest = bytes
        var result: [UInt8] = []
        repeat {
            var remainder = 0
            for i in rest.indices {
                remainder = remainder << 8 | Int(rest[i])
                rest[i] = UInt8(remainder / 10)
                remainder %= 10
            }
            result.append(0x30 + UInt8(remainder))
            rest = Array(rest.drop { $0 == 0 })
        } while !rest.isEmpty
        return String(decoding: result.reversed(), as: UTF8.self)
    }

    /// `bytes` plus 1 or, for a number above 0, minus 1.
    static func adding(_ step: Int, to bytes: [UInt8]) -> [UInt8] {
        var result = bytes
        for i in result.indices.reversed() {
            result[i] &+= UInt8(truncatingIfNeeded: step)
            if result[i] != (step > 0 ? 0 : 0xFF) { return result }
        }
        return step > 0 ? [1] + result : result
    }
}
