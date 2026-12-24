import XCTest
@testable import Sakuu

/// The sentence, the next step and the amount on a draft card.
final class DraftCardTests: XCTestCase {
    private func complete() -> Draft {
        var draft = Draft()
        draft.amount = 25_000
        draft.accountId = "wallet"
        draft.categoryId = "food"
        return draft
    }

    func testStepsFollowTheCardFromTopToBottom() {
        XCTAssertEqual(Draft().steps, [.amount, .category, .account])
        var transfer = Draft()
        transfer.kind = .transfer
        XCTAssertEqual(transfer.steps, [.amount, .account, .counterparty])
        XCTAssertTrue(complete().steps.isEmpty)
        XCTAssertNil(complete().missingNames)
    }

    func testMissingNamesStartWithACapital() {
        var draft = complete()
        draft.amount = nil
        XCTAssertEqual(draft.missingNames, L("nominal").prefix(1).uppercased() + L("nominal").dropFirst())
    }

    func testIssuesGoFromFailedToExpiring() throws {
        var draft = Draft()
        draft.duplicateNote = "Kopi"
        draft.note = "Tanggal"
        let now = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: 28, to: draft.createdAt))
        XCTAssertEqual(draft.issues(failure: "offline", now: now).map(\.kind), [.failed, .similar, .check, .incomplete, .expiring])
        XCTAssertTrue(complete().issues(failure: nil).isEmpty)
    }

    func testDaysLeftOnlyInTheLastThree() throws {
        let draft = Draft(), calendar = Calendar.current
        XCTAssertNil(draft.daysLeft(now: draft.createdAt))
        XCTAssertEqual(draft.daysLeft(now: try XCTUnwrap(calendar.date(byAdding: .day, value: 28, to: draft.createdAt))), 2)
        XCTAssertEqual(draft.daysLeft(now: draft.expiresAt), 1, "the last hours still count as a day")
    }

    func testChangingTheTypeClearsCategoryAndTarget() {
        var draft = complete()
        draft.counterpartyAccountId = "other"
        draft.change(to: .expense)
        XCTAssertEqual(draft.categoryId, "food", "the same type changes nothing")
        draft.change(to: .transfer)
        XCTAssertNil(draft.categoryId)
        XCTAssertNil(draft.counterpartyAccountId)
        XCTAssertEqual(draft.accountId, "wallet")
    }

    @MainActor func testTheAmountShrinksFromFiveToElevenDigits() {
        XCTAssertEqual(DraftCard.amountSize(0, most: 54), 54)
        XCTAssertEqual(DraftCard.amountSize(99_999, most: 54), 54)
        XCTAssertLessThan(DraftCard.amountSize(100_000, most: 54), 54)
        XCTAssertEqual(DraftCard.amountSize(98_765_432_100, most: 54), 28, accuracy: 0.01)
        XCTAssertEqual(DraftCard.amountSize(25_000, most: 38), 38)
    }
}
