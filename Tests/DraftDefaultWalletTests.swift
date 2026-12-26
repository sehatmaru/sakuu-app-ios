import XCTest
@testable import Sakuu

/// A draft whose words named no wallet is shown and saved with the main one, but never stored with it.
final class DraftDefaultWalletTests: XCTestCase {
    private func wallet(_ id: String, _ type: Account.AccountType = .bank, isDefault: Bool = false, isArchived: Bool = false) -> Account {
        Account(id: id, name: id, type: type, icon: nil, isArchived: isArchived, isDefault: isDefault, openingBalance: 0, creditLimit: nil, dueDate: nil)
    }

    private func draft(_ kind: Draft.Kind = .expense) -> Draft {
        var draft = Draft()
        draft.kind = kind
        draft.amount = 25_000
        if kind == .expense || kind == .income { draft.categoryId = "food" }
        return draft
    }

    func testTheMainWalletFillsInAndCompletesTheDraft() {
        let draft = draft(), full = draft.resolved(with: [wallet("cash"), wallet("bca", isDefault: true)])
        XCTAssertFalse(draft.isComplete)
        XCTAssertEqual(full.accountId, "bca")
        XCTAssertTrue(full.isComplete)
        XCTAssertNil(draft.accountId)
    }

    func testItFollowsAnotherMainWallet() {
        let draft = draft()
        XCTAssertEqual(draft.resolved(with: [wallet("a", isDefault: true), wallet("b")]).accountId, "a")
        XCTAssertEqual(draft.resolved(with: [wallet("a"), wallet("b", isDefault: true)]).accountId, "b")
    }

    func testAPickedWalletStays() {
        var draft = draft()
        draft.accountId = "cash"
        XCTAssertEqual(draft.resolved(with: [wallet("cash"), wallet("bca", isDefault: true)]).accountId, "cash")
    }

    func testWithoutAUsableMainWalletItStillAsks() {
        for wallets in [[], [wallet("a")], [wallet("a", isDefault: true, isArchived: true)], [wallet("a", .investment, isDefault: true)]] {
            XCTAssertEqual(draft().resolved(with: wallets).steps, [.account])
        }
    }

    func testATransferLeavesFromTheMainWalletButNeverGuessesWhereTo() {
        let wallets = [wallet("bca", isDefault: true), wallet("gopay", .ewallet)]
        var transfer = draft(.transfer)
        XCTAssertEqual(transfer.resolved(with: wallets).steps, [.counterparty])
        transfer.counterpartyAccountId = "gopay"
        XCTAssertTrue(transfer.resolved(with: wallets).isComplete)
        transfer.counterpartyAccountId = "bca"
        XCTAssertEqual(transfer.resolved(with: wallets).steps, [.account], "the main wallet is already where it goes")
    }

    func testACardBillWithoutAWalletWasPaidOutside() {
        var bill = draft(.cardPayment)
        bill.counterpartyAccountId = "card"
        XCTAssertNil(bill.resolved(with: [wallet("bca", isDefault: true)]).accountId)
        XCTAssertTrue(bill.isComplete)
    }

    func testOnlyAnExpenseThatNoLongerFitsIsOverBudget() {
        let budget = Budget(id: "b", categoryId: "food", name: "Food", amount: 100_000, periodUnit: "month", periodInterval: 1,
                            startDate: "2026-01-01", endDate: nil, isActive: true, spent: 0, temporary: nil, baseAmount: nil)
        let outlook = { (amount: Double, type: Transaction.TransactionType) in
            TransactionOutlook(type: type, amount: amount, date: Date(), categoryId: "food", budgets: [budget])
        }
        XCTAssertEqual(outlook(150_000, .expense).overBudget, 50_000)
        XCTAssertNil(outlook(100_000, .expense).overBudget)
        XCTAssertNil(outlook(0, .expense).overBudget)
        XCTAssertNil(outlook(150_000, .income).overBudget)
    }
}
