import Domain
import Foundation
import os

public enum ProductID {
    public static let monthly = "tend.pro.monthly"
    public static let yearly = "tend.pro.yearly"
    public static let all = [yearly, monthly]
}

/// What the paywall shows for one subscription option.
public struct ProductInfo: Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var price: String
    public var period: String
    /// "1 week free", when the user is eligible for an introductory offer.
    public var introOffer: String?
    /// "$2.50 a month", for comparing a yearly price with the monthly one.
    public var monthlyEquivalent: String?

    public init(id: String, title: String, price: String, period: String, introOffer: String? = nil, monthlyEquivalent: String? = nil) {
        self.id = id
        self.title = title
        self.price = price
        self.period = period
        self.introOffer = introOffer
        self.monthlyEquivalent = monthlyEquivalent
    }
}

public enum PurchaseOutcome: Sendable, Equatable {
    case purchased
    /// Waiting for approval, for example Ask to Buy. The plan updates later through `planUpdates`.
    case pending
    case cancelled
}

public enum PurchaseError: Error, Equatable, LocalizedError {
    case productNotFound
    case failedVerification

    public var errorDescription: String? {
        switch self {
        case .productNotFound: "That subscription isn't available right now. Try again later."
        case .failedVerification: "The App Store couldn't verify this purchase, so Pro wasn't unlocked."
        }
    }
}

public protocol PurchasesClient: Sendable {
    func products() async throws -> [ProductInfo]
    func purchase(_ productID: String) async throws -> PurchaseOutcome
    /// Re-syncs with the App Store, for users who reinstalled or switched devices.
    func restore() async throws
    /// The plan from verified, unexpired, unrevoked transactions on this device.
    func currentPlan() async -> Plan
    /// Emits the plan whenever a transaction changes it: renewals, refunds, family sharing, Ask to Buy.
    func planUpdates() -> AsyncStream<Plan>
}

/// Simulated store for demo mode and UI tests. No App Store account involved.
public final class DemoPurchasesClient: PurchasesClient, Sendable {
    private let state: OSAllocatedUnfairLock<(plan: Plan, listeners: [UUID: AsyncStream<Plan>.Continuation])>

    public init(plan: Plan = .free) {
        state = OSAllocatedUnfairLock(initialState: (plan, [:]))
    }

    public func products() async throws -> [ProductInfo] {
        [
            ProductInfo(id: ProductID.yearly, title: "Yearly", price: "$29.99", period: "year", introOffer: "1 week free", monthlyEquivalent: "$2.50 a month"),
            ProductInfo(id: ProductID.monthly, title: "Monthly", price: "$4.99", period: "month"),
        ]
    }

    public func purchase(_ productID: String) async throws -> PurchaseOutcome {
        guard ProductID.all.contains(productID) else { throw PurchaseError.productNotFound }
        set(.pro)
        return .purchased
    }

    public func restore() async throws {}

    public func currentPlan() async -> Plan { state.withLock { $0.plan } }

    public func planUpdates() -> AsyncStream<Plan> {
        let (stream, continuation) = AsyncStream<Plan>.makeStream()
        let id = UUID()
        state.withLock { $0.listeners[id] = continuation }
        continuation.onTermination = { [weak self] _ in self?.state.withLock { _ = $0.listeners.removeValue(forKey: id) } }
        return stream
    }

    /// Lets Settings switch back to Free in demo mode.
    public func set(_ plan: Plan) {
        let listeners = state.withLock { state -> [AsyncStream<Plan>.Continuation] in
            state.plan = plan
            return Array(state.listeners.values)
        }
        for listener in listeners { listener.yield(plan) }
    }
}
