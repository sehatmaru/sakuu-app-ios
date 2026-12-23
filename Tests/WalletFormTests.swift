import XCTest
@testable import Sakuu

@MainActor
final class WalletFormTests: XCTestCase {
    private func icon(_ id: String) -> WalletIcon { WalletIcon.allIcons.first { $0.id == id }! }
    /// Longer than a pick stays in view.
    private func wait() async throws { try await Task.sleep(for: .seconds(0.6)) }

    func testBankKeepsItsBrandColour() async throws {
        let form = WalletForm()
        form.pick(.bank)
        form.pick(icon("jago"))
        try await wait()
        XCTAssertEqual(form.step, .amount)
        form.amount = 2_500_000
        form.isDefault = true
        XCTAssertEqual(form.wallet, NewWallet(name: "Jago", type: .bank, balance: 2_500_000, icon: "jago", isDefault: true))
    }

    func testCardAsksSixThingsAndKeepsAnUnprintedBill() async throws {
        let form = WalletForm()
        form.pick(.credit)
        XCTAssertEqual(form.steps.count, 6)
        form.pick(icon("bri")); try await wait()
        form.pickNetwork("visa"); try await wait()
        XCTAssertFalse(form.canContinue)
        form.figure = 10_000_000
        form.next()
        form.pickDay(11); try await wait()
        form.pickDay(27); try await wait()
        XCTAssertTrue(form.isLast)
        form.figure = 600_000
        XCTAssertNil(form.wallet?.openingUnbilledUntil)
        form.isPrinted = false
        XCTAssertEqual(form.wallet, NewWallet(name: "BRI Visa", type: .credit, balance: 600_000, icon: "bri", color: "00529C",
                                              creditLimit: 10_000_000, dueDate: "27", statementDay: 11, cardNetwork: "visa",
                                              openingUnbilledUntil: CreditStatement.nextCutoffString(statementDay: 11), isDefault: false))
    }

    func testOtherAsksForANameInTheTypeColour() {
        let form = WalletForm()
        form.pick(.ewallet)
        form.pickOther()
        XCTAssertEqual(form.step, .name)
        XCTAssertFalse(form.canContinue)
        form.name = " ShopeePay "
        form.finishTyping()
        form.next()
        XCTAssertEqual(form.wallet, NewWallet(name: "ShopeePay", type: .ewallet, balance: 0, color: "00AA44", isDefault: false))
    }

    func testTakenNamesGetANumber() {
        let form = WalletForm { name, _ in ["GoPay", "GoPay 2"].contains(name) }
        form.pick(.ewallet)
        form.pick(icon("gopay"))
        XCTAssertEqual(form.name, "GoPay 3")
        form.name = ""
        form.finishTyping()
        XCTAssertEqual(form.name, "GoPay 3")
    }

    func testBackKeepsAnswersButNotTheLogo() async throws {
        let form = WalletForm()
        form.pick(.cash)
        form.next()
        form.amount = 50_000
        XCTAssertTrue(form.back())
        XCTAssertEqual(form.amount, 50_000)
        XCTAssertTrue(form.back())
        XCTAssertNil(form.type)
        XCTAssertFalse(form.back())

        form.pick(.bank)
        form.pick(icon("bca")); try await wait()
        XCTAssertTrue(form.back())
        XCTAssertNil(form.provider)
        XCTAssertEqual(form.name, "")
    }
}
