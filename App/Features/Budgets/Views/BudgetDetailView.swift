import SwiftUI

/// One budget, one period at a time: how much is left or over, since when and why, the total growing against the limit,
/// a pocket for every period, and the expenses. Picking an older pocket swaps everything in place.
struct BudgetDetailView: View {
    let budget: Budget
    let category: Category
    /// Source of the live budget and its transactions, so the page follows Ubah and new expenses right away.
    @ObservedObject var viewModel: BudgetListViewModel

    @Environment(\.dismiss) private var dismiss
    @AppStorage("isBalanceVisible") private var isBalanceVisible = true

    @State private var showAdjust = false
    @State private var showUnsetDialog = false
    @State private var showCancelTemporaryDialog = false
    @State private var isDeleting = false
    @State private var isCancellingTemporary = false
    @State private var failed = false
    @State private var detailTransaction: Transaction?

    /// Start of the finished period on show; nil = the running one.
    @State private var pickedPeriod: Date?
    /// The day under the finger on the chart.
    @State private var pickedDay: Int?
    @State private var sortsByAmount = false

    @State private var past: [PastPeriod] = []
    @State private var history: History?
    @State private var historyFailed = false
    /// Where older periods continue; nil when there are none.
    @State private var nextOffset: Int?

    /// This budget in one finished period, from the same calculation as Riwayat budget.
    private struct PastPeriod: Identifiable {
        var id: Date { interval.start }
        let interval: DateInterval
        let row: BudgetHistoryRow
    }

    private struct History {
        let budgets: [BudgetHistoryBudget]
        let changes: [BudgetAmountChange]
    }

    /// The budget as the list has it now (amount changes land there), else the one we were opened with.
    private var live: Budget { viewModel.budgets.first { $0.id == budget.id } ?? budget }
    private var cycle: PaydayCycle { .current }
    private var baseAmount: Double { live.baseAmount ?? live.amount }

    private var running: BudgetCourse {
        BudgetCourse(transactions: viewModel.allExpenseTransactions.filter { $0.categoryId == category.id },
                     limit: live.amount, interval: cycle.period(containing: Date()))
    }

    private func money(_ value: Double) -> String {
        isBalanceVisible ? value.formattedAsCurrency() : "Rp" + hiddenAmount
    }

    /// "Rp1,4 jt", which never breaks across two lines.
    private func short(_ value: Double) -> String {
        "Rp" + (isBalanceVisible ? value.abbreviatedRupiah().replacingOccurrences(of: " ", with: "\u{00A0}") : hiddenAmount)
    }

    private func day(_ date: Date) -> String {
        TransactionDates.dayMonth.string(from: date).replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    var body: some View {
        let running = running
        let old = past.first { $0.id == pickedPeriod }
        let course = old.map { BudgetCourse(transactions: $0.row.transactions, limit: $0.row.amount, interval: $0.interval) } ?? running
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                hero(course)
                    .padding(.horizontal, 24)
                    .padding(.top, 10)
                BudgetCourseChart(course: course, isEstimate: old?.row.source == .estimate, isVisible: isBalanceVisible, picked: $pickedDay)
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L("Pengeluaran %1$@ dari budget %2$@", money(course.spent), money(course.limit)))
                periods(running)
                if old == nil { amountAndActions }
                transactionList(course)
            }
            // a short older period keeps enough room below, so picking it never moves the page
            .padding(.bottom, old == nil ? 32 : max(32, 560 - CGFloat(course.transactions.count) * 65))
        }
        .background(Color.appBackground)
        .navigationTitle(category.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(category.name).font(.app(17, weight: .semibold)).foregroundStyle(Color.appText)
                    Text(cycle.rangeLabel(for: course.interval.start)).font(.app(12)).foregroundStyle(Color.appTextSecondary).monospacedDigit()
                }
                .lineLimit(1)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
        }
        .task { if history == nil { await loadHistory() } }
        .onReceive(viewModel.$allExpenseTransactions.dropFirst()) { rebuildPast($0) }
        .fullScreenCover(isPresented: $showAdjust) {
            AdjustBudgetView(budget: live, category: category, viewModel: viewModel) {
                ToastCenter.shared.show(L("Budget disesuaikan"))
            }
        }
        .confirmDialog(isPresented: $showCancelTemporaryDialog, icon: "arrow.uturn.backward",
                       title: L("Kembali ke budget awal?"),
                       message: L("Mulai periode ini, budget %@ kembali ke %@. Periode yang sudah lewat tidak berubah.",
                                  category.name, money(baseAmount)),
                       confirmTitle: L("Kembali ke budget awal"), cancelTitle: L("Tidak jadi"),
                       isBusy: isCancellingTemporary) { cancelTemporary() }
        .confirmDialog(isPresented: $showUnsetDialog, icon: "trash", destructive: true, title: L("Hapus budget ini?"),
                       message: L("Transaksi tidak ikut terhapus. Riwayat periode sebelumnya tetap tersimpan."),
                       confirmTitle: L("Hapus"), isBusy: isDeleting) { deleteBudget() }
        .confirmDialog(isPresented: $failed, icon: "exclamationmark.triangle", title: L("Gagal menyimpan"),
                       message: L("Perubahan budget belum tersimpan. Coba lagi."), confirmTitle: nil, cancelTitle: L("Tutup"))
        .sheet(item: $detailTransaction) { txn in
            TransactionDetailView(transaction: txn, categories: [category], accounts: viewModel.accounts, isEditable: false)
                .adaptiveSheet()
        }
    }

    // MARK: Hero

    private func hero(_ course: BudgetCourse) -> some View {
        let figures = BudgetFigures(amount: course.limit, spent: course.spent, isVisible: isBalanceVisible)
        return VStack(alignment: .leading, spacing: 0) {
            Text(heroLabel(course))
                .scaledFont(15)
                .foregroundStyle(Color.appTextSecondary)
            HStack(spacing: 12) {
                HeroAmount(value: abs(course.left), color: course.isOver ? .appError : .appText,
                           isVisible: isBalanceVisible, weight: .ultraLight)
                Spacer(minLength: 0)
                BudgetPocket(icon: category.icon ?? "tag", left: figures.left, color: figures.color, width: 72)
            }
            .padding(.top, 2)
            newsText(course)
                .scaledFont(15)
                .lineSpacing(3)
                .monospacedDigit()
                .foregroundStyle(Color.appTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 10)
        }
    }

    private func heroLabel(_ course: BudgetCourse) -> String {
        guard course.isRunning else { return course.isOver ? L("Lewat budget") : L("Sisa budget") }
        if course.daysLeft <= 1 { return course.isOver ? L("Lewat budget, hari terakhir periode") : L("Sisa budget, hari terakhir periode") }
        return course.isOver ? L("Lewat budget, periode tinggal %lld hari", course.daysLeft)
            : L("Sisa budget, periode tinggal %lld hari", course.daysLeft)
    }

    private func newsText(_ course: BudgetCourse) -> Text {
        switch course.news {
        case .over(let id):
            guard let tx = course.transactions.first(where: { $0.id == id }) else { return Text(verbatim: "") }
            return sentence(L("Lewat sejak %1$@, setelah %2$@ %3$@."), (day(tx.date), true),
                            (tx.shortName ?? Lx("transaksi", en: "a transaction of"), false), (short(tx.amount), true))
        case .usedUp:
            return Text(L("Budget periode ini sudah habis."))
        case .perDay(let amount):
            return sentence(L("Bisa pakai %1$@ sampai %2$@."), (L("%@/hari", short(amount)), true),
                            (day(course.date(ofDay: course.dayCount - 1)), false))
        case .spent:
            return sentence(L("Terpakai %1$@ dari %2$@."), (short(course.spent), true), (short(course.limit), false))
        }
    }

    /// `format` with its %1$@, %2$@ … filled in, in that order; the strong ones stand out.
    private func sentence(_ format: String, _ parts: (text: String, isStrong: Bool)...) -> Text {
        var result = Text(verbatim: "")
        var rest = Substring(format)
        for (index, part) in parts.enumerated() {
            guard let slot = rest.range(of: "%\(index + 1)$@") else { continue }
            let value = Text(verbatim: part.text)
            result = result + Text(verbatim: String(rest[..<slot.lowerBound]))
                + (part.isStrong ? value.fontWeight(.semibold).foregroundStyle(Color.appText) : value)
            rest = rest[slot.upperBound...]
        }
        return result + Text(verbatim: String(rest))
    }

    // MARK: Periods

    /// One pocket per period, the running one first. Hidden while no period has finished yet.
    @ViewBuilder
    private func periods(_ running: BudgetCourse) -> some View {
        if historyFailed {
            HStack(spacing: 12) {
                Text(L("Periode lama belum bisa dimuat."))
                    .scaledFont(15)
                    .foregroundStyle(Color.appTextSecondary)
                Spacer(minLength: 0)
                Button(L("Coba lagi")) { Task { await loadHistory() } }
                    .font(.app(15, weight: .semibold))
                    .foregroundStyle(Color.appPrimaryText)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
        } else if history == nil || !past.isEmpty {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 4) {
                        periodCard(running.interval, amount: running.limit, spent: running.spent, isPicked: pickedPeriod == nil) {
                            pick(nil, scrollTo: running.interval.start, proxy)
                        }
                        ForEach(past) { period in
                            periodCard(period.interval, amount: period.row.amount, spent: period.row.spent, isPicked: pickedPeriod == period.id) {
                                pick(period.id, scrollTo: period.id, proxy)
                            }
                            .onAppear { if period.id == past.last?.id { loadMore() } }
                        }
                        if history == nil {
                            ForEach(0..<3, id: \.self) { _ in
                                VStack(spacing: 7) {
                                    PocketOutline().fill(Color.appFill).shimmer().clipShape(PocketOutline()).frame(width: 36, height: 34)
                                    SkeletonBlock(width: 84, height: 11, radius: 5)
                                    SkeletonBlock(width: 60, height: 11, radius: 5)
                                }
                                .frame(width: 112)
                            }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .contentMargins(.horizontal, 14, for: .scrollContent)
                .scrollIndicators(.hidden)
            }
            .padding(.top, 12)
        }
    }

    private func periodCard(_ interval: DateInterval, amount: Double, spent: Double, isPicked: Bool, action: @escaping () -> Void) -> some View {
        let figures = BudgetFigures(amount: amount, spent: spent, isVisible: isBalanceVisible)
        let range = cycle.rangeLabel(for: interval.start)
        return Button(action: action) {
            VStack(spacing: 1) {
                BudgetPocket(left: figures.left, color: figures.color, width: 36)
                    .padding(.bottom, 5)
                Text(range)
                    .font(.app(12.5, weight: isPicked ? .semibold : .regular))
                    .foregroundStyle(isPicked ? Color.appText : .appTextSecondary)
                Text(figures.status)
                    .font(.app(12))
                    .foregroundStyle(figures.isOver ? Color.appError : .appTextSecondary)
            }
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 5)
            .padding(.top, 10)
            .padding(.bottom, 9)
            .frame(width: 112)
            .background { if isPicked { RoundedRectangle(cornerRadius: 18).fill(Color.appFill) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .id(interval.start)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(range + ", " + figures.spoken)
        .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
    }

    private func pick(_ period: Date?, scrollTo id: Date, _ proxy: ScrollViewProxy) {
        guard period != pickedPeriod else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        pickedDay = nil
        pickedPeriod = period
        withAnimation(.settle(0.3)) { proxy.scrollTo(id, anchor: .center) }
    }

    private func loadHistory() async {
        historyFailed = false
        do {
            async let budgets = SupabaseRepository.shared.fetchBudgetsForHistory()
            async let changes = SupabaseRepository.shared.fetchBudgetAmountChanges()
            // this budget alone, so periods without it are skipped
            let loaded = try await History(budgets: budgets.filter { $0.id == budget.id }, changes: changes)
            let first = page(from: -1, of: loaded, viewModel.allExpenseTransactions)
            (past, nextOffset) = first
            history = loaded
        } catch is CancellationError {
        } catch {
            historyFailed = true
        }
    }

    private func page(from offset: Int, of history: History, _ transactions: [Transaction]) -> ([PastPeriod], Int?) {
        let page = BudgetHistory.page(from: offset, budgets: history.budgets, changes: history.changes, transactions: transactions,
                                      shownCategoryIds: [category.id], cycle: cycle)
        return (page.periods.compactMap { period in period.rows.first.map { PastPeriod(interval: period.interval, row: $0) } }, page.next)
    }

    private func loadMore() {
        guard let history, let start = nextOffset else { return }
        let more = page(from: start, of: history, viewModel.allExpenseTransactions)
        past += more.0
        nextOffset = more.1
    }

    /// An edited or new expense may belong to an older period: work out the ones on show again.
    private func rebuildPast(_ transactions: [Transaction]) {
        guard let history, !past.isEmpty else { return }
        var periods: [PastPeriod] = []
        var next: Int? = -1
        while periods.count < past.count, let start = next {
            let more = page(from: start, of: history, transactions)
            periods += more.0
            next = more.1
        }
        past = periods
        nextOffset = next
    }

    // MARK: Budget and actions

    private var amountAndActions: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionDivider().padding(.horizontal, -24)
            Text(L("Budget %@", money(live.amount)))
                .scaledFont(16, weight: .medium)
                .foregroundStyle(Color.appText)
                .monospacedDigit()
                .padding(.top, 15)
            Text(live.temporary == nil ? L("Berlaku tiap periode") : L("Sementara, biasanya %@", short(baseAmount)))
                .scaledFont(13)
                .foregroundStyle(Color.appTextSecondary)
                .monospacedDigit()
                .padding(.top, 2)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { actions(stacked: false) }
                VStack(spacing: 8) { actions(stacked: true) }
            }
            .padding(.top, 12)
            .padding(.bottom, 18)
            SectionDivider().padding(.horizontal, -24)
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
    }

    @ViewBuilder
    private func actions(stacked: Bool) -> some View {
        action(L("Ubah"), icon: "slider.horizontal.3") { showAdjust = true }
        if live.temporary != nil {
            // hugs its text in a row, so the longest label is never the one cut off
            action(L("Ke %@", short(baseAmount)), icon: "arrow.uturn.backward", fills: stacked) { showCancelTemporaryDialog = true }
                .accessibilityLabel(L("Kembali ke budget awal") + ", " + money(baseAmount))
        }
        action(L("Hapus"), icon: "trash", color: .appError) { showUnsetDialog = true }
    }

    private func action(_ title: String, icon: String, color: Color = .appText, fills: Bool = true, run: @escaping () -> Void) -> some View {
        Button { if WorkspaceStore.shared.requireOwner() { run() } } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 15, weight: .medium))
                Text(title).scaledFont(15, weight: .semibold).monospacedDigit()
            }
            .foregroundStyle(color)
            .fixedSize()
            .padding(.horizontal, 10)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: 44)
            .background(Color.appFill, in: Capsule())
        }
        .buttonStyle(PressScaleStyle())
    }

    private func cancelTemporary() {
        isCancellingTemporary = true
        Task {
            let ok = await viewModel.cancelTemporary(budget: live)
            isCancellingTemporary = false
            showCancelTemporaryDialog = false
            if ok {
                ToastCenter.shared.show(L("Kembali ke budget awal"))
            } else {
                failed = true
            }
        }
    }

    private func deleteBudget() {
        isDeleting = true
        Task {
            let ok = await viewModel.removeBudget(id: budget.id)
            isDeleting = false
            showUnsetDialog = false
            if ok { dismiss() } else { failed = true }
        }
    }

    // MARK: Transactions

    @ViewBuilder
    private func transactionList(_ course: BudgetCourse) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            SectionHeader(title: L("%lld transaksi", course.transactions.count))
            if course.transactions.count > 1 {
                Button { sortsByAmount.toggle() } label: {
                    HStack(spacing: 5) {
                        Text(sortsByAmount ? L("Terbesar") : L("Terbaru")).font(.app(15))
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Color.appTextSecondary)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 14)
        if course.transactions.isEmpty {
            EmptyMessage(icon: "tray", title: L("Belum ada transaksi"),
                         message: course.isRunning ? L("Pengeluaran kategori ini bulan ini muncul di sini.")
                             : L("Tidak ada pengeluaran kategori ini di periode itu."))
                .padding(.vertical, 32)
        } else {
            let sorted = sortsByAmount ? course.transactions.sorted { $0.amount > $1.amount } : course.transactions
            let touched = pickedDay.map { Set(course.transactions(onDay: $0).map(\.id)) } ?? []
            ForEach(sorted) { transaction in
                Button { detailTransaction = transaction } label: {
                    TransactionRowView(transaction: transaction, categories: [category], accounts: viewModel.accounts,
                                       showBalance: isBalanceVisible, showWalletChip: true, showsDayOnly: true)
                        .padding(.horizontal, 12)
                        .background { if touched.contains(transaction.id) { RoundedRectangle(cornerRadius: 14).fill(Color.appFill) } }
                        .padding(.horizontal, 12)
                }
                .buttonStyle(RowPressStyle())
            }
        }
    }
}
