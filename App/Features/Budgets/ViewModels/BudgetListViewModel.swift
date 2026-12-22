import Foundation

struct BudgetListItem: Identifiable {
    let id: String
    let category: Category
    let budget: Budget?
}

@MainActor
final class BudgetListViewModel: ObservableObject {
    @Published var budgets: [Budget] = []
    @Published var categories: [Category] = []
    @Published var totalBudget: Double = 0
    @Published var totalSpent: Double = 0
    @Published var isLoading = false
    @Published var isRefreshing = false
    @Published var hasLoadedOnce = false
    @Published var errorMessage: String?
    @Published var allExpenseTransactions: [Transaction] = []
    @Published var accounts: [Account] = []
    /// Hidden categories (and their budgets) stay off the Budget page and Tambah budget.
    @Published var preferences: [CategoryPreference] = []

    private var loadedUserId: String?

    var totalRemaining: Double { totalBudget - totalSpent }

    var budgetItems: [BudgetListItem] {
        let categories = expenseCategories
        let set = categories.compactMap { category in budgets.first { $0.categoryId == category.id } }
        let setItems = Budget.mostUrgentFirst(set).compactMap { budget in
            categories.first { $0.id == budget.categoryId }.map { BudgetListItem(id: $0.id, category: $0, budget: budget) }
        }

        let unsetItems = categories
            .filter { category in !budgets.contains(where: { $0.categoryId == category.id }) }
            .map { BudgetListItem(id: $0.id, category: $0, budget: nil) }

        return setItems + unsetItems
    }

    /// Shown expense categories (hidden and system ones left out), the ones Budget lists.
    var shownExpenseCategories: [Category] { expenseCategories }

    private var expenseCategories: [Category] {
        // Penyesuaian Saldo is used by balance corrections on its own and never gets a budget.
        categories.filter { $0.type == .expense && !CategoryCatalog.isSystem($0) }.arranged(by: preferences).shown
    }

    /// Budgets of shown categories only.
    var visibleBudgets: [Budget] {
        let shown = Set(expenseCategories.map(\.id))
        return budgets.filter { shown.contains($0.categoryId) }
    }

    /// Shown expense categories without a budget, in the user's order (Tambah budget step 1).
    var availableCategories: [Category] {
        expenseCategories.filter { category in !budgets.contains { $0.categoryId == category.id } }
    }

    /// Average spent in the category over the last 3 full payday periods.
    func threeMonthAverage(categoryId: String) -> Double {
        let cycle = PaydayCycle.current
        let periods = (1...3).map { cycle.period(offset: -$0) }
        let total = allExpenseTransactions
            .filter { tx in tx.type == .expense && tx.categoryId == categoryId && periods.contains { $0.start <= tx.date && tx.date < $0.end } }
            .reduce(0) { $0 + $1.amount }
        return (total / 3).rounded()
    }

    /// Spent in the category during the running period.
    func spentThisPeriod(categoryId: String) -> Double {
        let period = PaydayCycle.current.period(containing: Date())
        return allExpenseTransactions
            .filter { $0.type == .expense && $0.categoryId == categoryId && $0.date >= period.start && $0.date < period.end }
            .reduce(0) { $0 + $1.amount }
    }

    func loadBudgets(userId: String, forceRefresh: Bool = false) async {
        if forceRefresh {
            isRefreshing = false
            isLoading = false
        }
        guard !isLoading, !isRefreshing else { return }

        if !forceRefresh, hasLoadedOnce, loadedUserId == userId {
            return
        }

        if !forceRefresh, let cached = AppDataCache.shared.budgetState(for: userId) {
            errorMessage = nil
            loadedUserId = userId
            hasLoadedOnce = true
            budgets = cached.budgets
            categories = cached.categories
            allExpenseTransactions = cached.allExpenseTransactions
            accounts = cached.accounts
            preferences = (try? await SupabaseRepository.shared.fetchCategoryPreferences()) ?? preferences
            recalculate()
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
            async let budgetsTask = SupabaseRepository.shared.fetchBudgets(userId: userId)
            async let categoriesTask = SupabaseRepository.shared.fetchCategories()
            async let transactionsTask = TransactionStore.shared.fetchAll(userId: userId)
            async let accountsTask = SupabaseRepository.shared.fetchAccounts(userId: userId)
            async let preferencesTask = SupabaseRepository.shared.fetchCategoryPreferences()

            let (fetchedBudgets, fetchedCategories, fetchedTransactions, fetchedAccounts) = try await (
                budgetsTask,
                categoriesTask,
                transactionsTask,
                accountsTask
            )

            budgets = fetchedBudgets.map { budget in
                var copy = budget
                copy.spent = budget.spentInCurrentPeriod(transactions: fetchedTransactions)
                return copy
            }

            preferences = (try? await preferencesTask) ?? preferences
            categories = fetchedCategories
            allExpenseTransactions = fetchedTransactions
            accounts = fetchedAccounts
            recalculate()
            loadedUserId = userId
            hasLoadedOnce = true
            AppDataCache.shared.setBudgetState(.init(
                budgets: budgets,
                categories: categories,
                allExpenseTransactions: allExpenseTransactions,
                accounts: accounts
            ), for: userId)
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
            hasLoadedOnce = true
        }
    }

    func addBudget(categoryId: String, name: String, amount: Double, periodUnit: String, periodInterval: Int, startDate: String, endDate: String?, userId: String) async -> Bool {
        do {
            let budget = try await SupabaseRepository.shared.createBudget(
                categoryId: categoryId, name: name, amount: amount,
                periodUnit: periodUnit, periodInterval: periodInterval,
                startDate: startDate, endDate: endDate, userId: userId
            )
            budgets.append(budget)
            recalculate()
            cacheCurrentState()
            NotificationCenter.default.post(name: .dataDidChange, object: nil)
            return true
        } catch is CancellationError {
            return false
        } catch {
            print("❌ addBudget failed: \(error)")
            return false
        }
    }

    func setBudget(categoryId: String, name: String, amount: Double, periodUnit: String, periodInterval: Int, startDate: String, endDate: String?, userId: String) async -> Bool {
        do {
            let budget = try await SupabaseRepository.shared.createBudget(
                categoryId: categoryId, name: name, amount: amount,
                periodUnit: periodUnit, periodInterval: periodInterval,
                startDate: startDate, endDate: endDate, userId: userId
            )
            budgets.append(budget)
            recalculate()
            cacheCurrentState()
            NotificationCenter.default.post(name: .dataDidChange, object: nil)
            return true
        } catch is CancellationError {
            return false
        } catch {
            print("❌ setBudget failed: \(error)")
            return false
        }
    }

    func updateBudget(id: String, name: String, amount: Double, periodUnit: String, periodInterval: Int, startDate: String, endDate: String?, isActive: Bool) async -> Bool {
        do {
            let updated = try await SupabaseRepository.shared.updateBudget(
                id: id, name: name, amount: amount,
                periodUnit: periodUnit, periodInterval: periodInterval,
                startDate: startDate, endDate: endDate, isActive: isActive
            )
            if let idx = budgets.firstIndex(where: { $0.id == updated.id }) {
                budgets[idx] = updated
            }
            recalculate()
            cacheCurrentState()
            NotificationCenter.default.post(name: .dataDidChange, object: nil)
            return true
        } catch is CancellationError {
            return false
        } catch {
            print("❌ updateBudget failed: \(error)")
            return false
        }
    }

    /// Changes a budget's amount: for good from this period on, or for N periods (fixed dates),
    /// after which it returns to its own amount by itself.
    func saveAmount(budget: Budget, amount: Double, duration: BudgetAmountDuration) async -> Bool {
        let cycle = PaydayCycle.current
        let start = cycle.period(containing: Date()).start
        do {
            switch duration {
            case .forever:
                // a base amount does not end a temporary one on the server, which would then keep winning
                if budget.temporary != nil {
                    try await SupabaseRepository.shared.cancelBudgetTemporary(budgetId: budget.id, periodStart: start)
                }
                try await SupabaseRepository.shared.setBudgetAmount(
                    budgetId: budget.id, amount: amount, kind: "base", from: start, to: nil)
            case .periods(let n):
                try await SupabaseRepository.shared.setBudgetAmount(
                    budgetId: budget.id, amount: amount, kind: "temporary", from: start,
                    to: cycle.period(offset: max(n, 1) - 1).end)
            }
            await reload()
            return true
        } catch {
            print("❌ saveAmount failed: \(error)")
            // the temporary amount may already be gone
            if budget.temporary != nil, duration == .forever { await reload() }
            return false
        }
    }

    /// Back to the budget's own amount from this period on.
    func cancelTemporary(budget: Budget) async -> Bool {
        do {
            try await SupabaseRepository.shared.cancelBudgetTemporary(
                budgetId: budget.id, periodStart: PaydayCycle.current.period(containing: Date()).start)
            await reload()
            return true
        } catch {
            print("❌ cancelTemporary failed: \(error)")
            return false
        }
    }

    private func reload() async {
        if let userId = loadedUserId { await loadBudgets(userId: userId, forceRefresh: true) }
        NotificationCenter.default.post(name: .dataDidChange, object: nil)
    }

    func removeBudget(id: String) async -> Bool {
        do {
            try await SupabaseRepository.shared.softDeleteBudget(id: id)
            budgets.removeAll { $0.id == id }
            recalculate()
            cacheCurrentState()
            NotificationCenter.default.post(name: .dataDidChange, object: nil)
            return true
        } catch is CancellationError {
            return false
        } catch {
            print("❌ removeBudget failed: \(error)")
            return false
        }
    }

    private func recalculate() {
        totalBudget = visibleBudgets.reduce(0) { $0 + $1.amount }
        totalSpent = visibleBudgets.reduce(0) { $0 + $1.spent }
    }

    private func cacheCurrentState() {
        guard let userId = loadedUserId else { return }
        AppDataCache.shared.setBudgetState(.init(
            budgets: budgets,
            categories: categories,
            allExpenseTransactions: allExpenseTransactions,
            accounts: accounts
        ), for: userId)
    }
}
