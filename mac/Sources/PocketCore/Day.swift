import Foundation

/// A calendar day with no time or time zone, stored as "yyyy-MM-dd".
/// Money moves on days, so this avoids every midnight / time-zone surprise.
public struct Day: Hashable, Comparable, Codable, CustomStringConvertible, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    /// Fixed calendar for arithmetic, so results never depend on the machine's time zone.
    static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day `date` falls on in `calendar` (the user's own calendar by default).
    public init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: c.year!, month: c.month!, day: c.day!)
    }

    public init?(iso: String) {
        let utf8 = iso.utf8
        guard utf8.count == 10 else { return nil }
        var idx = utf8.startIndex
        @inline(__always) func digit() -> Int? {
            let b = utf8[idx]
            utf8.formIndex(after: &idx)
            guard b >= 48 && b <= 57 else { return nil }
            return Int(b - 48)
        }
        @inline(__always) func dash() -> Bool {
            let b = utf8[idx]
            utf8.formIndex(after: &idx)
            return b == 45
        }
        guard let y0 = digit(), let y1 = digit(), let y2 = digit(), let y3 = digit(),
              dash(),
              let m0 = digit(), let m1 = digit(),
              dash(),
              let d0 = digit(), let d1 = digit() else { return nil }
        let year = y0 * 1000 + y1 * 100 + y2 * 10 + y3
        let month = m0 * 10 + m1
        let day = d0 * 10 + d1
        guard let valid = Day.validated(year: year, month: month, day: day) else { return nil }
        self = valid
    }

    /// Validates a Gregorian calendar date in 0001...9999 without Foundation Calendar overhead.
    public static func validated(year: Int, month: Int, day: Int) -> Day? {
        guard (1...9999).contains(year), (1...12).contains(month),
              (1...daysInMonth(year: year, month: month)).contains(day) else { return nil }
        return Day(year: year, month: month, day: day)
    }

    public static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
    }

    public static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 2: isLeapYear(year) ? 29 : 28
        case 4, 6, 9, 11: 30
        default: 31
        }
    }

    /// Days since 1970-01-01 (Howard Hinnant's proleptic Gregorian algorithm).
    var epochDay: Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }

    private static func civil(fromEpochDay z: Int) -> Day {
        let z = z + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let y = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp + (mp < 10 ? 3 : -9)
        return Day(year: y + (m <= 2 ? 1 : 0), month: m, day: d)
    }

    /// Seconds between 1970-01-01T00:00:00Z and 00:00:00Z on this day.
    public var unixDayStart: TimeInterval { TimeInterval(epochDay * 86_400) }

    /// 1 = Sunday ... 7 = Saturday, matching Foundation's Gregorian Calendar.component(.weekday).
    public var weekday: Int {
        let r = (epochDay + 4) % 7
        return (r >= 0 ? r : r + 7) + 1
    }

    public static var today: Day { Day(Date()) }

    public var iso: String {
        guard year >= 0 && year <= 9999 && month >= 0 && month <= 99 && day >= 0 && day <= 99 else {
            return String(format: "%04d-%02d-%02d", year, month, day)
        }
        return String(unsafeUninitializedCapacity: 10) { buf in
            let zero: UInt8 = 48
            buf[0] = zero &+ UInt8(year / 1000)
            buf[1] = zero &+ UInt8((year / 100) % 10)
            buf[2] = zero &+ UInt8((year / 10) % 10)
            buf[3] = zero &+ UInt8(year % 10)
            buf[4] = 45 // '-'
            buf[5] = zero &+ UInt8(month / 10)
            buf[6] = zero &+ UInt8(month % 10)
            buf[7] = 45 // '-'
            buf[8] = zero &+ UInt8(day / 10)
            buf[9] = zero &+ UInt8(day % 10)
            return 10
        }
    }
    public var description: String { iso }

    /// Noon UTC on this day: safe for arithmetic.
    var anchorDate: Date { Day.utc.date(from: DateComponents(year: year, month: month, day: day, hour: 12))! }

    /// Noon on this day in the user's calendar: use for display and for DatePicker.
    public var localDate: Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? Date()
    }

    public func adding(days n: Int) -> Day {
        n == 0 ? self : Day.civil(fromEpochDay: epochDay + n)
    }

    /// Month and year math clamps to the month's end (Jan 31 + 1 month = Feb 28).
    public func adding(months n: Int) -> Day {
        if n == 0 { return self }
        let total = year * 12 + (month - 1) + n
        let newYear = total >= 0 ? total / 12 : (total - 11) / 12
        let newMonth = total - newYear * 12 + 1
        return Day(year: newYear, month: newMonth, day: min(day, Day.daysInMonth(year: newYear, month: newMonth)))
    }

    public func adding(years n: Int) -> Day {
        adding(months: 12 * n)
    }

    public func days(until other: Day) -> Int {
        other.epochDay - epochDay
    }

    public var yearMonth: YearMonth { YearMonth(year: year, month: month) }

    public static func < (a: Day, b: Day) -> Bool { (a.year, a.month, a.day) < (b.year, b.month, b.day) }

    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let d = Day(iso: s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad day \(s)"))
        }
        self = d
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(iso)
    }
}

public struct YearMonth: Hashable, Comparable, Sendable {
    public let year: Int
    public let month: Int

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public var first: Day { Day(year: year, month: month, day: 1) }
    public var last: Day { Day(year: year, month: month, day: Day.daysInMonth(year: year, month: month)) }
    public func adding(_ n: Int) -> YearMonth {
        let total = year * 12 + (month - 1) + n
        let newYear = total >= 0 ? total / 12 : (total - 11) / 12
        return YearMonth(year: newYear, month: total - newYear * 12 + 1)
    }
    public func contains(_ d: Day) -> Bool { d.year == year && d.month == month }

    public static func < (a: YearMonth, b: YearMonth) -> Bool { (a.year, a.month) < (b.year, b.month) }
}
