import StoreKit
import StoreKitTest
import XCTest
@testable import Sakuu

@MainActor
final class PlusProductsTests: XCTestCase {
    func testBothPlansLoadFromTheStoreWithTheTrial() async throws {
        let session = try SKTestSession(configurationFileNamed: "Sakuu")
        session.disableDialogs = true
        session.clearTransactions()
        // the first request after the session starts can come back empty
        _ = try await Product.products(for: [Entitlement.yearlyProductID])
        await PlusPurchases.shared.loadProducts()
        let products = PlusPurchases.shared.products
        XCTAssertEqual(products[.yearly]?.id, Entitlement.yearlyProductID)
        XCTAssertEqual(products[.monthly]?.id, Entitlement.monthlyProductID)
        XCTAssertEqual(products[.yearly]?.subscription?.introductoryOffer?.paymentMode, .freeTrial)
        XCTAssertEqual(products[.yearly]?.subscription?.subscriptionPeriod.unit, .year)
    }

    /// Once the trial is used, the App Store says so for both plans and the paywall no longer promises anything free.
    func testTrialIsGoneAfterItWasUsedOnce() async throws {
        let session = try SKTestSession(configurationFileNamed: "Sakuu")
        session.disableDialogs = true
        session.clearTransactions()
        _ = try await Product.products(for: [Entitlement.yearlyProductID])
        await PlusPurchases.shared.loadProducts()
        XCTAssertEqual(PlusPurchases.shared.freeDays, [.yearly: 7, .monthly: 7])
        try await session.buyProduct(identifier: Entitlement.monthlyProductID)
        await PlusPurchases.shared.loadProducts()
        XCTAssertEqual(PlusPurchases.shared.freeDays, [.yearly: 0, .monthly: 0])
        session.clearTransactions()
    }
}
