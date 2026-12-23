import Foundation

/// Date and time text as RFC 3339 defines it, the content of tag 0.
enum DateText {
    /// Seconds from 1970-01-01 to 2001-01-01, where `Date` counts from.
    private static let referenceSeconds = 978_307_200

    /// The text for `date` in UTC, or nil outside the years 0 to 9999, which
    /// are all that RFC 3339 can write. It has the 3, 6, or 9 fractional
    /// digits that it takes to give the same date back.
    static func write(_ date: Date) -> String? {
        let time = date.timeIntervalSinceReferenceDate
        guard time > -1e12, time < 1e12 else { return nil }
        var seconds = Int(time.rounded(.down))
        let fraction = time - Double(seconds)
        var digits = ""
        for (count, scale) in [(3, 1e3), (6, 1e6), (9, 1e9)] {
            var units = Int((fraction * scale).rounded())
            var whole = seconds
            if units == Int(scale) { (whole, units) = (seconds + 1, 0) }
            guard count == 9 || Double(whole) + Double(units) / scale == time else { continue }
            seconds = whole
            digits = padded(units, count)
            break
        }
        let total = seconds + referenceSeconds
        let day = Int((Double(total) / 86_400).rounded(.down))
        let second = total - day * 86_400
        let (year, month, dayOfMonth) = civil(day: day)
        guard (0...9999).contains(year) else { return nil }
        return padded(year, 4) + "-" + padded(month, 2) + "-" + padded(dayOfMonth, 2)
            + "T" + padded(second / 3600, 2) + ":" + padded(second / 60 % 60, 2) + ":" + padded(second % 60, 2) + "." + digits + "Z"
    }

    /// Reads any RFC 3339 `date-time`: fractional digits are optional and
    /// their number is free, and the offset is `Z` or `+hh:mm`. A leap second
    /// (`:60`) is the first second of the next minute, as `Date` has none.
    static func read(_ text: String) -> Date? {
        let bytes = Array(text.utf8)
        var position = 0
        func byte(_ choices: String) -> UInt8? {
            guard position < bytes.count, choices.utf8.contains(bytes[position]) else { return nil }
            position += 1
            return bytes[position - 1]
        }
        func number(_ count: Int, _ range: ClosedRange<Int>) -> Int? {
            var value = 0
            for _ in 0..<count {
                guard let digit = byte("0123456789") else { return nil }
                value = value * 10 + Int(digit - 0x30)
            }
            return range.contains(value) ? value : nil
        }
        guard let year = number(4, 0...9999), byte("-") != nil,
              let month = number(2, 1...12), byte("-") != nil,
              let day = number(2, 1...daysIn(month: month, year: year)), byte("Tt") != nil,
              let hour = number(2, 0...23), byte(":") != nil,
              let minute = number(2, 0...59), byte(":") != nil,
              let second = number(2, 0...60) else { return nil }
        var fraction = 0.0
        if byte(".") != nil {
            let start = position
            while byte("0123456789") != nil {}
            guard position > start, let value = Double("0." + String(decoding: bytes[start..<position], as: UTF8.self)) else { return nil }
            fraction = value
        }
        var offset = 0
        if let sign = byte("+-") {
            guard let hours = number(2, 0...23), byte(":") != nil, let minutes = number(2, 0...59) else { return nil }
            offset = (hours * 3600 + minutes * 60) * (sign == UInt8(ascii: "-") ? -1 : 1)
        } else if byte("Zz") == nil {
            return nil
        }
        guard position == bytes.count else { return nil }
        let days = dayNumber(year: year, month: month, day: day)
        let total = days * 86_400 + hour * 3600 + minute * 60 + second - offset
        return Date(timeIntervalSinceReferenceDate: Double(total - referenceSeconds) + fraction)
    }

    private static func padded(_ value: Int, _ width: Int) -> String {
        let digits = String(value)
        return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }

    private static func daysIn(month: Int, year: Int) -> Int {
        switch month {
        case 2: return year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28
        case 4, 6, 9, 11: return 30
        default: return 31
        }
    }

    // The Gregorian calendar in both directions, as RFC 3339 uses it for all
    // years. Years start in March here, so that a leap day is the last one.

    /// Days from 1970-01-01.
    private static func dayNumber(year: Int, month: Int, day: Int) -> Int {
        let y = month > 2 ? year : year - 1
        let era = (y >= 0 ? y : y - 399) / 400
        let yearOfEra = y - era * 400
        let dayOfYear = (153 * (month > 2 ? month - 3 : month + 9) + 2) / 5 + day - 1
        return era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719_468
    }

    private static func civil(day: Int) -> (year: Int, month: Int, day: Int) {
        let shifted = day + 719_468
        let era = (shifted >= 0 ? shifted : shifted - 146_096) / 146_097
        let dayOfEra = shifted - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let m = (5 * dayOfYear + 2) / 153
        let month = m < 10 ? m + 3 : m - 9
        return (yearOfEra + era * 400 + (month <= 2 ? 1 : 0), month, dayOfYear - (153 * m + 2) / 5 + 1)
    }
}
