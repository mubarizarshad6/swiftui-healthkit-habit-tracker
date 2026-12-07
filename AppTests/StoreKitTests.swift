import Domain
import Purchases
import StoreKitTest
import XCTest

/// Runs the real StoreKit 2 client against Tend.storekit, with no App Store account.
final class StoreKitTests: XCTestCase {
    private var session: SKTestSession!
    private let client = StoreKitPurchasesClient()

    override func setUp() async throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Tend", withExtension: "storekit"))
        session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
    }

    override func tearDown() async throws {
        session.clearTransactions()
    }

    func testLoadsBothPlansYearlyFirstWithTheTrial() async throws {
        let products = try await client.products()
        XCTAssertEqual(products.map(\.id), [ProductID.yearly, ProductID.monthly])
        XCTAssertEqual(products[0].introOffer, "1 week free")
        XCTAssertEqual(products[0].period, "year")
        XCTAssertEqual(products[0].monthlyEquivalent, "$2.50 a month")
        XCTAssertNil(products[1].introOffer)
    }

    func testPurchaseUnlocksPro() async throws {
        let before = await client.currentPlan()
        XCTAssertEqual(before, .free)
        let outcome = try await client.purchase(ProductID.monthly)
        XCTAssertEqual(outcome, .purchased)
        let after = await client.currentPlan()
        XCTAssertEqual(after, .pro)
    }

    func testARefundTakesProAway() async throws {
        _ = try await client.purchase(ProductID.yearly)
        let transaction = try XCTUnwrap(session.allTransactions().first)
        try session.refundTransaction(identifier: UInt(transaction.identifier))
        let plan = await planSettles(on: .free)
        XCTAssertEqual(plan, .free)
    }

    func testAnExpiredSubscriptionIsFree() async throws {
        _ = try await client.purchase(ProductID.monthly)
        let transaction = try XCTUnwrap(session.allTransactions().first)
        try session.expireSubscription(productIdentifier: transaction.productIdentifier)
        let plan = await planSettles(on: .free)
        XCTAssertEqual(plan, .free)
    }

    func testAskToBuyIsPendingUntilApproved() async throws {
        session.askToBuyEnabled = true
        let outcome = try await client.purchase(ProductID.monthly)
        XCTAssertEqual(outcome, .pending)
        let plan = await client.currentPlan()
        XCTAssertEqual(plan, .free)
    }

    /// The test session applies refunds and expiries asynchronously, as the App Store does.
    private func planSettles(on expected: Plan, timeout: Duration = .seconds(5)) async -> Plan {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        var plan = await client.currentPlan()
        while plan != expected, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
            plan = await client.currentPlan()
        }
        return plan
    }

    func testUnknownProductsAreReported() async {
        do {
            _ = try await client.purchase("tend.pro.lifetime")
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? PurchaseError, .productNotFound)
        }
    }
}
