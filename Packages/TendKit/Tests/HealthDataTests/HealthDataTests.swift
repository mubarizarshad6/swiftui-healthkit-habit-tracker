import Domain
import Foundation
import Testing
@testable import HealthData

@Suite("Health data")
struct HealthDataTests {
    let chicago: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        return calendar
    }()

    func at(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    @Test func overlappingSleepFromTwoSourcesIsCountedOnce() {
        // Watch: 23:00-07:00. Phone: 23:30-06:30 (inside the watch block). Chicago is UTC-6 in December.
        let watch = DateInterval(start: at("2026-12-07T05:00:00Z"), end: at("2026-12-07T13:00:00Z"))
        let phone = DateInterval(start: at("2026-12-07T05:30:00Z"), end: at("2026-12-07T12:30:00Z"))
        let hours = SleepMath.hoursByWakeDay([watch, phone], calendar: chicago)
        #expect(hours == [LocalDay(year: 2026, month: 12, day: 7): 8])
    }

    @Test func separateBlocksAddUpAndCountForTheDayTheyEnd() {
        let night = DateInterval(start: at("2026-12-07T05:00:00Z"), end: at("2026-12-07T11:00:00Z")) // 23:00-05:00
        let backToSleep = DateInterval(start: at("2026-12-07T11:30:00Z"), end: at("2026-12-07T13:00:00Z")) // 05:30-07:00
        let nap = DateInterval(start: at("2026-12-07T20:00:00Z"), end: at("2026-12-07T20:30:00Z")) // 14:00-14:30
        let hours = SleepMath.hoursByWakeDay([nap, night, backToSleep], calendar: chicago)
        #expect(hours[LocalDay(year: 2026, month: 12, day: 7)] == 8)
    }

    @Test func touchingIntervalsMerge() {
        let first = DateInterval(start: at("2026-12-07T05:00:00Z"), end: at("2026-12-07T08:00:00Z"))
        let second = DateInterval(start: at("2026-12-07T08:00:00Z"), end: at("2026-12-07T09:00:00Z"))
        #expect(SleepMath.merged([second, first]).count == 1)
    }

    @Test func demoDataIsStableAndBelievable() async throws {
        let today = LocalDay(year: 2026, month: 12, day: 7)
        let client = DemoHealthDataClient(today: today)
        let first = try await client.dailyTotals(.steps, from: today.adding(days: -29), to: today, calendar: chicago)
        let second = try await client.dailyTotals(.steps, from: today.adding(days: -29), to: today, calendar: chicago)
        #expect(first == second)
        #expect(first.count == 30)
        #expect(first.values.allSatisfy { (3000...14000).contains($0) })

        let sleep = try await client.dailyTotals(.sleepHours, from: today.adding(days: -6), to: today, calendar: chicago)
        #expect(sleep.values.allSatisfy { (6...8).contains($0) })
        // Nothing is reported for the future.
        #expect(try await client.dailyTotals(.steps, from: today.adding(days: 1), to: today.adding(days: 3), calendar: chicago).isEmpty)
    }
}
