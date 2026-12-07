import Domain
import Foundation
import os
import Persistence
import Testing
@testable import Sync

/// An in-memory server with the same rules as the Postgres schema: last writer wins on `updated_at`,
/// and every accepted write gets a new, increasing server sequence used as the pull cursor.
final class FakeServer: RemoteStore, Sendable {
    struct State {
        var habits: [UUID: (SyncedHabit, Int)] = [:]
        var checkIns: [String: (SyncedCheckIn, Int)] = [:]
        var sequence = 0
        var failNextPush = false
        var pushCount = 0
    }

    let state = OSAllocatedUnfairLock(initialState: State())

    func push(_ changes: PendingChanges) async throws {
        try state.withLock { state in
            state.pushCount += 1
            if state.failNextPush {
                state.failNextPush = false
                throw URLError(.notConnectedToInternet)
            }
            for item in changes.habits {
                if let existing = state.habits[item.habit.id], existing.0.habit.updatedAt > item.habit.updatedAt { continue }
                state.sequence += 1
                state.habits[item.habit.id] = (item, state.sequence)
            }
            for item in changes.checkIns {
                let key = "\(item.checkIn.habitID)|\(item.checkIn.day)"
                if let existing = state.checkIns[key], existing.0.checkIn.updatedAt > item.checkIn.updatedAt { continue }
                state.sequence += 1
                state.checkIns[key] = (item, state.sequence)
            }
        }
    }

    func pull(after cursor: String?, limit: Int) async throws -> RemotePage {
        state.withLock { state in
            let position = PullCursor(cursor)
            let afterHabits = position.habits.flatMap(Int.init) ?? 0
            let afterCheckIns = position.checkIns.flatMap(Int.init) ?? 0
            let habits = state.habits.values.filter { $0.1 > afterHabits }.sorted { $0.1 < $1.1 }.prefix(limit)
            let checkIns = state.checkIns.values.filter { $0.1 > afterCheckIns }.sorted { $0.1 < $1.1 }.prefix(limit)
            let next = PullCursor(
                habits: habits.last.map { String($0.1) } ?? position.habits,
                checkIns: checkIns.last.map { String($0.1) } ?? position.checkIns
            )
            return RemotePage(
                changes: RemoteChanges(habits: habits.map(\.0), checkIns: checkIns.map(\.0)),
                cursor: next.encoded,
                hasMore: habits.count == limit || checkIns.count == limit
            )
        }
    }
}

final class MemoryCursors: SyncCursorStore, Sendable {
    let values = OSAllocatedUnfairLock(initialState: [UUID: String]())
    func cursor(for userID: UUID) -> String? { values.withLock { $0[userID] } }
    func setCursor(_ cursor: String?, for userID: UUID) { values.withLock { $0[userID] = cursor } }
}

@Suite("Sync engine")
struct SyncEngineTests {
    let user = UUID()
    let today = LocalDay(year: 2026, month: 12, day: 7)
    let t0 = Date(timeIntervalSince1970: 1_796_000_000)

    struct Device {
        let repository: SwiftDataHabitRepository
        let engine: SyncEngine
    }

    func device(_ server: FakeServer, pageSize: Int = 500) throws -> Device {
        let repository = SwiftDataHabitRepository(container: try TendStore.makeContainer(inMemory: true))
        return Device(repository: repository, engine: SyncEngine(repository: repository, remote: server, cursors: MemoryCursors(), userID: user, pageSize: pageSize))
    }

    func habit(_ name: String, at date: Date) -> Habit {
        Habit(name: name, symbol: "book", color: .moss, startDay: today.adding(days: -10), updatedAt: date)
    }

    @Test func pushesLocalChangesAndClearsThem() async throws {
        let server = FakeServer()
        let phone = try device(server)
        let read = habit("Read", at: t0)
        try await phone.repository.save(read)
        try await phone.repository.setValue(1, habitID: read.id, day: today, at: t0)

        try await phone.engine.sync()

        #expect(server.state.withLock { ($0.habits.count, $0.checkIns.count) } == (1, 1))
        #expect(try await phone.repository.pendingChanges().isEmpty)
        if case .idle(let date) = await phone.engine.status { #expect(date != nil) } else { Issue.record("expected idle") }
    }

    @Test func twoDevicesConverge() async throws {
        let server = FakeServer()
        let phone = try device(server)
        let ipad = try device(server)

        let read = habit("Read", at: t0)
        try await phone.repository.save(read)
        try await phone.repository.setValue(1, habitID: read.id, day: today, at: t0)
        try await phone.engine.sync()
        try await ipad.engine.sync()
        #expect(try await ipad.repository.habits().map(\.name) == ["Read"])
        #expect(try await ipad.repository.checkIns(habitID: read.id).count == 1)

        // Un-ticking on the iPad reaches the phone.
        try await ipad.repository.setValue(nil, habitID: read.id, day: today, at: t0.addingTimeInterval(60))
        try await ipad.engine.sync()
        try await phone.engine.sync()
        #expect(try await phone.repository.checkIns(habitID: read.id).isEmpty)

        // So does a deletion.
        try await phone.repository.deleteHabit(id: read.id, at: t0.addingTimeInterval(120))
        try await phone.engine.sync()
        try await ipad.engine.sync()
        #expect(try await ipad.repository.habits().isEmpty)
    }

    @Test func theLaterEditWinsOnBothDevices() async throws {
        let server = FakeServer()
        let phone = try device(server)
        let ipad = try device(server)
        let original = habit("Read", at: t0)
        try await phone.repository.save(original)
        try await phone.engine.sync()
        try await ipad.engine.sync()

        // Both edit while offline; the iPad's edit is later.
        var onPhone = original
        onPhone.name = "Read 10 pages"
        onPhone.updatedAt = t0.addingTimeInterval(10)
        try await phone.repository.save(onPhone)
        var onIpad = original
        onIpad.name = "Read 30 minutes"
        onIpad.updatedAt = t0.addingTimeInterval(20)
        try await ipad.repository.save(onIpad)

        // The iPad syncs first, then the phone's older edit is rejected by the server.
        try await ipad.engine.sync()
        try await phone.engine.sync()
        try await ipad.engine.sync()

        #expect(try await phone.repository.habit(id: original.id)?.name == "Read 30 minutes")
        #expect(try await ipad.repository.habit(id: original.id)?.name == "Read 30 minutes")
    }

    @Test func aFailedPushKeepsChangesForNextTime() async throws {
        let server = FakeServer()
        let phone = try device(server)
        try await phone.repository.save(habit("Read", at: t0))
        server.state.withLock { $0.failNextPush = true }

        await #expect(throws: URLError.self) { try await phone.engine.sync() }
        #expect(await phone.engine.status == .failed(message: "Offline. Changes are saved and will sync later.", lastSynced: nil))
        #expect(try await phone.repository.pendingChanges().habits.count == 1)

        try await phone.engine.sync()
        #expect(try await phone.repository.pendingChanges().isEmpty)
        #expect(server.state.withLock { $0.habits.count } == 1)
    }

    @Test func pullsInPagesUntilDone() async throws {
        let server = FakeServer()
        let phone = try device(server)
        let read = habit("Read", at: t0)
        try await phone.repository.save(read)
        for offset in 0..<120 {
            try await phone.repository.setValue(1, habitID: read.id, day: today.adding(days: -offset), at: t0)
        }
        try await phone.engine.sync()

        let ipad = try device(server, pageSize: 25)
        try await ipad.engine.sync()
        #expect(try await ipad.repository.checkIns(habitID: read.id).count == 120)
    }

    @Test func cursorsSurviveTheRoundTrip() {
        let cursor = PullCursor(habits: "2026-12-07T10:00:00.123456+00:00", checkIns: nil)
        #expect(PullCursor(cursor.encoded) == cursor)
        #expect(PullCursor(nil) == PullCursor(habits: nil, checkIns: nil))
        #expect(PullCursor(habits: nil, checkIns: nil).encoded == nil)
        let both = PullCursor(habits: "a", checkIns: "b")
        #expect(PullCursor(both.encoded) == both)
    }
}
