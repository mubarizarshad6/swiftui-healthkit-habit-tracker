import Domain
import Foundation
import Observation
import Persistence
import Purchases
import Sync

public enum PaywallReason: String, Identifiable, Sendable {
    case habitLimit
    case insightsHistory
    case settings

    public var id: String { rawValue }

    public var message: String {
        switch self {
        case .habitLimit: "The free plan covers \(Plan.freeHabitLimit) habits. Pro removes the limit."
        case .insightsHistory: "Pro shows up to a year of history."
        case .settings: "Unlimited habits and a full year of insights."
        }
    }
}

/// App-wide state shared by every screen: the habit list, the plan, the account and sync.
/// Screen-specific state lives in each feature's own model.
@MainActor
@Observable
public final class AppModel {
    public let environment: AppEnvironment

    public private(set) var habits: [Habit] = []
    public private(set) var plan: Plan = .free
    public private(set) var session: UserSession?
    public private(set) var syncStatus: SyncStatus = .off
    public private(set) var today: LocalDay
    /// Bumped after every data change so screens know to reload.
    public private(set) var revision = 0
    public var paywall: PaywallReason?
    public var healthConnected: Bool {
        didSet { environment.preferences.healthConnected = healthConnected }
    }

    @ObservationIgnored private var syncEngine: SyncEngine?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var started = false

    public init(environment: AppEnvironment) {
        self.environment = environment
        self.today = environment.today
        self.healthConnected = environment.preferences.healthConnected || environment.isDemo
    }

    public var repository: any HabitRepository { environment.repository }
    public var calendar: Calendar { environment.calendar }
    public var weekStart: Weekday { environment.weekStart }
    public var now: Date { environment.now() }
    public var canSync: Bool { environment.account != nil }

    public var canAddHabit: Bool { plan.canAddHabit(activeHabitCount: habits.count) }

    /// Starts listening to data, purchase and account changes. Safe to call more than once.
    public func start() async {
        guard !started else { return }
        started = true

        if environment.isDemo, !environment.preferences.demoSeeded {
            try? await DemoData.seed(into: repository, health: environment.health, today: today, now: now, calendar: calendar)
            environment.preferences.demoSeeded = true
        }

        plan = await environment.purchases.currentPlan()
        await reloadHabits()
        await refreshHealth()

        tasks.append(Task { [weak self, repository] in
            for await _ in repository.changes() {
                await self?.reloadHabits()
            }
        })
        tasks.append(Task { [weak self, purchases = environment.purchases] in
            for await plan in purchases.planUpdates() {
                self?.plan = plan
            }
        })
        if let account = environment.account {
            session = await account.currentSession()
            await startSync()
            tasks.append(Task { [weak self] in
                for await session in account.sessionUpdates() {
                    guard let self, session != self.session else { continue }
                    self.session = session
                    await self.startSync()
                }
            })
        }
    }

    /// Called when the app comes to the foreground: the day may have changed, and the widget may
    /// have written check-ins from another process.
    public func didBecomeActive() async {
        today = environment.today
        await reloadHabits()
        await refreshHealth()
        await syncNow()
    }

    public func reloadHabits() async {
        habits = (try? await repository.habits()) ?? habits
        revision += 1
        await environment.reminders.reschedule(for: habits)
    }

    // MARK: Health

    public func connectHealth() async {
        let metrics = Set(habits.compactMap(\.kind.metric))
        try? await environment.health.requestAuthorization(for: metrics.isEmpty ? Set(HealthMetric.allCases) : metrics)
        healthConnected = true
        await refreshHealth()
    }

    /// Copies the last week of Apple Health totals into check-ins, so streaks, sync and the widget
    /// all see one source of truth.
    public func refreshHealth() async {
        guard healthConnected, environment.health.isAvailable else { return }
        let start = today.adding(days: -6)
        for habit in habits {
            guard case .health(let metric, _) = habit.kind else { continue }
            let first = max(start, habit.startDay)
            guard let totals = try? await environment.health.dailyTotals(metric, from: first, to: today, calendar: calendar) else { continue }
            for (day, value) in totals {
                try? await repository.setValue(value.roundedForStorage(metric), habitID: habit.id, day: day, at: now)
            }
        }
    }

    // MARK: Account and sync

    public func signInWithApple(idToken: String, nonce: String) async throws {
        guard let account = environment.account else { return }
        session = try await account.signInWithApple(idToken: idToken, nonce: nonce)
        await startSync()
    }

    public func signOut() async {
        try? await environment.account?.signOut()
        await syncEngine?.reset()
        session = nil
        await startSync()
    }

    public func deleteAccount() async throws {
        try await environment.account?.deleteAccount()
        await syncEngine?.reset()
        session = nil
        await startSync()
    }

    public func syncNow() async {
        guard let syncEngine else { return }
        try? await syncEngine.sync()
    }

    private func startSync() async {
        guard let session, let make = environment.makeSyncEngine else {
            syncEngine = nil
            syncStatus = .off
            return
        }
        let engine = make(session)
        syncEngine = engine
        tasks.append(Task { [weak self] in
            for await status in engine.statusUpdates() {
                self?.syncStatus = status
            }
        })
        await syncNow()
    }

    // MARK: Demo

    /// Wipes the store and seeds the sample habits again.
    public func resetDemoData() async {
        guard environment.isDemo else { return }
        try? await repository.deleteAllLocalData()
        try? await DemoData.seed(into: repository, health: environment.health, today: today, now: now, calendar: calendar)
        await reloadHabits()
    }

    // MARK: Plan

    public func setDemoPlan(_ plan: Plan) {
        guard environment.isDemo, let demo = environment.purchases as? DemoPlanSwitching else { return }
        demo.set(plan)
    }
}

/// Lets demo mode flip between Free and Pro without the App Store.
public protocol DemoPlanSwitching { func set(_ plan: Plan) }

extension DemoPurchasesClient: DemoPlanSwitching {}

extension Double {
    /// Health totals are stored at the precision people read them: whole steps, minutes and
    /// calories, and tenths of an hour for sleep. This avoids rewriting a row for every tiny change.
    func roundedForStorage(_ metric: HealthMetric) -> Double {
        metric == .sleepHours ? (self * 10).rounded() / 10 : rounded()
    }
}
