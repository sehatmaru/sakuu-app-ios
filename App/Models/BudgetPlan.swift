import Foundation

/// What was spent in a category during one finished period.
struct PastSpending: Identifiable, Equatable {
    var id: Date { interval.start }
    let interval: DateInterval
    let spent: Double

    /// The last `count` finished periods, newest first, going back no further than the user's first transaction.
    static func last(_ count: Int = 5, categoryId: String, transactions: [Transaction], cycle: PaydayCycle = .current,
                     now: Date = Date(), calendar: Calendar = .current) -> [PastSpending] {
        guard let first = transactions.map(\.date).min() else { return [] }
        let expenses = transactions.filter { $0.type == .expense && $0.categoryId == categoryId }
        return (1...count).map { cycle.period(offset: -$0, from: now, calendar: calendar) }
            .filter { $0.end > first }
            .map { period in
                PastSpending(interval: period, spent: expenses.filter { $0.date >= period.start && $0.date < period.end }.reduce(0) { $0 + $1.amount })
            }
    }
}

/// A budget as Ubah budget finds it, and whether an edit would change anything.
struct BudgetPlan: Equatable {
    /// The amount in force this period.
    let amount: Double
    /// The budget's own amount, which a temporary one hands back to.
    let base: Double
    /// Periods a temporary amount still runs, this one included; nil without one.
    let temporaryPeriods: Int?

    static let maxPeriods = 12

    init(amount: Double, base: Double, temporaryPeriods: Int?) {
        self.amount = amount; self.base = base; self.temporaryPeriods = temporaryPeriods
    }

    init(budget: Budget, cycle: PaydayCycle = .current, now: Date = Date(), calendar: Calendar = .current) {
        let periods = budget.temporary.map { change in
            let end = change.effectiveTo ?? now
            return (1...Self.maxPeriods).first { cycle.period(offset: $0 - 1, from: now, calendar: calendar).end >= end } ?? Self.maxPeriods
        }
        self.init(amount: budget.amount, base: budget.baseAmount ?? budget.amount, temporaryPeriods: periods)
    }

    /// `typed` 0 = nothing typed, the amount in force stays. An amount equal to the budget's own is never temporary.
    func isChanged(typed: Int, duration: BudgetAmountDuration) -> Bool {
        let new = typed > 0 ? Double(typed) : amount
        switch duration {
        case .forever: return temporaryPeriods != nil || new != amount
        case .periods(let count): return new != base && (new != amount || count != temporaryPeriods)
        }
    }
}
