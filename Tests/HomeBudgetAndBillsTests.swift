import XCTest
@testable import Sakuu

final class HomeBudgetAndBillsTests: XCTestCase {
    private func budget(_ id: String, _ spent: Double, of amount: Double) -> Budget {
        Budget(id: id, categoryId: id, name: id, amount: amount, periodUnit: "month", periodInterval: 1, startDate: "2026-01-01",
               endDate: nil, isActive: true, spent: spent, temporary: nil, baseAmount: nil)
    }
    private func bill(_ id: String, _ date: String?, _ amount: Double = 100) -> CardSubscription {
        CardSubscription(id: id, accountId: "a", name: id, amount: amount, frequency: .monthly, nextBillingDate: date, isActive: true,
                         categoryId: nil, note: nil, createdAt: nil, updatedAt: nil)
    }

    func testBudgetsOverTheirLimitComeFirstThenTheClosestToIt() {
        let sorted = Budget.mostUrgentFirst([budget("half", 500, of: 1_000), budget("little over", 2_600, of: 2_500),
                                             budget("almost", 90, of: 100), budget("far over", 6_500, of: 5_000)])
        XCTAssertEqual(sorted.map(\.id), ["far over", "little over", "almost", "half"])
    }

    @MainActor func testTheBudgetPageUsesTheSameOrderAndPutsUnsetCategoriesLast() {
        let model = BudgetListViewModel()
        model.categories = ["unset", "half", "little over", "far over"].map {
            Sakuu.Category(id: $0, name: $0, icon: nil, color: nil, type: .expense, systemKey: nil)
        }
        // "little over" is further past its limit in percent, "far over" in rupiah
        model.budgets = [budget("half", 500, of: 1_000), budget("little over", 200, of: 100), budget("far over", 6_500, of: 5_000)]
        XCTAssertEqual(model.budgetItems.map(\.id), ["far over", "little over", "half", "unset"])
    }

    func testBillsSplitAtThePeriodEndAndTheTotalCountsHiddenOnes() {
        let end = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 25))!
        let bills = UpcomingBills([bill("after", "2026-12-25"), bill("d", "2026-12-24"), bill("a", "2026-12-20"), bill("none", nil),
                                   bill("b", "2026-12-21"), bill("c", "2026-12-22")], periodEnd: end)
        XCTAssertEqual(bills.untilPeriodEnd.map(\.id), ["a", "b", "c", "d"])
        XCTAssertEqual(bills.later.map(\.id), ["after"])
        XCTAssertEqual(bills.totalUntilPeriodEnd, 400)
        XCTAssertEqual(bills.shown(limit: 3).untilPeriodEnd.count, 3)
        XCTAssertTrue(bills.shown(limit: 3).later.isEmpty)
    }
}
