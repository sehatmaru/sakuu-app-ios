import XCTest
@testable import Sakuu

final class WalletEditTests: XCTestCase {
    private func wallet(_ type: Account.AccountType = .bank, balance: Double, limit: Double? = nil) -> Account {
        Account(id: "a", name: "BCA", type: type, icon: "bca", isArchived: false, isDefault: false, openingBalance: 0, currentBalance: balance,
                creditLimit: limit, dueDate: limit == nil ? nil : "20", statementDay: limit == nil ? nil : 1)
    }

    func testUntouchedBalanceKeepsItsExactValue() {
        let account = wallet(balance: 1000.4), saved = WalletEdit(account)
        var edit = saved
        edit.name = "BCA Utama"
        XCTAssertEqual(edit.newBalance(for: account, from: saved), 1000.4)
        edit.balance = 2000
        XCTAssertEqual(edit.newBalance(for: account, from: saved), 2000)
    }

    func testCardDebtMovesByWhatEachBillChanged() {
        let card = wallet(.credit, balance: 300, limit: 1000), saved = WalletEdit(card, billed: 200, running: 100)
        var edit = saved
        edit.billed = 250
        edit.running = 0
        XCTAssertEqual(edit.newBalance(for: card, from: saved), 250)
        XCTAssertEqual(edit.applied(to: card, from: saved).availableCredit, 750)
    }

    func testReloadKeepsOnlyWhatWasTouched() {
        let old = WalletEdit(wallet(balance: 100))
        var edit = old, new = old
        edit.name = "Tabungan"
        new.balance = 80
        new.name = "BCA lama"
        let result = edit.rebased(from: old, to: new)
        XCTAssertEqual(result.name, "Tabungan")
        XCTAssertEqual(result.balance, 80)
    }

    @MainActor func testDraftIgnoresReloadsWhileSaving() {
        let draft = WalletDraft(WalletEdit(wallet(balance: 100)))
        draft.current.balance = 150
        draft.saving = wallet(balance: 100)
        draft.follow(WalletEdit(wallet(balance: 150)))
        XCTAssertTrue(draft.isDirty)
        draft.markSaved(draft.current)
        XCTAssertFalse(draft.isDirty)
    }
}
