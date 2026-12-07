import AppCore
import Domain
import Foundation
import HabitFeature
import InsightsFeature
import PaywallFeature
import Persistence
import Testing
import TodayFeature

/// Screen logic tested against the real store (in memory) and demo services, with the clock
/// pinned to Monday 7 December 2026, 9:41 in Chicago.
@MainActor
@Suite("Screens")
struct FeatureTests {
    nonisolated static let now = ISO8601DateFormatter().date(from: "2026-12-07T15:41:00Z")!
    let today = LocalDay(year: 2026, month: 12, day: 7)

    func makeApp(seeded: Bool = true) async throws -> AppModel {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Chicago")!
        let defaults = UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
        let preferences = Preferences(defaults: defaults)
        preferences.demoSeeded = !seeded
        let container = try TendStore.makeContainer(inMemory: true)
        let app = AppModel(environment: .demo(container: container, now: { Self.now }, calendar: calendar, preferences: preferences))
        await app.start()
        return app
    }

    @Test func todayShowsWhatIsDueAndTicksManualHabits() async throws {
        let app = try await makeApp()
        let model = TodayModel(app: app)
        await model.load()

        // Monday: all six sample habits are due (the gym habit has not been done this week yet).
        #expect(model.due.map(\.habit.name).contains("Read 20 minutes"))
        #expect(model.due.count == 6)
        let read = try #require(model.due.first { $0.habit.name == "Read 20 minutes" })
        #expect(!read.isDone)
        // The sample data guarantees the last nine days; earlier days are random.
        #expect(read.streak.current >= 9)

        await model.toggle(read)
        await app.reloadHabits()
        await model.load()
        let ticked = try #require(model.due.first { $0.habit.name == "Read 20 minutes" })
        #expect(ticked.isDone)
        #expect(ticked.streak.current == read.streak.current + 1)
    }

    @Test func healthHabitsCannotBeTickedByHand() async throws {
        let app = try await makeApp()
        let model = TodayModel(app: app)
        await model.load()
        let walk = try #require(model.due.first { $0.habit.name == "Walk 8,000 steps" })
        #expect(!walk.isManual)
        let before = walk.value
        await model.toggle(walk)
        await model.load()
        #expect(model.due.first { $0.habit.name == "Walk 8,000 steps" }?.value == before)
    }

    @Test func pastDaysCanBeFilledIn() async throws {
        let app = try await makeApp(seeded: false)
        try await app.repository.save(Habit(name: "Floss", symbol: "checkmark", color: .ocean, startDay: today.adding(days: -5), updatedAt: Self.now))
        await app.reloadHabits()
        let model = TodayModel(app: app)
        model.select(today.adding(days: -2))
        await model.load()
        let row = try #require(model.due.first)
        await model.toggle(row)
        let checkIns = try await app.repository.checkIns(habitID: row.habit.id)
        #expect(checkIns.map(\.day) == [today.adding(days: -2)])

        // The future is not selectable.
        model.select(today.adding(days: 1))
        #expect(model.selectedDay == today.adding(days: -2))
    }

    @Test func theFreePlanLimitOpensThePaywall() async throws {
        let app = try await makeApp()
        #expect(app.plan == .free)
        let model = TodayModel(app: app)
        model.addHabit()
        #expect(app.paywall == .habitLimit)
        #expect(!model.showingEditor)
    }

    @Test func buyingProLiftsTheLimit() async throws {
        let app = try await makeApp()
        let paywall = PaywallModel(app: app, reason: .habitLimit)
        await paywall.load()
        #expect(paywall.selectedID == "tend.pro.yearly")
        #expect(await paywall.purchase())
        try await Task.sleep(for: .milliseconds(50))
        #expect(app.plan == .pro)
        #expect(app.canAddHabit)
    }

    @Test func theEditorValidatesAndSaves() async throws {
        let app = try await makeApp(seeded: false)
        let editor = HabitEditorModel(app: app)
        #expect(editor.validationMessage == "Give the habit a name.")
        editor.name = "Run"
        editor.frequency = .weekdays
        editor.weekdays = []
        #expect(editor.validationMessage == "Pick at least one day.")
        editor.weekdays = [.tuesday, .thursday]
        editor.tracksHealth = true
        editor.selectMetric(.exerciseMinutes)
        #expect(editor.target == 30)
        #expect(await editor.save())

        let saved = try await app.repository.habits()
        #expect(saved.count == 1)
        #expect(saved[0].schedule == .weekdays([.tuesday, .thursday]))
        #expect(saved[0].kind == .health(.exerciseMinutes, target: 30))
        #expect(saved[0].startDay == today)
    }

    @Test func templatesPrefillTheEditor() async throws {
        let app = try await makeApp(seeded: false)
        let template = HabitTemplate.suggestions.first { $0.name == "Strength training" }!
        let editor = HabitEditorModel(app: app, template: template)
        #expect(editor.name == "Strength training")
        #expect(editor.frequency == .weekly)
        #expect(editor.timesPerWeek == 3)
    }

    @Test func longInsightRangesArePro() async throws {
        let app = try await makeApp()
        let insights = InsightsModel(app: app)
        insights.select(.year)
        #expect(app.paywall == .insightsHistory)
        #expect(insights.range == .month)

        await insights.load()
        #expect(insights.points.count == 30)
        #expect(insights.habitRates.count == 6)
        #expect((insights.overall ?? 0) > 0.5)
    }

    @Test func habitDetailLoadsBeforeDecidingItIsMissing() async throws {
        let app = try await makeApp()
        let walk = try #require(app.habits.first { $0.name == "Walk 8,000 steps" })
        let detail = HabitDetailModel(app: app, habitID: walk.id)
        #expect(!detail.isLoaded)
        await detail.load()
        #expect(detail.isLoaded)
        #expect(detail.habit?.id == walk.id)
        #expect(detail.recentValues.count == 14)
        #expect(!detail.canGoForward)

        let missing = HabitDetailModel(app: app, habitID: UUID())
        await missing.load()
        #expect(missing.isLoaded && missing.habit == nil && !missing.wasDeleted)
    }

    @Test func healthTotalsBecomeCheckIns() async throws {
        let app = try await makeApp()
        let walk = try #require(app.habits.first { $0.name == "Walk 8,000 steps" })
        let checkIns = try await app.repository.checkIns(habitID: walk.id)
        #expect(checkIns.contains { $0.day == today })
        #expect(checkIns.count == 76)
    }
}
