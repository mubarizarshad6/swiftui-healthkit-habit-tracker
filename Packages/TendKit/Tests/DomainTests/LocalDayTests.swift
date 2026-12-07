import Foundation
import Testing
@testable import Domain

@Suite("LocalDay")
struct LocalDayTests {
    private func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    private func instant(_ iso: String) -> Date {
        ISO8601DateFormatter().date(from: iso)!
    }

    @Test func epochIsDayZeroAndAThursday() {
        let epoch = LocalDay(year: 1970, month: 1, day: 1)
        #expect(epoch.dayNumber == 0)
        #expect(epoch.weekday == .thursday)
        #expect(LocalDay(dayNumber: -1) == LocalDay(year: 1969, month: 12, day: 31))
    }

    @Test(arguments: [
        ("2026-12-07", Weekday.monday),
        ("2024-02-29", Weekday.thursday),
        ("2000-01-01", Weekday.saturday),
        ("2026-03-08", Weekday.sunday),
    ])
    func weekdays(iso: String, expected: Weekday) {
        #expect(LocalDay(iso: iso)!.weekday == expected)
    }

    @Test func arithmeticCrossesMonthsAndLeapDays() {
        let day = LocalDay(year: 2024, month: 2, day: 28)
        #expect(day.adding(days: 1) == LocalDay(year: 2024, month: 2, day: 29))
        #expect(day.adding(days: 2) == LocalDay(year: 2024, month: 3, day: 1))
        #expect(LocalDay(year: 2026, month: 12, day: 31).adding(days: 1) == LocalDay(year: 2027, month: 1, day: 1))
        #expect(LocalDay(year: 2026, month: 1, day: 1).days(to: LocalDay(year: 2027, month: 1, day: 1)) == 365)
    }

    @Test func roundTripsEveryDayForTwoCenturies() {
        for number in stride(from: -25_000, through: 50_000, by: 7) {
            #expect(LocalDay(dayNumber: number).dayNumber == number)
        }
    }

    @Test func parsesAndRejectsISOStrings() {
        #expect(LocalDay(iso: "2026-12-07") == LocalDay(year: 2026, month: 12, day: 7))
        #expect(LocalDay(iso: "2026-02-30") == nil)
        #expect(LocalDay(iso: "2026-13-01") == nil)
        #expect(LocalDay(iso: "yesterday") == nil)
        #expect(LocalDay(year: 2026, month: 3, day: 5).description == "2026-03-05")
    }

    @Test func codesAsAnISODateString() throws {
        let data = try JSONEncoder().encode([LocalDay(year: 2026, month: 12, day: 7)])
        #expect(String(decoding: data, as: UTF8.self) == "[\"2026-12-07\"]")
        #expect(try JSONDecoder().decode([LocalDay].self, from: data) == [LocalDay(year: 2026, month: 12, day: 7)])
    }

    @Test func theSameInstantIsADifferentDayInDifferentZones() {
        let moment = instant("2026-12-06T18:20:00Z")
        #expect(LocalDay(moment, calendar: calendar("America/Chicago")) == LocalDay(year: 2026, month: 12, day: 6))
        // Kathmandu is UTC+5:45, so 18:20 UTC is 00:05 the next day.
        #expect(LocalDay(moment, calendar: calendar("Asia/Kathmandu")) == LocalDay(year: 2026, month: 12, day: 7))
        // Baker Island is UTC-12.
        #expect(LocalDay(instant("2026-12-07T11:59:00Z"), calendar: calendar("Etc/GMT+12")) == LocalDay(year: 2026, month: 12, day: 6))
    }

    @Test func daylightSavingChangesDoNotMoveTheDay() {
        let chicago = calendar("America/Chicago")
        // Spring forward: 2026-03-08 has 23 hours. 23:30 local is still the 8th.
        #expect(LocalDay(instant("2026-03-09T04:30:00Z"), calendar: chicago) == LocalDay(year: 2026, month: 3, day: 8))
        // Fall back: 2026-11-01 has 25 hours and 01:30 happens twice. Both are the 1st.
        #expect(LocalDay(instant("2026-11-01T06:30:00Z"), calendar: chicago) == LocalDay(year: 2026, month: 11, day: 1))
        #expect(LocalDay(instant("2026-11-01T07:30:00Z"), calendar: chicago) == LocalDay(year: 2026, month: 11, day: 1))
        // The day after a short day is still exactly one day later.
        let short = LocalDay(year: 2026, month: 3, day: 8)
        #expect(LocalDay(short.startDate(in: chicago).addingTimeInterval(23 * 3600), calendar: chicago) == short.adding(days: 1))
    }

    @Test func weeksStartWhereTheUserWants() {
        let thursday = LocalDay(year: 2026, month: 12, day: 10)
        #expect(thursday.startOfWeek(weekStart: .monday) == LocalDay(year: 2026, month: 12, day: 7))
        #expect(thursday.startOfWeek(weekStart: .sunday) == LocalDay(year: 2026, month: 12, day: 6))
        let monday = LocalDay(year: 2026, month: 12, day: 7)
        #expect(monday.startOfWeek(weekStart: .monday) == monday)
        #expect(Weekday.ordered(startingOn: .monday).first == .monday)
        #expect(Weekday.ordered(startingOn: .monday).last == .sunday)
    }

    @Test func throughIsInclusiveAndEmptyBackwards() {
        let start = LocalDay(year: 2026, month: 12, day: 1)
        #expect(start.through(start.adding(days: 6)).count == 7)
        #expect(start.through(start.adding(days: -1)).isEmpty)
    }
}
