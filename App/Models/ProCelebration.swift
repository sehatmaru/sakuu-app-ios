import Foundation

/// Why the paywall is shown. The offer reads the same for every reason.
enum PlusReason: Identifiable, Equatable {
    case moneyWallets, investmentWallets, categories(CategoryType), budgets, workspaces, notifications, receiptPhoto, pdfReport, aiHelp, general

    var id: String {
        switch self {
        case .categories(let type): "categories-\(type.rawValue)"
        default: "\(self)"
        }
    }
}

/// The words after Sakuu Pro turned on, by the door the paywall was opened from.
enum ProCelebration {
    /// Nil when the name was skipped in setup, or is only an email address.
    static func firstName(_ name: String?) -> String? {
        guard let name, name != L("Tamu"), !name.contains("@") else { return nil }
        return name.split(separator: " ").first.map(String.init)
    }

    static func title(_ reason: PlusReason, isRestored: Bool, name: String?) -> String {
        if isRestored { return name.map { L("Pro aktif lagi, %@.", $0) } ?? L("Pro aktif lagi.") }
        switch reason {
        case .moneyWallets, .investmentWallets: return L("Dompetmu sekarang tanpa batas.")
        case .categories: return L("Kategorimu sekarang tanpa batas.")
        case .budgets: return L("Budgetmu sekarang tanpa batas.")
        case .receiptPhoto: return L("Foto struk sudah terbuka.")
        case .aiHelp: return L("Bantuan AI sekarang tanpa batas.")
        case .notifications: return L("Notifikasi bank sudah terbuka.")
        case .pdfReport: return L("Laporan PDF sudah terbuka.")
        case .general, .workspaces: return name.map { L("Semua terbuka, %@.", $0) } ?? L("Semua terbuka.")
        }
    }

    /// Back to what the paywall interrupted; nil when there is nothing to go on with.
    static func goOn(_ reason: PlusReason, isRestored: Bool) -> String? {
        guard !isRestored else { return nil }
        switch reason {
        case .moneyWallets, .investmentWallets: return L("Lanjut tambah dompet")
        case .categories: return L("Lanjut tambah kategori")
        case .budgets: return L("Lanjut tambah budget")
        case .receiptPhoto: return L("Lanjut foto struk")
        case .pdfReport: return L("Lanjut buat laporan")
        case .general, .workspaces, .aiHelp, .notifications: return nil
        }
    }

    struct Buttons: Equatable {
        let primary: String
        let secondary: String?
        /// The main button leads to automatic recording; every other button just goes back.
        let opensAutoRecord: Bool
    }

    /// `autoRecord` is the title of the way into automatic recording; nil when it already runs on this iPhone.
    static func buttons(_ reason: PlusReason, isRestored: Bool, autoRecord: String?) -> Buttons {
        let goOn = goOn(reason, isRestored: isRestored)
        guard let autoRecord else { return Buttons(primary: goOn ?? L("Mulai"), secondary: nil, opensAutoRecord: false) }
        return Buttons(primary: autoRecord, secondary: goOn ?? L("Nanti saja"), opensAutoRecord: true)
    }

    /// When the next payment is. "Diperpanjang" only when the App Store said so; nil without an end date.
    static func billing(_ entitlement: Entitlement, willRenew: Bool?, now: Date = Date(), calendar: Calendar = .current) -> String? {
        guard let until = entitlement.until else { return nil }
        let date = day(until, now: now, calendar: calendar)
        if willRenew != false, entitlement.status == .trial { return L("Gratis sampai %@, batalkan kapan saja.", date) }
        return willRenew == true ? L("Diperpanjang otomatis %@.", date) : L("Aktif sampai %@.", date)
    }

    /// "3 Januari", with the year when it is not this one.
    static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        let f = DateFormatter()
        f.locale = AppLanguage.locale
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.dateFormat = calendar.isDate(date, equalTo: now, toGranularity: .year) ? "d MMMM" : "d MMMM yyyy"
        return f.string(from: date)
    }
}
