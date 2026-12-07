import AppIntents
import DesignSystem
import Domain
import Persistence
import SwiftUI
import WidgetKit
import WidgetSupport

@main
struct TendWidgetBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "TendToday", intent: TodayWidgetConfiguration.self, provider: TodayProvider()) { entry in
            TodayWidgetEntryView(entry: entry)
                .containerBackground(Palette.surface, for: .widget)
                .widgetURL(URL(string: "tend://today"))
        }
        .configurationDisplayName("Today")
        .description("Today's habits. Tap a circle to check one off.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

/// The widget has no options yet; the intent exists so the timeline provider can be async.
struct TodayWidgetConfiguration: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Today"
}

struct TodayEntry: TimelineEntry {
    var date: Date
    var snapshot: WidgetSnapshot
}

struct TodayProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TodayEntry {
        TodayEntry(date: .now, snapshot: .placeholder(day: LocalDay(.now, calendar: .current)))
    }

    func snapshot(for configuration: TodayWidgetConfiguration, in context: Context) async -> TodayEntry {
        if context.isPreview { return placeholder(in: context) }
        return await load()
    }

    func timeline(for configuration: TodayWidgetConfiguration, in context: Context) async -> Timeline<TodayEntry> {
        let entry = await load()
        // Refresh just after midnight, when a new day's habits become due.
        let tomorrow = Calendar.current.startOfDay(for: .now).addingTimeInterval(24 * 3600 + 60)
        return Timeline(entries: [entry], policy: .after(tomorrow))
    }

    private func load() async -> TodayEntry {
        let today = LocalDay(.now, calendar: .current)
        guard let container = try? TendStore.makeContainer(name: TendStore.activeName, appGroup: TendStore.appGroup) else {
            return TodayEntry(date: .now, snapshot: WidgetSnapshot(day: today, habits: []))
        }
        let snapshot = await WidgetLoader.snapshot(repository: SwiftDataHabitRepository(container: container), today: today)
        return TodayEntry(date: .now, snapshot: snapshot)
    }
}

struct TodayWidgetEntryView: View {
    var entry: TodayEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        TodayWidgetView(snapshot: entry.snapshot, size: size) { habit in
            if habit.isManual {
                Button(intent: ToggleHabitIntent(habitID: habit.id)) {
                    CheckMark(progress: habit.progress, color: habit.color, size: 26)
                }
                .buttonStyle(.plain)
            } else {
                CheckMark(progress: habit.progress, color: habit.color, size: 26)
            }
        }
    }

    private var size: WidgetSize {
        switch family {
        case .systemSmall: .small
        case .systemLarge: .large
        default: .medium
        }
    }
}

/// Ticks or unticks a manual habit for today, straight from the widget.
struct ToggleHabitIntent: AppIntent {
    static let title: LocalizedStringResource = "Check off a habit"
    static let isDiscoverable = false

    @Parameter(title: "Habit ID")
    var habitID: String

    init() {}

    init(habitID: UUID) {
        self.habitID = habitID.uuidString
    }

    func perform() async throws -> some IntentResult {
        guard let id = UUID(uuidString: habitID) else { return .result() }
        let container = try TendStore.makeContainer(name: TendStore.activeName, appGroup: TendStore.appGroup)
        let repository = SwiftDataHabitRepository(container: container)
        let today = LocalDay(.now, calendar: .current)
        let isDone = try await repository.checkIns(from: today, to: today).contains { $0.habitID == id && $0.value >= 1 }
        try await repository.setValue(isDone ? nil : 1, habitID: id, day: today, at: .now)
        return .result()
    }
}
