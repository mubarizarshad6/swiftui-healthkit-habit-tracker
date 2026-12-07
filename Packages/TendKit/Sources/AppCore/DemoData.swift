import Domain
import Foundation
import HealthData
import Persistence

/// Sample habits with about ten weeks of believable history, for demo mode and screenshots.
/// Deterministic: the same `today` always produces the same data.
public enum DemoData {
    public static func habits(today: LocalDay, now: Date) -> [Habit] {
        [
            Habit(id: id(1), name: "Walk 8,000 steps", symbol: "figure.walk", color: .moss, kind: .health(.steps, target: 8000), sortOrder: 0, startDay: today.adding(days: -75), updatedAt: now),
            Habit(id: id(2), name: "Read 20 minutes", symbol: "book", color: .tangerine, reminder: ReminderTime(hour: 21, minute: 30), sortOrder: 1, startDay: today.adding(days: -75), updatedAt: now),
            Habit(id: id(3), name: "Meditate", symbol: "brain.head.profile", color: .lagoon, kind: .health(.mindfulMinutes, target: 10), sortOrder: 2, startDay: today.adding(days: -60), updatedAt: now),
            Habit(id: id(4), name: "Strength training", symbol: "dumbbell", color: .berry, schedule: .timesPerWeek(3), sortOrder: 3, startDay: today.adding(days: -60), updatedAt: now),
            Habit(id: id(5), name: "Sleep 7 hours", symbol: "bed.double", color: .plum, kind: .health(.sleepHours, target: 7), sortOrder: 4, startDay: today.adding(days: -45), updatedAt: now),
            Habit(id: id(6), name: "No phone after 10 pm", symbol: "moon.zzz", color: .slate, schedule: .weekdays([.sunday, .monday, .tuesday, .wednesday, .thursday]), sortOrder: 5, startDay: today.adding(days: -30), updatedAt: now),
        ]
    }

    public static func seed(into repository: any HabitRepository, health: any HealthDataClient, today: LocalDay, now: Date, calendar: Calendar) async throws {
        for habit in habits(today: today, now: now) {
            try await repository.save(habit)
            switch habit.kind {
            case .health(let metric, _):
                let totals = try await health.dailyTotals(metric, from: habit.startDay, to: today, calendar: calendar)
                for (day, value) in totals {
                    try await repository.setValue(value, habitID: habit.id, day: day, at: now)
                }
            case .manual:
                for day in habit.startDay.through(today.adding(days: -1)) where done(habit, on: day, today: today) {
                    try await repository.setValue(1, habitID: habit.id, day: day, at: now)
                }
            }
        }
    }

    /// Manual habits are done on most due days, with a clean run over the last week and a half so
    /// the streaks have something to show. Today is left open so there is something to tick.
    static func done(_ habit: Habit, on day: LocalDay, today: LocalDay) -> Bool {
        let recent = day >= today.adding(days: -9)
        switch habit.schedule {
        case .timesPerWeek:
            // Monday, Wednesday and Friday most weeks.
            let gym: Set<Weekday> = [.monday, .wednesday, .friday]
            return gym.contains(day.weekday) && (recent || noise(day.dayNumber, habit.sortOrder) < 0.85)
        default:
            guard habit.isDue(on: day) else { return false }
            return recent || noise(day.dayNumber, habit.sortOrder) < 0.8
        }
    }

    static func id(_ n: Int) -> UUID {
        UUID(uuidString: String(format: "7E4D0000-0000-4000-8000-%012d", n))!
    }

    static func noise(_ seed: Int, _ salt: Int) -> Double {
        var x = UInt64(bitPattern: Int64(seed &* 40503 &+ salt &* 7919))
        x ^= x >> 31
        x = x &* 0x9E3779B97F4A7C15
        x ^= x >> 29
        return Double(x % 1000) / 1000
    }
}
