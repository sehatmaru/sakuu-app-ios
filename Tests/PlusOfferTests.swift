import XCTest
@testable import Sakuu

final class PlusOfferTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Jakarta")!
        return c
    }

    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 23, minute: 30))!
    }

    private func lines(yearly: Bool = true, _ freeDays: Int?, on date: Date? = nil) -> PlusOffer.Lines {
        PlusOffer.lines(yearly: yearly, freeDays: freeDays, today: date ?? day(2026, 12, 27), calendar: calendar)
    }

    func testSavingIsRoundedDown() {
        XCTAssertEqual(PlusOffer.saving(yearly: 179_000, monthly: 19_000), 21) // 21.49
        XCTAssertEqual(PlusOffer.saving(yearly: 181, monthly: 19), 20) // 20.61
        XCTAssertEqual(PlusOffer.saving(yearly: 90, monthly: 10), 25)
        XCTAssertEqual(PlusOffer.saving(yearly: Decimal(string: "9.99"), monthly: Decimal(string: "0.99")), 15) // 15.9
    }

    func testNoSavingWithoutBothPricesOrACheaperYear() {
        XCTAssertNil(PlusOffer.saving(yearly: nil, monthly: 19_000))
        XCTAssertNil(PlusOffer.saving(yearly: 179_000, monthly: nil))
        XCTAssertNil(PlusOffer.saving(yearly: 228_000, monthly: 19_000))
        XCTAssertNil(PlusOffer.saving(yearly: 240_000, monthly: 19_000))
        XCTAssertNil(PlusOffer.saving(yearly: 227_900, monthly: 19_000)) // under 1%
    }

    func testTrialLengthFollowsTheOffer() {
        XCTAssertEqual(PlusOffer.days(.day, 3, from: day(2026, 12, 27), calendar: calendar), 3)
        XCTAssertEqual(PlusOffer.days(.day, 7, from: day(2026, 12, 27), calendar: calendar), 7)
        XCTAssertEqual(PlusOffer.days(.month, 1, from: day(2027, 2, 1), calendar: calendar), 28)
    }

    func testFirstPaymentCrossesMonthAndYear() {
        XCTAssertEqual(lines(7).info, "Hari ini gratis, baru bayar 3 Januari.")
        XCTAssertEqual(lines(7, on: day(2027, 1, 31)).info, "Hari ini gratis, baru bayar 7 Februari.")
        XCTAssertEqual(lines(7, on: day(2028, 2, 25)).info, "Hari ini gratis, baru bayar 3 Maret.") // leap year
        XCTAssertEqual(lines(3, on: day(2026, 12, 28)).info, "Hari ini gratis, baru bayar 31 Desember.")
    }

    func testTrialAvailable() {
        XCTAssertEqual(lines(7).button, "Coba gratis 7 hari")
        XCTAssertEqual(lines(14).button, "Coba gratis 14 hari")
        XCTAssertEqual(lines(7).renewal, "Setelah itu diperpanjang otomatis tiap tahun")
        XCTAssertEqual(lines(yearly: false, 7).renewal, "Setelah itu diperpanjang otomatis tiap bulan")
    }

    /// Used up (0) and not known yet (nil) never promise anything free.
    func testNoFreeWithoutAConfirmedTrial() {
        for days in [0, nil] as [Int?] {
            for yearly in [true, false] {
                let l = lines(yearly: yearly, days)
                XCTAssertEqual(l.button, "Mulai Sakuu Pro")
                XCTAssertEqual(l.info, yearly ? "Diperpanjang otomatis tiap tahun." : "Diperpanjang otomatis tiap bulan.")
                XCTAssertNil(l.renewal)
                XCTAssertFalse([l.info, l.detail, l.button].joined().lowercased().contains("gratis"))
            }
        }
    }
}
