import Foundation

/// What a transaction would do to the budget and the wallets once saved. Tambah and Detail read the same numbers from
/// here, so the sentence, the pocket and Simpan never disagree.
struct TransactionOutlook {
    var type: Transaction.TransactionType
    var amount: Double
    var date: Date
    var account: Account?
    var target: Account?
    var categoryId: String?
    /// nil until they are loaded: nothing is said about a budget that isn't known yet.
    var budgets: [Budget]?
    var transactions: [Transaction] = []
    /// The stored version when editing. Its effect is taken out first, so it never counts twice.
    var saved: Transaction?
    /// Simpan was tapped without a category.
    var asksForCategory = false
    /// Just saved: the sentence says what is, and warnings no longer help.
    var isDone = false
    var cycle = PaydayCycle.current
    var now = Date()
    var calendar = Calendar.current

    enum Line: Equatable {
        case none
        case pickCategory
        case overLimit(left: Double), belowZero(after: Double)
        case dayLeft(Double), dayOver(Double)
        case noBudgets, noCategoryBudget, outsidePeriod
        case left(Double), over(Double)
        case balance(Double, isNew: Bool)
        case overAsset(most: Double), transferBelowZero, cashAdvance
        case deposit, withdraw, cardBill, betweenWallets
    }

    // MARK: Wallets

    /// What the wallet holds without the stored transaction; a card's debt counts as negative.
    func balanceBefore(_ wallet: Account) -> Double {
        var value = wallet.isCreditCard ? -wallet.balance : wallet.balance
        if let saved {
            if saved.accountId == wallet.id { value += saved.type == .income ? -saved.amount : saved.amount }
            if saved.counterpartyAccountId == wallet.id { value -= saved.amount }
        }
        return value
    }

    /// What the wallet holds with this transaction in it.
    func balanceAfter(_ wallet: Account) -> Double {
        var value = balanceBefore(wallet)
        if wallet.id == account?.id { value += type == .income ? amount : -amount }
        if type == .transfer, wallet.id == target?.id { value += amount }
        return value
    }

    /// Money going into or out of an investment wallet can't be more than the source holds.
    /// The most that fits when it is, else nil.
    var assetMost: Double? {
        guard type == .transfer, let account, account.isInvestment || target?.isInvestment == true, amount > 0 else { return nil }
        let before = balanceBefore(account)
        return amount > before ? max(before, 0) : nil
    }

    /// Warnings are about the money being typed, not about one that was saved long ago.
    private var movesMoney: Bool {
        guard amount > 0, !isDone else { return false }
        guard let saved else { return true }
        return amount != saved.amount || account?.id != saved.accountId || type != saved.type
    }

    // MARK: Budget

    private var others: [Transaction] { transactions.filter { $0.id != saved?.id } }
    private var activeBudgets: [Budget] { (budgets ?? []).filter { $0.isActive && $0.amount > 0 } }

    /// The category's budget, with this transaction counted. nil when it has none or the date is in another period.
    var budgetUse: (amount: Double, spent: Double)? {
        guard type == .expense, let budget, isInPeriod(of: budget) else { return nil }
        return (budget.amount, budget.spentInCurrentPeriod(transactions: others, calendar: calendar, now: now) + amount)
    }

    /// How far the category's budget is passed with this transaction counted, the number in "lewat"; nil when it still fits.
    var overBudget: Double? {
        guard amount > 0, let use = budgetUse, use.spent > use.amount else { return nil }
        return use.spent - use.amount
    }

    private var budget: Budget? { categoryId.flatMap { id in activeBudgets.first { $0.categoryId == id } } }

    private func isInPeriod(of budget: Budget) -> Bool {
        budget.currentPeriod(calendar: calendar, now: now).map { date >= $0.start && date < $0.end } ?? false
    }

    /// All budgets spread evenly over the days of the payday period.
    private var leftOnDay: Double {
        let daily = activeBudgets.reduce(0) { $0 + $1.amount } / Double(max(cycle.days(on: date, calendar: calendar).total, 1))
        let spent = others.filter { $0.type == .expense && calendar.isDate($0.date, inSameDayAs: date) }.reduce(0) { $0 + $1.amount }
        return daily - spent - amount
    }

    // MARK: Sentence

    var line: Line {
        switch type {
        case .expense: expenseLine
        case .income: account.map { .balance(balanceAfter($0), isNew: movesMoney) } ?? .none
        case .transfer: transferLine
        case .cardPayment: .cardBill
        case .adjustment: .none
        }
    }

    private var expenseLine: Line {
        if asksForCategory, categoryId == nil { return .pickCategory }
        if movesMoney, let account {
            let before = balanceBefore(account)
            if account.isCreditCard {
                if let limit = account.creditLimit, amount > max(limit + before, 0) { return .overLimit(left: max(limit + before, 0)) }
            } else if amount > before {
                return .belowZero(after: before - amount)
            }
        }
        guard budgets != nil else { return .none }
        if activeBudgets.isEmpty { return .noBudgets }
        guard categoryId != nil else {
            guard cycle.contains(date, periodOf: now, calendar: calendar) else { return .outsidePeriod }
            let left = leftOnDay
            return left < 0 ? .dayOver(-left) : .dayLeft(left)
        }
        guard budget != nil else { return .noCategoryBudget }
        guard let budgetUse else { return .outsidePeriod }
        let left = budgetUse.amount - budgetUse.spent
        return left < 0 ? .over(-left) : .left(left)
    }

    private var transferLine: Line {
        guard let account, let target else { return .betweenWallets }
        if !isDone, let assetMost { return .overAsset(most: assetMost) }
        if account.isCreditCard { return .cashAdvance }
        if target.isInvestment { return .deposit }
        if account.isInvestment { return .withdraw }
        if movesMoney, amount > balanceBefore(account) { return .transferBelowZero }
        return target.isCreditCard ? .cardBill : .betweenWallets
    }
}
