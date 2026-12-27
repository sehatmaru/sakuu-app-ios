import SwiftUI

/// What a new user picked during setup (name, wallets, categories, payday), applied once
/// right after their account exists: guests sign in first with it, Google/Apple after sign-in.
struct OnboardingSetup {
    struct Wallet {
        let name: String
        let type: Account.AccountType
        let icon: String
        let balance: Double
    }

    var name: String
    var wallets: [Wallet]
    /// `systemKey`s of built-in categories to hide. Setup no longer asks, so always empty.
    var hiddenCategoryKeys: Set<String>
    /// Nil when skipped: Budget asks again later.
    var paydayDay: Int?
    /// Chose "Coba 7 hari" in step 6 (real accounts only).
    var joinsPlus = false
    /// The purchase in the last step waits for someone's approval (Ask to Buy).
    var isPlusPending = false
    /// The saving screen's animation runs until then: the welcome screen, which goes on from its last frame, waits for it.
    var showsUntil = Date.distantPast

    func finishShowing() async {
        let left = showsUntil.timeIntervalSinceNow
        if left > 0 { try? await Task.sleep(for: .seconds(left)) }
    }
}

/// The built-in categories a new account starts with, for the summary after setup
/// (categories can't be read before a guest signs in, so the list lives here).
struct OnboardingCategory: Identifiable {
    let key: String
    let name: String
    let icon: String
    let isExpense: Bool
    var id: String { key }

    /// Onboarding-only tint, cycled through a saturated palette (the saved colours are pastel).
    var hex: String {
        let palette = ["E8772E", "1F6FD1", "C2417A", "16875A", "6B4BC8", "D9A21B", "0E8C8C", "D93636", "143A73", "6E6E73"]
        let index = Self.all.firstIndex { $0.key == key } ?? 0
        return palette[index % palette.count]
    }
    var color: Color { Color(hex: hex) }

    /// The built-in list for accounts created from the "Perampingan Kategori" release on (category set 2).
    static let expense: [OnboardingCategory] = [
        .init(key: "expense_transport", name: "Transportasi", icon: "car", isExpense: true),
        .init(key: "expense_snack_coffee", name: "Jajan & Kopi", icon: "cup.and.saucer", isExpense: true),
        .init(key: "expense_daily_meals", name: "Makan Harian", icon: "fork.knife", isExpense: true),
        .init(key: "expense_groceries_household", name: "Belanja & Rumah Tangga", icon: "cart", isExpense: true),
        .init(key: "expense_bills_subscriptions", name: "Tagihan & Langganan", icon: "doc.text", isExpense: true),
        .init(key: "expense_health_sport", name: "Kesehatan & Olahraga", icon: "heart", isExpense: true),
        .init(key: "expense_etc", name: "Lain-lain", icon: "ellipsis", isExpense: true),
    ]

    static let income: [OnboardingCategory] = [
        .init(key: "income_salary", name: "Gaji", icon: "dollarsign.circle", isExpense: false),
        .init(key: "income_business", name: "Bisnis", icon: "briefcase", isExpense: false),
        .init(key: "income_investment", name: "Investasi", icon: "chart.line.uptrend.xyaxis", isExpense: false),
        .init(key: "income_other", name: "Lainnya", icon: "ellipsis", isExpense: false),
    ]

    static let all = expense + income
}

/// What the welcome screen after setup needs to know.
struct SetupWelcome: Equatable {
    var name: String
    var wallets: Int
    /// The balances typed in setup, together.
    var total: Double
    /// 31 means "Akhir bulan"; nil when the step was skipped, which counts as the 1st.
    var paydayDay: Int?
    var joinedPlus = false
    var isPlusPending = false
}

/// Where a button on the welcome screen leads once Beranda shows.
enum WelcomeNext { case record, balances, addWallet, autoRecord }

extension SetupWelcome {
    /// What it can say about the money: the same daily limit as the payday step, or what is missing to work it out.
    enum Money: Equatable {
        case limit(perDay: Double, label: String, note: String)
        case noBalance, noWallet
    }

    func money(now: Date = Date(), calendar: Calendar = .current) -> Money {
        guard wallets > 0 else { return .noWallet }
        let day = paydayDay ?? 1
        let end = PaydayCycle(day: day).period(containing: now, calendar: calendar).end
        let left = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: end).day ?? 1
        guard let perDay = SafeOutlook(safeToSpend: total, daysLeft: left, usualPerDay: 0).perDay else { return .noBalance }
        let note: String
        if day == 1 {
            let last = calendar.date(byAdding: .day, value: -1, to: end) ?? end
            note = L("sampai %@.", ProCelebration.day(last, now: last, calendar: calendar))
        } else {
            note = left <= 1 ? L("Besok gajian.") : L("sampai gajian %@.", ProCelebration.day(end, now: end, calendar: calendar))
        }
        return .limit(perDay: perDay, label: left <= 1 ? L("Aman dipakai hari ini") : L("Aman dipakai per hari"), note: note)
    }

    var firstName: String? { ProCelebration.firstName(name) }

    struct Step: Equatable {
        let title: String
        /// Nil only closes the screen.
        let next: WelcomeNext?
    }

    /// `autoRecord` is the title of the way into automatic recording; nil without Pro or when it already runs.
    func steps(_ money: Money, autoRecord: String?) -> (primary: Step, secondary: Step) {
        let home = Step(title: L("Lihat Beranda dulu"), next: nil)
        let first: Step
        switch money {
        case .limit: first = Step(title: L("Catat pengeluaran pertama"), next: .record)
        case .noBalance: first = Step(title: L("Isi saldo"), next: .balances)
        case .noWallet: first = Step(title: L("Tambah dompet"), next: .addWallet)
        }
        guard let autoRecord else { return (first, home) }
        return (Step(title: autoRecord, next: .autoRecord), first.next == .record ? home : first)
    }
}
