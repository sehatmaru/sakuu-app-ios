import Foundation
import SwiftUI

@MainActor
final class DashboardViewModel: ObservableObject {
    @Published var balance: Double = 0
    @Published var creditDebt: Double = 0
    /// Capital put into the active investment wallets (see `InvestmentSummary`).
    @Published var investmentCapital: Double = 0
    @Published var openingBalance: Double = 0
    @Published var totalIncome: Double = 0
    @Published var totalExpense: Double = 0
    @Published var netCashflow: Double = 0
    @Published var recentTransactions: [Transaction] = []
    @Published var monthlyCashflow: [(String, income: Double, expense: Double)] = []
    @Published var categorySpending: [(Category, amount: Double)] = []
    @Published var totalBudget: Double = 0
    @Published var totalSpent: Double = 0
    @Published var currentMonthTransactionCount = 0
    @Published var accounts: [Account] = []
    @Published var categories: [Category] = []
    /// Expense total per day of the current month, day 1 through today.
    @Published var dailyExpenses: [Double] = []
    /// The transactions behind `dailyExpenses`, day by day.
    @Published var expensesByDay: [[Transaction]] = []
    /// Spending on the last days of the previous period that fill the blank cells before the calendar starts.
    @Published var leadingExpenses: [Double] = []
    /// Budgets with `spent` filled for the current period.
    @Published var budgets: [Budget] = []
    /// Every active recurring bill; `UpcomingBills` sorts and splits them.
    @Published var upcomingSubscriptions: [CardSubscription] = []
    @Published var totalMonthlySubscriptions: Double = 0
    /// Card statements still owed now, across all active cards.
    @Published var cardDueTotal: Double = 0
    /// Cards whose last statement is past due and still owed, the longest overdue first.
    @Published var overdueBills: [OverdueCardBill] = []
    /// Bills still owed that fall due within `dueSoonDays` (H-3 and closer), nearest first.
    @Published var dueSoonBills: [OverdueCardBill] = []
    static let dueSoonDays = 3
    /// What Beranda's "Sudah kamu bayar?" card shows: the late bills first, then the ones about to fall due.
    var billBannerBills: [OverdueCardBill] { overdueBills + dueSoonBills }
    /// Subscriptions charged to cash, bank or e-wallet from today to month end.
    @Published var upcomingBillsTotal: Double = 0
    /// Every bill behind `cardDueTotal` and `upcomingBillsTotal` with the date it leaves.
    @Published var bills: [BalanceCourse.Entry] = []
    /// What this period's records did to the cash balance.
    @Published var cashRecords: [BalanceCourse.Entry] = []
    @Published var isLoading = false
    @Published var isRefreshing = false
    @Published var hasLoadedOnce = false
    private var loadedUserId: String?

    var totalRemaining: Double { totalBudget - totalSpent }
    /// Investment wallets, kept apart from the cash `balance`.
    var assetsTotal: Double { WealthSummary(accounts: accounts).assets }
    var wealth: Double { balance + assetsTotal }
    var hasInvestments: Bool { accounts.contains { $0.isActive && $0.isInvestment } }
    /// Gain over capital across all active investment wallets; nil while nothing was put in.
    var assetsGainPercent: Double? { investmentCapital > 0 ? (assetsTotal - investmentCapital) / investmentCapital : nil }

    /// Days left in the payday period, today counted.
    var daysLeftInPeriod: Int { PaydayCycle.current.days().left + 1 }
    /// What can be spent per day until the period ends, against what is usually spent.
    var outlook: SafeOutlook { SafeOutlook(safeToSpend: safeToSpend, daysLeft: daysLeftInPeriod, usualPerDay: health.usualPerDay) }

    /// Balance minus what already has to leave it: for each card, what is still owed on the last statement plus the
    /// charges since its cut-off (billed on the next statement), and this month's subscriptions paid from a wallet.
    var safeToSpend: Double { balance - cardDueTotal - upcomingBillsTotal }

    /// The balance over this period and where it goes, for the sheet behind the outlook.
    var balanceCourse: BalanceCourse {
        BalanceCourse(balance: balance, records: cashRecords, bills: bills, usualPerDay: outlook.usualPerDay, isEnough: outlook.isEnough,
                      interval: PaydayCycle.current.period(containing: Date(), calendar: calendar), calendar: calendar)
    }

    var averageDailySpending: Double {
        let now = Date()
        let days = calendar.range(of: .day, in: .month, for: now)?.count ?? 30
        return totalExpense / Double(days)
    }

    var savingsRate: Double {
        totalIncome > 0 ? netCashflow / totalIncome : 0
    }

    var previousMonthIncome: Double {
        monthlyCashflow.dropLast().last?.income ?? 0
    }

    var previousMonthExpense: Double {
        monthlyCashflow.dropLast().last?.expense ?? 0
    }

    var expenseChange: Double {
        totalExpense - previousMonthExpense
    }

    var previousMonthNetCashflow: Double {
        previousMonthIncome - previousMonthExpense
    }

    var netCashflowChange: Double {
        netCashflow - previousMonthNetCashflow
    }

    var incomeChange: Double {
        totalIncome - previousMonthIncome
    }

    var expenseChangePct: Double {
        previousMonthExpense > 0 ? (expenseChange / previousMonthExpense) * 100 : 0
    }

    var topCategoryName: String {
        categorySpending.first?.0.name ?? "-"
    }

    var topCategoryPct: Double {
        let total = categorySpending.map(\.amount).reduce(0, +)
        guard total > 0, let top = categorySpending.first else { return 0 }
        return top.amount / total * 100
    }

    @Published var errorMessage: String?

    @Published var health = FinancialHealth.empty

    private let calendar = Calendar.current

    func loadDashboard(userId: String, forceRefresh: Bool = false) async {
        if forceRefresh {
            isRefreshing = false
            isLoading = false
        }
        guard !isLoading, !isRefreshing else { return }

        if !forceRefresh, let cached = AppDataCache.shared.dashboardState(for: userId) {
            errorMessage = nil
            balance = cached.balance
            creditDebt = cached.creditDebt
            investmentCapital = cached.investmentCapital
            openingBalance = cached.openingBalance
            totalIncome = cached.totalIncome
            totalExpense = cached.totalExpense
            netCashflow = cached.netCashflow
            recentTransactions = cached.recentTransactions
            monthlyCashflow = cached.monthlyCashflow
            categorySpending = cached.categorySpending
            totalBudget = cached.totalBudget
            totalSpent = cached.totalSpent
            currentMonthTransactionCount = cached.currentMonthTransactionCount
            accounts = cached.accounts
            categories = cached.categories
            dailyExpenses = cached.dailyExpenses
            expensesByDay = cached.expensesByDay
            leadingExpenses = cached.leadingExpenses
            budgets = cached.budgets
            health = cached.health
            cardDueTotal = cached.cardDueTotal
            overdueBills = cached.overdueBills
            dueSoonBills = cached.dueSoonBills
            upcomingBillsTotal = cached.upcomingBillsTotal
            bills = cached.bills
            cashRecords = cached.cashRecords
            loadedUserId = userId
            hasLoadedOnce = true
            return
        }

        if forceRefresh, hasLoadedOnce {
            isRefreshing = true
        } else {
            isLoading = true
        }
        defer {
            isLoading = false
            isRefreshing = false
        }

        do {
            errorMessage = nil
            async let accountsTask = SupabaseRepository.shared.fetchAccounts(userId: userId)
            async let transactionsTask = TransactionStore.shared.fetchAll(userId: userId)
            async let categoriesTask = SupabaseRepository.shared.fetchCategories()
            async let budgetsTask = SupabaseRepository.shared.fetchBudgets(userId: userId)

            let (fetchedAccounts, transactions, fetchedCategories, budgets) = try await (accountsTask, transactionsTask, categoriesTask, budgetsTask)
            accounts = fetchedAccounts
            // Dompet and the pickers read this cache, so a Home refresh has to renew it too
            AppDataCache.shared.setAccounts(fetchedAccounts, for: userId)
            categories = fetchedCategories

            // Subscriptions can sit on any active wallet.
            let activeAccounts = fetchedAccounts.filter(\.isActive)
            let cards = activeAccounts.filter(\.isCreditCard)
            async let subsTask = SupabaseRepository.shared.fetchSubscriptions(accountIds: activeAccounts.map(\.id))
            async let plansTask = SupabaseRepository.shared.fetchInstallments(accountIds: cards.map(\.id))
            let subs = activeAccounts.isEmpty ? [] : ((try? await subsTask) ?? [])
            let installments = (try? await plansTask) ?? []
            let activeSubs = subs.filter { $0.isActive && $0.nextBillingDate != nil }
            upcomingSubscriptions = activeSubs
            totalMonthlySubscriptions = activeSubs.reduce(0) { $0 + $1.monthlyAmount }

            let billed = cards.compactMap { card in
                CreditStatement(card: card, transactions: transactions, installments: installments).map { (card, $0) }
            }
            let runningPeriod = PaydayCycle.current.period(containing: Date(), calendar: calendar)
            let periodEnd = runningPeriod.end
            // this period's charges are due only if their statement falls due before the period ends
            let cardBills = billed.flatMap { _, statement in
                [BalanceCourse.Entry(date: statement.dueDate, amount: statement.remaining)]
                    + (statement.nextDueDate < periodEnd ? [.init(date: statement.nextDueDate, amount: statement.currentPeriod)] : [])
            }
            cardDueTotal = cardBills.reduce(0) { $0 + $1.amount }
            overdueBills = billed
                .filter { $0.1.status == .overdue }
                .map { OverdueCardBill(card: $0.0, statement: $0.1) }
                .sorted { $0.statement.daysOverdue > $1.statement.daysOverdue }
            dueSoonBills = billed
                .filter { ($0.1.daysUntilDue ?? .max) <= Self.dueSoonDays }
                .map { OverdueCardBill(card: $0.0, statement: $0.1) }
                .sorted { ($0.statement.daysUntilDue ?? 0) < ($1.statement.daysUntilDue ?? 0) }
            let cardIds = Set(cards.map(\.id))
            let todayStart = calendar.startOfDay(for: Date())
            let walletBills = activeSubs
                .filter { !cardIds.contains($0.accountId) }
                .compactMap { sub in sub.nextBillingDateAsDate.map { BalanceCourse.Entry(date: $0, amount: sub.amount) } }
                .filter { $0.date >= todayStart && $0.date < periodEnd }
            upcomingBillsTotal = walletBills.reduce(0) { $0 + $1.amount }
            bills = cardBills + walletBills
            cashRecords = BalanceCourse.records(transactions.filter { $0.date >= runningPeriod.start },
                                                cash: Set(activeAccounts.filter { !$0.isCreditCard && !$0.isInvestment }.map(\.id)))
            // Reminders are background work (the shared-Workspace sync alone reads every Workspace): Beranda must not wait for them.
            let billedCards = billed.map(\.0), billedStatements = billed.map(\.1)
            Task {
                if ReminderSync.ownsReminders {
                    await ReminderSync.run(userId: userId)
                } else {
                    await NotificationManager.shared.resyncCardDue(cards: billedCards, statements: billedStatements)
                    await NotificationManager.shared.resyncInvestmentReminders(accounts: fetchedAccounts, transactions: transactions)
                }
            }

            // Archived wallets leave the totals, same as on Dompet.
            balance = WealthSummary(accounts: activeAccounts).cash
            creditDebt = cards.reduce(0) { $0 + max($1.balance, 0) }
            investmentCapital = activeAccounts.filter(\.isInvestment).reduce(0) { sum, account in
                sum + InvestmentSummary(account: account, transactions: transactions.filter {
                    $0.accountId == account.id || $0.counterpartyAccountId == account.id }).capital
            }

            let thisMonthTransactions = transactions.filter { isCurrentMonth($0.date) }
            currentMonthTransactionCount = thisMonthTransactions.count
            totalIncome = thisMonthTransactions.filter { $0.type == .income }.reduce(0) { $0 + $1.amount }
            totalExpense = thisMonthTransactions.filter { $0.type == .expense }.reduce(0) { $0 + $1.amount }
            netCashflow = totalIncome - totalExpense

            openingBalance = balance - netCashflow

            recentTransactions = Array(transactions.prefix(10))

            totalBudget = budgets.reduce(0) { $0 + $1.amount }

            self.budgets = budgets.map { budget in
                var copy = budget
                copy.spent = budget.spentInCurrentPeriod(transactions: transactions)
                return copy
            }
            totalSpent = self.budgets.reduce(0) { $0 + $1.spent }

            // One bar per day of the current period so far, from payday.
            let periodStart = PaydayCycle.current.period(containing: Date(), calendar: calendar).start
            let cal = calendar
            let dayIndex = { (date: Date) in
                cal.dateComponents([.day], from: periodStart, to: cal.startOfDay(for: date)).day ?? 0
            }
            let today = dayIndex(Date()) + 1
            expensesByDay = PeriodStatistics.expensesByDay(thisMonthTransactions, from: periodStart, days: today, calendar: cal)
            dailyExpenses = expensesByDay.map { $0.reduce(0) { $0 + $1.amount } }
            // the blanks before the first day of the calendar (Monday first) show the period before
            let blanks = (cal.component(.weekday, from: periodStart) + 5) % 7
            var tail = Array(repeating: 0.0, count: blanks)
            for tx in transactions where tx.type == .expense {
                let index = dayIndex(tx.date)
                if index < 0, index >= -blanks { tail[blanks + index] += tx.amount }
            }
            leadingExpenses = tail

            var categorySpendingMap: [String: Double] = [:]
            for tx in thisMonthTransactions where tx.type == .expense {
                guard let catId = tx.categoryId else { continue }
                categorySpendingMap[catId, default: 0] += tx.amount
            }

            categorySpending = categorySpendingMap
                .sorted { $0.value > $1.value }
                .compactMap { id, amount in
                    guard let cat = categories.first(where: { $0.id == id }) else { return nil }
                    return (cat, amount)
                }

            monthlyCashflow = computeMonthlyCashflow(transactions: transactions, months: 5)
            health = computeHealth(transactions: transactions)
            AppDataCache.shared.setDashboardState(.init(
                balance: balance,
                creditDebt: creditDebt,
                investmentCapital: investmentCapital,
                openingBalance: openingBalance,
                totalIncome: totalIncome,
                totalExpense: totalExpense,
                netCashflow: netCashflow,
                recentTransactions: recentTransactions,
                monthlyCashflow: monthlyCashflow,
                categorySpending: categorySpending,
                totalBudget: totalBudget,
                totalSpent: totalSpent,
                currentMonthTransactionCount: currentMonthTransactionCount,
                accounts: accounts,
                categories: categories,
                dailyExpenses: dailyExpenses,
                expensesByDay: expensesByDay,
                leadingExpenses: leadingExpenses,
                budgets: self.budgets,
                health: health,
                cardDueTotal: cardDueTotal,
                upcomingBillsTotal: upcomingBillsTotal,
                bills: bills,
                cashRecords: cashRecords,
                overdueBills: overdueBills,
                dueSoonBills: dueSoonBills
            ), for: userId)
            loadedUserId = userId
            hasLoadedOnce = true
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
            hasLoadedOnce = true
        }
    }

    /// Scores the last three finished payday cycles and today's balances.
    private func computeHealth(transactions: [Transaction]) -> FinancialHealth {
        let now = Date()
        let cycle = PaydayCycle.current
        let cashflow = FinancialHealth.cashflowCycles(transactions, cycle: cycle, now: now, calendar: calendar)
        let cards = accounts.filter { $0.isActive && $0.isCreditCard }
        let startOfToday = calendar.startOfDay(for: now)
        return FinancialHealth(.init(
            monthlyIncome: cashflow.income,
            monthlyExpense: cashflow.expense,
            liquidBalance: balance,
            creditDebt: cards.reduce(0) { $0 + max($1.balance, 0) },
            creditLimit: cards.reduce(0) { $0 + ($1.creditLimit ?? 0) },
            hasCreditCard: !cards.isEmpty,
            budgetTotal: totalBudget,
            budgetSpent: totalSpent,
            monthProgress: FinancialHealth.cycleProgress(cycle, on: now, calendar: calendar),
            topExpenseCategory: categorySpending.first?.0.name,
            hasTransactions: transactions.contains { $0.type == .income || $0.type == .expense },
            daysOfData: transactions.filter { $0.type != .adjustment }.map(\.date).min()
                .map { calendar.dateComponents([.day], from: calendar.startOfDay(for: $0), to: startOfToday).day ?? 0 } ?? 0,
            overdueBills: overdueBills.map {
                .init(cardName: $0.card.name, amount: $0.statement.remaining, daysLate: $0.statement.daysOverdue)
            },
            totalBalance: WealthSummary(accounts: accounts.filter(\.isActive)).total,
            safeToSpend: safeToSpend,
            daysLeft: daysLeftInPeriod,
            cyclesAreRunning: cashflow.isRunning
        ))
    }

    /// "Bulan ini" runs from payday (the calendar month when payday is the 1st).
    private func isCurrentMonth(_ date: Date) -> Bool {
        PaydayCycle.current.contains(date, calendar: calendar)
    }

    private func computeMonthlyCashflow(transactions: [Transaction], months: Int) -> [(String, income: Double, expense: Double)] {
        var result: [(String, income: Double, expense: Double)] = []
        let now = Date()
        for i in (0..<months).reversed() {
            guard let monthDate = calendar.date(byAdding: .month, value: -i, to: now) else { continue }
            let month = calendar.component(.month, from: monthDate)
            let year = calendar.component(.year, from: monthDate)

            let monthTxs = transactions.filter { tx in
                let txMonth = calendar.component(.month, from: tx.date)
                let txYear = calendar.component(.year, from: tx.date)
                return txMonth == month && txYear == year
            }

            let income = monthTxs.filter { $0.type == .income }.reduce(0) { $0 + $1.amount }
            let expense = monthTxs.filter { $0.type == .expense }.reduce(0) { $0 + $1.amount }

            let label = shortMonthLabel(month, year)
            result.append((label, income, expense))
        }
        return result
    }

    private func shortMonthLabel(_ month: Int, _ year: Int) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM"
        formatter.locale = AppLanguage.locale
        guard let date = calendar.date(from: DateComponents(year: year, month: month)) else { return "" }
        return formatter.string(from: date)
    }
}


/// A card whose last statement is past due and still owed.
struct OverdueCardBill: Identifiable {
    let card: Account
    let statement: CreditStatement
    var id: String { card.id }
}
