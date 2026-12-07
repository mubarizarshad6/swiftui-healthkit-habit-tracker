import AppCore
import Domain
import Foundation
import Observation

public struct TodayRow: Identifiable, Hashable, Sendable {
    public var habit: Habit
    public var value: Double
    public var isDone: Bool
    public var progress: Double
    public var streak: Streak
    public var detail: String
    /// Health habits are filled in by Apple Health, so their check mark is not tappable.
    public var isManual: Bool { habit.kind == .manual }
    public var id: UUID { habit.id }
}

@MainActor
@Observable
public final class TodayModel {
    public let app: AppModel
    public var selectedDay: LocalDay
    public private(set) var due: [TodayRow] = []
    public private(set) var notDue: [TodayRow] = []
    public private(set) var week: [DayScore] = []
    public private(set) var isLoaded = false
    public var showingEditor = false
    public var templateToAdd: HabitTemplate?
    public var errorMessage: String?

    public init(app: AppModel) {
        self.app = app
        self.selectedDay = app.today
    }

    public var isViewingToday: Bool { selectedDay == app.today }
    public var doneCount: Int { due.filter(\.isDone).count }

    public var summary: String {
        guard !due.isEmpty else { return isViewingToday ? "Nothing due today" : "Nothing was due" }
        let left = due.count - doneCount
        if left == 0 { return isViewingToday ? "All done for today" : "All done that day" }
        return left == 1 ? "1 habit left" : "\(left) habits left"
    }

    public func load() async {
        let habits = app.habits
        let today = app.today
        if selectedDay > today { selectedDay = today }
        let earliest = max(habits.map(\.startDay).min() ?? today, today.adding(days: -StreakCalculatorLookback.days))
        let checkIns = (try? await app.repository.checkIns(from: earliest, to: today)) ?? []
        let completed = Insights.completedDays(habits: habits, checkIns: checkIns)
        var values: [UUID: [LocalDay: Double]] = [:]
        for checkIn in checkIns { values[checkIn.habitID, default: [:]][checkIn.day] = checkIn.value }

        var dueRows: [TodayRow] = []
        var otherRows: [TodayRow] = []
        let day = selectedDay
        for habit in habits where day >= habit.startDay {
            let value = values[habit.id]?[day] ?? 0
            let done = completed[habit.id]?.contains(day) ?? false
            let row = TodayRow(
                habit: habit, value: value, isDone: done, progress: habit.progress(value: value),
                streak: StreakCalculator.streak(for: habit, completed: completed[habit.id] ?? [], today: today, weekStart: app.weekStart),
                detail: detail(for: habit, value: value, day: day, completed: completed[habit.id] ?? [])
            )
            if isDue(habit, on: day, completed: completed[habit.id] ?? []) || done {
                dueRows.append(row)
            } else {
                otherRows.append(row)
            }
        }
        due = dueRows
        notDue = otherRows
        week = Insights.dailyScores(habits: habits, completed: completed, days: today.adding(days: -6).through(today), weekStart: app.weekStart)
        isLoaded = true
    }

    /// Ticks or unticks a manual habit for the selected day.
    public func toggle(_ row: TodayRow) async {
        guard row.isManual else { return }
        do {
            try await app.repository.setValue(row.isDone ? nil : 1, habitID: row.habit.id, day: selectedDay, at: app.now)
        } catch {
            errorMessage = "Couldn't save that. Try again."
        }
    }

    public func addHabit() {
        if app.canAddHabit {
            templateToAdd = nil
            showingEditor = true
        } else {
            app.paywall = .habitLimit
        }
    }

    public func add(_ template: HabitTemplate) {
        if app.canAddHabit {
            templateToAdd = template
            showingEditor = true
        } else {
            app.paywall = .habitLimit
        }
    }

    public func select(_ day: LocalDay) {
        guard day <= app.today else { return }
        selectedDay = day
    }

    private func isDue(_ habit: Habit, on day: LocalDay, completed: Set<LocalDay>) -> Bool {
        if case .timesPerWeek(let target) = habit.schedule {
            let start = day.startOfWeek(weekStart: app.weekStart)
            return completed.filter { $0 >= start && $0 < day }.count < target
        }
        return habit.isDue(on: day)
    }

    private func detail(for habit: Habit, value: Double, day: LocalDay, completed: Set<LocalDay>) -> String {
        switch habit.kind {
        case .health(let metric, let target):
            return "\(metric.format(value)) of \(metric.format(target))"
        case .manual:
            if case .timesPerWeek(let target) = habit.schedule {
                let start = day.startOfWeek(weekStart: app.weekStart)
                let count = completed.filter { $0 >= start && $0 <= start.adding(days: 6) }.count
                return "\(min(count, target)) of \(target) this week"
            }
            return habit.schedule.summary
        }
    }
}

/// How far back Today looks to work out streaks.
enum StreakCalculatorLookback {
    static let days = 3650
}
