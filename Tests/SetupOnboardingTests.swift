import SwiftUI
import XCTest
@testable import Sakuu

/// Enhancement 2 - Setup awal pendaftaran: the numbers and texts behind the new steps and the welcome screen.
@MainActor
final class SetupOnboardingTests: XCTestCase {
    override func setUp() {
        UserDefaults.standard.set("id", forKey: "appLanguage")
    }

    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Jakarta")!
        return c
    }()

    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }

    // US: the period card on the payday step
    func testPeriodCardNumbersForPayday25() {
        let n = SetupPeriodCard.numbers(day: 25, now: date(2026, 10, 22), calendar: calendar)
        XCTAssertEqual(n, .init(total: 30, elapsed: 28, left: 3))
    }

    func testPeriodCardOnPaydayItselfIsDayOne() {
        let n = SetupPeriodCard.numbers(day: 25, now: date(2026, 10, 25), calendar: calendar)
        XCTAssertEqual(n.elapsed, 1)
        XCTAssertEqual(n.left, n.total)
    }

    func testEndOfMonthPaydayUsesTheLastDayOfShortMonths() {
        // 31 in February is the 28th: the period from Jan 31 to Feb 28 is 28 days long
        let n = SetupPeriodCard.numbers(day: 31, now: date(2027, 2, 10), calendar: calendar)
        XCTAssertEqual(n.total, 28)
        XCTAssertEqual(n.elapsed, 11)
    }

    // the welcome screen
    private func money(_ total: Double = 3_000_000, wallets: Int = 2, payday: Int? = 25, on now: Date) -> SetupWelcome.Money {
        SetupWelcome(name: "Dina", wallets: wallets, total: total, paydayDay: payday).money(now: now, calendar: calendar)
    }

    func testWelcomeCountsTheDaysToPayday() {
        XCTAssertEqual(money(on: date(2026, 10, 15)), .limit(perDay: 300_000, label: "Aman dipakai per hari", note: "sampai gajian 25 Oktober."))
        XCTAssertEqual(money(on: date(2026, 10, 24)), .limit(perDay: 3_000_000, label: "Aman dipakai hari ini", note: "Besok gajian."))
    }

    func testWelcomeWithoutAPaydayEndsOnTheLastDayOfTheMonth() {
        for day in [nil, 1] {
            XCTAssertEqual(money(payday: day, on: date(2026, 12, 22)), .limit(perDay: 300_000, label: "Aman dipakai per hari", note: "sampai 31 Desember."))
        }
    }

    func testWelcomeSaysWhatIsMissing() {
        XCTAssertEqual(money(0, on: date(2026, 10, 15)), .noBalance)
        XCTAssertEqual(money(0, wallets: 0, on: date(2026, 10, 15)), .noWallet)
    }

    func testWelcomeButtons() {
        let w = SetupWelcome(name: "Dina", wallets: 1, total: 1, paydayDay: 25)
        let limit = SetupWelcome.Money.limit(perDay: 1, label: "", note: "")
        func next(_ money: SetupWelcome.Money, _ auto: String?) -> [WelcomeNext?] {
            let s = w.steps(money, autoRecord: auto)
            return [s.primary.next, s.secondary.next]
        }
        XCTAssertEqual(next(limit, nil), [.record, nil])
        XCTAssertEqual(next(.noBalance, nil), [.balances, nil])
        XCTAssertEqual(next(.noWallet, nil), [.addWallet, nil])
        XCTAssertEqual(next(limit, "Aktifkan"), [.autoRecord, nil])
        XCTAssertEqual(next(.noBalance, "Aktifkan"), [.autoRecord, .balances])
        XCTAssertEqual(next(.noWallet, "Aktifkan"), [.autoRecord, .addWallet])
    }

    func testWelcomeNameIsTheFirstOneOrNone() {
        XCTAssertEqual(SetupWelcome(name: "Dina Putri", wallets: 0, total: 0).firstName, "Dina")
        XCTAssertNil(SetupWelcome(name: "Tamu", wallets: 0, total: 0).firstName)
        XCTAssertNil(ProCelebration.firstName("dina@contoh.id"))
        XCTAssertNil(SetupWelcome(name: "", wallets: 0, total: 0).firstName)
    }

    // the opening
    func testOpenerTimeWaitsForTheNameAndGoesOnFromThere() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        XCTAssertEqual(SetupOpener(stage: .asking, start: start).time(at: start.addingTimeInterval(30)), SetupOpener.rest)
        XCTAssertEqual(SetupOpener(stage: .running, start: start).time(at: start.addingTimeInterval(2)), 2)
        XCTAssertEqual(SetupOpener(stage: .running, start: start, isResumed: true).time(at: start), SetupOpener.resume)
        XCTAssertEqual(SetupOpener().time(at: start), .infinity)
    }

    func testOpenerTrackGoesThroughItsMarksAndEndsOnTheLast() {
        let marks: [(at: Double, to: Double, curve: UnitCurve)] = [(1, 10, .linear), (2, 0, .linear)]
        XCTAssertEqual([0, 0.5, 1, 1.5, 2, .infinity].map { SetupOpener.track($0, from: 0, at: 0, marks) }, [0, 5, 10, 5, 0, 0])
    }

    // the setup that is applied
    func testSetupDefaultsToNoTrial() {
        let setup = OnboardingSetup(name: "Dina", wallets: [], hiddenCategoryKeys: [], paydayDay: nil)
        XCTAssertFalse(setup.joinsPlus)
    }

    // US1: a card made in setup has a name only, so it has no bill until limit and due day are filled in
    private func card(limit: Double?, due: String?) -> Account {
        Account(id: "c", name: "Kartu kredit", type: .credit, icon: nil, isArchived: false, isDefault: false,
                openingBalance: 0, currentBalance: 0, creditLimit: limit, dueDate: due)
    }

    func testCardFromSetupHasNoBillUntilDetailsAreFilled() {
        let bare = card(limit: nil, due: nil)
        XCTAssertTrue(bare.needsCardDetails)
        XCTAssertNil(CreditStatement(card: bare, transactions: [], installments: []))
        XCTAssertTrue(card(limit: 5_000_000, due: nil).needsCardDetails)
        XCTAssertTrue(card(limit: nil, due: "20").needsCardDetails)
    }

    func testCompleteCardKeepsItsBill() {
        let full = card(limit: 5_000_000, due: "20")
        XCTAssertFalse(full.needsCardDetails)
        XCTAssertNotNil(CreditStatement(card: full, transactions: [], installments: []))
    }
}
