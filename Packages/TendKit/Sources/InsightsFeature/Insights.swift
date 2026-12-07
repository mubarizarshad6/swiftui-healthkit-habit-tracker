import AppCore
import Charts
import DesignSystem
import Domain
import Observation
import SwiftUI

public struct HabitRate: Identifiable, Hashable, Sendable {
    public var habit: Habit
    public var rate: Double
    public var streak: Streak
    public var id: UUID { habit.id }
}

public struct RatePoint: Identifiable, Hashable, Sendable {
    public var day: LocalDay
    public var rate: Double
    public var id: LocalDay { day }
}

@MainActor
@Observable
public final class InsightsModel {
    public enum Range: Int, CaseIterable, Identifiable {
        case week = 7, month = 30, quarter = 90, year = 365
        public var id: Int { rawValue }
        public var label: String {
            switch self {
            case .week: "7D"
            case .month: "30D"
            case .quarter: "90D"
            case .year: "1Y"
            }
        }
    }

    let app: AppModel
    public var range: Range = .month
    public private(set) var points: [RatePoint] = []
    public private(set) var weekdays: [WeekdayRate] = []
    public private(set) var habitRates: [HabitRate] = []
    public private(set) var overall: Double?
    public private(set) var perfectDays = 0
    public private(set) var bestStreak: Streak?
    public private(set) var isLoaded = false

    public init(app: AppModel) { self.app = app }

    /// Ranges beyond the plan's window open the paywall instead.
    public func select(_ newRange: Range) {
        if newRange.rawValue > app.plan.insightsWindowDays {
            app.paywall = .insightsHistory
        } else {
            range = newRange
        }
    }

    public func isLocked(_ option: Range) -> Bool { option.rawValue > app.plan.insightsWindowDays }

    public func load() async {
        let habits = app.habits
        let today = app.today
        let start = today.adding(days: -(range.rawValue - 1))
        let earliest = min(start, habits.map(\.startDay).min() ?? start)
        let checkIns = (try? await app.repository.checkIns(from: earliest, to: today)) ?? []
        let completed = Insights.completedDays(habits: habits, checkIns: checkIns)
        let days = start.through(today)
        let scores = Insights.dailyScores(habits: habits, completed: completed, days: days, weekStart: app.weekStart)

        let totals = scores.reduce(into: (done: 0, due: 0)) { $0.done += $1.done; $0.due += $1.due }
        overall = totals.due == 0 ? nil : Double(totals.done) / Double(totals.due)
        perfectDays = scores.filter(\.isPerfect).count
        weekdays = Insights.weekdayRates(scores, weekStart: app.weekStart)

        if range.rawValue <= 30 {
            points = scores.compactMap { score in score.rate.map { RatePoint(day: score.day, rate: $0) } }
        } else {
            // Long ranges are averaged by week so the chart stays readable.
            var weeks: [LocalDay: (done: Int, due: Int)] = [:]
            for score in scores {
                let week = score.day.startOfWeek(weekStart: app.weekStart)
                weeks[week, default: (0, 0)].done += score.done
                weeks[week, default: (0, 0)].due += score.due
            }
            points = weeks.keys.sorted().compactMap { week in
                guard let total = weeks[week], total.due > 0 else { return nil }
                return RatePoint(day: week, rate: Double(total.done) / Double(total.due))
            }
        }

        habitRates = habits.compactMap { habit in
            guard let rate = Insights.completionRate(for: habit, completed: completed[habit.id] ?? [], from: start, to: today, weekStart: app.weekStart) else { return nil }
            let streak = StreakCalculator.streak(for: habit, completed: completed[habit.id] ?? [], today: today, weekStart: app.weekStart)
            return HabitRate(habit: habit, rate: rate, streak: streak)
        }
        .sorted { $0.rate > $1.rate }
        bestStreak = habitRates.map(\.streak).filter { $0.unit == .days }.max { $0.current < $1.current }
        isLoaded = true
    }
}

public struct InsightsView: View {
    @State private var model: InsightsModel

    public init(app: AppModel) {
        _model = State(initialValue: InsightsModel(app: app))
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    rangePicker
                    if model.isLoaded && model.app.habits.isEmpty {
                        ContentUnavailableView("No habits yet", systemImage: "chart.bar", description: Text("Add a habit on Today and your progress shows up here."))
                            .padding(.top, 40)
                    } else {
                        HStack(spacing: 10) {
                            StatTile(value: model.overall.map(percent) ?? "–", label: "Completed")
                            StatTile(value: "\(model.perfectDays)", label: "Perfect days")
                            StatTile(value: model.bestStreak.map { "\($0.current)" } ?? "0", label: "Top streak")
                        }
                        trendCard
                        weekdayCard
                        habitsCard
                    }
                }
                .padding(20)
            }
            .background(Palette.background)
            .navigationTitle("Insights")
            .task(id: TaskKey(revision: model.app.revision, range: model.range, plan: model.app.plan)) { await model.load() }
        }
    }

    private struct TaskKey: Hashable {
        var revision: Int
        var range: InsightsModel.Range
        var plan: Plan
    }

    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }

    private var rangePicker: some View {
        HStack(spacing: 6) {
            ForEach(InsightsModel.Range.allCases) { option in
                Button { model.select(option) } label: {
                    HStack(spacing: 4) {
                        Text(option.label)
                        if model.isLocked(option) {
                            Image(systemName: "lock.fill").font(.caption2)
                        }
                    }
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .foregroundStyle(model.range == option ? Palette.onAccent : Palette.ink)
                    .background(model.range == option ? Palette.ink : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.label + (model.isLocked(option) ? ", Pro" : ""))
                .accessibilityAddTraits(model.range == option ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Palette.surface, in: Capsule())
    }

    private var trendCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(model.range.rawValue <= 30 ? "Daily completion" : "Weekly completion")
                .font(Typography.headline)
                .foregroundStyle(Palette.ink)
            Chart(model.points) { point in
                if model.range.rawValue <= 30 {
                    BarMark(x: .value("Day", point.day.startDate(in: model.app.calendar), unit: .day), y: .value("Done", point.rate))
                        .foregroundStyle(point.rate >= 1 ? Palette.success : Palette.accent)
                        .cornerRadius(3)
                } else {
                    AreaMark(x: .value("Week", point.day.startDate(in: model.app.calendar), unit: .weekOfYear), y: .value("Done", point.rate))
                        .foregroundStyle(LinearGradient(colors: [Palette.accent.opacity(0.35), Palette.accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Week", point.day.startDate(in: model.app.calendar), unit: .weekOfYear), y: .value("Done", point.rate))
                        .foregroundStyle(Palette.accent)
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2.5))
                }
            }
            .chartYScale(domain: 0...1)
            .chartYAxis {
                AxisMarks(values: [0, 0.5, 1]) { value in
                    AxisGridLine()
                    AxisValueLabel { Text(percent(value.as(Double.self) ?? 0)) }
                }
            }
            .frame(height: 190)
        }
        .card()
    }

    private var weekdayCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("By weekday")
                .font(Typography.headline)
                .foregroundStyle(Palette.ink)
            Chart(model.weekdays) { item in
                BarMark(x: .value("Weekday", item.weekday.shortName), y: .value("Done", item.rate))
                    .foregroundStyle(item.rate == model.weekdays.map(\.rate).max() ? Palette.accent : Palette.raised)
                    .cornerRadius(6)
                    .annotation(position: .top) {
                        Text(percent(item.rate)).font(.caption2.weight(.semibold)).foregroundStyle(Palette.secondaryInk)
                    }
            }
            .chartYScale(domain: 0...1.15)
            .chartYAxis(.hidden)
            .frame(height: 150)
        }
        .card()
    }

    private var habitsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Habits")
                .font(Typography.headline)
                .foregroundStyle(Palette.ink)
            ForEach(model.habitRates) { item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 10) {
                        HabitIcon(symbol: item.habit.symbol, color: item.habit.color, size: 28)
                        Text(item.habit.name)
                            .font(Typography.body)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                        Spacer()
                        Text(percent(item.rate))
                            .font(Typography.smallNumber)
                            .foregroundStyle(Palette.ink)
                    }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Palette.raised)
                            Capsule().fill(item.habit.color.color).frame(width: proxy.size.width * item.rate)
                        }
                    }
                    .frame(height: 6)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(item.habit.name), \(percent(item.rate)) done")
            }
        }
        .card()
    }
}
