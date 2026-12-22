import XCTest
@testable import Sakuu

final class BudgetPlanTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Jakarta")!
        return c
    }()

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d))! }

    private func tx(_ amount: Double, _ date: Date, category: String = "c") -> Transaction {
        Transaction(id: UUID().uuidString, accountId: "a", counterpartyAccountId: nil, categoryId: category, amount: amount, type: .expense,
                    description: nil, note: nil, date: date, delta: nil)
    }

    /// What is already spent counts, today is a day to spend in, and nothing left gives no figure.
    func testPerDay() {
        XCTAssertEqual(Budget.perDay(amount: 700_000, spent: 75_500, daysLeft: 3), 208_167)
        XCTAssertEqual(Budget.perDay(amount: 90, spent: 0, daysLeft: 0), 90)
        XCTAssertNil(Budget.perDay(amount: 75_500, spent: 75_500, daysLeft: 3))
        XCTAssertNil(Budget.perDay(amount: 50_000, spent: 75_500, daysLeft: 3))
    }

    func testSaveOnlyWhenPermanentBudgetChanges() {
        let plan = BudgetPlan(amount: 700, base: 700, temporaryPeriods: nil)
        XCTAssertFalse(plan.isChanged(typed: 0, duration: .forever))
        XCTAssertFalse(plan.isChanged(typed: 700, duration: .forever))
        XCTAssertTrue(plan.isChanged(typed: 800, duration: .forever))
        XCTAssertFalse(plan.isChanged(typed: 0, duration: .periods(1)), "same as its own amount")
        XCTAssertFalse(plan.isChanged(typed: 700, duration: .periods(3)))
        XCTAssertTrue(plan.isChanged(typed: 800, duration: .periods(1)))
    }

    func testSaveOnlyWhenTemporaryBudgetChanges() {
        let plan = BudgetPlan(amount: 5_000, base: 1_500, temporaryPeriods: 2)
        XCTAssertFalse(plan.isChanged(typed: 0, duration: .periods(2)), "opened and left alone")
        XCTAssertFalse(plan.isChanged(typed: 5_000, duration: .periods(2)))
        XCTAssertTrue(plan.isChanged(typed: 0, duration: .periods(3)), "longer")
        XCTAssertTrue(plan.isChanged(typed: 0, duration: .forever), "kept for good")
        XCTAssertTrue(plan.isChanged(typed: 1_500, duration: .forever), "back to its own amount")
        XCTAssertFalse(plan.isChanged(typed: 1_500, duration: .periods(3)))
    }

    func testTemporaryPeriodsLeft() {
        func periods(until end: Date) -> Int? {
            var budget = Budget(id: "b", categoryId: "c", name: "x", amount: 5, periodUnit: "month", periodInterval: 1,
                                startDate: "2026-01-01", endDate: nil, isActive: true, spent: 0, temporary: nil, baseAmount: 1)
            budget.temporary = BudgetAmountChange(budgetId: "b", kind: "temporary", amount: 5, effectiveFrom: day(2026, 10, 25), effectiveTo: end)
            return BudgetPlan(budget: budget, cycle: PaydayCycle(day: 25), now: day(2026, 12, 22), calendar: calendar).temporaryPeriods
        }
        XCTAssertEqual(periods(until: day(2026, 12, 25)), 1)
        XCTAssertEqual(periods(until: day(2027, 2, 25)), 3)
        XCTAssertEqual(periods(until: day(2027, 2, 1)), 3, "payday moved since")
        XCTAssertEqual(periods(until: day(2030, 1, 25)), 12)
    }

    func testPastSpending() {
        let all = [tx(9, day(2026, 12, 1)), tx(100, day(2026, 11, 24)), tx(50, day(2026, 10, 25)), tx(7, day(2026, 10, 1), category: "other")]
        let past = PastSpending.last(categoryId: "c", transactions: all, cycle: PaydayCycle(day: 25), now: day(2026, 12, 22), calendar: calendar)
        XCTAssertEqual(past.map(\.spent), [150, 0], "starts at the first transaction of any category")
        XCTAssertEqual(PastSpending.last(categoryId: "c", transactions: [], cycle: PaydayCycle(day: 25), now: day(2026, 12, 22), calendar: calendar), [])
    }
}
