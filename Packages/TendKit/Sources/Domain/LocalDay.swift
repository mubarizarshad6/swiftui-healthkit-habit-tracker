import Foundation

/// A calendar day as the user lived it: a year, month and day with no time and no time zone.
///
/// Habits are about days, not instants. Storing a `Date` for "I meditated on Tuesday" breaks the
/// moment the user flies to another time zone or the clocks change. `LocalDay` is created once,
/// from the device's calendar at the moment of the check-in, and from then on all arithmetic is
/// plain integer math on day numbers, so it cannot drift.
public struct LocalDay: Hashable, Comparable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        precondition((1...12).contains(month) && (1...31).contains(day), "invalid day \(year)-\(month)-\(day)")
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day `date` falls on in `calendar` (which carries the time zone).
    public init(_ date: Date, calendar: Calendar) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    /// Midnight at the start of this day in `calendar`.
    public func startDate(in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    /// Days since 1970-01-01 (proleptic Gregorian). Negative before 1970.
    public var dayNumber: Int { Self.daysFromCivil(year: year, month: month, day: day) }

    public init(dayNumber: Int) {
        let (y, m, d) = Self.civilFromDays(dayNumber)
        self.init(year: y, month: m, day: d)
    }

    public func adding(days: Int) -> LocalDay { LocalDay(dayNumber: dayNumber + days) }

    /// Whole days from `self` to `other` (positive when `other` is later).
    public func days(to other: LocalDay) -> Int { other.dayNumber - dayNumber }

    public var weekday: Weekday {
        // 1970-01-01 was a Thursday.
        let index = ((dayNumber % 7) + 7 + 4) % 7 // 0 = Sunday
        return Weekday(rawValue: index + 1)!
    }

    /// The first day of the week containing `self`, for weeks that start on `weekStart`.
    public func startOfWeek(weekStart: Weekday) -> LocalDay {
        let offset = (weekday.rawValue - weekStart.rawValue + 7) % 7
        return adding(days: -offset)
    }

    public static func < (lhs: LocalDay, rhs: LocalDay) -> Bool { lhs.dayNumber < rhs.dayNumber }

    /// Every day from `self` through `end`, inclusive. Empty when `end` is earlier.
    public func through(_ end: LocalDay) -> [LocalDay] {
        guard end >= self else { return [] }
        return (0...days(to: end)).map { adding(days: $0) }
    }

    // Howard Hinnant's days_from_civil / civil_from_days. Exact for any Gregorian date.
    static func daysFromCivil(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let mp = (month + 9) % 12
        let doy = (153 * mp + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    static func civilFromDays(_ z: Int) -> (Int, Int, Int) {
        let z = z + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, d)
    }
}

extension LocalDay: CustomStringConvertible, Codable {
    /// ISO 8601 calendar date, "2026-12-07". This is also the wire and storage format.
    public var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public init?(iso: String) {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return nil }
        let candidate = LocalDay(year: parts[0], month: parts[1], day: parts[2])
        // Reject impossible dates such as 2026-02-30 by round-tripping through the day number.
        guard LocalDay(dayNumber: candidate.dayNumber) == candidate else { return nil }
        self = candidate
    }

    public init(from decoder: Decoder) throws {
        let text = try decoder.singleValueContainer().decode(String.self)
        guard let value = LocalDay(iso: text) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Not a day: \(text)"))
        }
        self = value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

/// Weekdays numbered like `Calendar`: Sunday is 1, Saturday is 7.
public enum Weekday: Int, CaseIterable, Codable, Sendable, Comparable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday

    public static func < (lhs: Weekday, rhs: Weekday) -> Bool { lhs.rawValue < rhs.rawValue }

    /// The seven weekdays in display order for a week starting on `first`.
    public static func ordered(startingOn first: Weekday) -> [Weekday] {
        (0..<7).map { Weekday(rawValue: (first.rawValue - 1 + $0) % 7 + 1)! }
    }

    public var shortName: String {
        ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][rawValue - 1]
    }

    public var initial: String { String(shortName.prefix(1)) }
}
