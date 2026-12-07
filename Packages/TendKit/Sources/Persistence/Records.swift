import Domain
import Foundation
import SwiftData

/// SwiftData rows. They stay inside this module: everything outside works with the Domain value types.
///
/// Enums with payloads (schedule, kind) are stored as small JSON blobs. SwiftData's support for
/// composite enum attributes has changed between OS releases; a blob is stable and easy to migrate.
@Model
final class HabitRecord {
    @Attribute(.unique) var id: UUID
    var name: String
    var symbol: String
    var colorRaw: String
    var scheduleJSON: Data
    var kindJSON: Data
    var reminderHour: Int?
    var reminderMinute: Int?
    var sortOrder: Int
    var startDayNumber: Int
    var isArchived: Bool
    var updatedAt: Date
    /// Set when the habit is deleted, so the deletion can sync. Deleted rows are hidden everywhere else.
    var deletedAt: Date?
    /// True when this row changed locally and the server has not confirmed it yet.
    var needsPush: Bool

    init(id: UUID, name: String, symbol: String, colorRaw: String, scheduleJSON: Data, kindJSON: Data,
         reminderHour: Int?, reminderMinute: Int?, sortOrder: Int, startDayNumber: Int, isArchived: Bool,
         updatedAt: Date, deletedAt: Date?, needsPush: Bool) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.colorRaw = colorRaw
        self.scheduleJSON = scheduleJSON
        self.kindJSON = kindJSON
        self.reminderHour = reminderHour
        self.reminderMinute = reminderMinute
        self.sortOrder = sortOrder
        self.startDayNumber = startDayNumber
        self.isArchived = isArchived
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.needsPush = needsPush
    }
}

@Model
final class CheckInRecord {
    /// "habitID|2026-12-07". One row per habit per day, which makes writes idempotent.
    @Attribute(.unique) var key: String
    var habitID: UUID
    var dayNumber: Int
    var value: Double
    var updatedAt: Date
    var deletedAt: Date?
    var needsPush: Bool

    init(key: String, habitID: UUID, dayNumber: Int, value: Double, updatedAt: Date, deletedAt: Date?, needsPush: Bool) {
        self.key = key
        self.habitID = habitID
        self.dayNumber = dayNumber
        self.value = value
        self.updatedAt = updatedAt
        self.deletedAt = deletedAt
        self.needsPush = needsPush
    }

    static func key(habitID: UUID, day: LocalDay) -> String { "\(habitID.uuidString)|\(day)" }
}

private func makeEncoder() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.outputFormatting = .sortedKeys
    return encoder
}

extension HabitRecord {
    convenience init(_ habit: Habit, needsPush: Bool, deletedAt: Date? = nil) throws {
        let encoder = makeEncoder()
        self.init(
            id: habit.id, name: habit.name, symbol: habit.symbol, colorRaw: habit.color.rawValue,
            scheduleJSON: try encoder.encode(habit.schedule), kindJSON: try encoder.encode(habit.kind),
            reminderHour: habit.reminder?.hour, reminderMinute: habit.reminder?.minute, sortOrder: habit.sortOrder,
            startDayNumber: habit.startDay.dayNumber, isArchived: habit.isArchived, updatedAt: habit.updatedAt,
            deletedAt: deletedAt, needsPush: needsPush
        )
    }

    func apply(_ habit: Habit) throws {
        let encoder = makeEncoder()
        name = habit.name
        symbol = habit.symbol
        colorRaw = habit.color.rawValue
        scheduleJSON = try encoder.encode(habit.schedule)
        kindJSON = try encoder.encode(habit.kind)
        reminderHour = habit.reminder?.hour
        reminderMinute = habit.reminder?.minute
        sortOrder = habit.sortOrder
        startDayNumber = habit.startDay.dayNumber
        isArchived = habit.isArchived
        updatedAt = habit.updatedAt
    }

    func toHabit() throws -> Habit {
        let decoder = JSONDecoder()
        var reminder: ReminderTime?
        if let hour = reminderHour, let minute = reminderMinute {
            reminder = ReminderTime(hour: hour, minute: minute)
        }
        return Habit(
            id: id, name: name, symbol: symbol, color: HabitColor(rawValue: colorRaw) ?? .ocean,
            schedule: try decoder.decode(Schedule.self, from: scheduleJSON),
            kind: try decoder.decode(HabitKind.self, from: kindJSON),
            reminder: reminder, sortOrder: sortOrder, startDay: LocalDay(dayNumber: startDayNumber),
            isArchived: isArchived, updatedAt: updatedAt
        )
    }
}

extension CheckInRecord {
    var checkIn: CheckIn {
        CheckIn(habitID: habitID, day: LocalDay(dayNumber: dayNumber), value: value, updatedAt: updatedAt)
    }
}
