import AppCore
import Domain
import Foundation
import Observation

@MainActor
@Observable
public final class HabitEditorModel {
    public enum Frequency: String, CaseIterable, Identifiable {
        case daily = "Every day"
        case weekdays = "Some days"
        case weekly = "Times a week"
        public var id: String { rawValue }
    }

    let app: AppModel
    let original: Habit?

    public var name: String
    public var symbol: String
    public var color: HabitColor
    public var frequency: Frequency
    public var weekdays: Set<Weekday>
    public var timesPerWeek: Int
    public var tracksHealth: Bool
    public var metric: HealthMetric
    public var target: Double
    public var hasReminder: Bool
    public var reminderTime: Date
    public var isArchived: Bool
    public private(set) var isSaving = false
    public var errorMessage: String?

    public var isNew: Bool { original == nil }

    public init(app: AppModel, habit: Habit? = nil, template: HabitTemplate? = nil) {
        self.app = app
        self.original = habit
        let source = habit ?? template?.makeHabit(startDay: app.today, sortOrder: app.habits.count, now: app.now)
        name = source?.name ?? ""
        symbol = source?.symbol ?? "checkmark"
        color = source?.color ?? HabitColor.allCases[app.habits.count % HabitColor.allCases.count]
        isArchived = source?.isArchived ?? false

        switch source?.schedule ?? .daily {
        case .daily:
            frequency = .daily
            weekdays = [.monday, .tuesday, .wednesday, .thursday, .friday]
            timesPerWeek = 3
        case .weekdays(let days):
            frequency = .weekdays
            weekdays = days
            timesPerWeek = 3
        case .timesPerWeek(let count):
            frequency = .weekly
            weekdays = [.monday, .tuesday, .wednesday, .thursday, .friday]
            timesPerWeek = count
        }

        switch source?.kind ?? .manual {
        case .manual:
            tracksHealth = false
            metric = .steps
            target = HealthMetric.steps.defaultTarget
        case .health(let healthMetric, let healthTarget):
            tracksHealth = true
            metric = healthMetric
            target = healthTarget
        }

        hasReminder = source?.reminder != nil
        let reminder = source?.reminder ?? ReminderTime(hour: 20, minute: 0)
        reminderTime = app.calendar.date(bySettingHour: reminder.hour, minute: reminder.minute, second: 0, of: app.now) ?? app.now
    }

    public var schedule: Schedule {
        switch frequency {
        case .daily: .daily
        case .weekdays: weekdays.count == 7 ? .daily : .weekdays(weekdays)
        case .weekly: .timesPerWeek(timesPerWeek)
        }
    }

    public var draft: Habit {
        var habit = original ?? Habit(name: "", symbol: symbol, color: color, sortOrder: app.habits.count, startDay: app.today)
        habit.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        habit.symbol = symbol
        habit.color = color
        habit.schedule = schedule
        habit.kind = tracksHealth ? .health(metric, target: target) : .manual
        habit.isArchived = isArchived
        if hasReminder {
            let parts = app.calendar.dateComponents([.hour, .minute], from: reminderTime)
            habit.reminder = ReminderTime(hour: parts.hour ?? 20, minute: parts.minute ?? 0)
        } else {
            habit.reminder = nil
        }
        habit.updatedAt = app.now
        return habit
    }

    public var validationMessage: String? { draft.validationMessage }

    public func selectMetric(_ newMetric: HealthMetric) {
        metric = newMetric
        target = newMetric.defaultTarget
        if name.isEmpty || HabitTemplate.suggestions.contains(where: { $0.name == name }) {
            symbol = newMetric.symbol
        }
    }

    /// Saves and returns true when the sheet can close.
    public func save() async -> Bool {
        guard validationMessage == nil else { return false }
        isSaving = true
        defer { isSaving = false }
        let habit = draft
        do {
            try await app.repository.save(habit)
            if habit.kind.metric != nil, !app.healthConnected {
                await app.connectHealth()
            } else if habit.kind.metric != nil {
                await app.refreshHealth()
            }
            if habit.reminder != nil {
                _ = await app.environment.reminders.requestPermission()
            }
            return true
        } catch {
            errorMessage = "Couldn't save the habit. Try again."
            return false
        }
    }

    public func delete() async -> Bool {
        guard let original else { return true }
        do {
            try await app.repository.deleteHabit(id: original.id, at: app.now)
            return true
        } catch {
            errorMessage = "Couldn't delete the habit. Try again."
            return false
        }
    }
}
