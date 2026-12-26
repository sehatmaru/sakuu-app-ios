import SwiftUI

/// Icons, colours and naming rules shared by Kelola kategori and its form.
/// Icons are SF Symbol names, colours "#RRGGBB", like the seeded ones.
enum CategoryCatalog {
    /// Every icon on offer in one open pool, no grouping. Names this iOS doesn't know are dropped.
    static let allIcons: [String] = [
        "fork.knife", "cup.and.saucer", "takeoutbag.and.cup.and.straw", "wineglass", "mug", "birthday.cake",
        "carrot", "fish", "leaf", "cart", "basket", "bag", "gift", "tshirt", "scissors", "shippingbox",
        "car", "bus", "tram", "bicycle", "scooter", "airplane", "ferry", "fuelpump", "parkingsign",
        "house", "bed.double", "sofa", "lightbulb", "bolt", "drop", "flame", "wifi", "tv", "washer",
        "key", "hammer", "paintbrush", "phone", "envelope", "printer",
        "film", "gamecontroller", "music.note", "headphones", "ticket", "camera", "theatermasks",
        "party.popper", "book", "graduationcap", "pencil", "backpack", "books.vertical",
        "heart", "pills", "cross.case", "stethoscope", "bandage", "eyeglasses", "dumbbell",
        "figure.run", "figure.walk", "figure.2.and.child.holdinghands", "pawprint",
        "briefcase", "banknote", "creditcard", "wallet.bifold", "chart.line.uptrend.xyaxis",
        "dollarsign.circle", "percent", "storefront", "building.2", "hand.raised", "globe",
        "sun.max", "moon", "umbrella", "star", "flag", "gearshape", "tag", "ellipsis",
    ].filter { UIImage(systemName: $0) != nil }
    static let colors = ["#D93636", "#E8772E", "#D9A21B", "#16875A", "#0E8C8C",
                         "#1F6FD1", "#143A73", "#6B4BC8", "#C2417A", "#6E6E73"]
    /// The icons shown first, in the order of the design; the rest sit behind "Lihat semua ikon".
    static let featuredIcons: [String] = [
        "fork.knife", "cup.and.saucer", "cart", "basket", "car", "house", "phone", "heart", "dumbbell",
        "gamecontroller", "film", "dollarsign.circle", "bag", "airplane", "pawprint", "gift", "book",
        "chart.line.uptrend.xyaxis",
    ].filter { allIcons.contains($0) }

    static func visibleIcons(expanded: Bool) -> [String] { expanded ? allIcons : featuredIcons }
    /// A category whose icon is outside the first set opens with the whole list, so its icon is in view.
    static func needsAllIcons(for icon: String) -> Bool { !featuredIcons.contains(icon) }

    static let defaultIcon = "cart"

    /// The colour a new category gets: the one the fewest others of its type have, so what still shows colours can tell
    /// them apart. The first of `colors` wins a tie.
    static func leastUsedColor(among categories: [Category]) -> String {
        let used = categories.reduce(into: [String: Int]()) { $0[($1.color ?? "").uppercased(), default: 0] += 1 }
        return colors.min { used[$0, default: 0] < used[$1, default: 0] } ?? colors[0]
    }

    /// "Penyesuaian Saldo": used by balance corrections on its own, never listed or offered.
    static func isSystem(_ category: Category) -> Bool { category.systemKey == "adjustment" }

    /// Why `name` can't be saved for `type`, or nil. Duplicates count hidden categories too.
    static func validate(_ name: String, type: CategoryType, excluding id: String?,
                         in categories: [Category], hiddenIds: Set<String>) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return L("Nama belum diisi") }
        if trimmed.lowercased() == "penyesuaian saldo" { return L("Nama dipakai sistem") }
        if let dup = categories.first(where: {
            $0.type == type && $0.id != id && !isSystem($0) && $0.name.lowercased() == trimmed.lowercased()
        }) {
            return hiddenIds.contains(dup.id) ? L("Sudah ada “%@” (disembunyikan)", dup.name) : L("Sudah ada “%@”", dup.name)
        }
        return nil
    }

    /// "Rp1,5 jt" or "Rp400 rb".
    static func short(_ value: Double) -> String {
        guard value >= 1_000_000 else { return L("Rp%lld rb", Int((value / 1000).rounded())) }
        let millions = (value / 100_000).rounded() / 10
        let text = millions == millions.rounded() ? String(Int(millions)) : String(format: "%.1f", millions)
        return L("Rp%@ jt", text.replacingOccurrences(of: ".", with: AppLanguage.code == "en" ? "." : ","))
    }
}

/// Kategori baru / Ubah kategori: the category as one big pocket, its name typed right under it, then the budget and
/// Sembunyikan. The pocket shows what the rows say: green once there is a budget, dashed when hidden. Built-in categories
/// keep their icon. Simpan is there from the start for a new category, and once something changed for an old one.
struct CategoryFormView: View {
    enum Mode {
        case new(CategoryType)
        case edit(Category)
    }

    enum Outcome {
        case saved(Category, isNew: Bool)
        case hidden(Category)
        case shown(Category)
        /// Showing it again would go over the free limit: the list offers Saku Plus.
        case limit(CategoryType)
    }

    @Environment(\.dismiss) private var dismiss

    let mode: Mode
    /// Every category (hidden ones too) for the duplicate check.
    let categories: [Category]
    let hiddenIds: Set<String>
    let transactionCount: Int
    let budget: Budget?
    /// Average expense of the last three full periods, for the budget suggestion.
    let average: Double
    let userId: String
    /// False when the free limit is reached: switching Sembunyikan off then opens the Saku Plus offer.
    let canUnhide: Bool
    /// Called when something was saved, or to offer Saku Plus.
    let onClose: (Outcome) -> Void

    @State private var name: String
    @State private var icon: String
    @State private var budgetAmount: Double
    @State private var isHidden: Bool
    @State private var showsAllIcons: Bool
    @State private var showsPicker = false
    @FocusState private var nameFocused: Bool
    @State private var triedSave = false
    @State private var shakeX: CGFloat = 0
    /// Goes up when another icon was picked, once its sheet has gone.
    @State private var hop = 0
    @State private var shownIcon: String
    @State private var isSaving = false
    @State private var isShort = false
    @State private var showsBudget = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var errorMessage: String?
    @State private var outcomeAfterAlert: Outcome?

    init(mode: Mode, categories: [Category], hiddenIds: Set<String>, transactionCount: Int = 0,
         budget: Budget? = nil, average: Double = 0, userId: String, canUnhide: Bool = true,
         onClose: @escaping (Outcome) -> Void) {
        self.mode = mode
        self.categories = categories
        self.hiddenIds = hiddenIds
        self.transactionCount = transactionCount
        self.budget = budget
        self.average = average
        self.userId = userId
        self.canUnhide = canUnhide
        self.onClose = onClose
        let editing: Category? = if case .edit(let category) = mode { category } else { nil }
        let icon = editing.map { $0.icon ?? "tag" } ?? CategoryCatalog.defaultIcon
        _name = State(initialValue: editing?.name ?? "")
        _icon = State(initialValue: icon)
        _shownIcon = State(initialValue: icon)
        _isHidden = State(initialValue: editing.map { hiddenIds.contains($0.id) } ?? false)
        _showsAllIcons = State(initialValue: CategoryCatalog.needsAllIcons(for: icon))
        _budgetAmount = State(initialValue: budget?.amount ?? 0)
    }

    private var editing: Category? {
        if case .edit(let category) = mode { return category }
        return nil
    }
    private var type: CategoryType {
        switch mode {
        case .new(let type): type
        case .edit(let category): category.type
        }
    }
    private var isBuiltIn: Bool { editing?.isBuiltIn == true }
    private var wasHidden: Bool { editing.map { hiddenIds.contains($0.id) } ?? false }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var error: String? {
        CategoryCatalog.validate(name, type: type, excluding: editing?.id, in: categories, hiddenIds: hiddenIds)
    }
    private var showsError: Bool { error != nil && (triedSave || !trimmedName.isEmpty) }
    private var savesBudget: Bool { type == .expense && budgetAmount > 0 }
    private var cycle: PaydayCycle { .current }

    private var isDirty: Bool {
        guard let editing else { return true }
        return trimmedName != editing.name || icon != (editing.icon ?? "tag")
            || (type == .expense && budgetAmount != (budget?.amount ?? 0)) || isHidden != wasHidden
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                pocketButton
                nameField
                Text(showsError ? error ?? "" : meta)
                    .font(.app(15))
                    .foregroundStyle(showsError ? Color.appError : .appTextSecondary)
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .frame(minHeight: 20)
                    .padding(.top, 2)
                VStack(spacing: 0) {
                    if type == .expense { budgetRow }
                    if editing != nil { hideRow }
                }
                .padding(.top, 30)
            }
            .padding(.horizontal, 24)
            .padding(.top, isShort ? 8 : 26)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isDirty, !nameFocused {
                saveButton
                    .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 12)
                    .background(Color.appBackground)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .settle(0.35), value: isDirty)
        .animation(reduceMotion ? nil : .settle(0.3), value: nameFocused)
        .onGeometryChange(for: Bool.self, of: { $0.size.height + $0.safeAreaInsets.bottom < 640 }) { isShort = $0 }
        .foregroundStyle(Color.appText)
        .disabled(isSaving)
        .background(Color.appBackground)
        .navigationTitle(editing == nil ? L("Kategori baru") : L("Ubah kategori"))
        .navigationBarTitleDisplayMode(.inline)
        .hidesTabBarWhilePushed()
        .task {
            guard editing == nil, name.isEmpty else { return }
            // once the page has slid in
            try? await Task.sleep(for: .milliseconds(450))
            nameFocused = true
        }
        .sheet(isPresented: $showsBudget) {
            BudgetAmountSheet(amount: budgetAmount, average: average, cycle: cycle) { value in
                budgetAmount = value
                showsBudget = false
            }
        }
        .sheet(isPresented: $showsPicker, onDismiss: {
            guard shownIcon != icon else { return }
            shownIcon = icon
            if !reduceMotion { hop += 1 }
        }) { iconSheet }
        .alert("Gagal menyimpan", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {
                if let outcomeAfterAlert { close(outcomeAfterAlert) }
            }
        } message: { Text(errorMessage ?? "") }
        .onChange(of: name) { _, value in
            if value.count > 24 { name = String(value.prefix(24)) }
        }
    }

    // MARK: - Pocket and name

    private var pocketButton: some View {
        Button { nameFocused = false; showsPicker = true } label: {
            VStack(spacing: 4) {
                pocket
                    .keyframeAnimator(initialValue: CGFloat(0), trigger: hop) { $0.offset(y: $1) } keyframes: { _ in
                        CubicKeyframe(-9, duration: 0.16)
                        CubicKeyframe(0, duration: 0.24)
                    }
                if !isBuiltIn {
                    Text(L("Ubah ikon")).font(.app(15, weight: .semibold)).foregroundStyle(Color.appPrimaryText).frame(height: 44)
                }
            }
            .padding(.horizontal, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .allowsHitTesting(!isBuiltIn)
        .accessibilityLabel(L("Ubah ikon"))
        .accessibilityHidden(isBuiltIn)
    }

    /// Grey without a budget; the green rises from the bottom when one is set and sinks when it is removed.
    private var pocket: some View {
        let width: CGFloat = 112, height = width * 60 / 64
        return ZStack {
            BudgetPocket(icon: icon, left: 0, color: .appPrimary, width: width, isPlain: true)
            BudgetPocket(icon: icon, left: 1, color: .appPrimary, width: width)
                .mask(alignment: .bottom) { Rectangle().frame(height: savesBudget ? height : 0) }
                .animation(reduceMotion ? nil : .settle(0.55), value: savesBudget)
        }
        .opacity(isHidden ? 0 : 1)
        .overlay { BudgetPocket(icon: icon, left: nil, color: .appPrimary, width: width).opacity(isHidden ? 1 : 0) }
        .animation(.easeOut(duration: 0.2), value: isHidden)
    }

    private var nameField: some View {
        TextField("", text: $name, prompt: Text(L("Nama kategori")).foregroundStyle(Color.appTextTertiary))
            .font(.app(28, weight: .bold))
            .tracking(-0.4)
            .minimumScaleFactor(0.7)
            .multilineTextAlignment(.center)
            .submitLabel(.done)
            .focused($nameFocused)
            .frame(height: 44)
            .padding(.top, isBuiltIn ? 16 : 6)
            .offset(x: shakeX)
            .animation(.easeOut(duration: 0.09), value: shakeX)
            .accessibilityLabel(L("Nama kategori"))
    }

    /// "10 transaksi, biasa Rp3,8 jt per periode"; a new category only says which kind it is.
    private var meta: String {
        guard editing != nil else { return type == .income ? L("Pemasukan") : L("Pengeluaran") }
        let text = transactionCount == 0 ? L("Belum ada transaksi")
            : average > 0 ? L("%lld transaksi, biasa %@ per periode", transactionCount, CategoryCatalog.short(average))
            : L("%lld transaksi", transactionCount)
        return isBuiltIn ? L("%@, kategori bawaan", text) : text
    }

    // MARK: - Icon

    private var iconSheet: some View {
        let icons = CategoryCatalog.visibleIcons(expanded: showsAllIcons), rows = CGFloat((icons.count + 5) / 6)
        return VStack(spacing: 0) {
            Text(L("Ikon")).font(.app(22, weight: .bold)).tracking(-0.3)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24).padding(.top, 22)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 6), spacing: 8) {
                ForEach(icons, id: \.self) { symbol in
                    let isOn = symbol == icon
                    Button { choose(symbol) } label: {
                        Group {
                            if isOn {
                                BudgetPocket(icon: symbol, left: 1, color: .appPrimary, width: 46)
                            } else {
                                Image(systemName: symbol).font(.system(size: 21)).foregroundStyle(Color.appTextSecondary)
                            }
                        }
                        .frame(maxWidth: .infinity).frame(height: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(symbol)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
            // counted, so the sheet doesn't follow the lazy grid's estimate
            .frame(height: rows * 52 + (rows - 1) * 8, alignment: .top)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            if !showsAllIcons {
                Button { withAnimation(.settle(0.36)) { showsAllIcons = true } } label: {
                    Text(L("Lihat semua ikon")).font(.app(15, weight: .semibold)).foregroundStyle(Color.appPrimaryText)
                        .padding(.horizontal, 16).frame(height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, 10)
            }
        }
        .foregroundStyle(Color.appText)
        .padding(.bottom, 16)
        .filterSheet()
    }

    /// Stays a moment so the new icon is seen in its pocket.
    private func choose(_ symbol: String) {
        icon = symbol
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            showsPicker = false
        }
    }

    // MARK: - Budget and hide

    private var budgetRow: some View {
        Button { nameFocused = false; showsBudget = true } label: {
            HStack(spacing: 16) {
                PocketOutline().stroke(Color.appTextSecondary, style: StrokeStyle(lineWidth: 1.7, lineJoin: .round))
                    .frame(width: 20, height: 19).frame(width: 24)
                Text("Budget").font(.app(17, weight: .medium))
                Spacer(minLength: 0)
                Text(savesBudget ? "Rp" + budgetAmount.formattedAsDigits() : L("Belum diatur"))
                    .font(.app(17)).monospacedDigit()
                    .foregroundStyle(savesBudget ? Color.appText : .appTextSecondary)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.appTextTertiary)
                    .padding(.leading, -8)
            }
            .frame(height: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }

    private var hideRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                Image(systemName: "eye.slash")
                    .font(.system(size: 19))
                    .foregroundStyle(Color.appTextSecondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sembunyikan").font(.app(17, weight: .medium))
                    Text("Riwayat transaksi tetap tersimpan")
                        .font(.app(13))
                        .foregroundStyle(Color.appTextSecondary)
                }
                Spacer()
                Toggle("Sembunyikan kategori", isOn: Binding(get: { isHidden }, set: setHidden))
                    .labelsHidden()
                    .tint(.appPrimary)
            }
            .frame(minHeight: 60)
            if isHidden, !wasHidden, let budget, budget.amount > 0 {
                Text(L("Budget Rp%@ berhenti mulai periode ini.", budget.amount.formattedAsDigits()))
                    .font(.app(13))
                    .foregroundStyle(Color.appTextSecondary)
                    .padding(.leading, 40)
                    .padding(.bottom, 10)
                    .transition(.opacity)
            }
        }
        .animation(.settle(0.3), value: isHidden)
    }

    private func setHidden(_ value: Bool) {
        if !value, wasHidden, !canUnhide, let editing {
            close(.limit(editing.type))
            return
        }
        isHidden = value
    }

    /// Grey while the name is not right; a tap then says what is wrong.
    private var saveButton: some View {
        let isValid = error == nil
        return Button { if isValid { save() } else { blocked() } } label: {
            ZStack {
                Text(L("Simpan")).opacity(isSaving ? 0 : 1)
                if isSaving { ProgressView().tint(.white) }
            }
            .font(.app(17, weight: .semibold))
            .foregroundStyle(isValid ? Color.white : .appTextTertiary)
            .frame(maxWidth: .infinity).frame(height: 50)
            .background(isValid ? Color.appPrimary : .appFill, in: Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .animation(.easeInOut(duration: 0.25), value: isValid)
    }

    // MARK: - Actions

    private func blocked() {
        triedSave = true
        Task {
            for x in [-10, 9, -6, 4, 0] as [CGFloat] {
                shakeX = x
                try? await Task.sleep(for: .milliseconds(60))
            }
        }
    }

    private func close(_ outcome: Outcome) {
        onClose(outcome)
        WorkspaceStore.shared.announceSharedChange()
        dismiss()
    }

    private func save() {
        guard !isSaving, error == nil else { return }
        isSaving = true
        let name = trimmedName, type = type, icon = icon
        let amount = savesBudget ? budgetAmount : 0
        let hiddenNow = isHidden
        let repo = SupabaseRepository.shared
        Task {
            let category: Category
            do {
                if let editing {
                    if editing.isBuiltIn {
                        // Only the user's own name changes; typing the shared name again restores it.
                        category = editing.named(name)
                        if name != editing.name {
                            try await repo.setCategoryName(id: editing.id, name: category.defaultName == nil ? nil : name)
                        }
                    } else {
                        category = try await repo.updateCategory(id: editing.id, name: name, icon: icon, color: editing.color)
                    }
                } else {
                    let color = CategoryCatalog.leastUsedColor(among: categories.filter { $0.type == type })
                    category = try await repo.createCategory(name: name, type: type, icon: icon, color: color, userId: userId)
                }
            } catch {
                isSaving = false
                errorMessage = error.localizedDescription
                return
            }
            let isNew = editing == nil
            do {
                if type == .expense {
                    if amount > 0, let budget {
                        // A new amount goes through set_budget_amount so Budget history records it from this period on.
                        if budget.amount != amount {
                            try await repo.setBudgetAmount(
                                budgetId: budget.id, amount: amount, kind: "base",
                                from: PaydayCycle.current.period(containing: Date()).start, to: nil)
                        }
                        if budget.name != name {
                            _ = try await repo.updateBudget(
                                id: budget.id, name: name, amount: amount, periodUnit: budget.periodUnit,
                                periodInterval: budget.periodInterval, startDate: budget.startDate,
                                endDate: budget.endDate, isActive: true)
                        }
                    } else if amount > 0 {
                        let start = ISO8601DateFormatter().string(from: PaydayCycle.current.period(containing: Date()).start)
                        _ = try await repo.createBudget(
                            categoryId: category.id, name: name, amount: amount, periodUnit: "month",
                            periodInterval: 1, startDate: start, endDate: nil, userId: userId)
                    } else if let budget {
                        try await repo.softDeleteBudget(id: budget.id)
                    }
                }
                if !isNew, hiddenNow != wasHidden {
                    try await repo.setCategoryHidden(id: category.id, hidden: hiddenNow)
                }
            } catch {
                // The category is saved; closing after the alert avoids a duplicate on retry.
                isSaving = false
                NotificationCenter.default.post(name: .dataDidChange, object: nil)
                outcomeAfterAlert = .saved(category, isNew: isNew)
                errorMessage = L("Kategori tersimpan, tapi budget gagal disimpan. %@", error.localizedDescription)
                return
            }
            NotificationCenter.default.post(name: .dataDidChange, object: nil)
            isSaving = false
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            if !isNew, hiddenNow != wasHidden {
                close(hiddenNow ? .hidden(category) : .shown(category))
            } else {
                close(.saved(category, isNew: isNew))
            }
        }
    }
}

/// "Budget per periode": big amount, the period and per-day share, an average suggestion
/// the number pad, and Hapus budget when there is one (0). The first key replaces the shown amount.
private struct BudgetAmountSheet: View {
    let average: Double
    let cycle: PaydayCycle
    let onDone: (Double) -> Void

    private let hasBudget: Bool
    @State private var amount: Int
    @State private var isFresh = true
    @State private var isBumped = false
    @State private var detent: PresentationDetent = .medium

    init(amount: Double, average: Double, cycle: PaydayCycle, onDone: @escaping (Double) -> Void) {
        self.average = average
        self.cycle = cycle
        self.onDone = onDone
        hasBudget = amount > 0
        _amount = State(initialValue: Int(amount))
    }

    private var suggestion: Int { Int((average / 1000).rounded() * 1000) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(alignment: .top, spacing: 4) {
                    Text("Rp")
                        .font(.app(20))
                        .foregroundStyle(Color.appTextSecondary)
                        .padding(.top, 7)
                    Text(Double(amount).formattedAsDigits())
                        .font(.app(48, weight: .light))
                        .tracking(-1.8)
                        .foregroundStyle(amount > 0 ? Color.appText : Color(light: 0xC7C7CC, dark: 0x505050))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .contentTransition(.numericText())
                }
                .scaleEffect(isBumped ? 1.04 : 1)
                .animation(.easeOut(duration: 0.14), value: isBumped)
                Text(info)
                    .font(.app(13))
                    .foregroundStyle(Color.appTextSecondary)
                if suggestion > 0 {
                    Button {
                        withAnimation(.snappy(duration: 0.2)) { amount = suggestion }
                        isFresh = true
                        bump()
                    } label: {
                        Label(L("Rata-rata 3 bulan terakhir Rp%@", Double(suggestion).formattedAsDigits()), systemImage: "sparkles")
                            .font(.app(13, weight: .semibold))
                            .foregroundStyle(Color.appPrimary)
                            .padding(.leading, 10)
                            .padding(.trailing, 14)
                            .frame(height: 32)
                            .background(Color.appPrimary.opacity(0.1), in: Capsule())
                    }
                    .buttonStyle(PressScaleStyle())
                    .padding(.top, 6)
                }
            }
            .monospacedDigit()
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 18)

            AmountPad(color: .appPrimary, isEnabled: amount > 0, onPress: press, onSave: { onDone(Double(amount)) })
                .padding(.horizontal, 12)
                .padding(.bottom, hasBudget ? 6 : 12)
            if hasBudget {
                Button { onDone(0) } label: {
                    Text(L("Hapus budget")).font(.app(16, weight: .medium)).foregroundStyle(Color.appError)
                        .padding(.horizontal, 16).frame(height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(Color.appText)
        .filterSheet(detent: $detent)
        .fillsBehindKeyboard()
    }

    private var info: String {
        let days = max(cycle.days().total, 1)
        return L("Periode %@", cycle.label())
            + (amount > 0 ? " · " + L("≈Rp%@ per hari", (Double(amount) / Double(days)).formattedAsDigits()) : "")
    }

    private func press(_ key: String) {
        guard let next = NumberPad.apply(key, to: isFresh ? 0 : amount) else { return }
        isFresh = false
        withAnimation(.snappy(duration: 0.2)) { amount = next }
        bump()
    }

    private func bump() {
        isBumped = true
        Task {
            try? await Task.sleep(for: .milliseconds(110))
            isBumped = false
        }
    }
}
