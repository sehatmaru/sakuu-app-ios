import XCTest
@testable import Sakuu

final class SafeOutlookTests: XCTestCase {
    func testEnoughWhenTheSafeAmountCoversTheUsualDay() {
        let outlook = SafeOutlook(safeToSpend: 25_279_219, daysLeft: 3, usualPerDay: 1_800_000)
        XCTAssertEqual(outlook.perDay, 8_426_406)
        XCTAssertTrue(outlook.isEnough)
        XCTAssertFalse(SafeOutlook(safeToSpend: 2_700_000, daysLeft: 3, usualPerDay: 1_800_000).isEnough)
    }

    func testNobodyIsToldTheyFallShortBeforeTheyHaveSpentAnything() {
        XCTAssertTrue(SafeOutlook(safeToSpend: 500_000, daysLeft: 10, usualPerDay: 0).isEnough)
    }

    func testBillsBiggerThanTheBalanceShowTheShortfall() {
        let outlook = SafeOutlook(safeToSpend: -1_200_000, daysLeft: 3, usualPerDay: 0)
        XCTAssertNil(outlook.perDay)
        XCTAssertEqual(outlook.shortfall, 1_200_000)
        XCTAssertFalse(outlook.isEnough)
    }
}
