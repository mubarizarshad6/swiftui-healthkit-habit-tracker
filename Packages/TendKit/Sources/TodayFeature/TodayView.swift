import AppCore
import DesignSystem
import Domain
import HabitFeature
import SwiftUI

public struct TodayView: View {
    @State private var model: TodayModel
    @State private var path: [UUID] = []

    public init(app: AppModel) {
        _model = State(initialValue: TodayModel(app: app))
    }

    public var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    WeekStrip(scores: model.week, selected: model.selectedDay, today: model.app.today, calendar: model.app.calendar) { day in
                        model.select(day)
                    }
                    if model.isLoaded && model.app.habits.isEmpty {
                        EmptyToday(onTemplate: { model.add($0) }, onCustom: { model.addHabit() })
                    } else {
                        dialCard
                        habitList(model.due, title: model.isViewingToday ? "Due today" : "Due that day")
                        if !model.notDue.isEmpty {
                            habitList(model.notDue, title: "Not due", dimmed: true)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 32)
            }
            .scrollIndicators(.hidden)
            .background(Palette.background)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add habit", systemImage: "plus") { model.addHabit() }
                        .accessibilityIdentifier("add-habit")
                }
            }
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { id in
                HabitDetailView(app: model.app, habitID: id)
            }
            .sheet(isPresented: $model.showingEditor) {
                HabitEditorView(app: model.app, template: model.templateToAdd)
            }
            .task(id: TaskKey(revision: model.app.revision, day: model.selectedDay)) {
                await model.load()
            }
            .alert("Something went wrong", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
        }
    }

    private struct TaskKey: Hashable {
        var revision: Int
        var day: LocalDay
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.selectedDay.startDate(in: model.app.calendar).formatted(.dateTime.weekday(.wide).month(.wide).day()))
                .font(Typography.caption)
                .foregroundStyle(Palette.secondaryInk)
                .textCase(nil)
            Text(model.isViewingToday ? "Today" : model.selectedDay.startDate(in: model.app.calendar).formatted(.dateTime.weekday(.wide)))
                .font(Typography.title)
                .foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.top, 4)
    }

    private var dialCard: some View {
        HStack(spacing: 20) {
            DayDial(
                segments: model.due.map { DayDial.Segment(id: $0.id, color: $0.habit.color, progress: $0.progress) },
                done: model.doneCount, total: model.due.count
            )
            .frame(width: 148, height: 148)
            VStack(alignment: .leading, spacing: 6) {
                Text(model.summary)
                    .font(Typography.headline)
                    .foregroundStyle(Palette.ink)
                let perfect = Insights.perfectDayRun(model.week, today: model.app.today)
                if perfect > 1 {
                    Label("\(perfect) perfect days in a row", systemImage: "sparkles")
                        .font(Typography.caption)
                        .foregroundStyle(Palette.accent)
                }
                Text("Tap a circle to check a habit off. Health goals fill in from Apple Health.")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .card(padding: 18)
    }

    private func habitList(_ rows: [TodayRow], title: String, dimmed: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(Typography.caption)
                .foregroundStyle(Palette.secondaryInk)
                .padding(.leading, 4)
            VStack(spacing: 0) {
                ForEach(rows) { row in
                    HabitRowView(row: row, dimmed: dimmed) {
                        Task { await model.toggle(row) }
                    } open: {
                        path.append(row.habit.id)
                    }
                    if row.id != rows.last?.id {
                        Divider().overlay(Palette.hairline).padding(.leading, 68)
                    }
                }
            }
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }
}

struct HabitRowView: View {
    var row: TodayRow
    var dimmed: Bool
    var toggle: () -> Void
    var open: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Button(action: open) {
                HStack(spacing: 14) {
                    HabitIcon(symbol: row.habit.symbol, color: row.habit.color)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.habit.name)
                            .font(Typography.headline)
                            .foregroundStyle(Palette.ink)
                            .lineLimit(1)
                        HStack(spacing: 8) {
                            StreakLabel(row.streak, compact: true)
                            Text(row.detail)
                                .font(Typography.caption)
                                .foregroundStyle(Palette.secondaryInk)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 8)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows history and settings")
            .accessibilityIdentifier("row-\(row.habit.name)")

            Button(action: toggle) {
                CheckMark(progress: row.progress, color: row.habit.color)
                    .padding(6)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!row.isManual)
            .sensoryFeedback(.success, trigger: row.isDone) { _, isDone in isDone }
            .accessibilityLabel(row.isDone ? "\(row.habit.name), done" : "\(row.habit.name), not done")
            .accessibilityHint(row.isManual ? "Double-tap to toggle" : "Filled in from Apple Health")
            .accessibilityIdentifier("check-\(row.habit.name)")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .opacity(dimmed ? 0.55 : 1)
    }
}

/// The last seven days. Each day shows how much got done; tapping a past day lets you fill it in.
struct WeekStrip: View {
    var scores: [DayScore]
    var selected: LocalDay
    var today: LocalDay
    var calendar: Calendar
    var onSelect: (LocalDay) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(scores) { score in
                Button { onSelect(score.day) } label: {
                    VStack(spacing: 6) {
                        Text(score.day.weekday.initial)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Palette.tertiaryInk)
                        ZStack {
                            Circle().stroke(Palette.raised, lineWidth: 3)
                            Circle()
                                .trim(from: 0, to: score.rate ?? 0)
                                .stroke(score.isPerfect ? Palette.success : Palette.accent, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                            Text("\(score.day.day)")
                                .font(.system(size: 13, weight: score.day == selected ? .bold : .medium, design: .rounded))
                                .foregroundStyle(score.day == selected ? Palette.background : Palette.ink)
                                .frame(width: 26, height: 26)
                                .background(score.day == selected ? Palette.ink : Color.clear, in: Circle())
                        }
                        .frame(width: 36, height: 36)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(score.day.startDate(in: calendar).formatted(.dateTime.weekday(.wide).day()))
                .accessibilityValue(score.rate.map { "\(Int($0 * 100)) percent done" } ?? "Nothing due")
                .accessibilityAddTraits(score.day == selected ? .isSelected : [])
            }
        }
        .padding(.vertical, 10)
        .card(padding: 8)
    }
}

struct EmptyToday: View {
    var onTemplate: (HabitTemplate) -> Void
    var onCustom: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Start with one habit")
                .font(Typography.headline)
                .foregroundStyle(Palette.ink)
            Text("Small and daily works best. Health goals check themselves off from Apple Health.")
                .font(Typography.caption)
                .foregroundStyle(Palette.secondaryInk)
            ForEach(HabitTemplate.suggestions) { template in
                Button { onTemplate(template) } label: {
                    HStack(spacing: 12) {
                        HabitIcon(symbol: template.symbol, color: template.color, size: 34)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(template.name).font(Typography.headline).foregroundStyle(Palette.ink)
                            Text(template.kind == .manual ? template.schedule.summary : "From Apple Health")
                                .font(Typography.caption).foregroundStyle(Palette.secondaryInk)
                        }
                        Spacer()
                        Image(systemName: "plus.circle.fill").foregroundStyle(Palette.accent).font(.title3)
                    }
                }
                .buttonStyle(.plain)
            }
            Button("Create your own", action: onCustom)
                .buttonStyle(.primary)
                .padding(.top, 4)
        }
        .card(padding: 18)
    }
}
