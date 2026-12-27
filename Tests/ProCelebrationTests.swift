import XCTest
@testable import Sakuu

final class ProCelebrationTests: XCTestCase {
    override func setUp() {
        UserDefaults.standard.set("id", forKey: "appLanguage")
    }

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Jakarta")!
        return c
    }

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }

    func testTitleFollowsTheDoor() {
        XCTAssertEqual(ProCelebration.title(.general, isRestored: false, name: "Dina"), "Semua terbuka, Dina.")
        XCTAssertEqual(ProCelebration.title(.workspaces, isRestored: false, name: nil), "Semua terbuka.")
        XCTAssertEqual(ProCelebration.title(.budgets, isRestored: false, name: "Dina"), "Budgetmu sekarang tanpa batas.")
        XCTAssertEqual(ProCelebration.title(.budgets, isRestored: true, name: "Dina"), "Pro aktif lagi, Dina.")
    }

    func testButtons() {
        func buttons(_ reason: PlusReason, restored: Bool = false, _ auto: String?) -> [String?] {
            let b = ProCelebration.buttons(reason, isRestored: restored, autoRecord: auto)
            XCTAssertEqual(b.opensAutoRecord, auto != nil)
            return [b.primary, b.secondary]
        }
        XCTAssertEqual(buttons(.general, "Atur"), ["Atur", "Nanti saja"])
        XCTAssertEqual(buttons(.moneyWallets, "Atur"), ["Atur", "Lanjut tambah dompet"])
        XCTAssertEqual(buttons(.moneyWallets, restored: true, "Atur"), ["Atur", "Nanti saja"])
        XCTAssertEqual(buttons(.pdfReport, nil), ["Lanjut buat laporan", nil])
        XCTAssertEqual(buttons(.aiHelp, nil), ["Mulai", nil])
    }

    func testBillingLine() {
        func line(_ status: PlusStatus, _ until: Date?, renews: Bool?) -> String? {
            var e = Entitlement()
            e.status = status
            e.until = until
            return ProCelebration.billing(e, willRenew: renews, now: day(2026, 12, 27), calendar: calendar)
        }
        XCTAssertEqual(line(.trial, day(2026, 12, 30), renews: true), "Gratis sampai 30 Desember, batalkan kapan saja.")
        XCTAssertEqual(line(.trial, day(2027, 1, 3), renews: nil), "Gratis sampai 3 Januari 2027, batalkan kapan saja.")
        XCTAssertEqual(line(.trial, day(2026, 12, 30), renews: false), "Aktif sampai 30 Desember.")
        XCTAssertEqual(line(.active, day(2027, 1, 27), renews: true), "Diperpanjang otomatis 27 Januari 2027.")
        XCTAssertEqual(line(.active, day(2026, 12, 31), renews: nil), "Aktif sampai 31 Desember.")
        XCTAssertNil(line(.active, nil, renews: true))
    }
}
