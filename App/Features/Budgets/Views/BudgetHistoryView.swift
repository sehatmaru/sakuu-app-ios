import SwiftUI

/// Riwayat budget: one finished period at a time, picked by its pocket. What was left or over, money in and out, then every category.
struct BudgetHistoryView: View {
    @ObservedObject var viewModel: BudgetListViewModel

    @State private var budgets: [BudgetHistoryBudget] = []
    @State private var changes: [BudgetAmountChange] = []
    @State private var periods: [BudgetHistoryPeriod] = []
    /// Where older periods continue; nil when there are none.
    @State private var next: Int?
    /// Start of the period on show; nil = the last one that finished.
    @State private var picked: Date?
    @State private var isLoaded = false
    @State private var failed = false
    /// The pockets start full and drop to their level once.
    @State private var hasDropped = false
    @AppStorage("isBalanceVisible") private var isBalanceVisible = true
    /// The same choice as on the Budget page.
    @AppStorage("budgetShowsList") private var budgetShowsList = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var shown: BudgetHistoryPeriod? { periods.first { $0.id == picked } ?? periods.first }
    /// Text at the accessibility sizes does not fit under a pocket.
    private var showsList: Bool { budgetShowsList || typeSize.isAccessibilitySize }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if failed {
                    ErrorStateView(message: L("Riwayat belum bisa dimuat.")) { Task { await load() } }
                        .padding(24)
                } else if !isLoaded {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 60)
                } else if let shown {
                    summary(shown)
                    BudgetPeriodStrip(items: periods.map { .init(interval: $0.interval, amount: $0.totalBudget, spent: $0.totalSpent) },
                                      picked: shown.id, isVisible: isBalanceVisible,
                                      onPick: { start in withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) { picked = start } },
                                      onReachEnd: loadMore)
                        .padding(.top, 12)
                    cashFlow(shown)
                    categories(shown)
                } else {
                    runningPeriod
                }
            }
            .padding(.top, 10)
            .padding(.bottom, 32)
        }
        .background(Color.appBackground)
        .navigationTitle(L("Riwayat budget"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(L("Riwayat budget")).font(.app(17, weight: .semibold)).foregroundStyle(Color.appText)
                    if let shown {
                        Text(PaydayCycle.current.rangeLabel(for: shown.interval.start))
                            .font(.app(12)).foregroundStyle(Color.appTextSecondary).monospacedDigit()
                    }
                }
                .lineLimit(1)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
        }
        // coming back from a category keeps the period on show
        .task { if !isLoaded { await load() } }
        .onReceive(viewModel.$allExpenseTransactions.dropFirst()) { transactions in
            if isLoaded { show(atLeast: periods.count, transactions) }
        }
    }

    /// No finished period yet: the running one, laid out like a history row, with how far it has gone. It joins the list when it ends.
    private var runningPeriod: some View {
        let cycle = PaydayCycle.current
        let days = cycle.days()
        return VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: L("Periode berjalan"))
                .padding(.horizontal, 24)
                .padding(.top, 14)
                .padding(.bottom, 4)
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(cycle.label())
                        .font(.app(16, weight: .medium))
                        .foregroundStyle(Color.appText)
                    Spacer(minLength: 0)
                    Text(L("Berjalan"))
                        .font(.app(14))
                        .foregroundStyle(Color.appTextSecondary)
                }
                SegmentBar(value: Double(days.total - days.left) / Double(max(days.total, 1)), color: .appTextTertiary, replays: false)
                Text(L("Tinggal %lld hari", days.left + 1))
                    .font(.app(13))
                    .foregroundStyle(Color.appTextSecondary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
            Text(L("Riwayat muncul setelah periode budget pertamamu selesai."))
                .font(.app(13))
                .lineSpacing(2)
                .foregroundStyle(Color.appTextTertiary)
                .padding(.horizontal, 24)
                .padding(.top, 6)
        }
    }

    // MARK: Summary

    private func summary(_ period: BudgetHistoryPeriod) -> some View {
        let figures = BudgetFigures(amount: period.totalBudget, spent: period.totalSpent, isVisible: isBalanceVisible)
        let left = abs(period.totalBudget - period.totalSpent)
        let label = figures.isOver ? L("Lewat budget") : L("Sisa budget")
        return VStack(alignment: .leading, spacing: 0) {
            Text(label)
                .scaledFont(15)
                .foregroundStyle(Color.appTextSecondary)
                .accessibilityLabel(label + ", " + (isBalanceVisible ? left.formattedAsCurrency() : "Rp" + hiddenAmount))
            HStack(spacing: 12) {
                HeroAmount(value: left, color: figures.isOver ? .appError : .appText, isVisible: isBalanceVisible, weight: .ultraLight)
                    .animation(reduceMotion ? nil : .settle(0.4), value: left)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                BudgetPocket(left: hasDropped || reduceMotion ? figures.left : 1, color: figures.color, width: 72, duration: 0.35)
                    .onAppear { hasDropped = true }
            }
            .padding(.top, 2)
            sentence(period)
                .scaledFont(15)
                .lineSpacing(3)
                .monospacedDigit()
                .foregroundStyle(Color.appTextSecondary)
                .changesAtOnce()
                // room for two lines, so the pockets below stay under the finger
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
                .padding(.top, 10)
        }
        .padding(.horizontal, 24)
    }

    private func sentence(_ period: BudgetHistoryPeriod) -> Text {
        func strong(_ words: String) -> Text { Text(verbatim: words).fontWeight(.semibold).foregroundStyle(Color.appText) }
        let spent = Text(verbatim: L("Terpakai %1$@ dari %2$@.", short(period.totalSpent), short(period.totalBudget)))
        return period.overCount == 0 ? strong(L("Semua kategori aman.")) + Text(verbatim: " ") + spent
            : spent + Text(verbatim: " ") + strong(L("%lld kategori lewat %@", period.overCount, short(period.overAmount)) + ".")
    }

    private func short(_ value: Double) -> String { BudgetFigures.short(value, isVisible: isBalanceVisible) }

    // MARK: Cash flow

    private func cashFlow(_ period: BudgetHistoryPeriod) -> some View {
        let sign = period.net < 0 ? "−" : period.net > 0 ? "+" : ""
        return VStack(alignment: .leading, spacing: 6) {
            SectionDivider()
                .padding(.horizontal, -24)
                .padding(.bottom, 10)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) { flows(period, sign, gap: true) }
                VStack(alignment: .leading, spacing: 4) { flows(period, sign, gap: false) }
            }
            if period.outsideBudget > 0 {
                Text(L("%@ di antaranya keluar di luar budget.", short(period.outsideBudget)))
                    .scaledFont(13)
                    .foregroundStyle(Color.appTextSecondary)
            }
        }
        .monospacedDigit()
        .changesAtOnce()
        .padding(.horizontal, 24)
        .padding(.top, 16)
    }

    @ViewBuilder
    private func flows(_ period: BudgetHistoryPeriod, _ sign: String, gap: Bool) -> some View {
        flow(L("Masuk"), period.income)
        if gap { Spacer(minLength: 12) }
        flow(Lx("Keluar", en: "Out"), period.expense)
        if gap { Spacer(minLength: 12) }
        flow(Lx("Selisih", en: "Net"), period.net, sign: sign)
    }

    private func flow(_ title: String, _ value: Double, sign: String = "") -> some View {
        (Text(verbatim: title + " ").foregroundStyle(Color.appTextSecondary)
            + Text(verbatim: isBalanceVisible ? sign + value.abbreviatedRupiah() : hiddenAmount).fontWeight(.medium).foregroundStyle(Color.appText))
            .scaledFont(15)
            .lineLimit(1)
    }

    // MARK: Categories

    private func categories(_ period: BudgetHistoryPeriod) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                SectionHeader(title: L("Per kategori"))
                if !typeSize.isAccessibilitySize { BudgetLayoutSwitch(showsList: $budgetShowsList) }
            }
            .padding(.horizontal, 24)
            // one on top of the other while they cross-fade
            ZStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    if showsList { rows(period) } else { pockets(period) }
                    if period.hasEstimate {
                        Text(L("Perkiraan. Budget belum diatur di periode ini, jadi dihitung dari budget yang aktif sekarang."))
                            .scaledFont(13)
                            .lineSpacing(2)
                            .foregroundStyle(Color.appTextSecondary)
                            .padding(.horizontal, 24)
                            .padding(.top, 18)
                    }
                }
                .id("\(period.id.timeIntervalSince1970) \(showsList)")
                .transition(.opacity)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: showsList)
        }
        .padding(.top, 22)
        // a period with few budgets keeps enough room below, so picking it never moves the page
        .frame(minHeight: periods.count > 1 ? 620 : nil, alignment: .top)
    }

    private func pockets(_ period: BudgetHistoryPeriod) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: 3), spacing: 22) {
            ForEach(period.rowsByUrgency) { row in
                link(row, period, style: PressScaleStyle()) { category, figures in
                    BudgetTile(category: category, figures: figures, note: row.isDeleted ? L("Sudah dihapus") : nil,
                               startsFull: !hasDropped && !reduceMotion)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
    }

    private func rows(_ period: BudgetHistoryPeriod) -> some View {
        VStack(spacing: 0) {
            ForEach(period.rowsByUrgency) { row in
                link(row, period, style: RowPressStyle()) { category, figures in
                    BudgetCardView(category: category, figures: figures,
                                   marker: (row.source == .temporary ? " · " + L("Sementara") : "")
                                       + (row.isDeleted ? " · " + L("Sudah dihapus") : ""))
                        .padding(.horizontal, 24)
                }
            }
        }
    }

    /// The budget's own page, opened at this period.
    @ViewBuilder
    private func link(_ row: BudgetHistoryRow, _ period: BudgetHistoryPeriod, style: some ButtonStyle,
                      @ViewBuilder label: (Category, BudgetFigures) -> some View) -> some View {
        if let category = viewModel.categories.first(where: { $0.id == row.categoryId }) {
            NavigationLink(destination: BudgetDetailView(row: row, interval: period.interval, category: category, viewModel: viewModel).detailPage()) {
                label(category, BudgetFigures(amount: row.amount, spent: row.spent, isVisible: isBalanceVisible))
            }
            .buttonStyle(style)
        }
    }

    // MARK: Loading

    private func load() async {
        failed = false
        do {
            async let b = SupabaseRepository.shared.fetchBudgetsForHistory()
            async let c = SupabaseRepository.shared.fetchBudgetAmountChanges()
            (budgets, changes) = try await (b, c)
            show(atLeast: 1, viewModel.allExpenseTransactions)
            isLoaded = true
        } catch is CancellationError {
        } catch {
            failed = true
        }
    }

    /// Pages from the newest finished period on, until there are `count` periods or nothing older.
    private func show(atLeast count: Int, _ transactions: [Transaction]) {
        var (found, older) = page(from: -1, transactions)
        while found.count < count, let start = older {
            let more = page(from: start, transactions)
            found += more.periods
            older = more.next
        }
        periods = found
        next = older
    }

    private func loadMore() {
        guard let start = next else { return }
        let more = page(from: start, viewModel.allExpenseTransactions)
        periods += more.periods
        next = more.next
    }

    private func page(from offset: Int, _ transactions: [Transaction]) -> (periods: [BudgetHistoryPeriod], next: Int?) {
        BudgetHistory.page(from: offset, budgets: budgets, changes: changes, transactions: transactions,
                           shownCategoryIds: Set(viewModel.shownExpenseCategories.map(\.id)))
    }
}
