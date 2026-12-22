import SwiftUI

/// The Transaksi tab: what went out and came in this payday period, a week at a time, and the list from the picked day back.
/// One day (`focus.selected`) decides all three: the hero shows its period, the calendar its week, the list starts at it.
struct TransactionListView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @StateObject private var viewModel: TransactionListViewModel
    @ObservedObject private var store = TransactionStore.shared

    /// True while the Transaksi tab is showing; leaving it starts over at today.
    private let isActive: Bool
    /// Counts taps on the Transaksi tab while it is already showing: back to the top and to today.
    private let todayRequests: Int
    /// Opens the add-transaction form from the empty state.
    private let onAdd: () -> Void

    init(viewModel: TransactionListViewModel = TransactionListViewModel(), isActive: Bool = true, todayRequests: Int = 0,
         onAdd: @escaping () -> Void = {}) {
        _viewModel = StateObject(wrappedValue: viewModel)
        self.isActive = isActive
        self.todayRequests = todayRequests
        self.onAdd = onAdd
    }

    @AppStorage("isBalanceVisible") private var isBalanceVisibleStorage = true
    @State private var isBalanceVisible = true
    @State private var focus = DayFocus(Calendar.current.startOfDay(for: Date()))
    /// The first day of the list. Scrolling moves `focus.selected` on, not this.
    @State private var start = Calendar.current.startOfDay(for: Date())
    /// Keluar or Masuk, when one of them is picked.
    @State private var flow: TransactionDays.Flow?
    /// The day selected before Keluar or Masuk was picked.
    @State private var dayBeforeFlow: Date?
    @State private var listTop: CGFloat = 0
    @State private var showsSearch = false
    @State private var showsPeriods = false
    /// The purchase behind a tapped running installment.
    @State private var openedInstallment: Transaction?
    @State private var payoffItem: RunningInstallment?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private static let topId = "top"
    /// Scrolled to the top of the screen, the calendar right under it is pinned and the list starts below that.
    private static let pinId = "pin"

    var body: some View {
        NavigationStack {
            ZStack {
                page
                    .opacity(showsSearch ? 0 : 1)
                    .allowsHitTesting(!showsSearch)
                    .accessibilityHidden(showsSearch)
                if showsSearch {
                    TransactionSearchView(viewModel: viewModel, isBalanceVisible: isBalanceVisible) { setSearch(false) }
                        .transition(.opacity)
                }
            }
            .background(Color.appBackground)
            .fadesUnderBars()
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: TransactionRoute.self) { route in
                if let transaction = viewModel.allTransactions.first(where: { $0.id == route.id }) {
                    TransactionDetailView(transaction: transaction, categories: viewModel.categories, accounts: viewModel.accounts).detailPage()
                }
            }
            .navigationDestination(isPresented: Binding(get: { openedInstallment != nil }, set: { if !$0 { openedInstallment = nil } })) {
                if let transaction = openedInstallment {
                    TransactionDetailView(transaction: transaction, categories: viewModel.categories, accounts: viewModel.accounts).detailPage()
                }
            }
            .onAppear { isBalanceVisible = isBalanceVisibleStorage }
            .onChange(of: isBalanceVisibleStorage) { _, newValue in isBalanceVisible = newValue }
            .onChange(of: scenePhase) { _, phase in if phase == .active { viewModel.refreshDays() } }
            .task {
                guard let userId = authViewModel.currentUser?.id, !viewModel.hasLoadedOnce else { return }
                await viewModel.loadTransactions(userId: userId)
            }
            .onReceive(NotificationCenter.default.publisher(for: .dataDidChange)) { _ in
                guard let userId = authViewModel.currentUser?.id else { return }
                // the transactions reload once through the store; wallets, categories and installments here
                Task { await viewModel.refreshSupportData(userId: userId) }
            }
            .sheet(item: $payoffItem) { item in
                if let card = viewModel.accounts.first(where: { $0.id == item.accountId }), let userId = authViewModel.currentUser?.id {
                    InstallmentPayoffSheet(item: item, card: card,
                                           wallets: viewModel.accounts.filter { $0.isActive && !$0.isCreditCard && !$0.isInvestment },
                                           categories: viewModel.categories, userId: userId,
                                           onDone: { Task { await viewModel.refreshInstallments() } })
                }
            }
        }
        .trackScreen("transactions")
    }

    // MARK: Page

    private var page: some View {
        ScrollViewReader { proxy in
            // A List, so rows get the native swipe-to-delete; every other block is a full-width, unstyled row.
            List {
                Color.clear.frame(height: 0).id(Self.topId).flatRow()
                header.flatRow()

                if let error = viewModel.errorMessage, !viewModel.hasLoadedOnce {
                    errorStateView(message: error).padding(24).flatRow()
                } else if !viewModel.hasLoadedOnce {
                    TransactionSkeleton().flatRow()
                } else {
                    if let error = viewModel.errorMessage {
                        ErrorBanner(message: error).padding(.horizontal, 24).padding(.top, 16).flatRow()
                    }
                    TransactionHero(days: viewModel.days, focus: focus, flow: flow, isVisible: isBalanceVisible,
                                    onPeriod: { showsPeriods = true }, onFlow: { toggle($0, proxy) }) { installments }
                        .flatRow()
                    Color.clear.frame(height: 1).id(Self.pinId).flatRow()

                    Section {
                        rows
                        Color.clear.frame(height: 96).flatRow() // room for the capture bar
                    } header: {
                        WeekCalendar(days: viewModel.days, focus: focus, flow: flow, isVisible: isBalanceVisible,
                                     onPick: { pick($0, proxy) }, onSwipe: { swipe(to: $0, proxy) })
                            .onGeometryChange(for: Bool.self) { [listTop] in $0.frame(in: .global).minY <= listTop + 2 } action: { pinned in
                                focus.isPinned = pinned
                                // back at the hero: the list's first day is the one on screen
                                if !pinned { focus.scrolled(to: start) }
                            }
                            .textCase(nil)
                            .listRowInsets(EdgeInsets())
                    }
                    .listSectionSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .environment(\.defaultMinListRowHeight, 0)
            .environment(\.defaultMinListHeaderHeight, 0)
            .listRowSpacing(0)
            .listSectionSpacing(0)
            .animation(.easeInOut(duration: 0.3), value: viewModel.hasLoadedOnce)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { listTop = $0 }
            // rows pass behind the pinned calendar, so they must not come out again behind the clock
            .overlay(alignment: .top) { Color.appBackground.frame(height: 0).background(Color.appBackground.ignoresSafeArea(edges: .top)) }
            .refreshable {
                guard let userId = authViewModel.currentUser?.id else { return }
                await runRefresh { await viewModel.loadTransactions(userId: userId, forceRefresh: true) }
            }
            .onChange(of: isActive) { _, active in if active { viewModel.refreshDays() } else { startOver(proxy) } }
            .onChange(of: todayRequests) { startOver(proxy, animated: true) }
            .onChange(of: viewModel.days.today) { startOver(proxy) }
            .sheet(isPresented: $showsPeriods) {
                PeriodPickerSheet(days: viewModel.days, selected: viewModel.days.period(containing: focus.selected).id, isVisible: isBalanceVisible,
                                  onLoad: { await viewModel.ensureLoaded(since: $0) }) { period in
                    showsPeriods = false
                    show(viewModel.days.lastDay(of: period), proxy)
                }
            }
        }
    }

    private var header: some View {
        ScreenHeader(title: L("Transaksi")) {
            Button { setSearch(true) } label: { Image(systemName: "magnifyingglass").frame(width: 32, height: 44) }
                .accessibilityLabel(L("Cari transaksi"))
                .disabled(!viewModel.hasLoadedOnce)
            Button {
                withAnimation(.smooth) { isBalanceVisible.toggle() }
                isBalanceVisibleStorage = isBalanceVisible
            } label: {
                Image(systemName: isBalanceVisible ? "eye" : "eye.slash").frame(width: 32, height: 44)
            }
            .accessibilityLabel(isBalanceVisible ? L("Sembunyikan saldo") : L("Tampilkan saldo"))
        }
        .buttonStyle(.plain)
    }

    /// 0% installments still being billed this period.
    @ViewBuilder private var installments: some View {
        let running = viewModel.runningInstallments
        if !running.isEmpty {
            RunningInstallmentsLink(items: running, isBalanceVisible: isBalanceVisible, onOpen: { id in
                openedInstallment = viewModel.allTransactions.first { $0.id == id }
            }, onChange: { id, months in await viewModel.changeInstallment(id: id, months: months) },
            onPayoff: { payoffItem = $0 },
            onUndoPayoff: { await viewModel.undoPayoff(id: $0.id) })
        }
    }

    private func errorStateView(message: String) -> some View {
        ErrorStateView(message: message) {
            guard let userId = authViewModel.currentUser?.id else { return }
            Task { await viewModel.loadTransactions(userId: userId, forceRefresh: true) }
        }
    }

    // MARK: The selected day

    /// Selects `day` and starts the list at it. The page stays where it is: with the calendar pinned, the list starts right under it.
    private func show(_ day: Date, _ proxy: ScrollViewProxy) {
        focus.hold()
        start = day
        focus.selected = day
        if focus.isPinned { proxy.scrollTo(Self.pinId, anchor: .top) }
        let period = viewModel.days.period(containing: day)
        if !period.isComplete { Task { await viewModel.ensureLoaded(since: period.interval.start) } }
    }

    private func pick(_ day: Date, _ proxy: ScrollViewProxy) {
        guard day != start || day != focus.selected else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        show(day, proxy)
    }

    /// The calendar was swiped to another week: its last day with transactions, once they are here.
    private func swipe(to monday: Date, _ proxy: ScrollViewProxy) {
        UISelectionFeedbackGenerator().selectionChanged()
        let day = viewModel.days.lastDay(inWeek: monday, flow: flow)
        show(day, proxy)
        let period = viewModel.days.period(containing: monday)
        guard !period.isComplete else { return }
        Task {
            await viewModel.ensureLoaded(since: period.interval.start)
            guard focus.selected == day, start == day else { return }
            show(viewModel.days.lastDay(inWeek: monday, flow: flow), proxy)
        }
    }

    /// Keluar or Masuk was tapped; tapping the picked one lets go of it and returns to the day before.
    private func toggle(_ new: TransactionDays.Flow, _ proxy: ScrollViewProxy) {
        UISelectionFeedbackGenerator().selectionChanged()
        let before = dayBeforeFlow ?? focus.selected
        if flow == new {
            flow = nil
            dayBeforeFlow = nil
            show(before, proxy)
            return
        }
        dayBeforeFlow = before
        flow = new
        guard new == .income else { return show(before, proxy) }
        if let day = viewModel.days.lastIncomeDay(upTo: focus.selected) { return show(day, proxy) }
        show(focus.selected, proxy)
        guard !store.isComplete else { return }
        // none in the months here: look through the older ones
        let from = focus.selected
        Task {
            await store.loadAll()
            guard flow == .income, focus.selected == from, let day = viewModel.days.lastIncomeDay(upTo: from) else { return }
            show(day, proxy)
        }
    }

    /// The top of the page at today, without filter or search.
    private func startOver(_ proxy: ScrollViewProxy, animated: Bool = false) {
        if showsSearch { setSearch(false) }
        flow = nil
        dayBeforeFlow = nil
        show(viewModel.days.today, proxy)
        withAnimation(animated && !reduceMotion ? .smooth(duration: 0.35) : nil) { proxy.scrollTo(Self.topId, anchor: .top) }
    }

    private func setSearch(_ shows: Bool) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { showsSearch = shows }
    }

    // MARK: List

    @ViewBuilder private var rows: some View {
        if viewModel.hasNoTransactions {
            VStack(spacing: 22) {
                EmptyMessage(
                    icon: "tray",
                    title: L("Belum ada transaksi"),
                    message: L("Pemasukan dan pengeluaran yang kamu catat di %@ akan muncul di sini.", PaydayCycle.current.label())
                )
                EmptyStateButton(title: L("Catat transaksi"), action: onAdd)
            }
            .padding(.horizontal, 40)
            .padding(.top, 40)
            .flatRow()
        } else if !viewModel.days.period(containing: start).isComplete {
            // the day asked for is still being downloaded
            TransactionSkeleton.Rows().padding(.horizontal, 24).flatRow()
        } else {
            let running = viewModel.runningByTransaction
            let line = listTop + WeekCalendar.height + 16
            ForEach(viewModel.days.items(from: start, flow: flow)) { item in
                switch item {
                case .period(let period):
                    periodHeader(period).flatRow()
                case .header(let date, let total):
                    TransactionDayHeader(date: date, total: total, isIncome: flow == .income, isVisible: isBalanceVisible)
                        .reports(date, at: line, to: focus)
                        .flatRow()
                case .row(let transaction, let date):
                    TransactionListRow(transaction: transaction, categories: viewModel.categories, accounts: viewModel.accounts,
                                       installment: running[transaction.id], isBalanceVisible: isBalanceVisible, onDelete: viewModel.delete)
                        .reports(date, at: line, to: focus)
                        .flatRow() // again: the row's own is lost behind `reports`
                case .emptyDay(let date):
                    emptyText(flow == .income ? L("Tidak ada pemasukan.") : flow == .expense ? L("Tidak ada pengeluaran.") : L("Tidak ada transaksi."))
                        .reports(date, at: line, to: focus)
                        .flatRow()
                case .emptyWeek(let date):
                    emptyText(L("Tidak ada uang masuk di minggu ini."))
                        .padding(.top, 8)
                        .reports(date, at: line, to: focus)
                        .flatRow()
                }
            }
            if !store.isComplete {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .task(id: store.loadedSince) { await store.loadOlder() }
                    .accessibilityLabel(L("Memuat"))
                    .flatRow()
            }
        }
    }

    private func emptyText(_ text: String) -> some View {
        Text(text)
            .font(.app(15))
            .foregroundStyle(Color.appTextSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
    }

    /// The list goes on in an older period.
    private func periodHeader(_ period: TransactionDays.Period) -> some View {
        let word = flow == .income ? Lx("Masuk", en: "In") : Lx("Keluar", en: "Out")
        return HStack(alignment: .firstTextBaseline) {
            Text(PaydayCycle.current.label(for: period.interval.start))
                .font(.app(17, weight: .semibold))
                .foregroundStyle(Color.appText)
            Spacer(minLength: 12)
            if period.isComplete {
                Text(word + " " + BudgetFigures.short(flow == .income ? period.income : period.expense, isVisible: isBalanceVisible))
                    .font(.app(13))
                    .foregroundStyle(Color.appTextSecondary)
                    .monospacedDigit()
            } else {
                SkeletonBlock(width: 90, height: 13, radius: 5)
            }
        }
        .padding(.top, 20)
        .overlay(alignment: .top) { Rectangle().fill(Color.appDivider).frame(height: 1) }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .task { if !period.isComplete { await viewModel.ensureLoaded(since: period.interval.start) } }
    }
}

/// A row's push route: the id only, so the detail view is built when it is opened, not once per row.
struct TransactionRoute: Hashable { let id: String }

/// "Hari ini", "Kemarin" or "Min, 13 Des", and what the day adds up to.
struct TransactionDayHeader: View {
    let date: Date
    let total: Double?
    let isIncome: Bool
    let isVisible: Bool

    var body: some View {
        HStack {
            Text(TransactionDates.dayName(date))
            Spacer()
            if let total {
                Text(isVisible ? (isIncome ? "+" : "") + total.formattedAsCurrency() : "Rp" + hiddenAmount)
            }
        }
        .font(.app(13))
        .foregroundStyle(Color.appTextSecondary)
        .monospacedDigit()
        .padding(.top, 16)
        .padding(.bottom, 3)
        .padding(.horizontal, 24)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// One transaction in the lists of Transaksi: opens its detail, swipes away to delete.
struct TransactionListRow: View {
    let transaction: Transaction
    let categories: [Category]
    let accounts: [Account]
    let installment: RunningInstallment?
    let isBalanceVisible: Bool
    let onDelete: (Transaction) -> Void

    var body: some View {
        // The link sits behind the row so the List draws no disclosure chevron.
        ZStack {
            NavigationLink(value: TransactionRoute(id: transaction.id)) { EmptyView() }.opacity(0)
            TransactionRowView(
                transaction: transaction,
                categories: categories,
                accounts: accounts,
                showBalance: isBalanceVisible,
                showDate: false,
                showWalletChip: true,
                installment: installment.map { ($0.billedNow, $0.months) },
                isDense: true
            )
        }
        .padding(.horizontal, 24)
        .flatRow()
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) { onDelete(transaction) } label: {
                Image(systemName: "trash")
            }
            .accessibilityLabel(L("Hapus"))
            .tint(Color.appError)
        }
    }
}

/// The page's shape while the first months load.
struct TransactionSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SkeletonBlock(width: 120, height: 15, radius: 5).padding(.vertical, 14.5)
            HStack(spacing: 12) {
                ForEach(0..<2, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 11) {
                        SkeletonBlock(width: 52, height: 15, radius: 5)
                        SkeletonBlock(width: 110, height: 34, radius: 8)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.top, 8)
            SkeletonBlock(width: 150, height: 15, radius: 5).padding(.top, 23)
            HStack(spacing: 4) {
                ForEach(0..<7, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 10).fill(Color.appFill).frame(height: SpendingDayCell.height())
                }
            }
            .shimmer()
            .padding(.top, 44)
            Rows().padding(.top, 12)
        }
        .padding(.horizontal, 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Memuat"))
    }

    struct Rows: View {
        /// Widths: title, subtitle, amount.
        private static let widths: [(CGFloat, CGFloat, CGFloat)] = [
            (180, 104, 72), (142, 84, 64), (200, 116, 80), (154, 90, 60), (186, 110, 76), (128, 78, 68), (168, 96, 70),
        ]

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                SkeletonBlock(width: 60, height: 13, radius: 5).padding(.vertical, 8)
                ForEach(Self.widths, id: \.0) { row in
                    HStack(spacing: 14) {
                        Circle().fill(Color.appFill).frame(width: 24, height: 24)
                        VStack(alignment: .leading, spacing: 7) {
                            SkeletonBlock(width: row.0, height: 14)
                            SkeletonBlock(width: row.1, height: 11, radius: 4)
                        }
                        Spacer(minLength: 0)
                        SkeletonBlock(width: row.2, height: 14)
                    }
                    .padding(.vertical, 12)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L("Memuat"))
        }
    }
}

struct RowPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.5 : 1.0)
            .animation(.easeInOut(duration: 0.12), value: configuration.isPressed)
    }
}

extension View {
    /// A List row with no insets, separator or background: the page lays itself out, only the swipe is native.
    func flatRow() -> some View {
        listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
    }
}

private extension View {
    /// Tells `focus` when this row is the one just under the pinned calendar.
    func reports(_ day: Date, at line: CGFloat, to focus: DayFocus) -> some View {
        onGeometryChange(for: Bool.self) { proxy in
            let frame = proxy.frame(in: .global)
            return frame.minY <= line && frame.maxY > line
        } action: { isTop in
            if isTop { focus.scrolled(to: day) }
        }
    }
}
