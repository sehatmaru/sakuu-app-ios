import SwiftUI

/// Kategori: every category as a pocket, three in a row, Pengeluaran and Pemasukan apart. Green has a budget, grey has none;
/// how much of it is left is on the Budget page. A tap opens the form. Hidden ones sit in a folded section at the bottom.
struct CategoriesView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @StateObject private var model: CategoriesModel
    /// 0 = Pengeluaran, 1 = Pemasukan.
    @State private var typeIndex = 0
    @State private var rowsShown = UIAccessibility.isReduceMotionEnabled
    @State private var isHiddenOpen = false
    @State private var flashId: String?
    @State private var form: FormItem?
    @State private var limitReason: PlusReason?
    @State private var query = ""
    @State private var showsSearch = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var plus = PlusStore.shared
    @ObservedObject private var workspaceStore = WorkspaceStore.shared
    private let loadsOnAppear: Bool

    init() {
        _model = StateObject(wrappedValue: CategoriesModel())
        loadsOnAppear = true
    }

    #if DEBUG
    /// Screenshots and previews: a model that is already filled, nothing is fetched.
    init(previewModel: CategoriesModel) {
        _model = StateObject(wrappedValue: previewModel)
        loadsOnAppear = false
    }
    #endif

    private static let hiddenRowHeight: CGFloat = 60
    private static let columns = Array(repeating: GridItem(.flexible(), spacing: 0, alignment: .top), count: 3)

    private struct FormItem: Identifiable, Hashable {
        static func == (a: FormItem, b: FormItem) -> Bool { a.id == b.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
        let id: String
        let mode: CategoryFormView.Mode
    }

    private var type: CategoryType { typeIndex == 0 ? .expense : .income }
    private var userId: String { authViewModel.currentUser?.id ?? "" }

    var body: some View {
        VStack(spacing: 0) {
            header
            if workspaceStore.showsSwitcher && !workspaceStore.canEditActive { ownerOnlyNote }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if model.isLoading {
                        skeleton
                    } else if let error = model.errorMessage, model.categories.isEmpty {
                        VStack(spacing: 20) {
                            EmptyMessage(icon: "wifi.slash", title: L("Gagal memuat kategori"), message: error)
                            EmptyStateButton(title: L("Coba lagi"), icon: "arrow.clockwise", isSecondary: true) { Task { await load() } }
                        }
                        .padding(.horizontal, 40)
                        .padding(.top, 100)
                    } else {
                        content
                    }
                }
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
        // Swiping anywhere on the page switches type.
        .simultaneousGesture(typeSwipe)
        .background(Color.appBackground)
        .navigationTitle(L("Kategori"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                HStack(spacing: 0) {
                    if !showsSearch {
                        barButton("magnifyingglass", L("Cari kategori")) { withAnimation(.easeOut(duration: 0.2)) { showsSearch = true } }
                    }
                    barButton("plus", L("Tambah kategori")) { add() }
                }
                // the actions wait until the categories are in
                .disabled(model.isLoading)
            }
            .withoutGlass()
        }
        .navigationDestination(item: $form) { item in
            let id: String? = if case .edit(let c) = item.mode { c.id } else { nil }
            CategoryFormView(
                mode: item.mode,
                categories: model.categories,
                hiddenIds: model.hiddenIds,
                transactionCount: id.flatMap { model.counts[$0] } ?? 0,
                budget: id.flatMap { model.budgets[$0] },
                average: id.flatMap { model.averages[$0] } ?? 0,
                userId: userId,
                canUnhide: !atLimit(type),
                onClose: handle
            )
        }
        .detailPage()
        .plusOffer($limitReason)
        .task { if loadsOnAppear { await load() } else { rowsShown = true } }
        .trackScreen("categories")
    }

    private func load() async {
        await model.load(userId: userId)
        // only the first time: coming back from a category runs this again
        if !rowsShown { replayRows() }
    }

    private func add() {
        guard WorkspaceStore.shared.requireOwner() else { return }
        if atLimit(type) { limitReason = .categories(type) } else { form = FormItem(id: "new-\(type.rawValue)", mode: .new(type)) }
    }

    /// A member opens the list to look and to pick categories; only the Owner edits it.
    private var ownerOnlyNote: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock").font(.system(size: 17)).foregroundStyle(Color.appTextSecondary)
            Text(L("Kategori diatur Pemilik Workspace. Kamu bisa melihat dan memakainya."))
                .font(.app(13)).foregroundStyle(Color.appTextSecondary).lineSpacing(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Color.appFill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.horizontal, 24).padding(.top, 12)
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showsSearch {
                HStack(spacing: 14) {
                    SearchField(prompt: L("Cari kategori"), text: $query, autofocus: true)
                    Button {
                        query = ""
                        withAnimation(.easeOut(duration: 0.2)) { showsSearch = false }
                    } label: {
                        Text(L("Batal")).font(.app(16, weight: .medium)).foregroundStyle(Color.appTextSecondary)
                            .frame(height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 24)
                .frame(height: 52)
                .transition(.opacity)
            }
            TransactionTypeTabs(types: [.expense, .income], selected: type == .expense ? .expense : .income,
                                name: { $0 == .income ? L("Pemasukan") : L("Pengeluaran") }) { setType($0 == .income ? 1 : 0) }
                .padding(.horizontal, 14)
                .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func barButton(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 20)).foregroundStyle(Color.appText)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    /// Horizontal drags only; a mostly vertical drag is the list scrolling.
    private var typeSwipe: some Gesture {
        DragGesture(minimumDistance: 24)
            .onEnded { value in
                let dx = value.translation.width
                guard abs(dx) > 70, abs(value.translation.height) < 50 else { return }
                setType(dx < 0 ? 1 : 0)
            }
    }

    private func setType(_ index: Int) {
        guard index != typeIndex else { return }
        withAnimation(.settle(0.4)) { typeIndex = index }
        UISelectionFeedbackGenerator().selectionChanged()
        replayRows()
    }

    /// Pockets rise in one after another.
    private func replayRows() {
        if reduceMotion { rowsShown = true; return }
        var reset = SwiftUI.Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) { rowsShown = false }
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            rowsShown = true
        }
    }

    // MARK: - Content

    private var skeleton: some View {
        LazyVGrid(columns: Self.columns, spacing: 24) {
            ForEach(0..<12, id: \.self) { _ in
                VStack(spacing: 8) {
                    PocketOutline().fill(Color.appFill).shimmer().clipShape(PocketOutline()).frame(width: 64, height: 60)
                    SkeletonBlock(width: 76, height: 12, radius: 6)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .transition(.opacity)
    }

    private var trimmed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isSearching: Bool { !trimmed.isEmpty }

    @ViewBuilder
    private var content: some View {
        let all = model.arranged(type)
        let lists = isSearching
            ? (shown: all.shown.filter { $0.name.localizedCaseInsensitiveContains(trimmed) },
               hidden: all.hidden.filter { $0.name.localizedCaseInsensitiveContains(trimmed) })
            : all
        LazyVGrid(columns: Self.columns, spacing: 24) {
            ForEach(Array(lists.shown.enumerated()), id: \.element.id) { index, category in
                tile(category).rise(rowsShown, y: 14, delay: 0.035 * Double(min(index, 12)), fade: 0.46, move: 0.46)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 18)
        if isSearching, lists.shown.isEmpty, lists.hidden.isEmpty {
            EmptyMessage(icon: "magnifyingglass", title: L("Tidak ada kategori “%@”", trimmed), message: "")
                .padding(.horizontal, 40)
                .padding(.top, 60)
        }
        if !isSearching, lists.shown.isEmpty {
            let allHidden = !lists.hidden.isEmpty
            VStack(spacing: 20) {
                EmptyMessage(
                    icon: "tag",
                    title: allHidden ? L("Semua kategori disembunyikan") : L("Belum ada kategori"),
                    message: allHidden ? L("Tampilkan lagi dari bagian Disembunyikan di bawah.")
                        : type == .expense ? L("Kategori pengeluaran yang kamu tambah akan muncul di sini.")
                        : L("Kategori pemasukan yang kamu tambah akan muncul di sini."))
                if !allHidden {
                    EmptyStateButton(title: L("Tambah kategori"), icon: nil) { add() }
                }
            }
            .padding(.horizontal, 40)
            .padding(.top, 70)
        }

        if !lists.hidden.isEmpty {
            hiddenSection(lists.hidden, forceOpen: lists.shown.isEmpty || isSearching)
        }
        Color.clear.frame(height: 40)
    }

    private func edit(_ category: Category) {
        guard WorkspaceStore.shared.requireOwner() else { return }
        form = FormItem(id: category.id, mode: .edit(category))
    }

    private func flashFill(_ category: Category) -> some View {
        RoundedRectangle(cornerRadius: 16)
            .fill(flashId == category.id ? Color.appPrimary.opacity(0.1) : .clear)
            .animation(.easeInOut(duration: 0.7), value: flashId)
    }

    private func tile(_ category: Category) -> some View {
        let budget = model.budgets[category.id].flatMap { $0.amount > 0 ? L("Budget %@", $0.amount.abbreviatedRupiah()) : nil }
        return Button { edit(category) } label: {
            VStack(spacing: 0) {
                BudgetPocket(icon: category.icon ?? "tag", left: 1, color: .appPrimary, width: 64, isPlain: budget == nil)
                Text(category.name)
                    .font(.app(14, weight: .medium))
                    .foregroundStyle(Color.appText)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
                if let budget {
                    Text(budget).font(.app(13)).foregroundStyle(Color.appTextSecondary).monospacedDigit().lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            .padding(.horizontal, 3)
            .frame(maxWidth: .infinity)
            .background { flashFill(category).padding(-6) }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel([category.name, budget].compactMap { $0 }.joined(separator: ", "))
    }

    private func hiddenSection(_ hidden: [Category], forceOpen: Bool) -> some View {
        let isOpen = isHiddenOpen || forceOpen
        return VStack(spacing: 0) {
            Button {
                withAnimation(.settle(0.38)) { isHiddenOpen.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text(L("Disembunyikan")).font(.app(17, weight: .semibold)).foregroundStyle(Color.appText)
                    Spacer()
                    Text("\(hidden.count)").font(.app(15)).foregroundStyle(Color.appTextSecondary).monospacedDigit()
                    Image(systemName: "chevron.down")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.appTextSecondary)
                        .rotationEffect(.degrees(isOpen ? 0 : -90))
                        .animation(.timingCurve(0.3, 1.3, 0.5, 1, duration: 0.3), value: isOpen)
                }
                .frame(height: 52)
                .padding(.horizontal, 24)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? L("Terbuka") : L("Tertutup"))

            VStack(spacing: 0) {
                ForEach(hidden) { category in
                    let count = model.counts[category.id] ?? 0
                    HStack(spacing: 14) {
                        Button { edit(category) } label: {
                            HStack(spacing: 14) {
                                BudgetPocket(icon: category.icon ?? "tag", left: nil, color: .appPrimary, width: 40)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(category.name).font(.app(16, weight: .medium)).foregroundStyle(Color.appText)
                                    Text(count > 0 ? L("%lld transaksi", count) : L("Belum ada transaksi"))
                                        .font(.app(13)).foregroundStyle(Color.appTextSecondary).monospacedDigit()
                                }
                                .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .frame(maxHeight: .infinity)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Button("Tampilkan") { if WorkspaceStore.shared.requireOwner() { show(category) } }
                            .font(.app(15, weight: .semibold))
                            .foregroundStyle(Color.appPrimaryText)
                            .frame(minWidth: 44, minHeight: 44)
                            .buttonStyle(PressScaleStyle())
                    }
                    .frame(height: Self.hiddenRowHeight)
                    .background { flashFill(category).padding(.horizontal, -8) }
                    .padding(.horizontal, 24)
                }
            }
            .frame(height: isOpen ? CGFloat(hidden.count) * Self.hiddenRowHeight : 0, alignment: .top)
            .clipped()
            // clipping only hides the folded rows; they could still be tapped and read out
            .allowsHitTesting(isOpen)
            .accessibilityHidden(!isOpen)
        }
        .padding(.top, 22)
    }

    // MARK: - Actions

    /// Free accounts hold at most 7 expense and 5 income categories that are shown.
    private func atLimit(_ type: CategoryType) -> Bool {
        !plus.isPlus && FreeLimits.activeCount(model.arranged(type).shown, type: type) >= FreeLimits.categories(type)
    }

    private func show(_ category: Category) {
        if atLimit(category.type) { limitReason = .categories(category.type); return }
        Task {
            guard await model.setHidden(category.id, hidden: false) else { return }
            flash(category.id, for: 1.2)
            say(L("%@ ditampilkan", category.name))
        }
    }

    private func say(_ text: String) {
        ToastCenter.shared.show(text)
    }

    private func flash(_ id: String, for seconds: Double) {
        flashId = id
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            if flashId == id { flashId = nil }
        }
    }

    private func handle(_ outcome: CategoryFormView.Outcome) {
        switch outcome {
        case .saved(let category, let isNew):
            setType(category.type == .expense ? 0 : 1)
            say(isNew ? L("Kategori ditambahkan") : L("Perubahan disimpan"))
            Task {
                await load()
                flash(category.id, for: 1.1)
            }
        case .hidden(let category):
            setType(category.type == .expense ? 0 : 1)
            isHiddenOpen = true
            say(L("%@ disembunyikan", category.name))
            Task {
                await load()
                flash(category.id, for: 1.5)
            }
        case .shown(let category):
            setType(category.type == .expense ? 0 : 1)
            say(L("%@ ditampilkan", category.name))
            Task {
                await load()
                flash(category.id, for: 1.2)
            }
        case .limit(let type):
            // the form is closing; the offer opens once it has gone
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                limitReason = .categories(type)
            }
        }
    }
}

/// Categories (without the system one), the user's preferences and per-category stats.
@MainActor
final class CategoriesModel: ObservableObject {
    @Published var categories: [Category] = []
    @Published var preferences: [CategoryPreference] = []
    @Published var counts: [String: Int] = [:]
    @Published var budgets: [String: Budget] = [:]
    /// Average expense per period over the last three full periods.
    @Published var averages: [String: Double] = [:]
    @Published var isLoading = true
    @Published var errorMessage: String?

    private let repo = SupabaseRepository.shared

    var hiddenIds: Set<String> { Set(preferences.filter(\.isHidden).map(\.categoryId)) }

    func arranged(_ type: CategoryType) -> (shown: [Category], hidden: [Category]) {
        categories.filter { $0.type == type }.arranged(by: preferences)
    }

    func load(userId: String) async {
        do {
            async let cats = repo.fetchCategories()
            async let prefs = repo.fetchCategoryPreferences()
            async let txns = TransactionStore.shared.fetchAll(userId: userId)
            async let buds = repo.fetchBudgets(userId: userId)
            let (c, p, t, b) = try await (cats, prefs, txns, buds)
            categories = c.filter { !CategoryCatalog.isSystem($0) }
            preferences = p
            counts = Dictionary(grouping: t.compactMap(\.categoryId), by: { $0 }).mapValues(\.count)
            budgets = Dictionary(b.filter(\.isActive).map { ($0.categoryId, $0) }, uniquingKeysWith: { first, _ in first })
            let cycle = PaydayCycle.current
            let start = cycle.period(offset: -3).start, end = cycle.period(offset: -1).end
            var sums: [String: Double] = [:]
            for txn in t where txn.type == .expense && txn.date >= start && txn.date < end {
                if let id = txn.categoryId { sums[id, default: 0] += txn.amount }
            }
            averages = sums.mapValues { $0 / 3 }
            errorMessage = nil
        } catch is CancellationError {
            return
        } catch {
            errorMessage = error.localizedDescription
        }
        withAnimation(.easeInOut(duration: 0.3)) { isLoading = false }
    }

    /// Shows or hides on the server, then locally; false when the write failed.
    func setHidden(_ id: String, hidden: Bool) async -> Bool {
        do {
            try await repo.setCategoryHidden(id: id, hidden: hidden)
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
        withAnimation(.settle(0.3)) { updatePreference(id) { $0.isHidden = hidden } }
        NotificationCenter.default.post(name: .dataDidChange, object: nil)
        return true
    }

    private func updatePreference(_ id: String, _ change: (inout CategoryPreference) -> Void) {
        if let i = preferences.firstIndex(where: { $0.categoryId == id }) {
            change(&preferences[i])
        } else {
            var pref = CategoryPreference(categoryId: id, isHidden: false, sortOrder: nil)
            change(&pref)
            preferences.append(pref)
        }
    }
}
