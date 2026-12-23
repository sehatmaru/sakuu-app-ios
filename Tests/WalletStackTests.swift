import XCTest
@testable import Sakuu

final class WalletStackTests: XCTestCase {
    private func places(_ count: Int, main: Bool = false, isOpen: Bool = false) -> [StackPlace] {
        (0..<count).map { StackPlace(index: $0, count: count, leadsWithMain: main, isOpen: isOpen) }
    }

    func testOpenCardsShowOneStripEach() {
        XCTAssertEqual(places(3, isOpen: true).map(\.y), [0, 54, 108])
        XCTAssertTrue(places(7, main: true, isOpen: true).allSatisfy { $0.isShown && $0.scale == 1 })
        XCTAssertEqual(StackPlace.pocketTop(count: 7, isOpen: true), 378)
    }

    func testClosedLastThreePeek() {
        let closed = places(5)
        XCTAssertEqual(closed.map(\.isShown), [false, false, true, true, true])
        XCTAssertEqual(closed.suffix(3).map(\.y), [0, 8, 16])
        XCTAssertEqual(closed.last?.scale, 1)
        XCTAssertEqual(StackPlace.pocketTop(count: 5, isOpen: false), 24)
    }

    func testClosedMainWalletTakesTheBackSpot() {
        XCTAssertEqual(places(5, main: true).map(\.isShown), [true, false, false, true, true])
        XCTAssertEqual(places(5, main: true)[0].y, 0)
        XCTAssertEqual(places(3, main: true).map(\.isShown), [true, true, true])
    }

    func testOneWalletStillPeeks() {
        XCTAssertEqual(places(1).map(\.y), [0])
        XCTAssertEqual(StackPlace.pocketTop(count: 1, isOpen: false), 8)
    }

    func testNotePicksTheFirstThatApplies() {
        func wallet(_ type: Account.AccountType, _ balance: Double, limit: Double? = nil, due: String? = nil) -> Account {
            Account(id: "a", name: "a", type: type, icon: nil, isArchived: false, isDefault: false,
                    openingBalance: balance, currentBalance: balance, creditLimit: limit, dueDate: due)
        }
        XCTAssertNil(WalletStrip.note(for: wallet(.bank, 10), isMain: false, statement: nil))
        XCTAssertEqual(WalletStrip.note(for: wallet(.bank, -10), isMain: true, statement: nil), L("Dompet default"))
        XCTAssertEqual(WalletStrip.note(for: wallet(.bank, -10), isMain: false, statement: nil), L("Saldo minus"))
        XCTAssertEqual(WalletStrip.note(for: wallet(.credit, 10), isMain: false, statement: nil), L("Lengkapi"))
    }
}
