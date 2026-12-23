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

    @MainActor func testNewValueSaysWhatChanged() {
        let edit = ValueEdit(last: 20_687_500.4)
        XCTAssertEqual(edit.line(capital: 29_300_000), .last)
        XCTAssertFalse(edit.isChanged)
        // the first digit replaces the last value
        edit.press("2")
        XCTAssertEqual(edit.amount, 2)
        XCTAssertEqual(edit.line(capital: 0), .down(20_687_498.4))
        for key in ["del", "0"] { edit.press(key) }
        XCTAssertEqual(edit.line(capital: 29_300_000), .lostAll)
        XCTAssertEqual(edit.line(capital: 0), .down(20_687_500.4))
        for key in ["2", "0", "6", "8", "7", "5", "0", "0"] { edit.press(key) }
        XCTAssertEqual(edit.line(capital: 0), .same)
        edit.press("000")
        XCTAssertEqual(edit.amount, 20_687_500_000)
        // over 11 digits
        edit.press("0")
        XCTAssertEqual(edit.amount, 20_687_500_000)
    }

    @MainActor func testNewValueFollowsAReloadUntilTypedOrSaving() {
        let edit = ValueEdit(last: 100)
        edit.follow(120)
        XCTAssertEqual(edit.amount, 120)
        edit.press("5")
        edit.follow(130)
        XCTAssertEqual(edit.amount, 5)
        XCTAssertEqual(edit.last, 130)
        edit.isSaving = true
        edit.follow(5)
        edit.press("1")
        XCTAssertEqual(edit.last, 130)
        XCTAssertEqual(edit.amount, 5)
    }

    func testCardFiguresSayWhatTheyDo() {
        var edit = WalletEdit(wallet(.credit, balance: 300, limit: 1000), billed: 200, running: 100)
        XCTAssertEqual(edit.line(\.limit, 2000), .limitLeft(1700))
        XCTAssertEqual(edit.line(\.limit, 250), .limitBelowDebt(50))
        XCTAssertFalse(edit.line(\.limit, 250).isBlocked)
        XCTAssertEqual(edit.line(\.limit, 0), .noLimit)
        XCTAssertEqual(edit.line(\.billed, 900), .debt(1000, left: 0))
        XCTAssertEqual(edit.line(\.running, 801), .overLimit(1000))
        XCTAssertTrue(edit.line(\.running, 801).isBlocked)
        edit.limit = 0
        XCTAssertEqual(edit.line(\.running, 801), .debt(1001, left: nil))
    }
}
