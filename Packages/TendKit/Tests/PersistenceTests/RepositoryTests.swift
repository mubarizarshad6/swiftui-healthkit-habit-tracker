import Domain
import Foundation
import Testing
@testable import Persistence

@Suite("SwiftData repository")
struct RepositoryTests {
    let today = LocalDay(year: 2026, month: 12, day: 7)
    let t0 = Date(timeIntervalSince1970: 1_796_000_000)

    func makeRepository() throws -> SwiftDataHabitRepository {
        SwiftDataHabitRepository(container: try TendStore.makeContainer(inMemory: true))
    }

    func habit(_ name: String, order: Int = 0, kind: HabitKind = .manual, schedule: Schedule = .daily) -> Habit {
        Habit(name: name, symbol: "book", color: .berry, schedule: schedule, kind: kind, sortOrder: order, startDay: today.adding(days: -30), updatedAt: t0)
    }

    @Test func savesAndReadsBackEveryField() async throws {
        let repository = try makeRepository()
        var original = habit("Walk", kind: .health(.steps, target: 9000), schedule: .weekdays([.monday, .thursday]))
        original.reminder = ReminderTime(hour: 7, minute: 30)
        try await repository.save(original)
        #expect(try await repository.habit(id: original.id) == original)
    }

    @Test func listsActiveHabitsInSortOrder() async throws {
        let repository = try makeRepository()
        var archived = habit("Old", order: 0)
        archived.isArchived = true
        try await repository.save(habit("Second", order: 2))
        try await repository.save(habit("First", order: 1))
        try await repository.save(archived)
        #expect(try await repository.habits().map(\.name) == ["First", "Second"])
        #expect(try await repository.habits(includeArchived: true).count == 3)
    }

    @Test func checkInsAreOnePerHabitPerDay() async throws {
        let repository = try makeRepository()
        let read = habit("Read")
        try await repository.save(read)
        try await repository.setValue(1, habitID: read.id, day: today, at: t0)
        try await repository.setValue(1, habitID: read.id, day: today, at: t0.addingTimeInterval(5))
        try await repository.setValue(1, habitID: read.id, day: today.adding(days: -1), at: t0)
        let all = try await repository.checkIns(habitID: read.id)
        #expect(all.map(\.day) == [today.adding(days: -1), today])
        // Writing the same value again did not touch the row.
        #expect(all.last?.updatedAt == t0)
    }

    @Test func removingACheckInLeavesATombstoneForSync() async throws {
        let repository = try makeRepository()
        let read = habit("Read")
        try await repository.save(read)
        try await repository.setValue(1, habitID: read.id, day: today, at: t0)
        try await repository.markPushed(try await repository.pendingChanges())
        try await repository.setValue(nil, habitID: read.id, day: today, at: t0.addingTimeInterval(60))

        #expect(try await repository.checkIns(from: today, to: today).isEmpty)
        let pending = try await repository.pendingChanges()
        #expect(pending.checkIns.count == 1)
        #expect(pending.checkIns.first?.deletedAt == t0.addingTimeInterval(60))
    }

    @Test func rangeQueriesUseLocalDays() async throws {
        let repository = try makeRepository()
        let read = habit("Read")
        try await repository.save(read)
        for offset in -10...0 {
            try await repository.setValue(1, habitID: read.id, day: today.adding(days: offset), at: t0)
        }
        let week = try await repository.checkIns(from: today.adding(days: -6), to: today)
        #expect(week.count == 7)
        #expect(week.first?.day == today.adding(days: -6))
    }

    @Test func deletingAHabitHidesItAndItsCheckIns() async throws {
        let repository = try makeRepository()
        let read = habit("Read")
        try await repository.save(read)
        try await repository.setValue(1, habitID: read.id, day: today, at: t0)
        try await repository.deleteHabit(id: read.id, at: t0.addingTimeInterval(10))

        #expect(try await repository.habits().isEmpty)
        #expect(try await repository.habit(id: read.id) == nil)
        #expect(try await repository.checkIns(from: today, to: today).isEmpty)
        let pending = try await repository.pendingChanges()
        #expect(pending.habits.first?.deletedAt != nil)
        #expect(pending.checkIns.first?.deletedAt != nil)
    }

    @Test func reorderOnlyTouchesRowsThatMoved() async throws {
        let repository = try makeRepository()
        let a = habit("A", order: 0), b = habit("B", order: 1), c = habit("C", order: 2)
        for h in [a, b, c] { try await repository.save(h) }
        try await repository.markPushed(try await repository.pendingChanges())

        try await repository.reorder([a.id, c.id, b.id], at: t0.addingTimeInterval(1))
        #expect(try await repository.habits().map(\.name) == ["A", "C", "B"])
        #expect(Set(try await repository.pendingChanges().habits.map(\.habit.name)) == ["B", "C"])
    }

    @Test func markPushedKeepsRowsThatChangedAgainMeanwhile() async throws {
        let repository = try makeRepository()
        var read = habit("Read")
        try await repository.save(read)
        let sent = try await repository.pendingChanges()

        read.name = "Read 30 minutes"
        read.updatedAt = t0.addingTimeInterval(30)
        try await repository.save(read)
        try await repository.markPushed(sent)

        let pending = try await repository.pendingChanges()
        #expect(pending.habits.map(\.habit.name) == ["Read 30 minutes"])
    }

    @Test func remoteChangesUseLastWriterWins() async throws {
        let repository = try makeRepository()
        var local = habit("Local name")
        local.updatedAt = t0.addingTimeInterval(100)
        try await repository.save(local)

        var olderRemote = local
        olderRemote.name = "Old remote name"
        olderRemote.updatedAt = t0
        try await repository.applyRemote(RemoteChanges(habits: [SyncedHabit(habit: olderRemote, deletedAt: nil)]))
        #expect(try await repository.habit(id: local.id)?.name == "Local name")

        var newerRemote = local
        newerRemote.name = "New remote name"
        newerRemote.updatedAt = t0.addingTimeInterval(200)
        try await repository.applyRemote(RemoteChanges(habits: [SyncedHabit(habit: newerRemote, deletedAt: nil)]))
        #expect(try await repository.habit(id: local.id)?.name == "New remote name")
        #expect(try await repository.pendingChanges().habits.isEmpty)
    }

    @Test func remoteDeletionsAndNewRowsApply() async throws {
        let repository = try makeRepository()
        let remoteHabit = habit("From another phone")
        try await repository.applyRemote(RemoteChanges(
            habits: [SyncedHabit(habit: remoteHabit, deletedAt: nil)],
            checkIns: [SyncedCheckIn(checkIn: CheckIn(habitID: remoteHabit.id, day: today, value: 1, updatedAt: t0), deletedAt: nil)]
        ))
        #expect(try await repository.habits().map(\.name) == ["From another phone"])
        #expect(try await repository.checkIns(habitID: remoteHabit.id).count == 1)
        #expect(try await repository.pendingChanges().isEmpty)

        try await repository.applyRemote(RemoteChanges(habits: [SyncedHabit(habit: remoteHabit, deletedAt: t0.addingTimeInterval(1))]))
        #expect(try await repository.habits().isEmpty)
    }

    @Test func writesNotifyListeners() async throws {
        let repository = try makeRepository()
        var iterator = repository.changes().makeAsyncIterator()
        try await repository.save(habit("Read"))
        let fired: Void? = await iterator.next()
        #expect(fired != nil)
    }
}
