import Foundation

/// A wallet's balance at the end of each of the last 30 days, worked back from the balance it has now.
/// A card's balance is its debt.
struct WalletCourse {
    static let days = 30

    /// One per day, today last.
    let dates: [Date]
    let balances: [Double]

    /// `balance` is the stored one, `unsaved` a correction still being typed. nil when nothing moved in these days.
    init?(account: Account, unsaved: Double = 0, transactions: [Transaction], now: Date = Date(), calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        dates = (0...Self.days).compactMap { calendar.date(byAdding: .day, value: $0 - Self.days, to: today) }
        var moved = Array(repeating: 0.0, count: Self.days + 1)
        moved[Self.days] = unsaved
        var isUsed = false
        for txn in transactions {
            let ago = calendar.dateComponents([.day], from: calendar.startOfDay(for: txn.date), to: today).day ?? 0
            // one dated ahead is in the balance already, so it counts today
            let day = Self.days - max(ago, 0)
            guard day > 0 else { continue }
            isUsed = true
            if txn.type == .adjustment {
                if txn.accountId == account.id { moved[day] += txn.delta ?? txn.amount }
            } else {
                for (id, effect) in SupabaseRepository.balanceEffects(of: txn, isCredit: [account.id: account.isCreditCard]) where id == account.id {
                    moved[day] += effect
                }
            }
        }
        guard isUsed else { return nil }
        var points = Array(repeating: account.balance + unsaved, count: Self.days + 1)
        for day in stride(from: Self.days, to: 0, by: -1) { points[day - 1] = points[day] - moved[day] }
        balances = points
    }
}

extension [Transaction] {
    /// What went in and out of one wallet this month; a card's charges count as out.
    func monthFlow(of accountId: String, now: Date = Date()) -> (in: Double, out: Double) {
        let calendar = Calendar.current
        return filter { calendar.isDate($0.date, equalTo: now, toGranularity: .month) }
            .reduce(into: (0.0, 0.0)) { flow, txn in
                switch txn.type {
                case .income, .cardPayment: flow.0 += txn.amount
                case .expense: flow.1 += txn.amount
                case .transfer:
                    if txn.counterpartyAccountId == accountId { flow.0 += txn.amount } else { flow.1 += txn.amount }
                case .adjustment: break
                }
            }
    }
}
