import Foundation
import Testing
@testable import Domain

/// Dates are hand-checked: 2026-12-07 is a Monday.
@Suite("Streaks")
struct StreakTests {
    let today = LocalDay(year: 2026, month: 12, day: 7)

    func habit(_ schedule: Schedule = .daily, startedDaysAgo: Int = 400) -> Habit {
        Habit(name: "Read", symbol: "book", color: .tangerine, schedule: schedule, startDay: today.adding(days: -startedDaysAgo))
    }

    func days(_ offsets: Int...) -> Set<LocalDay> { Set(offsets.map { today.adding(days: $0) }) }

    @Test func countsConsecutiveDaysEndingToday() {
        let streak = StreakCalculator.streak(for: habit(), completed: days(0, -1, -2, -3, -4), today: today)
        #expect(streak == Streak(current: 5, best: 5, unit: .days))
    }

    @Test func anUnfinishedTodayDoesNotBreakTheStreak() {
        let streak = StreakCalculator.streak(for: habit(), completed: days(-1, -2, -3), today: today)
        #expect(streak.current == 3)
    }

    @Test func aMissedYesterdayResetsIt() {
        let streak = StreakCalculator.streak(for: habit(), completed: days(-2, -3, -4), today: today)
        #expect(streak.current == 0)
        #expect(streak.best == 3)
    }

    @Test func bestKeepsTheLongestEarlierRun() {
        let streak = StreakCalculator.streak(for: habit(), completed: days(0, -1, -5, -6, -7, -8, -9, -10), today: today)
        #expect(streak.current == 2)
        #expect(streak.best == 6)
    }

    @Test func onlyDueWeekdaysCount() {
        // Mon/Wed/Fri. Done: Mon 11-30, Wed 12-02, Fri 12-04, Mon 12-07 (today). Tue and Thu are not due.
        let mwf = habit(.weekdays([.monday, .wednesday, .friday]))
        let streak = StreakCalculator.streak(for: mwf, completed: days(0, -3, -5, -7), today: today)
        #expect(streak.current == 4)
    }

    @Test func extraDaysDoNotAddButDoNotHurt() {
        let mwf = habit(.weekdays([.monday, .wednesday, .friday]))
        // Done on Sunday 12-06 as well (not due). Still 4.
        let streak = StreakCalculator.streak(for: mwf, completed: days(0, -1, -3, -5, -7), today: today)
        #expect(streak.current == 4)
    }

    @Test func daysBeforeTheStartDayNeverBreakIt() {
        let new = habit(startedDaysAgo: 2)
        let streak = StreakCalculator.streak(for: new, completed: days(0, -1, -2), today: today)
        #expect(streak == Streak(current: 3, best: 3, unit: .days))
        let fresh = StreakCalculator.streak(for: habit(startedDaysAgo: 0), completed: [], today: today)
        #expect(fresh == Streak(current: 0, best: 0, unit: .days))
    }

    @Test func weeklyTargetsCountWeeks() {
        // 3 times a week, weeks start Monday. This week (from 12-07) has 1 so far: in progress.
        // Last week (11-30...12-06): 3. The week before (11-23...11-29): 3. Before that: 1.
        let weekly = habit(.timesPerWeek(3))
        let completed = days(0, -1, -3, -6, -8, -9, -12, -16)
        let streak = StreakCalculator.streak(for: weekly, completed: completed, today: today)
        #expect(streak == Streak(current: 2, best: 2, unit: .weeks))
    }

    @Test func aWeekThatMetTheTargetCountsImmediately() {
        let weekly = habit(.timesPerWeek(1))
        let streak = StreakCalculator.streak(for: weekly, completed: days(0, -7, -14), today: today)
        #expect(streak.current == 3)
    }

    @Test func aMissedWeekResetsTheWeeklyStreak() {
        let weekly = habit(.timesPerWeek(2))
        // Last week only once. The week before twice.
        let streak = StreakCalculator.streak(for: weekly, completed: days(-2, -8, -10), today: today)
        #expect(streak.current == 0)
        #expect(streak.best == 1)
    }

    @Test func labelsReadNaturally() {
        #expect(Streak(current: 1, best: 1, unit: .days).label == "1 day")
        #expect(Streak(current: 12, best: 12, unit: .days).label == "12 days")
        #expect(Streak(current: 3, best: 3, unit: .weeks).label == "3 weeks")
    }
}
