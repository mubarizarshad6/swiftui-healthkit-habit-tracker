import Domain
import SwiftUI

/// A habit's symbol on a tinted rounded tile.
public struct HabitIcon: View {
    var symbol: String
    var color: HabitColor
    var size: CGFloat

    public init(symbol: String, color: HabitColor, size: CGFloat = 40) {
        self.symbol = symbol
        self.color = color
        self.size = size
    }

    public var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(color.color)
            .frame(width: size, height: size)
            .background(color.tint, in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// The round check control. Empty, partly filled (health goals in progress) or done.
public struct CheckMark: View {
    var progress: Double
    var color: HabitColor
    var size: CGFloat

    public init(progress: Double, color: HabitColor, size: CGFloat = 34) {
        self.progress = progress
        self.color = color
        self.size = size
    }

    private var isDone: Bool { progress >= 1 }

    public var body: some View {
        ZStack {
            Circle()
                .strokeBorder(Palette.hairline, lineWidth: 2.5)
            if !isDone, progress > 0 {
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(color.color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(1.25)
            }
            if isDone {
                Circle().fill(color.color)
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.42, weight: .bold))
                    .foregroundStyle(.white)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: size, height: size)
        .animation(.spring(duration: 0.3, bounce: 0.35), value: isDone)
        .animation(.easeOut(duration: 0.4), value: progress)
    }
}

/// Today's dial: one arc per habit due today, filled as each is done.
/// It is the screen's single strong visual, so it carries the date and the count in its center.
public struct DayDial: View {
    public struct Segment: Identifiable, Hashable {
        public var id: UUID
        public var color: HabitColor
        public var progress: Double

        public init(id: UUID, color: HabitColor, progress: Double) {
            self.id = id
            self.color = color
            self.progress = progress
        }
    }

    var segments: [Segment]
    var done: Int
    var total: Int
    var lineWidth: CGFloat

    public init(segments: [Segment], done: Int, total: Int, lineWidth: CGFloat = 16) {
        self.segments = segments
        self.done = done
        self.total = total
        self.lineWidth = lineWidth
    }

    public var body: some View {
        ZStack {
            if segments.isEmpty {
                Circle().stroke(Palette.raised, lineWidth: lineWidth)
            }
            ForEach(Array(segments.enumerated()), id: \.element.id) { index, segment in
                let span = 1 / Double(segments.count)
                let gap = segments.count > 1 ? min(0.012, span * 0.15) : 0
                let start = Double(index) * span + gap / 2
                let end = Double(index + 1) * span - gap / 2
                Circle()
                    .trim(from: start, to: end)
                    .stroke(Palette.raised, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                Circle()
                    .trim(from: start, to: start + (end - start) * min(max(segment.progress, 0), 1))
                    .stroke(segment.color.color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .opacity(segment.progress > 0 ? 1 : 0)
            }
            .rotationEffect(.degrees(-90))

            VStack(spacing: 0) {
                Text("\(done)")
                    .font(Typography.largeNumber)
                    .foregroundStyle(Palette.ink)
                    .contentTransition(.numericText())
                Text(total == 0 ? "nothing due" : "of \(total) done")
                    .font(Typography.caption)
                    .foregroundStyle(Palette.secondaryInk)
            }
        }
        .padding(lineWidth / 2)
        .animation(.spring(duration: 0.45, bounce: 0.2), value: segments)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(total == 0 ? "Nothing due today" : "\(done) of \(total) habits done today")
    }
}

/// "🔥 12 days" without the emoji: a flame symbol and the count.
public struct StreakLabel: View {
    var streak: Streak
    var compact: Bool

    public init(_ streak: Streak, compact: Bool = false) {
        self.streak = streak
        self.compact = compact
    }

    public var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "flame.fill")
                .foregroundStyle(streak.current > 0 ? Palette.accent : Palette.tertiaryInk)
            Text(compact ? "\(streak.current)" : streak.label)
                .font(Typography.smallNumber)
                .foregroundStyle(streak.current > 0 ? Palette.ink : Palette.tertiaryInk)
                .contentTransition(.numericText())
        }
        .font(.caption)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Streak \(streak.label)")
    }
}

/// A small, labelled statistic for detail screens.
public struct StatTile: View {
    var value: String
    var label: String

    public init(value: String, label: String) {
        self.value = value
        self.label = label
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(Typography.number)
                .foregroundStyle(Palette.ink)
            Text(label)
                .font(Typography.caption)
                .foregroundStyle(Palette.secondaryInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

/// A month of days as a grid of rounded cells, colored when the habit was done.
public struct MonthGrid: View {
    var month: LocalDay
    var completed: Set<LocalDay>
    var isDue: (LocalDay) -> Bool
    var today: LocalDay
    var color: HabitColor
    var weekStart: Weekday

    public init(month: LocalDay, completed: Set<LocalDay>, isDue: @escaping (LocalDay) -> Bool, today: LocalDay, color: HabitColor, weekStart: Weekday = .monday) {
        self.month = LocalDay(year: month.year, month: month.month, day: 1)
        self.completed = completed
        self.isDue = isDue
        self.today = today
        self.color = color
        self.weekStart = weekStart
    }

    private var days: [LocalDay?] {
        let first = month
        var day = first
        var result: [LocalDay?] = Array(repeating: nil, count: (first.weekday.rawValue - weekStart.rawValue + 7) % 7)
        while day.month == first.month {
            result.append(day)
            day = day.adding(days: 1)
        }
        return result
    }

    public var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(Weekday.ordered(startingOn: weekStart), id: \.self) { weekday in
                Text(weekday.initial)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Palette.tertiaryInk)
            }
            ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                if let day {
                    cell(day)
                } else {
                    Color.clear.frame(height: 30)
                }
            }
        }
    }

    @ViewBuilder
    private func cell(_ day: LocalDay) -> some View {
        let done = completed.contains(day)
        let future = day > today
        RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(done ? color.color : (isDue(day) && !future ? Palette.raised : Color.clear))
            .overlay {
                Text("\(day.day)")
                    .font(.caption2.weight(day == today ? .bold : .medium))
                    .foregroundStyle(done ? Color.white : (future ? Palette.tertiaryInk : Palette.secondaryInk))
            }
            .overlay {
                if day == today {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Palette.ink, lineWidth: 1.5)
                }
            }
            .frame(height: 30)
            .accessibilityLabel("\(day.description), \(done ? "done" : "not done")")
    }
}
