import Foundation

/// How often a habit is due.
public enum Schedule: Hashable, Codable, Sendable {
    /// Every day.
    case daily
    /// Only on these weekdays (never empty).
    case weekdays(Set<Weekday>)
    /// Any days, as long as it happens this many times in the week (1...6).
    case timesPerWeek(Int)

    /// Whether the habit is due on `day`. Weekly targets can be done on any day.
    public func isDue(on day: LocalDay) -> Bool {
        switch self {
        case .daily, .timesPerWeek: true
        case .weekdays(let days): days.contains(day.weekday)
        }
    }

    public var summary: String {
        switch self {
        case .daily:
            return "Every day"
        case .weekdays(let days):
            if days == [.monday, .tuesday, .wednesday, .thursday, .friday] { return "Weekdays" }
            if days == [.saturday, .sunday] { return "Weekends" }
            if days.count == 7 { return "Every day" }
            return Weekday.ordered(startingOn: .monday).filter(days.contains).map(\.shortName).joined(separator: ", ")
        case .timesPerWeek(let count):
            return count == 1 ? "Once a week" : "\(count) times a week"
        }
    }

    /// True for schedules the editor accepts.
    public var isValid: Bool {
        switch self {
        case .daily: true
        case .weekdays(let days): !days.isEmpty
        case .timesPerWeek(let count): (1...6).contains(count)
        }
    }
}

/// Apple Health measurements a habit can track automatically, one total per day.
public enum HealthMetric: String, CaseIterable, Codable, Sendable {
    case steps
    case exerciseMinutes
    case activeEnergy
    case mindfulMinutes
    case sleepHours

    public var title: String {
        switch self {
        case .steps: "Steps"
        case .exerciseMinutes: "Exercise"
        case .activeEnergy: "Active energy"
        case .mindfulMinutes: "Mindful minutes"
        case .sleepHours: "Sleep"
        }
    }

    public var unit: String {
        switch self {
        case .steps: "steps"
        case .exerciseMinutes, .mindfulMinutes: "min"
        case .activeEnergy: "kcal"
        case .sleepHours: "h"
        }
    }

    public var defaultTarget: Double {
        switch self {
        case .steps: 8000
        case .exerciseMinutes: 30
        case .activeEnergy: 500
        case .mindfulMinutes: 10
        case .sleepHours: 7
        }
    }

    public var symbol: String {
        switch self {
        case .steps: "figure.walk"
        case .exerciseMinutes: "figure.run"
        case .activeEnergy: "flame"
        case .mindfulMinutes: "brain.head.profile"
        case .sleepHours: "bed.double"
        }
    }

    /// The number alone, e.g. "8,214" or "7.5".
    public func formatNumber(_ value: Double) -> String {
        switch self {
        case .sleepHours:
            let rounded = (value * 10).rounded() / 10
            return rounded == rounded.rounded() ? "\(Int(rounded))" : String(format: "%.1f", rounded)
        default:
            return Int(value.rounded()).formatted(.number)
        }
    }

    /// Progress toward a goal, e.g. "5,009 / 8,000 steps".
    public func formatProgress(_ value: Double, of target: Double) -> String {
        "\(formatNumber(value)) / \(format(target))"
    }

    /// Formats a daily value for display, e.g. "8,214 steps" or "7.5 h".
    public func format(_ value: Double) -> String {
        switch self {
        case .sleepHours:
            let rounded = (value * 10).rounded() / 10
            return rounded == rounded.rounded() ? "\(Int(rounded)) h" : String(format: "%.1f h", rounded)
        default:
            return "\(Int(value.rounded()).formatted(.number)) \(unit)"
        }
    }
}

/// Whether a habit is ticked by hand or filled in from Apple Health.
public enum HabitKind: Hashable, Codable, Sendable {
    case manual
    case health(HealthMetric, target: Double)

    public var metric: HealthMetric? {
        if case .health(let metric, _) = self { metric } else { nil }
    }
}

/// The palette a user picks a habit's color from. Rendering lives in DesignSystem.
public enum HabitColor: String, CaseIterable, Codable, Sendable {
    case tangerine, berry, plum, ocean, lagoon, moss, sun, slate
}

public struct ReminderTime: Hashable, Codable, Sendable {
    public var hour: Int
    public var minute: Int

    public init(hour: Int, minute: Int) {
        self.hour = hour
        self.minute = minute
    }
}

public struct Habit: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var name: String
    public var symbol: String
    public var color: HabitColor
    public var schedule: Schedule
    public var kind: HabitKind
    public var reminder: ReminderTime?
    public var sortOrder: Int
    /// The first day the habit counts. Days before it never break a streak or lower a rate.
    public var startDay: LocalDay
    public var isArchived: Bool
    public var updatedAt: Date

    public init(
        id: UUID = UUID(), name: String, symbol: String, color: HabitColor, schedule: Schedule = .daily,
        kind: HabitKind = .manual, reminder: ReminderTime? = nil, sortOrder: Int = 0, startDay: LocalDay,
        isArchived: Bool = false, updatedAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.color = color
        self.schedule = schedule
        self.kind = kind
        self.reminder = reminder
        self.sortOrder = sortOrder
        self.startDay = startDay
        self.isArchived = isArchived
        self.updatedAt = updatedAt
    }

    /// The value that counts as done for one day.
    public var dailyTarget: Double {
        if case .health(_, let target) = kind { target } else { 1 }
    }

    public func isComplete(value: Double) -> Bool { value >= dailyTarget }

    /// Fraction of the daily target reached, 0...1.
    public func progress(value: Double) -> Double { min(max(value / dailyTarget, 0), 1) }

    public func isDue(on day: LocalDay) -> Bool { day >= startDay && schedule.isDue(on: day) }
}

/// One habit's value on one day. Manual habits store 1 when ticked; health habits store the day's total.
public struct CheckIn: Hashable, Codable, Sendable {
    public var habitID: UUID
    public var day: LocalDay
    public var value: Double
    public var updatedAt: Date

    public init(habitID: UUID, day: LocalDay, value: Double, updatedAt: Date = .now) {
        self.habitID = habitID
        self.day = day
        self.value = value
        self.updatedAt = updatedAt
    }
}

extension Habit {
    /// Validation the editor shows inline. Returns nil when the habit can be saved.
    public var validationMessage: String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Give the habit a name." }
        if trimmed.count > 40 { return "Keep the name under 40 characters." }
        if !schedule.isValid { return "Pick at least one day." }
        if case .health(_, let target) = kind, !(target > 0) { return "Set a daily goal above zero." }
        return nil
    }
}
