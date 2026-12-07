import Domain
import Foundation
import os
import SwiftData

/// Builds the SwiftData container. The app and the widget open the same store in a shared App Group.
public enum TendStore {
    public static let appGroup = "group.com.mubarizarshad.tend"
    public static let liveName = "Tend"
    public static let demoName = "TendDemo"

    /// Which store the app last opened, so the widget shows the same one (live or demo).
    public static var activeName: String {
        get { UserDefaults(suiteName: appGroup)?.string(forKey: "store.active") ?? liveName }
        set { UserDefaults(suiteName: appGroup)?.set(newValue, forKey: "store.active") }
    }

    public static func makeContainer(inMemory: Bool = false, name: String = liveName, appGroup: String? = nil) throws -> ModelContainer {
        let schema = Schema([HabitRecord.self, CheckInRecord.self])
        let group: ModelConfiguration.GroupContainer
        if inMemory {
            group = .none
        } else if let appGroup, FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup) != nil {
            group = .identifier(appGroup)
        } else {
            // No App Group entitlement (for example an unsigned build): keep the store in the app's own container.
            group = .none
        }
        let configuration = ModelConfiguration(
            inMemory ? "\(name)-\(UUID().uuidString)" : name, schema: schema, isStoredInMemoryOnly: inMemory, allowsSave: true,
            groupContainer: group, cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}

/// SwiftData implementation of `HabitRepository`.
///
/// It is an actor with its own `ModelContext`, so reads and writes never block the main thread and
/// SwiftData objects never leave it: callers only ever see Sendable value types.
public actor SwiftDataHabitRepository: HabitRepository, ModelActor {
    public nonisolated let modelContainer: ModelContainer
    public nonisolated let modelExecutor: any ModelExecutor
    private let broadcaster = ChangeBroadcaster()

    public init(container: ModelContainer) {
        modelContainer = container
        let context = ModelContext(container)
        context.autosaveEnabled = false
        modelExecutor = DefaultSerialModelExecutor(modelContext: context)
    }

    public nonisolated func changes() -> AsyncStream<Void> { broadcaster.stream() }

    // MARK: Habits

    public func habits(includeArchived: Bool) throws -> [Habit] {
        let descriptor = FetchDescriptor<HabitRecord>(
            predicate: #Predicate { $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.sortOrder), SortDescriptor(\.startDayNumber)]
        )
        return try modelContext.fetch(descriptor)
            .map { try $0.toHabit() }
            .filter { includeArchived || !$0.isArchived }
    }

    public func habit(id: UUID) throws -> Habit? {
        guard let record = try habitRecord(id), record.deletedAt == nil else { return nil }
        return try record.toHabit()
    }

    public func save(_ habit: Habit) throws {
        if let record = try habitRecord(habit.id) {
            try record.apply(habit)
            record.deletedAt = nil
            record.needsPush = true
        } else {
            modelContext.insert(try HabitRecord(habit, needsPush: true))
        }
        try commit()
    }

    public func deleteHabit(id: UUID, at date: Date) throws {
        guard let record = try habitRecord(id) else { return }
        record.deletedAt = date
        record.updatedAt = date
        record.needsPush = true
        let habitID = id
        let checkIns = try modelContext.fetch(FetchDescriptor<CheckInRecord>(predicate: #Predicate { $0.habitID == habitID && $0.deletedAt == nil }))
        for checkIn in checkIns {
            checkIn.deletedAt = date
            checkIn.updatedAt = date
            checkIn.needsPush = true
        }
        try commit()
    }

    public func reorder(_ ids: [UUID], at date: Date) throws {
        for (index, id) in ids.enumerated() {
            guard let record = try habitRecord(id), record.sortOrder != index else { continue }
            record.sortOrder = index
            record.updatedAt = date
            record.needsPush = true
        }
        try commit()
    }

    // MARK: Check-ins

    public func checkIns(from start: LocalDay, to end: LocalDay) throws -> [CheckIn] {
        let first = start.dayNumber
        let last = end.dayNumber
        let descriptor = FetchDescriptor<CheckInRecord>(
            predicate: #Predicate { $0.dayNumber >= first && $0.dayNumber <= last && $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.dayNumber)]
        )
        return try modelContext.fetch(descriptor).map(\.checkIn)
    }

    public func checkIns(habitID: UUID) throws -> [CheckIn] {
        let id = habitID
        let descriptor = FetchDescriptor<CheckInRecord>(
            predicate: #Predicate { $0.habitID == id && $0.deletedAt == nil },
            sortBy: [SortDescriptor(\.dayNumber)]
        )
        return try modelContext.fetch(descriptor).map(\.checkIn)
    }

    public func setValue(_ value: Double?, habitID: UUID, day: LocalDay, at date: Date) throws {
        let key = CheckInRecord.key(habitID: habitID, day: day)
        let existing = try checkInRecord(key)

        switch (existing, value) {
        case (nil, nil):
            return
        case (nil, let value?):
            modelContext.insert(CheckInRecord(key: key, habitID: habitID, dayNumber: day.dayNumber, value: value, updatedAt: date, deletedAt: nil, needsPush: true))
        case (let record?, nil):
            guard record.deletedAt == nil else { return }
            record.deletedAt = date
            record.updatedAt = date
            record.needsPush = true
        case (let record?, let value?):
            guard record.deletedAt != nil || record.value != value else { return }
            record.value = value
            record.deletedAt = nil
            record.updatedAt = date
            record.needsPush = true
        }
        try commit()
    }

    // MARK: Sync support

    public func pendingChanges() throws -> PendingChanges {
        let habits = try modelContext.fetch(FetchDescriptor<HabitRecord>(predicate: #Predicate { $0.needsPush == true }))
        let checkIns = try modelContext.fetch(FetchDescriptor<CheckInRecord>(predicate: #Predicate { $0.needsPush == true }))
        return PendingChanges(
            habits: try habits.map { SyncedHabit(habit: try $0.toHabit(), deletedAt: $0.deletedAt) },
            checkIns: checkIns.map { SyncedCheckIn(checkIn: $0.checkIn, deletedAt: $0.deletedAt) }
        )
    }

    /// Clears the "needs push" flag, but only for rows that have not changed again since they were sent.
    public func markPushed(_ pushed: PendingChanges) throws {
        for item in pushed.habits {
            if let record = try habitRecord(item.habit.id), record.updatedAt == item.habit.updatedAt {
                record.needsPush = false
            }
        }
        for item in pushed.checkIns {
            if let record = try checkInRecord(CheckInRecord.key(habitID: item.checkIn.habitID, day: item.checkIn.day)),
               record.updatedAt == item.checkIn.updatedAt {
                record.needsPush = false
            }
        }
        try modelContext.save()
    }

    /// Last writer wins: a remote row replaces the local one unless the local one is newer.
    public func applyRemote(_ changes: RemoteChanges) throws {
        guard !changes.isEmpty else { return }
        for item in changes.habits {
            if let record = try habitRecord(item.habit.id) {
                guard record.updatedAt <= item.habit.updatedAt else { continue }
                try record.apply(item.habit)
                record.deletedAt = item.deletedAt
                record.needsPush = false
            } else {
                modelContext.insert(try HabitRecord(item.habit, needsPush: false, deletedAt: item.deletedAt))
            }
        }
        for item in changes.checkIns {
            let key = CheckInRecord.key(habitID: item.checkIn.habitID, day: item.checkIn.day)
            if let record = try checkInRecord(key) {
                guard record.updatedAt <= item.checkIn.updatedAt else { continue }
                record.value = item.checkIn.value
                record.updatedAt = item.checkIn.updatedAt
                record.deletedAt = item.deletedAt
                record.needsPush = false
            } else {
                modelContext.insert(CheckInRecord(
                    key: key, habitID: item.checkIn.habitID, dayNumber: item.checkIn.day.dayNumber,
                    value: item.checkIn.value, updatedAt: item.checkIn.updatedAt, deletedAt: item.deletedAt, needsPush: false
                ))
            }
        }
        try commit()
    }

    public func deleteAllLocalData() throws {
        try modelContext.delete(model: CheckInRecord.self)
        try modelContext.delete(model: HabitRecord.self)
        try commit()
    }

    // MARK: Helpers

    private func habitRecord(_ id: UUID) throws -> HabitRecord? {
        var descriptor = FetchDescriptor<HabitRecord>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func checkInRecord(_ key: String) throws -> CheckInRecord? {
        var descriptor = FetchDescriptor<CheckInRecord>(predicate: #Predicate { $0.key == key })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func commit() throws {
        try modelContext.save()
        broadcaster.send()
    }
}

/// Fan-out of "something changed" to any number of listeners.
final class ChangeBroadcaster: Sendable {
    private let continuations = OSAllocatedUnfairLock(initialState: [UUID: AsyncStream<Void>.Continuation]())

    func stream() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        continuations.withLock { $0[id] = continuation }
        continuation.onTermination = { [weak self] _ in
            self?.continuations.withLock { _ = $0.removeValue(forKey: id) }
        }
        return stream
    }

    func send() {
        let current = continuations.withLock { Array($0.values) }
        for continuation in current { continuation.yield() }
    }
}
