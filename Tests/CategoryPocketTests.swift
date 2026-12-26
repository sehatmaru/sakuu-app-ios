import SwiftUI
import XCTest
@testable import Sakuu

/// The pocket of the picked category, and the height of the sheet it is picked from.
@MainActor final class CategoryPocketTests: XCTestCase {
    private let food = Sakuu.Category(id: "food", name: "Food", icon: "fork.knife", color: nil, type: .expense, systemKey: nil)

    private func pocket(_ amount: Double, picked: Bool = true, hasBudget: Bool = true) -> BudgetPocket {
        let budget = Budget(id: "b", categoryId: "food", name: "Food", amount: 100_000, periodUnit: "month", periodInterval: 1,
                            startDate: "2026-01-01", endDate: nil, isActive: true, spent: 0, temporary: nil, baseAmount: nil)
        return TransactionOutlook(type: .expense, amount: amount, date: Date(), categoryId: picked ? "food" : nil, budgets: hasBudget ? [budget] : [])
            .pocket(for: picked ? food : nil, width: 50)
    }

    func testNothingPickedIsGreyWithoutAnIcon() {
        let pocket = pocket(0, picked: false)
        XCTAssertTrue(pocket.isPlain)
        XCTAssertNil(pocket.icon)
    }

    func testAPickedCategoryWithoutABudgetIsFull() {
        let pocket = pocket(30_000, hasBudget: false)
        XCTAssertFalse(pocket.isPlain)
        XCTAssertEqual(pocket.left, 1)
        XCTAssertEqual(pocket.color, .appPrimary)
        XCTAssertEqual(pocket.icon, "fork.knife")
    }

    func testWithABudgetItHoldsWhatIsLeft() throws {
        let pocket = pocket(30_000)
        XCTAssertFalse(pocket.isPlain)
        XCTAssertEqual(try XCTUnwrap(pocket.left), 0.7, accuracy: 0.001)
    }

    func testOverTheBudgetItIsEmptyAndRed() {
        let pocket = pocket(130_000)
        XCTAssertFalse(pocket.isPlain)
        XCTAssertEqual(pocket.left, 0)
        XCTAssertEqual(pocket.color, .appError)
    }

    func testTheSheetGrowsByWholeRows() {
        let height = CategoryPickerSheet.height
        XCTAssertEqual(height(0, 5), height(0, 8))
        XCTAssertEqual(height(0, 9) - height(0, 8), 106)
        // the most used are a group of their own, left out when there are none
        XCTAssertEqual(height(4, 12) - height(0, 12), 137)
    }
}
