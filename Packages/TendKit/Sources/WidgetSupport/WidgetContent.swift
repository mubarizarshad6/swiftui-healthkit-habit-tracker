import DesignSystem
import Domain
import Foundation
import Persistence
import SwiftUI

/// What the widget shows for one habit.
public struct WidgetHabit: Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var symbol: String
    public var color: HabitColor
    public var progress: Double
    public var isDone: Bool
    public var isManual: Bool
}

public struct WidgetSnapshot: Hashable, Sendable {
    public var day: LocalDay
    public var habits: [WidgetHabit]

    public var done: Int { habits.filter(\.isDone).count }

    public init(day: LocalDay, habits: [WidgetHabit]) {
        self.day = day
        self.habits = habits
    }

    public static func placeholder(day: LocalDay) -> WidgetSnapshot {
        WidgetSnapshot(day: day, habits: [
            WidgetHabit(id: UUID(), name: "Walk 8,000 steps", symbol: "figure.walk", color: .moss, progress: 0.7, isDone: false, isManual: false),
            WidgetHabit(id: UUID(), name: "Read 20 minutes", symbol: "book", color: .tangerine, progress: 1, isDone: true, isManual: true),
            WidgetHabit(id: UUID(), name: "Meditate", symbol: "brain.head.profile", color: .lagoon, progress: 1, isDone: true, isManual: false),
            WidgetHabit(id: UUID(), name: "Strength training", symbol: "dumbbell", color: .berry, progress: 0, isDone: false, isManual: true),
        ])
    }
}

/// Builds the widget's snapshot from the shared store, with the same rules as Today.
public enum WidgetLoader {
    public static func snapshot(repository: any HabitRepository, today: LocalDay, weekStart: Weekday = .monday) async -> WidgetSnapshot {
        let habits = (try? await repository.habits()) ?? []
        let checkIns = (try? await repository.checkIns(from: today.startOfWeek(weekStart: weekStart), to: today)) ?? []
        let completed = Insights.completedDays(habits: habits, checkIns: checkIns)
        let values = Dictionary(checkIns.filter { $0.day == today }.map { ($0.habitID, $0.value) }, uniquingKeysWith: { _, last in last })

        let rows: [WidgetHabit] = habits.compactMap { habit in
            let done = completed[habit.id]?.contains(today) ?? false
            let due: Bool
            if case .timesPerWeek(let target) = habit.schedule {
                let start = today.startOfWeek(weekStart: weekStart)
                due = today >= habit.startDay && (completed[habit.id]?.filter { $0 >= start && $0 < today }.count ?? 0) < target
            } else {
                due = habit.isDue(on: today)
            }
            guard due || done else { return nil }
            let value = values[habit.id] ?? 0
            return WidgetHabit(id: habit.id, name: habit.name, symbol: habit.symbol, color: habit.color, progress: habit.progress(value: value), isDone: done, isManual: habit.kind == .manual)
        }
        return WidgetSnapshot(day: today, habits: rows)
    }
}

/// The widget's layout. The check control is injected so the widget extension can wrap it in an
/// App Intent button while tests and previews render it plain.
public enum WidgetSize: Sendable { case small, medium, large }

public struct TodayWidgetView<Check: View>: View {
    var data: WidgetSnapshot
    var size: WidgetSize
    var check: (WidgetHabit) -> Check

    public init(snapshot: WidgetSnapshot, size: WidgetSize, @ViewBuilder check: @escaping (WidgetHabit) -> Check) {
        self.data = snapshot
        self.size = size
        self.check = check
    }

    private var limit: Int {
        switch size {
        case .small: 0
        case .medium: 4
        case .large: 8
        }
    }

    public var body: some View {
        switch size {
        case .small: small
        case .medium, .large: list
        }
    }

    private var small: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Today")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Palette.secondaryInk)
            DayDial(
                segments: data.habits.map { DayDial.Segment(id: $0.id, color: $0.color, progress: $0.progress) },
                done: data.done, total: data.habits.count, lineWidth: 10
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Today")
                    .font(.headline)
                    .foregroundStyle(Palette.ink)
                Spacer()
                Text("\(data.done) of \(data.habits.count)")
                    .font(Typography.smallNumber)
                    .foregroundStyle(Palette.secondaryInk)
            }
            if data.habits.isEmpty {
                Spacer()
                Text("Nothing due today.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.secondaryInk)
                Spacer()
            } else {
                ForEach(data.habits.prefix(limit)) { habit in
                    HStack(spacing: 10) {
                        HabitIcon(symbol: habit.symbol, color: habit.color, size: 26)
                        Text(habit.name)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        check(habit)
                    }
                }
                if data.habits.count > limit {
                    Text("+\(data.habits.count - limit) more")
                        .font(.caption)
                        .foregroundStyle(Palette.secondaryInk)
                }
                Spacer(minLength: 0)
            }
        }
    }
}
