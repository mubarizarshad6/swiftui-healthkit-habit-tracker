import Domain
import Foundation
import StoreKit

/// StoreKit 2 implementation. Every transaction is checked with StoreKit's own JWS verification
/// before it unlocks anything, and finished only after its effect is recorded.
public struct StoreKitPurchasesClient: PurchasesClient {
    public init() {}

    public func products() async throws -> [ProductInfo] {
        let products = try await Product.products(for: ProductID.all)
        let monthly = products.first { $0.id == ProductID.monthly }
        return await products
            .sorted { ProductID.all.firstIndex(of: $0.id)! < ProductID.all.firstIndex(of: $1.id)! }
            .asyncMap { product in await Self.info(for: product, monthly: monthly) }
    }

    public func purchase(_ productID: String) async throws -> PurchaseOutcome {
        guard let product = try await Product.products(for: [productID]).first else {
            throw PurchaseError.productNotFound
        }
        switch try await product.purchase() {
        case .success(let verification):
            let transaction = try Self.verified(verification)
            await transaction.finish()
            return .purchased
        case .pending:
            return .pending
        case .userCancelled:
            return .cancelled
        @unknown default:
            return .cancelled
        }
    }

    public func restore() async throws {
        try await AppStore.sync()
    }

    public func currentPlan() async -> Plan {
        for await result in Transaction.currentEntitlements {
            guard case .verified(let transaction) = result,
                  ProductID.all.contains(transaction.productID),
                  transaction.revocationDate == nil,
                  transaction.expirationDate.map({ $0 > .now }) ?? true
            else { continue }
            return .pro
        }
        return .free
    }

    public func planUpdates() -> AsyncStream<Plan> {
        AsyncStream { continuation in
            let task = Task {
                for await update in Transaction.updates {
                    if case .verified(let transaction) = update {
                        await transaction.finish()
                    }
                    continuation.yield(await currentPlan())
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func verified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .verified(let value): return value
        case .unverified: throw PurchaseError.failedVerification
        }
    }

    static func info(for product: Product, monthly: Product?) async -> ProductInfo {
        let unit = product.subscription?.subscriptionPeriod.unit
        let period = unit == .year ? "year" : "month"

        var intro: String?
        if let offer = product.subscription?.introductoryOffer,
           offer.paymentMode == .freeTrial,
           await product.subscription?.isEligibleForIntroOffer == true {
            intro = "\(offer.period.value) \(offer.period.unit.label(count: offer.period.value)) free"
        }

        var equivalent: String?
        if unit == .year, monthly != nil {
            equivalent = (product.price / 12).formatted(product.priceFormatStyle) + " a month"
        }
        return ProductInfo(id: product.id, title: unit == .year ? "Yearly" : "Monthly", price: product.displayPrice, period: period, introOffer: intro, monthlyEquivalent: equivalent)
    }
}

private extension Product.SubscriptionPeriod.Unit {
    func label(count: Int) -> String {
        let word = switch self {
        case .day: "day"
        case .week: "week"
        case .month: "month"
        case .year: "year"
        @unknown default: "period"
        }
        return count == 1 ? word : word + "s"
    }
}

private extension Sequence {
    func asyncMap<T>(_ transform: (Element) async -> T) async -> [T] {
        var result: [T] = []
        for element in self { result.append(await transform(element)) }
        return result
    }
}
