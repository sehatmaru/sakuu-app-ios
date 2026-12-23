import Foundation

extension Account {
    var isInvestment: Bool { type == .investment }
}

/// Which wallet may sit on which side of a transaction. Investment wallets hold value, not spending money:
/// they only ever move through a transfer with a non-investment wallet, or a value update.
enum WalletRules {
    /// Wallets an expense or income can be recorded on.
    static func spendingSources(_ accounts: [Account]) -> [Account] {
        accounts.filter { $0.isActive && !$0.isInvestment }
    }

    /// Wallets money can be sent to from `source` (nil: no source picked yet). A card can't receive a
    /// transfer, and two investment wallets can't trade with each other.
    static func transferTargets(from source: Account?, in accounts: [Account]) -> [Account] {
        accounts.filter { $0.isActive && !$0.isCreditCard && $0.id != source?.id && !(source?.isInvestment == true && $0.isInvestment) }
    }

    static func canTransfer(from source: Account, to target: Account) -> Bool {
        source.id != target.id && !target.isCreditCard && !(source.isInvestment && target.isInvestment)
    }

    /// Money moved from a cash wallet into an investment wallet.
    static func isDeposit(_ txn: Transaction, accounts: [Account]) -> Bool {
        guard txn.type == .transfer, let counterparty = txn.counterpartyAccountId else { return false }
        return accounts.first { $0.id == counterparty }?.isInvestment == true
    }

    /// Money moved from an investment wallet back to a cash wallet.
    static func isWithdrawal(_ txn: Transaction, accounts: [Account]) -> Bool {
        txn.type == .transfer && accounts.first { $0.id == txn.accountId }?.isInvestment == true
    }
}

/// Cash, investment assets and the two together, over the active wallets. Credit cards stay out of both,
/// as they do in the cash balance today.
struct WealthSummary: Equatable {
    let cash: Double
    let assets: Double
    var total: Double { cash + assets }

    init(accounts: [Account]) {
        let active = accounts.filter(\.isActive)
        cash = active.filter { !$0.isCreditCard && !$0.isInvestment }.reduce(0) { $0 + $1.balance }
        assets = active.filter(\.isInvestment).reduce(0) { $0 + $1.balance }
    }
}

/// What an investment wallet is worth, what was put in, and the difference.
struct InvestmentSummary: Equatable {
    let value: Double
    /// Starting value plus deposits minus withdrawals. Needs the wallet's opening balance to stay untouched.
    let capital: Double
    let lastUpdated: Date?

    var gain: Double { value - capital }
    /// Nil while nothing has been put in, so there is no percentage to show.
    var percent: Double? { capital > 0 ? gain / capital : nil }

    init(account: Account, transactions: [Transaction]) {
        value = account.balance
        var capital = account.openingBalance
        var updated: Date?
        for txn in transactions {
            switch txn.type {
            case .transfer:
                if txn.counterpartyAccountId == account.id { capital += txn.amount }
                if txn.accountId == account.id { capital -= txn.amount }
            case .adjustment where txn.accountId == account.id:
                updated = max(updated ?? txn.date, txn.date)
            default: break
            }
        }
        self.capital = capital
        lastUpdated = updated
    }
}

extension InvestmentSummary {
    /// "4%" or "4,5%": at most one decimal in the app's language; `signed` adds + or −.
    static func percentText(_ fraction: Double, signed: Bool = false) -> String {
        let f = NumberFormatter()
        f.locale = AppLanguage.locale
        f.maximumFractionDigits = 1
        f.minimumFractionDigits = 0
        let body = (f.string(from: NSNumber(value: abs(fraction * 100))) ?? "0") + "%"
        guard signed else { return body }
        return (fraction > 0.0004 ? "+" : fraction < -0.0004 ? "−" : "") + body
    }
}

extension Account {
    var openedDate: Date? {
        guard let openedAt else { return nil }
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: openedAt) ?? ISO8601DateFormatter().date(from: openedAt)
    }
}
