import Domain
import Foundation
import HealthData
import Persistence
import Purchases
import Reminders
import SwiftData
import Sync

/// Every outside dependency the app uses, in one value. Screens get it from `AppModel`; tests and
/// previews build one from fakes. Nothing reaches for a singleton.
public struct AppEnvironment: Sendable {
    public var repository: any HabitRepository
    public var health: any HealthDataClient
    public var purchases: any PurchasesClient
    public var reminders: any ReminderScheduler
    /// Nil when no backend is configured: the app runs fully on-device.
    public var account: (any AccountClient)?
    public var makeSyncEngine: (@Sendable (UserSession) -> SyncEngine)?
    public var preferences: Preferences
    public var now: @Sendable () -> Date
    public var calendar: Calendar
    public var weekStart: Weekday
    /// Demo mode: sample health data, a simulated store and sample habits.
    public var isDemo: Bool

    public init(
        repository: any HabitRepository, health: any HealthDataClient, purchases: any PurchasesClient,
        reminders: any ReminderScheduler, account: (any AccountClient)? = nil,
        makeSyncEngine: (@Sendable (UserSession) -> SyncEngine)? = nil, preferences: Preferences = Preferences(),
        now: @escaping @Sendable () -> Date = { .now }, calendar: Calendar = .current, weekStart: Weekday = .monday,
        isDemo: Bool = false
    ) {
        self.repository = repository
        self.health = health
        self.purchases = purchases
        self.reminders = reminders
        self.account = account
        self.makeSyncEngine = makeSyncEngine
        self.preferences = preferences
        self.now = now
        self.calendar = calendar
        self.weekStart = weekStart
        self.isDemo = isDemo
    }

    public var today: LocalDay { LocalDay(now(), calendar: calendar) }
}

extension AppEnvironment {
    /// The production setup. Supabase sync is added only when a configuration is present.
    public static func live(container: ModelContainer, supabase: SupabaseConfig?, weekStart: Weekday = .monday) -> AppEnvironment {
        let repository = SwiftDataHabitRepository(container: container)
        var environment = AppEnvironment(
            repository: repository, health: HealthKitClient(), purchases: StoreKitPurchasesClient(),
            reminders: NotificationReminderScheduler(), weekStart: weekStart
        )
        if let supabase {
            let client = supabase.makeClient()
            environment.account = SupabaseAccountClient(client: client)
            let remote = SupabaseRemoteStore(client: client)
            environment.makeSyncEngine = { session in
                SyncEngine(repository: repository, remote: remote, cursors: UserDefaultsCursorStore(), userID: session.userID)
            }
        }
        return environment
    }

    /// Demo mode for reviewers and UI tests: an in-memory or on-disk store, sample health data and
    /// a simulated App Store. `now` can be pinned so screenshots are reproducible.
    public static func demo(container: ModelContainer, now: @escaping @Sendable () -> Date = { .now }, calendar: Calendar = .current, preferences: Preferences = Preferences()) -> AppEnvironment {
        let today = LocalDay(now(), calendar: calendar)
        return AppEnvironment(
            repository: SwiftDataHabitRepository(container: container),
            health: DemoHealthDataClient(today: today),
            purchases: DemoPurchasesClient(),
            reminders: NoReminderScheduler(),
            preferences: preferences,
            now: now, calendar: calendar, isDemo: true
        )
    }
}

/// Small persisted settings. Backed by UserDefaults (thread-safe), injectable for tests.
public final class Preferences: @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public var healthConnected: Bool {
        get { defaults.bool(forKey: "health.connected") }
        set { defaults.set(newValue, forKey: "health.connected") }
    }

    public var demoSeeded: Bool {
        get { defaults.bool(forKey: "demo.seeded") }
        set { defaults.set(newValue, forKey: "demo.seeded") }
    }
}
