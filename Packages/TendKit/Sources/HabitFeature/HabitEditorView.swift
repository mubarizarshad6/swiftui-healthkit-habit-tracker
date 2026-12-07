import AppCore
import DesignSystem
import Domain
import SwiftUI

public struct HabitEditorView: View {
    @State private var model: HabitEditorModel
    @State private var confirmingDelete = false
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool

    public init(app: AppModel, habit: Habit? = nil, template: HabitTemplate? = nil) {
        _model = State(initialValue: HabitEditorModel(app: app, habit: habit, template: template))
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 14) {
                        HabitIcon(symbol: model.symbol, color: model.color, size: 48)
                        TextField("Habit name", text: $model.name)
                            .font(Typography.headline)
                            .focused($nameFocused)
                            .submitLabel(.done)
                            .accessibilityIdentifier("habit-name")
                    }
                    .padding(.vertical, 4)
                }

                Section("Track with") {
                    Picker("Track with", selection: $model.tracksHealth) {
                        Text("Check off myself").tag(false)
                        Text("Apple Health").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())

                    if model.tracksHealth {
                        Picker("Measure", selection: Binding(get: { model.metric }, set: { model.selectMetric($0) })) {
                            ForEach(HealthMetric.allCases, id: \.self) { metric in
                                Label(metric.title, systemImage: metric.symbol).tag(metric)
                            }
                        }
                        Stepper(value: $model.target, in: range(for: model.metric), step: step(for: model.metric)) {
                            HStack {
                                Text("Daily goal")
                                Spacer()
                                Text(model.metric.format(model.target))
                                    .font(Typography.smallNumber)
                                    .foregroundStyle(Palette.secondaryInk)
                            }
                        }
                    }
                }

                Section("How often") {
                    Picker("How often", selection: $model.frequency) {
                        ForEach(HabitEditorModel.Frequency.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())

                    switch model.frequency {
                    case .daily:
                        EmptyView()
                    case .weekdays:
                        WeekdayPicker(selection: $model.weekdays, color: model.color)
                    case .weekly:
                        Stepper(value: $model.timesPerWeek, in: 1...6) {
                            Text(model.timesPerWeek == 1 ? "Once a week" : "\(model.timesPerWeek) times a week")
                        }
                    }
                }

                Section("Look") {
                    ColorRow(selection: $model.color)
                    SymbolGrid(selection: $model.symbol, color: model.color)
                }

                Section {
                    Toggle("Remind me", isOn: $model.hasReminder.animation())
                    if model.hasReminder {
                        DatePicker("Time", selection: $model.reminderTime, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    if model.hasReminder, case .weekdays = model.schedule {
                        Text("Only on the days it's due.")
                    }
                }

                if !model.isNew {
                    Section {
                        Toggle("Archive", isOn: $model.isArchived)
                        Button("Delete habit", role: .destructive) { confirmingDelete = true }
                    } footer: {
                        Text("Archived habits keep their history but leave Today.")
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Palette.background)
            .navigationTitle(model.isNew ? "New habit" : "Edit habit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(model.isNew ? "Add" : "Save") {
                        Task { if await model.save() { dismiss() } }
                    }
                    .disabled(model.validationMessage != nil || model.isSaving)
                    .accessibilityIdentifier("save-habit")
                }
            }
            .safeAreaInset(edge: .bottom) {
                if let message = model.validationMessage, !model.name.isEmpty {
                    Text(message)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.accent)
                        .padding(8)
                }
            }
            .confirmationDialog("Delete this habit and its history?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    Task { if await model.delete() { dismiss() } }
                }
            }
            .alert("Something went wrong", isPresented: Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
            .onAppear { if model.isNew && model.name.isEmpty { nameFocused = true } }
        }
    }

    private func range(for metric: HealthMetric) -> ClosedRange<Double> {
        switch metric {
        case .steps: 1000...30000
        case .exerciseMinutes, .mindfulMinutes: 1...180
        case .activeEnergy: 50...2000
        case .sleepHours: 4...12
        }
    }

    private func step(for metric: HealthMetric) -> Double {
        switch metric {
        case .steps: 500
        case .exerciseMinutes, .mindfulMinutes: 5
        case .activeEnergy: 50
        case .sleepHours: 0.5
        }
    }
}

struct WeekdayPicker: View {
    @Binding var selection: Set<Weekday>
    var color: HabitColor

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Weekday.ordered(startingOn: .monday), id: \.self) { day in
                let on = selection.contains(day)
                Button {
                    if on { selection.remove(day) } else { selection.insert(day) }
                } label: {
                    Text(day.initial)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .foregroundStyle(on ? Color.white : Palette.ink)
                        .background(on ? color.color : Palette.raised, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.shortName)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

struct ColorRow: View {
    @Binding var selection: HabitColor

    var body: some View {
        HStack {
            ForEach(HabitColor.allCases, id: \.self) { color in
                Button { selection = color } label: {
                    Circle()
                        .fill(color.color)
                        .frame(width: 28, height: 28)
                        .overlay(Circle().strokeBorder(Palette.ink, lineWidth: selection == color ? 2.5 : 0).padding(-4))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(color.name)
                .accessibilityAddTraits(selection == color ? .isSelected : [])
            }
        }
        .padding(.vertical, 6)
    }
}

struct SymbolGrid: View {
    @Binding var selection: String
    var color: HabitColor

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 10) {
            ForEach(HabitSymbols.all, id: \.self) { symbol in
                Button { selection = symbol } label: {
                    Image(systemName: symbol)
                        .font(.system(size: 18, weight: .medium))
                        .frame(width: 42, height: 42)
                        .foregroundStyle(selection == symbol ? Color.white : Palette.secondaryInk)
                        .background(selection == symbol ? color.color : Palette.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(symbol.replacingOccurrences(of: ".", with: " "))
            }
        }
        .padding(.vertical, 6)
    }
}
