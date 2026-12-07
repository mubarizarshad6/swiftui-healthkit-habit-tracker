import Domain
import Foundation

/// The app's only way to read and write habits. Screens, the widget and sync all go through it.
public protocol HabitRepository: Sendable {
    func habits(includeArchived: Bool) async throws -> [Habit]
    func habit(id: UUID) async throws -> Habit?
    /// Inserts or updates. The caller sets `updatedAt`; the change is queued for sync.
    func save(_ habit: Habit) async throws
    /// Deletes a habit and its check-ins. Kept as tombstones until sync confirms them.
    func deleteHabit(id: UUID, at date: Date) async throws
    /// Rewrites sort order to match `ids`.
    func reorder(_ ids: [UUID], at date: Date) async throws

    func checkIns(from start: LocalDay, to end: LocalDay) async throws -> [CheckIn]
    func checkIns(habitID: UUID) async throws -> [CheckIn]
    /// Sets one habit's value for one day. `nil` removes it. Writing the same value twice is a no-op.
    func setValue(_ value: Double?, habitID: UUID, day: LocalDay, at date: Date) async throws

    /// Fires after every local write or applied remote change.
    func changes() -> AsyncStream<Void>

    // Sync support.
    func pendingChanges() async throws -> PendingChanges
    func markPushed(_ pushed: PendingChanges) async throws
    func applyRemote(_ changes: RemoteChanges) async throws
    func deleteAllLocalData() async throws
}

public extension HabitRepository {
    func habits() async throws -> [Habit] { try await habits(includeArchived: false) }
}

/// A habit row as sync sees it, including deletions.
public struct SyncedHabit: Hashable, Sendable {
    public var habit: Habit
    public var deletedAt: Date?

    public init(habit: Habit, deletedAt: Date?) {
        self.habit = habit
        self.deletedAt = deletedAt
    }
}

public struct SyncedCheckIn: Hashable, Sendable {
    public var checkIn: CheckIn
    public var deletedAt: Date?

    public init(checkIn: CheckIn, deletedAt: Date?) {
        self.checkIn = checkIn
        self.deletedAt = deletedAt
    }
}

/// Local rows waiting to be sent to the server.
public struct PendingChanges: Hashable, Sendable {
    public var habits: [SyncedHabit]
    public var checkIns: [SyncedCheckIn]

    public init(habits: [SyncedHabit] = [], checkIns: [SyncedCheckIn] = []) {
        self.habits = habits
        self.checkIns = checkIns
    }

    public var isEmpty: Bool { habits.isEmpty && checkIns.isEmpty }
}

/// Rows the server sent back. Applied with last-writer-wins on `updatedAt`.
public typealias RemoteChanges = PendingChanges
