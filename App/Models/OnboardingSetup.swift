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

/// What the welcome screen after setup shows (design "Siap"): the counts, the payday, and Plus.
struct SetupWelcome: Equatable {
    var name: String
    var wallets: Int
    var categories: Int
    /// 31 means "Akhir bulan", 1 "Tidak tentu / tanggal 1"; nil when the step was skipped.
    var paydayDay: Int?
    var joinedPlus: Bool
    var plusUntil: Date?
    /// For the summary rows on the welcome screen.
    var walletNames: [String] = []
    var expenseCategories = 0
    var incomeCategories = 0
}
