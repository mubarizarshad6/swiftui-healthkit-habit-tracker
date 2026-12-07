import Domain
import Foundation
import Persistence

public struct UserSession: Hashable, Sendable {
    public var userID: UUID
    public var email: String?

    public init(userID: UUID, email: String?) {
        self.userID = userID
        self.email = email
    }
}

/// Account handling. The app works fully without an account; signing in only adds sync.
public protocol AccountClient: Sendable {
    func currentSession() async -> UserSession?
    func sessionUpdates() -> AsyncStream<UserSession?>
    /// Exchanges a Sign in with Apple identity token for a session. `nonce` is the raw nonce whose
    /// SHA-256 was sent to Apple, which stops a stolen token from being replayed.
    func signInWithApple(idToken: String, nonce: String) async throws -> UserSession
    func signOut() async throws
    /// Deletes the account and all its rows on the server (App Store guideline 5.1.1(v)).
    func deleteAccount() async throws
}

/// The server side of sync.
public protocol RemoteStore: Sendable {
    /// Upserts rows. The server keeps whichever version has the later `updatedAt`.
    func push(_ changes: PendingChanges) async throws
    /// Rows changed on the server after `cursor`, oldest first, at most `limit` of each kind.
    /// The returned cursor is opaque and only moves forward.
    func pull(after cursor: String?, limit: Int) async throws -> RemotePage
}

public struct RemotePage: Sendable {
    public var changes: RemoteChanges
    public var cursor: String?
    /// True when a page was full, so there may be more.
    public var hasMore: Bool

    public init(changes: RemoteChanges, cursor: String?, hasMore: Bool) {
        self.changes = changes
        self.cursor = cursor
        self.hasMore = hasMore
    }
}

/// Where the pull cursor is kept between launches, per account.
public protocol SyncCursorStore: Sendable {
    func cursor(for userID: UUID) -> String?
    func setCursor(_ cursor: String?, for userID: UUID)
}

public final class UserDefaultsCursorStore: SyncCursorStore, @unchecked Sendable {
    // UserDefaults is documented as thread-safe.
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public func cursor(for userID: UUID) -> String? { defaults.string(forKey: key(userID)) }
    public func setCursor(_ cursor: String?, for userID: UUID) { defaults.set(cursor, forKey: key(userID)) }
    private func key(_ userID: UUID) -> String { "sync.cursor.\(userID.uuidString)" }
}

public enum SyncStatus: Equatable, Sendable {
    case off
    case idle(lastSynced: Date?)
    case syncing
    case failed(message: String, lastSynced: Date?)

    public var label: String {
        switch self {
        case .off: return "Sign in to sync"
        case .syncing: return "Syncing…"
        case .idle(let date?): return "Synced \(date.formatted(.relative(presentation: .named)))"
        case .idle(nil): return "Ready to sync"
        case .failed(let message, _): return message
        }
    }
}
