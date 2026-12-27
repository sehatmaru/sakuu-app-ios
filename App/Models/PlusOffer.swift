import Foundation

/// What the paywall says about saving, the free trial and the first payment. Every number comes from the App Store.
enum PlusOffer {
    /// How much cheaper yearly is than twelve monthly payments, in whole percent rounded down. nil when there is nothing to show.
    static func saving(yearly: Decimal?, monthly: Decimal?) -> Int? {
        guard let yearly, let monthly, monthly > 0, yearly < monthly * 12 else { return nil }
        let percent = NSDecimalNumber(decimal: (monthly * 12 - yearly) * 100 / (monthly * 12)).doubleValue
        let whole = Int(percent + 1e-9)
        return whole > 0 ? whole : nil
    }

    /// The length of a trial in days, counted on the calendar so a one-month trial starting today ends on the right date.
    static func days(_ unit: Calendar.Component, _ count: Int, from today: Date = Date(), calendar: Calendar = .current) -> Int {
        guard let end = calendar.date(byAdding: unit, value: count, to: today) else { return 0 }
        return calendar.dateComponents([.day], from: today, to: end).day ?? 0
    }

    static func firstPayment(freeDays: Int, from today: Date = Date(), calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: freeDays, to: today) ?? today
    }

    struct Lines: Equatable {
        let info: String
        let detail: String
        let button: String
        /// Under the button; nil when `info` already says it.
        let renewal: String?
    }

    /// `freeDays` is nil until the App Store answered, 0 when the trial is used up. Only a confirmed trial says free.
    static func lines(yearly: Bool, freeDays: Int?, today: Date = Date(), calendar: Calendar = .current) -> Lines {
        guard let freeDays, freeDays > 0 else {
            return Lines(info: yearly ? L("Diperpanjang otomatis tiap tahun.") : L("Diperpanjang otomatis tiap bulan."),
                         detail: L("Bisa batal kapan saja di App Store."),
                         button: Lx("Mulai Sakuu Pro", en: "Get Sakuu Pro"), renewal: nil)
        }
        let formatter = DateFormatter()
        formatter.locale = AppLanguage.locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "d MMMM"
        let date = formatter.string(from: firstPayment(freeDays: freeDays, from: today, calendar: calendar))
        return Lines(info: L("Hari ini gratis, baru bayar %@.", date),
                     detail: L("Batal sebelum itu, kamu tidak ditagih."),
                     button: L("Coba gratis %lld hari", freeDays),
                     renewal: yearly ? L("Setelah itu diperpanjang otomatis tiap tahun") : L("Setelah itu diperpanjang otomatis tiap bulan"))
    }
}
