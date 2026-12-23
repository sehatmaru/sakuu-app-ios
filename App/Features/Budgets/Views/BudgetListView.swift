import SwiftUI

struct BudgetListView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @StateObject private var viewModel: BudgetListViewModel

    init(viewModel: BudgetListViewModel = BudgetListViewModel()) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }
    /// Same key as `PaydaySetting`, so the header follows a payday saved anywhere.
    @AppStorage("paydayDay") private var paydayRaw = 0
    /// "Nanti saja" on the "Kapan kamu gajian?" card, per device.
    @AppStorage("paydayCardDismissed") private var isPaydayCardDismissed = false
    /// The category getting a budget, while its page is open.
    @State private var addTarget: Category?
    @State private var limitReason: PlusReason?
    @ObservedObject private var plus = PlusStore.shared

    @State private var showPaydaySheet = false
    /// Payday the header keeps showing while it fades out to the new period.
    @State private var frozenPayday: Int?
    @State private var isPeriodHidden = false
    /// Row that just got a budget, tinted for a moment.
    @State private var flashId: String?
    @AppStorage("isBalanceVisible") private var isBalanceVisibleStorage = true
    /// Local copy so the toggle animates (an @AppStorage change ignores withAnimation); same as Transaksi.
    @State private var isBalanceVisible = true
    @AppStorage("budgetShowsList") private var budgetShowsList = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// False until the pockets have dropped from full to what is left, once per launch.
    @State private var pocketsSettled = false
    @ScaledMetric(relativeTo: .footnote) private var unsetWidth: CGFloat = 110

    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 4, alignment: .top), count: 3)

    /// Text at the accessibility sizes does not fit under a pocket.
    private var showsList: Bool { budgetShowsList || typeSize.isAccessibilitySize }

    private var setItems: [BudgetListItem] {
        viewModel.budgetItems.filter { $0.budget != nil }
    }

    private var unsetItems: [BudgetListItem] {
        viewModel.budgetItems.filter { $0.budget == nil }
    }

    private var headerPayday: Int? {
        let day = frozenPayday ?? paydayRaw
        return day == 0 ? nil : day
    }

    private var showsPaydayCard: Bool {
        viewModel.hasLoadedOnce && paydayRaw == 0 && !isPaydayCardDismissed
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenHeader(title: L("Budget")) {
                        NavigationLink(destination: BudgetHistoryView(viewModel: viewModel).detailPage()) {
                            Image(systemName: "clock.arrow.circlepath")
                        }
                        .accessibilityLabel(L("Riwayat budget"))
                        Button {
                            withAnimation(.smooth) { isBalanceVisible.toggle() }
                            isBalanceVisibleStorage = isBalanceVisible
                        } label: {
                            Image(systemName: isBalanceVisible ? "eye" : "eye.slash")
                        }
                        .accessibilityLabel(isBalanceVisible ? L("Sembunyikan saldo") : L("Tampilkan saldo"))
                    }

                    periodHeader

                    if showsPaydayCard {
                        paydayCard
                            .padding(.horizontal, 24)
                            .padding(.top, 18)
                            .transition(.opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
                    }

                    if let error = viewModel.errorMessage, !viewModel.hasLoadedOnce {
                        errorStateView(message: error)
                            .padding(24)
                    } else if !viewModel.hasLoadedOnce {
                        budgetSkeleton
                    } else {
                        if let error = viewModel.errorMessage {
                            ErrorBanner(message: error).padding(.horizontal, 24).padding(.top, 16)
                        }
                        if viewModel.budgetItems.isEmpty {
                            emptyState
                        } else {
                            if let summary { summaryBlock(summary) }
                            budgetList
                        }
                    }
                }
                .padding(.bottom, 16)
                .animation(.easeInOut(duration: 0.3), value: viewModel.hasLoadedOnce)
                .animation(.settle(0.42), value: showsPaydayCard)
            }
            .scrollsToTopOnTabTap()
            .background(Color.appBackground)
            .fadesUnderBars()
            .toolbar(.hidden, for: .navigationBar)
            // before the sheets below: a sheet inherits what is applied outside it, and must not get pull-to-refresh
            .refreshable {
                guard let userId = authViewModel.currentUser?.id else { return }
                await runRefresh { await viewModel.loadBudgets(userId: userId, forceRefresh: true) }
            }
            .fullScreenCover(item: $addTarget) { category in
                if let userId = authViewModel.currentUser?.id {
                    AddBudgetView(viewModel: viewModel, userId: userId, category: category, onAdded: budgetAdded)
                }
            }
            .plusOffer($limitReason)
            .sheet(isPresented: $showPaydaySheet) {
                PaydaySheet(context: .card, onDone: { day in paydayPicked(day) }, onWillSave: { frozenPayday = paydayRaw })
            }
                .onAppear { isBalanceVisible = isBalanceVisibleStorage }
            .onChange(of: isBalanceVisibleStorage) { _, newValue in isBalanceVisible = newValue }
            .task {
                guard let userId = authViewModel.currentUser?.id else { return }
                await viewModel.loadBudgets(userId: userId)
            }
            .onReceive(NotificationCenter.default.publisher(for: .dataDidChange)) { _ in
                guard let userId = authViewModel.currentUser?.id else { return }
                Task {
                    await viewModel.loadBudgets(userId: userId, forceRefresh: true)
                }
            }
        }
        .trackScreen("budgets")
    }

    private func errorStateView(message: String) -> some View {
        ErrorStateView(message: message) {
            guard let userId = authViewModel.currentUser?.id else { return }
            Task {
                await viewModel.loadBudgets(userId: userId, forceRefresh: true)
            }
        }
    }

    // MARK: Period

    /// "25 Sep – 24 Okt, 3 hari lagi".
    private var periodHeader: some View {
        // the user's real cycle (payday history and early-salary shifts); only while the payday picker is animating
        // does the header show the frozen day on its own
        let cycle = frozenPayday == nil ? PaydayCycle.current : PaydayCycle(day: headerPayday ?? 1)
        let days = cycle.days()
        return Text(verbatim: cycle.rangeLabel() + ", " + L("%lld hari lagi", days.left + 1))
            .scaledFont(15)
            .monospacedDigit()
            .foregroundStyle(Color.appTextSecondary)
            .padding(.horizontal, 24)
            .padding(.top, 2)
            .opacity(isPeriodHidden ? 0 : 1)
            .offset(y: isPeriodHidden ? 8 : 0)
            .animation(.easeInOut(duration: 0.22), value: isPeriodHidden)
    }

    /// One plain row, like the budget rows below it: tap anywhere to set the payday.
    private var paydayCard: some View {
        Button { showPaydaySheet = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "calendar.badge.checkmark")
                    .font(.system(size: 20))
                    .foregroundStyle(Color.appPrimary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Kapan kamu gajian?")
                        .font(.app(16, weight: .medium))
                        .foregroundStyle(Color.appText)
                    Text(L("Periode budget mulai saat gaji masuk, bukan tanggal 1."))
                        .font(.app(13))
                        .lineSpacing(2)
                        .foregroundStyle(Color.appTextSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.appTextTertiary)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(RowPressStyle())
    }

    /// Card sheet closed: fade the header out, bring it back on the new period, then say so.
    private func paydayPicked(_ day: Int?) {
        guard day != nil else { frozenPayday = nil; return }
        isPeriodHidden = true
        Task {
            try? await Task.sleep(for: .milliseconds(360))
            frozenPayday = nil
            isPeriodHidden = false
            try? await Task.sleep(for: .milliseconds(140))
            ToastCenter.shared.show(L("Periode budget diperbarui"))
        }
    }

    // MARK: Summary

    /// All budgets of the period added up and set against how much of the period has gone; nil while loading or with a payday change running.
    private var summary: BudgetSummary? {
        guard viewModel.hasLoadedOnce, frozenPayday == nil else { return nil }
        let days = PaydayCycle.current.days()
        return BudgetSummary(budgets: viewModel.visibleBudgets, dayNumber: days.total - days.left, totalDays: days.total)
    }

    /// "Rp2,3 jt", which never breaks across two lines.
    private func short(_ amount: Double) -> String {
        "Rp" + (isBalanceVisible ? amount.abbreviatedRupiah().replacingOccurrences(of: " ", with: "\u{00A0}") : hiddenAmount)
    }

    /// What is left of all budgets, one bar, and one sentence about how they are doing.
    private func summaryBlock(_ s: BudgetSummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("Sisa budget dari %@", short(s.total)))
                .scaledFont(15)
                .foregroundStyle(Color.appTextSecondary)
            HeroAmount(value: s.remaining, size: .hero, color: s.remaining < 0 ? .appError : .appText,
                       isVisible: isBalanceVisible, weight: .ultraLight)
                .padding(.top, 8)
            SpentBar(total: s.total, spent: s.spent)
                .padding(.top, 20)
            newsText(s.news)
                .scaledFont(15)
                .lineSpacing(3)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)
        }
        .padding(.horizontal, 24)
        .padding(.top, 22)
    }

    private func newsText(_ news: BudgetSummary.News) -> Text {
        let (strong, rest): (String, String) = switch news {
        case .onTrack(let perDay):
            (L("Semua kategori masih aman."), " " + L("Bisa pakai %@/hari.", short(perDay)))
        case .covered(let over, let amount, let others):
            (L("%lld kategori lewat %@", over, short(amount)), ", " + L("masih tertutup sisa dari %lld kategori lain.", others))
        case .overTotal(let amount, let over):
            (L("Budget sudah lewat %@.", short(amount)), " " + L("%lld kategori melebihi batasnya.", over))
        }
        return Text(verbatim: strong).fontWeight(.semibold).foregroundStyle(Color.appText)
            + Text(verbatim: rest).foregroundStyle(Color.appTextSecondary)
    }

    // MARK: Budgets

    private var budgetList: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !setItems.isEmpty {
                HStack(spacing: 8) {
                    SectionHeader(title: L("Per kategori"))
                    if !typeSize.isAccessibilitySize {
                        BudgetLayoutSwitch(showsList: $budgetShowsList)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 6)
                Group {
                    if showsList { rows } else { pockets }
                }
                .transition(.opacity)
            }
            if !unsetItems.isEmpty {
                SectionHeader(title: L("Belum diatur"), trailing: "\(unsetItems.count)")
                    .padding(.horizontal, 24)
                    .padding(.top, setItems.isEmpty ? 14 : 22)
                unsetPockets
            }
            Text("Tiap periode mulai dari nol. Sisa tidak terbawa ke periode berikutnya.")
                .font(.app(13))
                .lineSpacing(2)
                .foregroundStyle(Color.appTextTertiary)
                .padding(.horizontal, 24)
                .padding(.top, 18)
                .padding(.bottom, 36)
        }
        .padding(.top, 12)
        .animation(.easeInOut(duration: 0.2), value: showsList)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(Array(setItems.enumerated()), id: \.element.id) { i, item in
                NavigationLink(destination: budgetDetailDestination(for: item).detailPage()) {
                    BudgetCardView(budget: item.budget!, category: item.category,
                                   fillDelay: 0.3 + Double(i) * 0.07, isFillActive: !isPeriodHidden,
                                   isBalanceVisible: isBalanceVisible)
                        .padding(.horizontal, 24)
                        .background(flash(item))
                        .animation(.easeInOut(duration: 0.7), value: flashId)
                }
                .buttonStyle(RowPressStyle())
            }
        }
    }

    private var pockets: some View {
        LazyVGrid(columns: Self.columns, spacing: 22) {
            ForEach(setItems) { item in
                NavigationLink(destination: budgetDetailDestination(for: item).detailPage()) {
                    BudgetTile(category: item.category, figures: BudgetFigures(budget: item.budget!, isVisible: isBalanceVisible),
                               startsFull: !pocketsSettled && !reduceMotion)
                        .background { RoundedRectangle(cornerRadius: 16).fill(flash(item)).padding(-6) }
                        .animation(.easeInOut(duration: 0.7), value: flashId)
                }
                .buttonStyle(PressScaleStyle())
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .task {
            // the page fades in with full pockets, then they all drop to what is left
            guard !pocketsSettled else { return }
            try? await Task.sleep(for: .milliseconds(320))
            pocketsSettled = true
        }
    }

    /// The tint on a budget that was just added.
    private func flash(_ item: BudgetListItem) -> some ShapeStyle {
        (flashId == item.category.id ? Color.appPrimary.opacity(0.1) : .clear)
    }

    /// The categories without a budget, the ones used most first: tap to set one, starting on the amount.
    private var unsetPockets: some View {
        let usual = unsetItems.map { (category: $0.category, average: viewModel.threeMonthAverage(categoryId: $0.category.id)) }
            .sorted { $0.average > $1.average }
        return ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 0) {
                ForEach(usual, id: \.category.id) { category, average in
                    Button { requestAdd(category) } label: { unsetTile(category, average: average) }
                        .buttonStyle(PressScaleStyle())
                }
            }
            .padding(.vertical, 12)
        }
        .contentMargins(.horizontal, 20, for: .scrollContent)
        .scrollIndicators(.hidden)
    }

    private func unsetTile(_ category: Category, average: Double) -> some View {
        VStack(spacing: 2) {
            PocketOutline()
                .stroke(Color.appBorder, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, dash: [5, 4]))
                .overlay { Image(systemName: category.icon ?? "tag").font(.system(size: 21)).foregroundStyle(Color.appTextTertiary).offset(y: 2) }
                .frame(width: 66, height: 62)
                .padding(.bottom, 6)
                .accessibilityHidden(true)
            Text(category.name)
                .scaledFont(13, weight: .medium)
                .foregroundStyle(Color.appText)
            Text(average > 0 ? L("Biasa %@", isBalanceVisible ? average.abbreviatedRupiah() : hiddenAmount) : L("Belum dipakai"))
                .scaledFont(13)
                .foregroundStyle(Color.appTextSecondary)
        }
        .monospacedDigit()
        .lineLimit(1)
        .minimumScaleFactor(0.85)
        .padding(.horizontal, 2)
        .frame(width: unsetWidth)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint("Atur budget")
    }

    private var emptyState: some View {
        EmptyMessage(icon: "chart.pie",
                     title: L("Belum ada budget"),
                     message: L("Atur batas pengeluaran per kategori. Tiap periode mulai dari nol, sisa tidak terbawa."))
            .padding(.horizontal, 40)
            .padding(.top, 70)
    }

    /// Free accounts hold at most 7 budgets; existing ones are never removed.
    private func requestAdd(_ category: Category) {
        guard WorkspaceStore.shared.requireOwner() else { return }
        if !plus.isPlus && viewModel.budgets.count >= FreeLimits.budgets { limitReason = .budgets } else { addTarget = category }
    }

    private func budgetAdded(_ category: Category) {
        flashId = category.id
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            ToastCenter.shared.show(L("Budget %@ aktif", category.name))
            try? await Task.sleep(for: .milliseconds(1100))
            flashId = nil
        }
    }

    /// Placeholder in the shape of the page while budgets load: the total, then pockets or rows.
    private var budgetSkeleton: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                SkeletonBlock(width: 170, height: 14, radius: 7)
                SkeletonBlock(width: 230, height: 44, radius: 12).padding(.top, 14)
                SkeletonBlock(height: 6, radius: 3).padding(.top, 24)
                SkeletonBlock(width: 280, height: 14, radius: 7).padding(.top, 18)
                SkeletonBlock(width: 120, height: 14, radius: 7).padding(.top, 9)
                SkeletonBlock(width: 130, height: 18, radius: 9).padding(.top, 44)
            }
            .padding(.horizontal, 24)
            .padding(.top, 24)
            if showsList { skeletonRows } else { skeletonPockets }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Memuat")
    }

    private var skeletonPockets: some View {
        LazyVGrid(columns: Self.columns, spacing: 22) {
            ForEach(0..<9, id: \.self) { _ in
                VStack(spacing: 7) {
                    PocketOutline().fill(Color.appFill).shimmer().clipShape(PocketOutline())
                        .frame(width: 66, height: 62)
                    SkeletonBlock(width: 76, height: 12, radius: 6)
                    SkeletonBlock(width: 58, height: 12, radius: 6)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
    }

    private var skeletonRows: some View {
        VStack(spacing: 0) {
            ForEach(0..<5, id: \.self) { _ in
                HStack(alignment: .top, spacing: 14) {
                    SkeletonBlock(width: 24, height: 24, radius: 8)
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            SkeletonBlock(width: 120, height: 14, radius: 7)
                            Spacer()
                            SkeletonBlock(width: 64, height: 14, radius: 7)
                        }
                        SkeletonBlock(height: 8, radius: 2)
                        SkeletonBlock(width: 150, height: 11, radius: 6)
                    }
                }
                .padding(.vertical, 13)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
    }

    private func budgetDetailDestination(for item: BudgetListItem) -> BudgetDetailView {
        BudgetDetailView(budget: item.budget!, category: item.category, viewModel: viewModel)
    }
}

/// The words, amounts and colour of one budget in one period, the same for its pocket, its row and its page.
struct BudgetFigures {
    let amount: Double
    let spent: Double
    /// Days left to spend in, today included; nil for a finished period.
    var daysLeft: Int?
    let isVisible: Bool

    init(amount: Double, spent: Double, daysLeft: Int? = nil, isVisible: Bool) {
        self.amount = amount; self.spent = spent; self.daysLeft = daysLeft; self.isVisible = isVisible
    }

    init(budget: Budget, isVisible: Bool) {
        self.init(amount: budget.amount, spent: budget.spent, daysLeft: budget.daysRemaining + 1, isVisible: isVisible)
    }

    private var remaining: Double { amount - spent }
    var progress: Double { amount > 0 ? spent / amount : 0 }

    var isOver: Bool { remaining < 0 }
    /// How full its pocket is, 0...1.
    var left: Double { min(max(1 - progress, 0), 1) }
    var color: Color { progress > 1 ? .appError : progress >= 0.8 ? .appWarning : .appPrimary }
    /// "Lewat 1,5 jt", "Sisa 480 rb" or "Habis".
    var status: String { status { isVisible ? $0.abbreviatedRupiah() : hiddenAmount } }
    /// "160 rb/hari", today counted as a day to spend in; nil when nothing is left.
    var perDay: String? { perDay { isVisible ? $0.abbreviatedRupiah() : hiddenAmount } }
    /// The same with full amounts, which VoiceOver reads out as rupiah.
    var spoken: String {
        let full: (Double) -> String = { isVisible ? $0.formattedAsCurrency() : hiddenAmount }
        return [status(full), perDay(full)].compactMap { $0 }.joined(separator: ", ")
    }

    /// "Rp1,4 jt", which never breaks across two lines.
    static func short(_ value: Double, isVisible: Bool) -> String {
        "Rp" + (isVisible ? value.abbreviatedRupiah().replacingOccurrences(of: " ", with: "\u{00A0}") : hiddenAmount)
    }

    /// The same, but in full where rounding to thousands would change it: "Rp75.500", "Rp412 rb".
    static func exact(_ value: Double, isVisible: Bool) -> String {
        isVisible && value < 1_000_000 && !Int(value).isMultiple(of: 1000) ? value.formattedAsCurrency() : short(value, isVisible: isVisible)
    }

    private func status(_ money: (Double) -> String) -> String {
        remaining == 0 ? L("Habis") : L(isOver ? "Lewat %@" : "Sisa %@", money(abs(remaining)))
    }

    private func perDay(_ money: (Double) -> String) -> String? {
        guard let daysLeft, let perDay = Budget.perDay(amount: amount, spent: spent, daysLeft: daysLeft) else { return nil }
        return L("%@/hari", money(perDay))
    }
}

/// A budget in the grid: its pocket, name, what is left and what that is per day.
struct BudgetTile: View {
    let category: Category
    let figures: BudgetFigures
    /// A last line under what is left, e.g. "Sudah dihapus".
    var note: String?
    let startsFull: Bool

    var body: some View {
        VStack(spacing: 2) {
            BudgetPocket(icon: category.icon ?? "tag", left: startsFull ? 1 : figures.left, color: figures.color)
                .padding(.bottom, 6)
            Text(category.name)
                .scaledFont(13, weight: .medium)
                .foregroundStyle(Color.appText)
                .minimumScaleFactor(0.85)
            Text(figures.status)
                .scaledFont(13, weight: figures.isOver ? .medium : .regular)
                .foregroundStyle(figures.isOver ? Color.appError : .appTextSecondary)
                .minimumScaleFactor(0.85)
            if let line = note ?? figures.perDay {
                Text(line).scaledFont(12).foregroundStyle(Color.appTextSecondary).minimumScaleFactor(0.85)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([category.name, figures.spoken, note].compactMap { $0 }.joined(separator: ", "))
    }
}

/// Pockets or a list, on Budget and in its history; both keep the choice under "budgetShowsList".
struct BudgetLayoutSwitch: View {
    @Binding var showsList: Bool

    var body: some View {
        IconSwitch(options: [(false, Lx("Kantong", en: "Pockets")), (true, Lx("Daftar", en: "List"))], selection: $showsList) { list in
            if list {
                Image(systemName: "line.3.horizontal")
            } else {
                PocketOutline().stroke(style: StrokeStyle(lineWidth: 1.7, lineJoin: .round)).frame(width: 16, height: 15)
            }
        }
    }
}

/// Budget row: name and what is left, 30 ticks green / orange from 80% / red past the limit, then spent of amount and per day.
struct BudgetCardView: View {
    let category: Category
    let figures: BudgetFigures
    /// After spent of amount: " · Sementara".
    var marker = ""
    /// Bottom right: per day, or that a budget which is over is only temporary.
    var note: String?
    /// Stagger for the segment bar's fill-in, so rows fill one after another.
    var fillDelay: Double = 0
    /// Empties the bar while false, e.g. while the period changes.
    var isFillActive = true

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // side by side, or one under the other once the text is too large to share a line
        let line = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return HStack(alignment: .top, spacing: 14) {
            Image(systemName: category.icon ?? "tag")
                .font(.system(size: 20))
                .foregroundStyle(Color.appTextSecondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 9) {
                line {
                    Text(category.name)
                        .scaledFont(16, weight: .medium)
                        .foregroundStyle(Color.appText)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(figures.status)
                        .scaledFont(14)
                        .foregroundStyle(figures.isOver ? Color.appError : .appTextSecondary)
                        .layoutPriority(1)
                }
                SegmentBar(value: figures.progress, color: figures.color, delay: fillDelay, isActive: isFillActive, replays: false)
                line {
                    Text(verbatim: L("%@ dari %@", money(figures.spent), money(figures.amount)) + marker)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let note { Text(note).layoutPriority(1) }
                }
                .scaledFont(13)
                .foregroundStyle(Color.appTextSecondary)
            }
            .monospacedDigit()
            .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
        }
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }

    private func money(_ amount: Double) -> String {
        figures.isVisible ? amount.formattedAsCurrency() : "Rp" + hiddenAmount
    }
}

extension BudgetCardView {
    /// A budget in its running period.
    init(budget: Budget, category: Category, fillDelay: Double, isFillActive: Bool, isBalanceVisible: Bool) {
        let figures = BudgetFigures(budget: budget, isVisible: isBalanceVisible)
        let isTemporary = budget.temporary != nil
        self.init(category: category, figures: figures, marker: isTemporary && !figures.isOver ? " · " + L("Sementara") : "",
                  note: figures.perDay ?? (isTemporary && figures.isOver ? L("Sementara") : nil),
                  fillDelay: fillDelay, isFillActive: isFillActive)
    }
}
