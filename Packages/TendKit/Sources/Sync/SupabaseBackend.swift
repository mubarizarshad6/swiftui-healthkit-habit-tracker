import Domain
import Foundation
import Persistence
import Supabase

public struct SupabaseConfig: Sendable {
    public var url: URL
    public var publishableKey: String

    public init(url: URL, publishableKey: String) {
        self.url = url
        self.publishableKey = publishableKey
    }

    /// Reads `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` from Info.plist (filled from Config.xcconfig).
    /// Returns nil when they are missing, and the app runs without accounts.
    public static func fromBundle(_ bundle: Bundle = .main) -> SupabaseConfig? {
        guard let urlString = bundle.object(forInfoDictionaryKey: "SUPABASE_URL") as? String,
              let key = bundle.object(forInfoDictionaryKey: "SUPABASE_PUBLISHABLE_KEY") as? String,
              !key.isEmpty, let url = URL(string: urlString), url.host() != nil
        else { return nil }
        return SupabaseConfig(url: url, publishableKey: key)
    }

    public func makeClient() -> SupabaseClient {
        SupabaseClient(supabaseURL: url, supabaseKey: publishableKey)
    }
}

public struct SupabaseAccountClient: AccountClient {
    private let client: SupabaseClient

    public init(client: SupabaseClient) { self.client = client }

    public func currentSession() async -> UserSession? {
        guard let session = try? await client.auth.session else { return nil }
        return UserSession(session)
    }

    public func sessionUpdates() -> AsyncStream<UserSession?> {
        let client = client
        return AsyncStream { continuation in
            let task = Task {
                for await change in client.auth.authStateChanges {
                    continuation.yield(change.session.map(UserSession.init))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    public func signInWithApple(idToken: String, nonce: String) async throws -> UserSession {
        let session = try await client.auth.signInWithIdToken(credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce))
        return UserSession(session)
    }

    public func signOut() async throws {
        try await client.auth.signOut()
    }

    public func deleteAccount() async throws {
        try await client.rpc("delete_my_account").execute()
        try? await client.auth.signOut()
    }
}

extension UserSession {
    init(_ session: Session) {
        self.init(userID: session.user.id, email: session.user.email)
    }
}

/// PostgREST implementation of `RemoteStore`. Row Level Security on the server limits every query
/// to the signed-in user's rows, so nothing here filters by user.
public struct SupabaseRemoteStore: RemoteStore {
    private let client: SupabaseClient

    public init(client: SupabaseClient) { self.client = client }

    public func push(_ changes: PendingChanges) async throws {
        // Habits first: a check-in's habit must exist before the server accepts the check-in.
        if !changes.habits.isEmpty {
            try await client.from("habits").upsert(changes.habits.map(HabitRow.init), onConflict: "id").execute()
        }
        if !changes.checkIns.isEmpty {
            try await client.from("check_ins").upsert(changes.checkIns.map(CheckInRow.init), onConflict: "habit_id,day").execute()
        }
    }

    public func pull(after cursor: String?, limit: Int) async throws -> RemotePage {
        let position = PullCursor(cursor)

        var habitQuery = client.from("habits").select()
        if let after = position.habits { habitQuery = habitQuery.gt("server_updated_at", value: after) }
        let habits: [HabitRow] = try await habitQuery.order("server_updated_at", ascending: true).limit(limit).execute().value

        var checkInQuery = client.from("check_ins").select()
        if let after = position.checkIns { checkInQuery = checkInQuery.gt("server_updated_at", value: after) }
        let checkIns: [CheckInRow] = try await checkInQuery.order("server_updated_at", ascending: true).limit(limit).execute().value

        let next = PullCursor(habits: habits.last?.serverUpdatedAt ?? position.habits, checkIns: checkIns.last?.serverUpdatedAt ?? position.checkIns)
        return RemotePage(
            changes: RemoteChanges(habits: try habits.map { try $0.synced() }, checkIns: checkIns.map { $0.synced() }),
            cursor: next.encoded,
            hasMore: habits.count == limit || checkIns.count == limit
        )
    }
}

/// One cursor per table, kept as the server's exact timestamp text so no precision is lost.
struct PullCursor: Equatable {
    var habits: String?
    var checkIns: String?

    init(habits: String?, checkIns: String?) {
        self.habits = habits
        self.checkIns = checkIns
    }

    init(_ encoded: String?) {
        let parts = (encoded ?? "").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        habits = parts.first.flatMap { $0.isEmpty ? nil : $0 }
        checkIns = parts.count > 1 && !parts[1].isEmpty ? parts[1] : nil
    }

    var encoded: String? {
        habits == nil && checkIns == nil ? nil : "\(habits ?? "")\n\(checkIns ?? "")"
    }
}

/// Wire format for `public.habits`. `server_updated_at` is set by the database and never sent.
struct HabitRow: Codable, Sendable {
    var id: UUID
    var name: String
    var symbol: String
    var color: String
    var schedule: Schedule
    var kind: HabitKind
    var reminderHour: Int?
    var reminderMinute: Int?
    var sortOrder: Int
    var startDay: LocalDay
    var isArchived: Bool
    var updatedAt: Date
    var deletedAt: Date?
    var serverUpdatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, name, symbol, color, schedule, kind
        case reminderHour = "reminder_hour", reminderMinute = "reminder_minute", sortOrder = "sort_order"
        case startDay = "start_day", isArchived = "is_archived", updatedAt = "updated_at", deletedAt = "deleted_at"
        case serverUpdatedAt = "server_updated_at"
    }

    init(_ item: SyncedHabit) {
        let habit = item.habit
        id = habit.id
        name = habit.name
        symbol = habit.symbol
        color = habit.color.rawValue
        schedule = habit.schedule
        kind = habit.kind
        reminderHour = habit.reminder?.hour
        reminderMinute = habit.reminder?.minute
        sortOrder = habit.sortOrder
        startDay = habit.startDay
        isArchived = habit.isArchived
        updatedAt = habit.updatedAt
        deletedAt = item.deletedAt
    }

    // Every object in a bulk upsert must have the same keys, and a cleared value must be sent as
    // null so it overwrites the old one, so optionals are always encoded.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(symbol, forKey: .symbol)
        try container.encode(color, forKey: .color)
        try container.encode(schedule, forKey: .schedule)
        try container.encode(kind, forKey: .kind)
        try container.encode(reminderHour, forKey: .reminderHour)
        try container.encode(reminderMinute, forKey: .reminderMinute)
        try container.encode(sortOrder, forKey: .sortOrder)
        try container.encode(startDay, forKey: .startDay)
        try container.encode(isArchived, forKey: .isArchived)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encode(deletedAt, forKey: .deletedAt)
    }

    func synced() throws -> SyncedHabit {
        var reminder: ReminderTime?
        if let reminderHour, let reminderMinute { reminder = ReminderTime(hour: reminderHour, minute: reminderMinute) }
        let habit = Habit(
            id: id, name: name, symbol: symbol, color: HabitColor(rawValue: color) ?? .ocean, schedule: schedule, kind: kind,
            reminder: reminder, sortOrder: sortOrder, startDay: startDay, isArchived: isArchived, updatedAt: updatedAt
        )
        return SyncedHabit(habit: habit, deletedAt: deletedAt)
    }
}

struct CheckInRow: Codable, Sendable {
    var habitID: UUID
    var day: LocalDay
    var value: Double
    var updatedAt: Date
    var deletedAt: Date?
    var serverUpdatedAt: String?

    enum CodingKeys: String, CodingKey {
        case habitID = "habit_id", day, value, updatedAt = "updated_at", deletedAt = "deleted_at", serverUpdatedAt = "server_updated_at"
    }

    init(_ item: SyncedCheckIn) {
        habitID = item.checkIn.habitID
        day = item.checkIn.day
        value = item.checkIn.value
        updatedAt = item.checkIn.updatedAt
        deletedAt = item.deletedAt
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(habitID, forKey: .habitID)
        try container.encode(day, forKey: .day)
        try container.encode(value, forKey: .value)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encode(deletedAt, forKey: .deletedAt)
    }

    func synced() -> SyncedCheckIn {
        SyncedCheckIn(checkIn: CheckIn(habitID: habitID, day: day, value: value, updatedAt: updatedAt), deletedAt: deletedAt)
    }
}
