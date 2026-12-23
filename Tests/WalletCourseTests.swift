import XCTest
@testable import Sakuu

final class WalletCourseTests: XCTestCase {
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 24, hour: 15))!
    private func ago(_ days: Int) -> Date { Calendar.current.date(byAdding: .day, value: -days, to: now)! }

    private func wallet(_ type: Account.AccountType, _ balance: Double) -> Account {
        Account(id: "a", name: "A", type: type, icon: nil, isArchived: false, isDefault: false, openingBalance: 0, currentBalance: balance,
                creditLimit: type == .credit ? 5_000 : nil, dueDate: nil)
    }

    private func tx(_ type: Transaction.TransactionType, _ amount: Double, _ days: Int, from: String = "a", to: String? = nil, delta: Double? = nil) -> Transaction {
        Transaction(id: UUID().uuidString, accountId: from, counterpartyAccountId: to, categoryId: nil, amount: amount, type: type,
                    description: nil, note: nil, date: ago(days), delta: delta)
    }

    func testWalletWorkedBackFromItsBalance() {
        let c = WalletCourse(account: wallet(.bank, 1_000), transactions: [
            tx(.expense, 200, 0), tx(.income, 500, 5), tx(.transfer, 100, 10, from: "b", to: "a"), tx(.adjustment, 50, 20, delta: -50), tx(.income, 9, 40),
        ], now: now)!
        XCTAssertEqual(c.balances.count, 31)
        XCTAssertEqual(c.balances[30], 1_000)
        XCTAssertEqual(c.balances[29], 1_200)
        XCTAssertEqual(c.balances[24], 700)
        XCTAssertEqual(c.balances[19], 600)
        XCTAssertEqual(c.balances[0], 650)
    }

    func testCardDebtRisesWithSpendingAndFallsWithPayments() {
        let c = WalletCourse(account: wallet(.credit, 1_000), transactions: [
            tx(.expense, 300, 1), tx(.transfer, 2_000, 3, from: "bank", to: "a"), tx(.cardPayment, 400, 6),
        ], now: now)!
        XCTAssertEqual(c.balances[30], 1_000)
        XCTAssertEqual(c.balances[28], 700)
        XCTAssertEqual(c.balances[26], 2_700)
        XCTAssertEqual(c.balances[0], 3_100)
    }

    func testUnsavedCorrectionOnlyMovesToday() {
        let c = WalletCourse(account: wallet(.bank, 1_000), unsaved: 250, transactions: [tx(.income, 100, 2)], now: now)!
        XCTAssertEqual(c.balances[30], 1_250)
        XCTAssertEqual(c.balances[29], 1_000)
    }

    func testNothingInThirtyDays() {
        XCTAssertNil(WalletCourse(account: wallet(.bank, 1_000), transactions: [tx(.income, 100, 31)], now: now))
        XCTAssertNil(WalletCourse(account: wallet(.cash, 0), transactions: [], now: now))
    }

    func testTheLineEndsOnTheBalance() {
        let c = WalletCourse(account: wallet(.bank, -800), transactions: [tx(.expense, 900, 0), tx(.income, 5_000, 4), tx(.expense, 4_000, 3)], now: now)!
        XCTAssertEqual(Smoothing.gauss(c.balances)[30], -800, accuracy: 0.001)
    }
}
