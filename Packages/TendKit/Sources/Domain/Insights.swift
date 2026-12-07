import Foundation

/// How a set of habits went on one day.
public struct DayScore: Hashable, Sendable, Identifiable {
    public var day: LocalDay
    public var due: Int
    public var done: Int

    public var id: LocalDay { day }
    /// 0...1, or nil when nothing was due.
    public var rate: Double? { due == 0 ? nil : Double(done) / Double(due) }
    public var isPerfect: Bool { due > 0 && done >= due }
}

public struct WeekdayRate: Hashable, Sendable, Identifiable {
    public var weekday: Weekday
    public var rate: Double
    public var id: Weekday { weekday }
}

/// Everything the charts need, derived from habits and check-ins. Pure, so it is tested directly.
public enum Insights {
    /// Completed days per habit. A day counts when its value reaches the habit's daily target.
    public static func completedDays(habits: [Habit], checkIns: [CheckIn]) -> [UUID: Set<LocalDay>] {
        let byID = Dictionary(uniqueKeysWithValues: habits.map { ($0.id, $0) })
        var result: [UUID: Set<LocalDay>] = [:]
        for checkIn in checkIns {
            guard let habit = byID[checkIn.habitID], habit.isComplete(value: checkIn.value) else { continue }
            result[habit.id, default: []].insert(checkIn.day)
        }
        return result
    }

    /// Day-by-day scores for `days`. Weekly-target habits count as due every day until the
    /// week's target is met, and as done on days they were done.
    public static func dailyScores(habits: [Habit], completed: [UUID: Set<LocalDay>], days: [LocalDay], weekStart: Weekday = .monday) -> [DayScore] {
        days.map { day in
            var due = 0
            var done = 0
            for habit in habits where !habit.isArchived {
                let doneToday = completed[habit.id]?.contains(day) ?? false
                if case .timesPerWeek(let target) = habit.schedule {
                    guard day >= habit.startDay else { continue }
                    let weekStartDay = day.startOfWeek(weekStart: weekStart)
                    let earlier = completed[habit.id]?.filter { $0 >= weekStartDay && $0 < day }.count ?? 0
                    if doneToday {
                        due += 1
                        done += 1
                    } else if earlier < target {
                        due += 1
                    }
                } else if habit.isDue(on: day) {
                    due += 1
                    if doneToday { done += 1 }
                }
            }
            return DayScore(day: day, due: due, done: done)
        }
    }

    /// Share of due days completed for one habit in `range`. Nil when nothing was due.
    public static func completionRate(for habit: Habit, completed: Set<LocalDay>, from start: LocalDay, to end: LocalDay, weekStart: Weekday = .monday) -> Double? {
        let first = max(start, habit.startDay)
        guard first <= end else { return nil }
        switch habit.schedule {
        case .daily, .weekdays:
            let due = first.through(end).filter { habit.isDue(on: $0) }
            guard !due.isEmpty else { return nil }
            return Double(due.filter(completed.contains).count) / Double(due.count)
        case .timesPerWeek(let target):
            var weeks: [LocalDay: Int] = [:]
            var week = first.startOfWeek(weekStart: weekStart)
            while week <= end {
                weeks[week] = 0
                week = week.adding(days: 7)
            }
            for day in completed where day >= first && day <= end {
                weeks[day.startOfWeek(weekStart: weekStart), default: 0] += 1
            }
            guard !weeks.isEmpty else { return nil }
            let total = weeks.values.reduce(0) { $0 + min($1, target) }
            return Double(total) / Double(target * weeks.count)
        }
    }

    /// Average completion by weekday over `scores`, in display order.
    public static func weekdayRates(_ scores: [DayScore], weekStart: Weekday = .monday) -> [WeekdayRate] {
        var sums: [Weekday: (done: Int, due: Int)] = [:]
        for score in scores where score.due > 0 {
            let current = sums[score.day.weekday] ?? (0, 0)
            sums[score.day.weekday] = (current.done + score.done, current.due + score.due)
        }
        return Weekday.ordered(startingOn: weekStart).compactMap { weekday in
            guard let sum = sums[weekday], sum.due > 0 else { return nil }
            return WeekdayRate(weekday: weekday, rate: Double(sum.done) / Double(sum.due))
        }
    }

    /// Perfect days in a row, ending today or yesterday (today may still be in progress).
    public static func perfectDayRun(_ scores: [DayScore], today: LocalDay) -> Int {
        var run = 0
        for score in scores.sorted(by: { $0.day > $1.day }) {
            if score.due == 0 { continue }
            if score.isPerfect {
                run += 1
            } else if score.day == today {
                continue
            } else {
                break
            }
        }
        return run
    }
}

/// What the free plan allows. Pro removes the limits.
public enum Plan: String, Sendable, Codable {
    case free
    case pro

    public static let freeHabitLimit = 3

    public func canAddHabit(activeHabitCount: Int) -> Bool {
        self == .pro || activeHabitCount < Self.freeHabitLimit
    }

    /// How many days back Insights can show.
    public var insightsWindowDays: Int { self == .pro ? 365 : 30 }
}
