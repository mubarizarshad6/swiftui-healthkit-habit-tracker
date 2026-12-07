import Foundation
import Testing
@testable import Domain

@Suite("Insights and plan rules")
struct InsightsTests {
    let today = LocalDay(year: 2026, month: 12, day: 7) // Monday

    func habit(_ name: String, _ schedule: Schedule = .daily, kind: HabitKind = .manual, start: Int = -100) -> Habit {
        Habit(name: name, symbol: "book", color: .ocean, schedule: schedule, kind: kind, startDay: today.adding(days: start))
    }

    @Test func healthCheckInsCountOnlyWhenTheTargetIsReached() {
        let walk = habit("Walk", kind: .health(.steps, target: 8000))
        let read = habit("Read")
        let completed = Insights.completedDays(habits: [walk, read], checkIns: [
            CheckIn(habitID: walk.id, day: today, value: 7999),
            CheckIn(habitID: walk.id, day: today.adding(days: -1), value: 8000),
            CheckIn(habitID: read.id, day: today, value: 1),
        ])
        #expect(completed[walk.id] == [today.adding(days: -1)])
        #expect(completed[read.id] == [today])
    }

    @Test func completionRateUsesOnlyDueDaysSinceTheStart() {
        let mwf = habit("Gym", .weekdays([.monday, .wednesday, .friday]), start: -13)
        // From 11-24 (Tue) to 12-07: due on 11-25, 11-27, 11-30, 12-02, 12-04, 12-07 = 6 days. Done 3.
        let completed: Set = [today, today.adding(days: -3), today.adding(days: -12)]
        let rate = Insights.completionRate(for: mwf, completed: completed, from: today.adding(days: -29), to: today)
        #expect(rate == 0.5)
    }

    @Test func weeklyRatesCapEachWeekAtTheTarget() {
        let weekly = habit("Swim", .timesPerWeek(2), start: -13)
        // Weeks from 11-23: 11-23 (Mon... ) contains start day 11-24. Done 4 times that week (capped at 2),
        // 0 times the next, 1 time this week: (2 + 0 + 1) / (2 * 3).
        let completed = Set([-13, -12, -11, -10, 0].map { today.adding(days: $0) })
        let rate = Insights.completionRate(for: weekly, completed: completed, from: today.adding(days: -13), to: today)
        #expect(rate == 0.5)
    }

    @Test func noDueDaysMeansNoRate() {
        let future = habit("Later", start: 5)
        #expect(Insights.completionRate(for: future, completed: [], from: today.adding(days: -6), to: today) == nil)
    }

    @Test func dailyScoresCountDueAndDone() {
        let read = habit("Read")
        let mondays = habit("Plan week", .weekdays([.monday]))
        let scores = Insights.dailyScores(
            habits: [read, mondays], completed: [read.id: [today], mondays.id: []],
            days: [today.adding(days: -1), today]
        )
        #expect(scores[0] == DayScore(day: today.adding(days: -1), due: 1, done: 0))
        #expect(scores[1] == DayScore(day: today, due: 2, done: 1))
    }

    @Test func weeklyHabitsStopBeingDueOnceTheWeekIsMet() {
        let weekly = habit("Swim", .timesPerWeek(1))
        // Done Monday. On Tuesday it is no longer due this week.
        let scores = Insights.dailyScores(habits: [weekly], completed: [weekly.id: [today]], days: [today, today.adding(days: 1)])
        #expect(scores[0] == DayScore(day: today, due: 1, done: 1))
        #expect(scores[1] == DayScore(day: today.adding(days: 1), due: 0, done: 0))
    }

    @Test func archivedHabitsAreLeftOut() {
        var old = habit("Old")
        old.isArchived = true
        let scores = Insights.dailyScores(habits: [old], completed: [:], days: [today])
        #expect(scores[0].due == 0)
        #expect(scores[0].rate == nil)
    }

    @Test func perfectDayRunToleratesAnUnfinishedToday() {
        let scores = [
            DayScore(day: today, due: 3, done: 1),
            DayScore(day: today.adding(days: -1), due: 3, done: 3),
            DayScore(day: today.adding(days: -2), due: 0, done: 0),
            DayScore(day: today.adding(days: -3), due: 2, done: 2),
            DayScore(day: today.adding(days: -4), due: 2, done: 1),
        ]
        #expect(Insights.perfectDayRun(scores, today: today) == 2)
    }

    @Test func weekdayRatesAverageByWeekday() {
        let scores = [
            DayScore(day: today, due: 2, done: 2),
            DayScore(day: today.adding(days: -7), due: 2, done: 0),
            DayScore(day: today.adding(days: 1), due: 4, done: 1),
        ]
        let rates = Insights.weekdayRates(scores)
        #expect(rates.map(\.weekday) == [.monday, .tuesday])
        #expect(rates[0].rate == 0.5)
        #expect(rates[1].rate == 0.25)
    }

    @Test func theFreePlanAllowsThreeHabits() {
        #expect(Plan.free.canAddHabit(activeHabitCount: 2))
        #expect(!Plan.free.canAddHabit(activeHabitCount: 3))
        #expect(Plan.pro.canAddHabit(activeHabitCount: 50))
        #expect(Plan.free.insightsWindowDays == 30)
        #expect(Plan.pro.insightsWindowDays == 365)
    }

    @Test func validationCatchesBadInput() {
        var draft = habit("  ")
        #expect(draft.validationMessage == "Give the habit a name.")
        draft.name = "Stretch"
        draft.schedule = .weekdays([])
        #expect(draft.validationMessage == "Pick at least one day.")
        draft.schedule = .daily
        draft.kind = .health(.steps, target: 0)
        #expect(draft.validationMessage == "Set a daily goal above zero.")
        draft.kind = .health(.steps, target: 6000)
        #expect(draft.validationMessage == nil)
    }

    @Test func schedulesDescribeThemselves() {
        #expect(Schedule.weekdays([.monday, .tuesday, .wednesday, .thursday, .friday]).summary == "Weekdays")
        #expect(Schedule.weekdays([.friday, .monday]).summary == "Mon, Fri")
        #expect(Schedule.timesPerWeek(3).summary == "3 times a week")
        #expect(HealthMetric.steps.format(8214) == "8,214 steps")
        #expect(HealthMetric.sleepHours.format(7.46) == "7.5 h")
        #expect(HealthMetric.sleepHours.format(8) == "8 h")
        #expect(HealthMetric.steps.formatProgress(5009, of: 8000) == "5,009 / 8,000 steps")
        #expect(HealthMetric.sleepHours.formatProgress(6.6, of: 7) == "6.6 / 7 h")
    }
}
