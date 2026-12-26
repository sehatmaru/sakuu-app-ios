import XCTest
@testable import Sakuu

/// What the stored draft keeps, through the store.
@MainActor
final class DraftDefaultWalletStoreTests: XCTestCase {
    private let main = Account(id: "bca", name: "BCA", type: .bank, icon: nil, isArchived: false, isDefault: true, openingBalance: 0,
                               creditLimit: nil, dueDate: nil)

    private func makeStore(recent: [Transaction] = []) -> DraftStore {
        let store = DraftStore(fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("default-wallet-\(UUID().uuidString).json"))
        store.seedReferenceData(accounts: [main], recent: recent, installments: [], subscriptions: [])
        return store
    }

    private func notification() -> Draft {
        Draft(kind: .expense, amount: 186_000, title: "Netflix", categoryId: "food", date: Date(), source: .notification)
    }

    func testUndoBringsBackTheDraftWithoutAWallet() throws {
        let store = makeStore()
        let draft = try XCTUnwrap(store.add([notification()]).first)
        XCTAssertTrue(draft.resolved(with: store.accounts).isComplete)
        store.discard(draft.id)
        store.restore(draft)
        XCTAssertNil(try XCTUnwrap(store.drafts.first).accountId)
    }

    func testABillOfAnotherWalletStillTakesTheWaitingDraft() {
        let store = makeStore()
        store.add([notification()])
        store.skipWaitingDrafts(billName: "Netflix", amount: 186_000, accountId: "visa", billingDate: Date())
        XCTAssertTrue(store.drafts.isEmpty)
        XCTAssertEqual(store.notices.first?.match, .bill(name: "Netflix"))
    }

    func testTheDuplicateCheckReadsTheMainWallet() {
        let saved = Transaction(id: "t", accountId: "bca", counterpartyAccountId: nil, categoryId: nil, amount: 186_000, type: .expense,
                                description: "Netflix", note: nil, date: Date(), delta: nil)
        let store = makeStore(recent: [saved])
        store.add([notification()])
        XCTAssertNotNil(store.drafts.first?.duplicateNote)
        XCTAssertNil(store.drafts.first?.accountId)
    }
}
