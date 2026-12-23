import XCTest
@testable import Sakuu

/// The sentence and the pocket of Tambah and Detail transaksi. Today is 22 Dec 2026, periods start on the 1st.
final class TransactionOutlookTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Jakarta")!
        return c
    }()

    private func day(_ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: m, day: d, hour: 9))! }

    private func wallet(_ id: String, _ type: Account.AccountType, _ balance: Double, limit: Double? = nil) -> Account {
        Account(id: id, name: id, type: type, icon: nil, isArchived: false, isDefault: false, openingBalance: 0,
                currentBalance: balance, creditLimit: limit, dueDate: nil)
    }

    private func txn(_ id: String, _ amount: Double, on date: Date, _ type: Transaction.TransactionType = .expense,
                     category: String? = "kopi", from: String = "bnc", to: String? = nil) -> Transaction {
        Transaction(id: id, accountId: from, counterpartyAccountId: to, categoryId: category, amount: amount, type: type,
                    description: nil, note: nil, date: date, delta: nil)
    }

    private func budget(_ category: String, _ amount: Double) -> Budget {
        Budget(id: category, categoryId: category, name: category, amount: amount, periodUnit: "month", periodInterval: 1,
               startDate: "2026-01-01", endDate: nil, isActive: true)
    }

    private lazy var bnc = wallet("bnc", .bank, 500_000)
    private lazy var visa = wallet("visa", .credit, 3_000_000, limit: 5_000_000)
    private lazy var stock = wallet("stock", .investment, 1_000_000)

    private func outlook(_ amount: Double, _ category: String? = "kopi", type: Transaction.TransactionType = .expense, from: Account? = nil,
                         to: Account? = nil, on date: Date? = nil, budgets: [Budget]? = nil, history: [Transaction] = [],
                         saved: Transaction? = nil) -> TransactionOutlook {
        TransactionOutlook(type: type, amount: amount, date: date ?? day(12, 22), account: from ?? bnc, target: to, categoryId: category,
                           budgets: budgets ?? [budget("kopi", 310_000)], transactions: history, saved: saved,
                           cycle: PaydayCycle(day: 1), now: day(12, 22), calendar: calendar)
    }

    func testBudgetCountsTheTypedAmount() {
        let past = [txn("a", 100_000, on: day(12, 3)), txn("b", 90_000, on: day(11, 30))]
        XCTAssertEqual(outlook(50_000, history: past).line, .left(160_000))
        XCTAssertEqual(outlook(250_000, history: past).line, .over(40_000))
        XCTAssertEqual(outlook(50_000, "wifi", history: past).line, .noCategoryBudget)
    }

    func testEditingNeverCountsTheTransactionTwice() {
        let saved = txn("a", 100_000, on: day(12, 3))
        XCTAssertEqual(outlook(100_000, history: [saved], saved: saved).line, .left(210_000))
        XCTAssertEqual(outlook(120_000, history: [saved], saved: saved).line, .left(190_000))
        // bnc already lost the 100.000, so 600.000 is what it can carry
        XCTAssertEqual(outlook(600_000, history: [saved], saved: saved).line, .over(290_000))
        XCTAssertEqual(outlook(610_000, history: [saved], saved: saved).line, .belowZero(after: -10_000))
    }

    func testAnotherPeriodLeavesThisBudgetAlone() {
        let past = outlook(50_000, on: day(11, 20))
        XCTAssertEqual(past.line, .outsidePeriod)
        XCTAssertNil(past.budgetUse)
    }

    func testDailyBudgetUsesTheDaysOfThePaydayPeriod() {
        XCTAssertEqual(outlook(0, nil).line, .dayLeft(10_000))   // 310.000 over 31 days
        XCTAssertEqual(outlook(4_000, nil, history: [txn("a", 8_000, on: day(12, 22))]).line, .dayOver(2_000))
        XCTAssertEqual(outlook(0, nil, budgets: []).line, .noBudgets)
    }

    func testWalletWarningsComeFirst() {
        XCTAssertEqual(outlook(500_001).line, .belowZero(after: -1))
        XCTAssertEqual(outlook(2_000_001, from: visa).line, .overLimit(left: 2_000_000))
        var asking = outlook(500_001, nil)
        asking.asksForCategory = true
        XCTAssertEqual(asking.line, .pickCategory)
        var done = outlook(500_001)
        done.isDone = true
        XCTAssertEqual(done.line, .over(190_001))
    }

    func testIncomeShowsTheNewBalance() {
        XCTAssertEqual(outlook(0, nil, type: .income).line, .balance(500_000, isNew: false))
        XCTAssertEqual(outlook(1_000, nil, type: .income).line, .balance(501_000, isNew: true))
        let saved = txn("a", 1_000, on: day(12, 3), .income)
        XCTAssertEqual(outlook(1_000, type: .income, saved: saved).line, .balance(500_000, isNew: false))
        XCTAssertEqual(outlook(3_000, type: .income, saved: saved).line, .balance(502_000, isNew: true))
    }

    func testTransfers() {
        let cash = wallet("bca", .bank, 0)
        XCTAssertEqual(outlook(1, type: .transfer, to: cash).line, .betweenWallets)
        XCTAssertEqual(outlook(500_001, type: .transfer, to: cash).line, .transferBelowZero)
        XCTAssertEqual(outlook(1, type: .transfer, to: stock).line, .deposit)
        XCTAssertEqual(outlook(500_001, type: .transfer, to: stock).line, .overAsset(most: 500_000))
        XCTAssertEqual(outlook(1, type: .transfer, from: stock, to: cash).line, .withdraw)
        XCTAssertEqual(outlook(1_000_001, type: .transfer, from: stock, to: cash).line, .overAsset(most: 1_000_000))
        XCTAssertEqual(outlook(1, type: .transfer, from: visa, to: cash).line, .cashAdvance)
        XCTAssertEqual(outlook(1, type: .transfer, to: visa).line, .cardBill)
        // a stored deposit already left the wallet
        let saved = txn("a", 200_000, on: day(12, 3), .transfer, category: nil, to: "stock")
        XCTAssertNil(outlook(700_000, type: .transfer, to: stock, saved: saved).assetMost)
        XCTAssertEqual(outlook(700_001, type: .transfer, to: stock, saved: saved).assetMost, 700_000)
    }
}
