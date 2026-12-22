import Combine
import SwiftUI

@MainActor
final class TransactionListViewModel: ObservableObject {
    @Published var allTransactions: [Transaction] = [] { didSet { runningCache = nil } }
    @Published var categories: [Category] = []
    @Published var accounts: [Account] = [] { didSet { runningCache = nil } }
    /// 0% card installments, for the "Cicilan berjalan" marker above the list.
    @Published var installments: [CardInstallment] = [] { didSet { runningCache = nil } }
    /// Every day and period of the history without the rows swiped away; the hero, calendar and list read this.
    @Published private(set) var days: TransactionDays
    /// Swiped away and waiting out the Urungkan window; the delete runs when it ends.
    @Published private(set) var hiddenIds: Set<String> = []
    @Published var isLoading = false
    @Published var isRefreshing = false
    @Published var hasLoadedOnce = false
    @Published var errorMessage: String?
    private var loadedUserId: String?
    private var cancellables = Set<AnyCancellable>()
    /// Purchases behind running installments that are older than the months loaded.
    private var extraPurchases: [Transaction] = [] { didSet { runningCache = nil } }

    private var deleteTasks: [String: Task<Void, Never>] = [:]
    /// The very first transaction, known before the history is downloaded.
    private var firstDate: Date?
    private var loadedSince: Date?
    private var cycle = PaydayCycle.current

    init() {
        days = TransactionDays([], loadedSince: nil, cycle: .current)
        // The transactions live in the shared store; this keeps the list and its figures in step with it.
        Publishers.CombineLatest(TransactionStore.shared.$transactions, TransactionStore.shared.$loadedSince)
            .sink { [weak self] list, since in
                guard let self else { return }
                self.allTransactions = list
                self.loadedSince = since
                if since == nil { self.firstDate = nil } // another Workspace
                self.rebuild()
                if !self.installments.isEmpty { Task { await self.loadMissingPurchases() } }
            }
            .store(in: &cancellables)
    }

    /// Nothing recorded at all, as opposed to nothing in the months loaded.
    var hasNoTransactions: Bool { allTransactions.isEmpty && firstDate == nil }
    /// All of the history is here.
    var isComplete: Bool { TransactionStore.shared.isComplete }

    private func rebuild() {
        cycle = .current
        days = TransactionDays(hiddenIds.isEmpty ? allTransactions : allTransactions.filter { !hiddenIds.contains($0.id) },
                               loadedSince: loadedSince, first: firstDate, cycle: cycle)
    }

    /// A new day or another payday since the figures were worked out.
    func refreshDays() {
        if !Calendar.current.isDateInToday(days.today) || cycle != .current { rebuild() }
    }

    // MARK: Older months

    private var wantedSince: Date?
    private var olderTask: Task<Void, Never>?

    /// Downloads everything from `date` on. Several calls at once become one or two requests.
    func ensureLoaded(since date: Date) async {
        guard let userId = TransactionStore.shared.userId, date < loadedSince ?? .distantFuture else { return }
        wantedSince = min(wantedSince ?? date, date)
        if olderTask == nil {
            olderTask = Task {
                while let wanted = wantedSince {
                    wantedSince = nil
                    try? await TransactionStore.shared.ensureLoaded(userId: userId, since: wanted)
                }
                olderTask = nil
            }
        }
        await olderTask?.value
    }

    private func loadFirstDate(userId: String) async {
        do { firstDate = try await SupabaseRepository.shared.firstTransactionDate(userId: userId) } catch { return }
        rebuild()
    }

    // MARK: Search

    /// What the search word and the filters leave, newest first.
    func search(_ query: String, filter: TransactionFilter) -> [Transaction] {
        let names = Dictionary(categories.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return allTransactions.filter {
            !hiddenIds.contains($0.id) && filter.matches($0)
                // the word is looked for in what the row shows: the note or the category name
                && $0.matches(search: query, categoryName: $0.categoryId.flatMap { names[$0] })
        }
    }

    // MARK: Swipe to delete

    /// Hides the row at once and offers Urungkan; the real delete runs when the toast ends.
    func delete(_ transaction: Transaction) {
        let id = transaction.id
        setHidden(id, true)
        ToastCenter.shared.show(L("Transaksi dihapus"), icon: .trash, undo: .init(run: { [weak self] in self?.undoDelete(id) }), duration: 3.8)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        deleteTasks[id] = Task {
            try? await Task.sleep(for: .seconds(3.8))
            guard !Task.isCancelled else { return }
            do {
                try await SupabaseRepository.shared.softDeleteTransaction(id: id)
                NotificationCenter.default.post(name: .dataDidChange, object: nil)
            } catch {
                setHidden(id, false)
            }
            deleteTasks[id] = nil
        }
    }

    private func undoDelete(_ id: String) {
        deleteTasks[id]?.cancel()
        deleteTasks[id] = nil
        setHidden(id, false)
    }

    private func setHidden(_ id: String, _ hidden: Bool) {
        withAnimation(.smooth(duration: 0.38)) {
            if hidden { hiddenIds.insert(id) } else { hiddenIds.remove(id) }
            rebuild()
        }
    }

    // MARK: Running installments

    /// Cleared whenever the data it is built from changes, so a render never recomputes it.
    private var runningCache: (list: [RunningInstallment], byTransaction: [String: RunningInstallment])?

    private var running: (list: [RunningInstallment], byTransaction: [String: RunningInstallment]) {
        if let runningCache { return runningCache }
        var list: [RunningInstallment] = []
        if !installments.isEmpty {
            let end = PaydayCycle.current.period(containing: Date()).end.addingTimeInterval(-1)
            list = RunningInstallments.compute(installments: installments, transactions: allTransactions + extraPurchases, accounts: accounts, periodEnd: end)
        }
        let value = (list, Dictionary(list.map { ($0.transactionId, $0) }, uniquingKeysWith: { first, _ in first }))
        runningCache = value
        return value
    }

    /// Installments still being billed at the end of the current payday period.
    var runningInstallments: [RunningInstallment] { running.list }
    /// The same installments by the id of their purchase, for the list rows.
    var runningByTransaction: [String: RunningInstallment] { running.byTransaction }

    func refreshInstallments() async {
        let ids = accounts.filter(\.isCreditCard).map(\.id)
        guard !ids.isEmpty else { installments = []; return }
        if let fetched = try? await SupabaseRepository.shared.fetchInstallments(accountIds: ids) { installments = fetched }
        await loadMissingPurchases()
    }

    /// An installment can be older than the months loaded; its purchase is read on its own so the plan still shows.
    private func loadMissingPurchases() async {
        let have = Set(allTransactions.map(\.id))
        let missing = installments.map(\.transactionId).filter { !have.contains($0) }
        guard Set(missing) != Set(extraPurchases.map(\.id)) else { return }
        extraPurchases = missing.isEmpty ? [] : ((try? await SupabaseRepository.shared.fetchTransactions(ids: missing)) ?? [])
    }

    /// A write elsewhere: wallets, categories and installments again. The transactions reload through the store.
    func refreshSupportData(userId: String) async {
        async let cats = SupabaseRepository.shared.fetchCategories()
        async let accts = SupabaseRepository.shared.fetchAccounts(userId: userId)
        if let c = try? await cats { categories = c }
        if let a = try? await accts { accounts = a }
        AppDataCache.shared.setTransactionState(.init(categories: categories, accounts: accounts), for: userId)
        await loadFirstDate(userId: userId)
        await refreshInstallments()
    }

    /// `months == nil` settles the plan now. Returns whether it saved.
    func changeInstallment(id: String, months: Int?) async -> Bool {
        do {
            if let months { try await SupabaseRepository.shared.updateInstallmentMonths(id: id, months: months) }
            else { try await SupabaseRepository.shared.deleteInstallment(id: id) }
        } catch { return false }
        await refreshInstallments()
        NotificationCenter.default.post(name: .dataDidChange, object: nil)
        return true
    }

    /// Takes back a payoff that goes into the next statement. Returns whether it saved.
    func undoPayoff(id: String) async -> Bool {
        do { try await SupabaseRepository.shared.undoInstallmentSettlement(id: id) } catch { return false }
        await refreshInstallments()
        NotificationCenter.default.post(name: .dataDidChange, object: nil)
        return true
    }

    func loadTransactions(userId: String, forceRefresh: Bool = false) async {
        if forceRefresh {
            isRefreshing = false
            isLoading = false
        }
        guard !isLoading, !isRefreshing else { return }
        let store = TransactionStore.shared

        if !forceRefresh, store.userId == userId, store.hasLoaded, let cached = AppDataCache.shared.transactionState(for: userId) {
            errorMessage = nil
            categories = cached.categories
            accounts = cached.accounts
            loadedUserId = userId
            Task { await loadFirstDate(userId: userId) }
            hasLoadedOnce = true
            await refreshInstallments()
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
            async let categoriesTask = SupabaseRepository.shared.fetchCategories()
            async let accountsTask = SupabaseRepository.shared.fetchAccounts(userId: userId)
            if forceRefresh, store.userId == userId, store.hasLoaded {
                await store.reload()
            } else {
                try await store.load(userId: userId)
            }
            let (fetchedCategories, fetchedAccounts) = try await (categoriesTask, accountsTask)
            categories = fetchedCategories
            accounts = fetchedAccounts
            AppDataCache.shared.setTransactionState(.init(categories: categories, accounts: accounts), for: userId)
            loadedUserId = userId
            if store.transactions.isEmpty { await loadFirstDate(userId: userId) } else { Task { await loadFirstDate(userId: userId) } }
            hasLoadedOnce = true
            await refreshInstallments()
        } catch {
            if error is CancellationError { return }
            errorMessage = error.localizedDescription
            hasLoadedOnce = true
        }
    }
}
