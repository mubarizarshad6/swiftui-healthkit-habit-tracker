import Foundation

/// Starting points offered when the user has no habits yet.
public struct HabitTemplate: Identifiable, Hashable, Sendable {
    public var id: String { name }
    public var name: String
    public var symbol: String
    public var color: HabitColor
    public var schedule: Schedule
    public var kind: HabitKind

    public func makeHabit(startDay: LocalDay, sortOrder: Int, now: Date = .now) -> Habit {
        Habit(name: name, symbol: symbol, color: color, schedule: schedule, kind: kind, sortOrder: sortOrder, startDay: startDay, updatedAt: now)
    }

    public static let suggestions: [HabitTemplate] = [
        HabitTemplate(name: "Walk 8,000 steps", symbol: "figure.walk", color: .moss, schedule: .daily, kind: .health(.steps, target: 8000)),
        HabitTemplate(name: "Sleep 7 hours", symbol: "bed.double", color: .plum, schedule: .daily, kind: .health(.sleepHours, target: 7)),
        HabitTemplate(name: "Read 20 minutes", symbol: "book", color: .tangerine, schedule: .daily, kind: .manual),
        HabitTemplate(name: "Meditate", symbol: "brain.head.profile", color: .lagoon, schedule: .daily, kind: .health(.mindfulMinutes, target: 10)),
        HabitTemplate(name: "Strength training", symbol: "dumbbell", color: .berry, schedule: .timesPerWeek(3), kind: .manual),
        HabitTemplate(name: "No phone after 10 pm", symbol: "moon.zzz", color: .slate, schedule: .weekdays([.sunday, .monday, .tuesday, .wednesday, .thursday]), kind: .manual),
    ]
}

/// Symbols offered in the habit editor.
public enum HabitSymbols {
    public static let all: [String] = [
        "checkmark", "book", "figure.walk", "figure.run", "dumbbell", "bicycle", "drop", "leaf",
        "bed.double", "moon.zzz", "brain.head.profile", "heart", "flame", "fork.knife", "cup.and.saucer",
        "pills", "music.note", "paintbrush", "pencil", "laptopcomputer", "phone.down", "sun.max",
        "figure.mind.and.body", "graduationcap",
    ]
}
