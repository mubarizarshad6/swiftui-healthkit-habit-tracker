import Foundation

public struct Streak: Hashable, Sendable {
    public enum Unit: Sendable { case days, weeks }

    public var current: Int
    public var best: Int
    public var unit: Unit

    public init(current: Int, best: Int, unit: Unit) {
        self.current = current
        self.best = best
        self.unit = unit
    }

    public var label: String {
        switch unit {
        case .days: current == 1 ? "1 day" : "\(current) days"
        case .weeks: current == 1 ? "1 week" : "\(current) weeks"
        }
    }
}

/// Streak rules, kept in one place so the app, the widget and the tests agree.
///
/// - Only days the habit is due count. A Monday-only habit is not broken by Tuesday.
/// - Today is still in progress: if today is due and not done yet, the streak continues from yesterday.
/// - Ticking a habit on a day it was not due is fine, it just does not add to the streak.
/// - Weekly targets ("3 times a week") count whole weeks that met the target. The current week
///   counts once it reaches the target and does not break the streak while it is still in progress.
/// - Nothing before the habit's start day counts either way.
public enum StreakCalculator {
    /// Look back at most this far. Ten years of daily habits is far beyond any real streak.
    static let maxLookbackDays = 3650

    public static func streak(for habit: Habit, completed: Set<LocalDay>, today: LocalDay, weekStart: Weekday = .monday) -> Streak {
        switch habit.schedule {
        case .daily, .weekdays:
            return dailyStreak(habit: habit, completed: completed, today: today)
        case .timesPerWeek(let target):
            return weeklyStreak(habit: habit, target: target, completed: completed, today: today, weekStart: weekStart)
        }
    }

    private static func dailyStreak(habit: Habit, completed: Set<LocalDay>, today: LocalDay) -> Streak {
        let earliest = max(habit.startDay, today.adding(days: -maxLookbackDays))
        let dueDays = earliest.through(today).filter { habit.isDue(on: $0) }

        var best = 0
        var run = 0
        for day in dueDays {
            if completed.contains(day) {
                run += 1
                best = max(best, run)
            } else if day != today {
                run = 0
            }
        }
        // `run` now holds the streak ending today, where an unfinished today does not count as a miss.
        return Streak(current: run, best: best, unit: .days)
    }

    private static func weeklyStreak(habit: Habit, target: Int, completed: Set<LocalDay>, today: LocalDay, weekStart: Weekday) -> Streak {
        let thisWeek = today.startOfWeek(weekStart: weekStart)
        let firstWeek = max(habit.startDay, today.adding(days: -maxLookbackDays)).startOfWeek(weekStart: weekStart)

        var counts: [LocalDay: Int] = [:]
        for day in completed where day >= habit.startDay && day <= today {
            counts[day.startOfWeek(weekStart: weekStart), default: 0] += 1
        }

        var best = 0
        var run = 0
        var week = firstWeek
        while week <= thisWeek {
            let met = counts[week, default: 0] >= target
            if met {
                run += 1
                best = max(best, run)
            } else if week != thisWeek {
                run = 0
            }
            week = week.adding(days: 7)
        }
        return Streak(current: run, best: best, unit: .weeks)
    }
}
