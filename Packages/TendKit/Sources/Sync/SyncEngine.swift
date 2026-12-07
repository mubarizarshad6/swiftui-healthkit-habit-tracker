import Domain
import Foundation
import os
import Persistence

/// Two-way sync between the local store and the server.
///
/// 1. Push every local row marked "needs push". Rows are cleared only if they did not change again
///    while the request was in flight, so nothing edited mid-sync is lost.
/// 2. Pull rows the server changed after the saved cursor, in pages, and apply them with
///    last-writer-wins on the row's `updatedAt`. The cursor is the server's own change timestamp,
///    so device clock skew can never make a pull skip rows.
///
/// Calls are coalesced: asking to sync while a sync runs schedules exactly one more pass.
public actor SyncEngine {
    private let repository: any HabitRepository
    private let remote: any RemoteStore
    private let cursors: any SyncCursorStore
    private let userID: UUID
    private let pageSize: Int
    private let now: @Sendable () -> Date

    private var isRunning = false
    private var runAgain = false
    private var lastSynced: Date?
    private let statusStream = OSAllocatedUnfairLock(initialState: [UUID: AsyncStream<SyncStatus>.Continuation]())
    public private(set) var status: SyncStatus = .idle(lastSynced: nil) {
        didSet { broadcast(status) }
    }

    /// Stop after this many pages in one pass; the next pass continues from the cursor.
    static let maxPagesPerPass = 40

    public init(repository: any HabitRepository, remote: any RemoteStore, cursors: any SyncCursorStore, userID: UUID,
                pageSize: Int = 500, now: @escaping @Sendable () -> Date = { .now }) {
        self.repository = repository
        self.remote = remote
        self.cursors = cursors
        self.userID = userID
        self.pageSize = pageSize
        self.now = now
    }

    public nonisolated func statusUpdates() -> AsyncStream<SyncStatus> {
        let (stream, continuation) = AsyncStream<SyncStatus>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        statusStream.withLock { $0[id] = continuation }
        continuation.onTermination = { [statusStream] _ in statusStream.withLock { _ = $0.removeValue(forKey: id) } }
        return stream
    }

    /// Runs one sync pass (or queues one if a pass is already running). Errors are reported through
    /// `status` and also thrown, so a pull-to-refresh can show them.
    public func sync() async throws {
        if isRunning {
            runAgain = true
            return
        }
        isRunning = true
        defer { isRunning = false }

        repeat {
            runAgain = false
            status = .syncing
            do {
                try await pushPending()
                try await pullAll()
                lastSynced = now()
                status = .idle(lastSynced: lastSynced)
            } catch {
                status = .failed(message: Self.message(for: error), lastSynced: lastSynced)
                throw error
            }
        } while runAgain
    }

    /// Forgets the cursor so the next sync pulls everything again (after sign-out or a restore).
    public func reset() {
        cursors.setCursor(nil, for: userID)
        lastSynced = nil
        status = .idle(lastSynced: nil)
    }

    private func pushPending() async throws {
        let pending = try await repository.pendingChanges()
        guard !pending.isEmpty else { return }
        try await remote.push(pending)
        try await repository.markPushed(pending)
    }

    private func pullAll() async throws {
        var cursor = cursors.cursor(for: userID)
        for _ in 0..<Self.maxPagesPerPass {
            let page = try await remote.pull(after: cursor, limit: pageSize)
            try await repository.applyRemote(page.changes)
            if let next = page.cursor {
                cursor = next
                cursors.setCursor(next, for: userID)
            }
            if !page.hasMore { return }
        }
    }

    private nonisolated func broadcast(_ status: SyncStatus) {
        let listeners = statusStream.withLock { Array($0.values) }
        for listener in listeners { listener.yield(status) }
    }

    static func message(for error: Error) -> String {
        if let urlError = error as? URLError, [.notConnectedToInternet, .networkConnectionLost, .timedOut].contains(urlError.code) {
            return "Offline. Changes are saved and will sync later."
        }
        return "Sync failed. Changes are saved on this phone."
    }
}
