import AppCore
import Charts
import DesignSystem
import Domain
import Observation
import SwiftUI

public struct DayValue: Identifiable, Hashable, Sendable {
    public var day: LocalDay
    public var value: Double
    public var id: LocalDay { day }
}

public struct WeekCount: Identifiable, Hashable, Sendable {
    public var weekStart: LocalDay
    public var done: Int
    public var id: LocalDay { weekStart }
}

@MainActor
@Observable
public final class HabitDetailModel {
    let app: AppModel
    let habitID: UUID

    public private(set) var habit: Habit?
    public private(set) var completed: Set<LocalDay> = []
    public private(set) var streak = Streak(current: 0, best: 0, unit: .days)
    public private(set) var rate30: Double?
    public private(set) var totalDone = 0
    public private(set) var recentValues: [DayValue] = []
    public private(set) var weeks: [WeekCount] = []
    /// True once a habit that was showing has been deleted (here or on another device).
    public private(set) var wasDeleted = false
    /// False until the first load finishes, so the screen never flashes "not found" while loading.
    public private(set) var isLoaded = false
    /// First day of the calendar grid: six weeks ending with the current week.
    public var gridStart: LocalDay
    public static let gridWeeks = 6

    public init(app: AppModel, habitID: UUID) {
        self.app = app
        self.habitID = habitID
        self.gridStart = app.today.startOfWeek(weekStart: app.weekStart).adding(days: -7 * (Self.gridWeeks - 1))
    }

    public func load() async {
        guard let habit = try? await app.repository.habit(id: habitID) else {
            if self.habit != nil { wasDeleted = true }
            self.habit = nil
            isLoaded = true
            return
        }
        let today = app.today
        let checkIns = (try? await app.repository.checkIns(habitID: habitID)) ?? []
        let done = Set(checkIns.filter { habit.isComplete(value: $0.value) }.map(\.day))
        let values = Dictionary(checkIns.map { ($0.day, $0.value) }, uniquingKeysWith: { _, last in last })

        self.habit = habit
        completed = done
        totalDone = done.count
        streak = StreakCalculator.streak(for: habit, completed: done, today: today, weekStart: app.weekStart)
        rate30 = Insights.completionRate(for: habit, completed: done, from: today.adding(days: -29), to: today, weekStart: app.weekStart)
        recentValues = today.adding(days: -13).through(today).map { DayValue(day: $0, value: values[$0] ?? 0) }

        let thisWeek = today.startOfWeek(weekStart: app.weekStart)
        weeks = (0..<12).reversed().map { back in
            let start = thisWeek.adding(days: -7 * back)
            let count = done.filter { $0 >= start && $0 <= start.adding(days: 6) }.count
            return WeekCount(weekStart: start, done: count)
        }
        isLoaded = true
    }

    public var gridEnd: LocalDay { gridStart.adding(days: 7 * Self.gridWeeks - 1) }

    public var canGoForward: Bool { gridEnd < app.today }

    public func moveGrid(by pages: Int) {
        gridStart = gridStart.adding(days: 7 * Self.gridWeeks * pages)
    }

    /// The most a week can count: 7, the weekday count, or the weekly target.
    public var weeklyTarget: Int {
        switch habit?.schedule {
        case .weekdays(let days)?: days.count
        case .timesPerWeek(let count)?: count
        default: 7
        }
    }
}

public struct HabitDetailView: View {
    @State private var model: HabitDetailModel
    @State private var editing = false
    @Environment(\.dismiss) private var dismiss

    public init(app: AppModel, habitID: UUID) {
        _model = State(initialValue: HabitDetailModel(app: app, habitID: habitID))
    }

    public var body: some View {
        ScrollView {
            if let habit = model.habit {
                VStack(alignment: .leading, spacing: 16) {
                    header(habit)
                    HStack(spacing: 10) {
                        StatTile(value: model.streak.label, label: "Current streak")
                        StatTile(value: "\(model.streak.best)", label: model.streak.unit == .days ? "Best (days)" : "Best (weeks)")
                        StatTile(value: model.rate30.map { "\(Int(($0 * 100).rounded()))%" } ?? "–", label: "Last 30 days")
                    }
                    calendarCard(habit)
                    chartCard(habit)
                }
                .padding(20)
            } else if model.isLoaded {
                ContentUnavailableView("Habit not found", systemImage: "questionmark.circle", description: Text("It may have been deleted on another device."))
                    .padding(.top, 80)
            }
        }
        .background(Palette.background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Edit") { editing = true }
                    .disabled(model.habit == nil)
                    .accessibilityIdentifier("edit-habit")
            }
        }
        .sheet(isPresented: $editing) {
            if let habit = model.habit {
                HabitEditorView(app: model.app, habit: habit)
            }
        }
        .onChange(of: model.wasDeleted) { _, deleted in
            if deleted { dismiss() }
        }
        .task(id: model.app.revision) { await model.load() }
    }

    private func header(_ habit: Habit) -> some View {
        HStack(spacing: 14) {
            HabitIcon(symbol: habit.symbol, color: habit.color, size: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(habit.name)
                    .font(Typography.title)
                    .foregroundStyle(Palette.ink)
                    .lineLimit(2)
                Text(subtitle(habit))
                    .font(Typography.caption)
                    .foregroundStyle(Palette.secondaryInk)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func subtitle(_ habit: Habit) -> String {
        var parts = [habit.schedule.summary]
        if case .health(let metric, let target) = habit.kind {
            parts.append("\(metric.format(target)) from Apple Health")
        }
        if let reminder = habit.reminder {
            let date = model.app.calendar.date(bySettingHour: reminder.hour, minute: reminder.minute, second: 0, of: model.app.now) ?? model.app.now
            parts.append("Reminder \(date.formatted(date: .omitted, time: .shortened))")
        }
        return parts.joined(separator: ", ")
    }

    private var rangeTitle: String {
        let calendar = model.app.calendar
        let start = model.gridStart.startDate(in: calendar).formatted(.dateTime.month(.abbreviated).day())
        let end = model.gridEnd.startDate(in: calendar).formatted(.dateTime.month(.abbreviated).day())
        return "\(start) – \(end)"
    }

    private func calendarCard(_ habit: Habit) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(rangeTitle)
                    .font(Typography.headline)
                    .foregroundStyle(Palette.ink)
                Spacer()
                Button("Earlier", systemImage: "chevron.left") { model.moveGrid(by: -1) }
                    .labelStyle(.iconOnly)
                Button("Later", systemImage: "chevron.right") { model.moveGrid(by: 1) }
                    .labelStyle(.iconOnly)
                    .disabled(!model.canGoForward)
            }
            .tint(Palette.ink)
            CalendarGrid(start: model.gridStart, weeks: HabitDetailModel.gridWeeks, completed: model.completed, isDue: { habit.isDue(on: $0) }, today: model.app.today, color: habit.color, weekStart: model.app.weekStart)
        }
        .card()
    }

    @ViewBuilder
    private func chartCard(_ habit: Habit) -> some View {
        if case .health(let metric, let target) = habit.kind {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Last 14 days")
                        .font(Typography.headline)
                        .foregroundStyle(Palette.ink)
                    Text("Dashed line: goal of \(metric.format(target))")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.secondaryInk)
                }
                Chart {
                    ForEach(model.recentValues) { item in
                        BarMark(x: .value("Day", item.day.startDate(in: model.app.calendar), unit: .day), y: .value(metric.title, item.value))
                            .foregroundStyle(item.value >= target ? habit.color.color : habit.color.color.opacity(0.35))
                            .cornerRadius(4)
                    }
                    RuleMark(y: .value("Goal", target))
                        .foregroundStyle(Palette.ink.opacity(0.6))
                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: 2)) { _ in
                        AxisValueLabel(format: .dateTime.day(), centered: true)
                    }
                }
                .frame(height: 180)
                .accessibilityLabel("Daily \(metric.title.lowercased()) for the last 14 days")
            }
            .card()
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("Last 12 weeks")
                    .font(Typography.headline)
                    .foregroundStyle(Palette.ink)
                Chart(model.weeks) { week in
                    BarMark(x: .value("Week", week.weekStart.startDate(in: model.app.calendar), unit: .weekOfYear), y: .value("Times done", week.done))
                        .foregroundStyle(week.done >= model.weeklyTarget ? habit.color.color : habit.color.color.opacity(0.45))
                        .cornerRadius(4)
                }
                .chartYScale(domain: 0...max(model.weeklyTarget, model.weeks.map(\.done).max() ?? 0))
                .chartXAxis {
                    AxisMarks(values: .stride(by: .weekOfYear, count: 3)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day(), centered: true)
                    }
                }
                .frame(height: 180)
                Text("\(model.totalDone) times in total")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.secondaryInk)
            }
            .card()
        }
    }
}
