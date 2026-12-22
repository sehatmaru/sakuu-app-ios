import SwiftUI

/// Manual entry: a coloured panel you swipe to change type (red expense, green income,
/// blue transfer), form rows below, and a numpad with Simpan. For expenses the panel
/// shows the day's remaining budget shrinking as you type.
struct AddTransactionView: View {
    @Environment(\.dismiss) private var dismiss

    let categories: [Category]
    let accounts: [Account]
    let userId: String
    let onSave: () -> Void
    var initialType: Transaction.TransactionType = .expense
    /// Keeps the form on `initialType`, e.g. a transfer started from a wallet.
    var locksType = false
    var initialAccount: Account?
    /// Starts a transfer as "Setor ke aset" or "Tarik dari aset" (the wallet given as `initialAccount` is the investment one).
    var initialAssetMode: AssetMode?

    /// A transfer into or out of an investment wallet; nil is a plain transfer between wallets.
    enum AssetMode: Equatable { case deposit, withdraw }

    @State private var typeIndex = 0
    @State private var assetMode: AssetMode?
    @State private var dragX: CGFloat = 0
    @State private var amount = 0
    @State private var isBumped = false
    @State private var shakeX: CGFloat = 0
    @State private var categoryShakeX: CGFloat = 0
    @State private var category: Category?
@State private var showsPeriodChoice = false
@State private var startsPeriod: Bool?
    @State private var account: Account?
    @State private var target: Account?
    /// Starts at the current instant, not midnight, so the hour of the entry is recorded and
    /// can be shown in the transaction lists (SAKU-770). Editing keeps the stored date.
    @State private var date = Date()
    @State private var note = ""
    @FocusState private var noteFocused: Bool
    @State private var sheet: PickerKind?
    @State private var flashed: Set<PickerKind> = []
    @State private var isEntered = false
    @State private var isSaving = false
    @State private var done: DoneSummary?
    @State private var errorMessage: String?
    /// Sum of this month's budgets and every expense, for the daily-budget strip.
    @State private var monthlyBudget: Double = 0
    @State private var expenses: [Transaction] = []
    /// Every transaction, for "Terakhir dipakai" and "Sering dipakai" in the pickers.
    @State private var history: [Transaction] = []
    /// 0% installment months for a new card expense; 0 means none.
    @State private var installmentMonths = 0
    /// The expense saved but its installment didn't; closing after the alert avoids a duplicate on retry.
    @State private var closesAfterAlert = false
    /// Hidden flags and order for the category picker.
    @State private var preferences: [CategoryPreference] = []
    /// Also make this expense a recurring bill, posted again each period; nil for a one-off.
    @State private var repeatFrequency: CardSubscription.Frequency?
    /// Short screens (iPhone SE) get a tighter header, rows and keys so nothing runs under the pad.
    @State private var isCompact = false
    @State private var showsRepeatMenu = false
    /// One-line hint under the repeat icon, e.g. why it can't be used right now.
    @State private var repeatBubble: String?
    /// The first-time tooltip on the repeat icon; shown once, ever.
    @AppStorage("seenRepeatTip") private var seenRepeatTip = false
    @State private var showsRepeatTip = false

    enum PickerKind: String, Identifiable {
        case category, account, target, date, installment
        var id: String { rawValue }
    }

    private struct DoneSummary {
        let title: String
        let detail: String
        let footnote: String
    }

    private static let types = TransactionStyle.entryTypes

    private var style: TransactionStyle { Self.types[typeIndex] }
    private var isTransfer: Bool { style.type == .transfer }
    /// Editing keeps a transfer a transfer, and expense/income on their side of the carousel.
    private var allowedTypes: ClosedRange<Int> {
        if locksType, let i = Self.types.firstIndex(where: { $0.type == initialType }) { return i...i }
        return 0...2
    }
    private var activeAccounts: [Account] {
        accounts.filter(\.isActive).sorted { $0.isDefault && !$1.isDefault }
    }
    private var hasInvestments: Bool { activeAccounts.contains(where: \.isInvestment) }
    private var cashWallets: [Account] { activeAccounts.filter { !$0.isInvestment && !$0.isCreditCard } }
    private var investmentWallets: [Account] { activeAccounts.filter(\.isInvestment) }
    private var panelColor: Color { isTransfer && assetMode != nil ? .appInvestmentPanel : style.color }
    private var showsAssetModes: Bool { isTransfer && hasInvestments }
    /// Expense and income can't sit on an investment wallet; a transfer's source depends on its mode.
    private var sourceAccounts: [Account] {
        guard isTransfer else { return WalletRules.spendingSources(activeAccounts) }
        switch assetMode {
        case .deposit: return cashWallets
        case .withdraw: return investmentWallets
        case nil: return activeAccounts
        }
    }
    private var targetAccounts: [Account] {
        switch assetMode {
        case .deposit: return investmentWallets
        case .withdraw: return cashWallets
        case nil: return WalletRules.transferTargets(from: account, in: activeAccounts)
        }
    }
    /// What stops a transfer into or out of an asset: more than the cash wallet holds, or than the asset is worth.
    private var assetError: String? {
        guard isTransfer, let account, let mode = assetMode, amount > 0, Double(amount) > account.balance else { return nil }
        let money = "Rp" + account.balance.formattedAsDigits()
        return mode == .withdraw ? L("Melebihi nilai %@ %@", account.name, money) : L("Melebihi saldo %@ %@", account.name, money)
    }
    /// An expense bigger than the wallet holds: a warning only, the person may still save (the balance then goes negative).
    private var overBalanceWarning: String? {
        guard style.type == .expense, !isTransfer, let account, !account.isCreditCard, !account.isInvestment,
              amount > 0, Double(amount) > account.balance else { return nil }
        return L("Melebihi saldo %@ %@", account.name, (account.balance < 0 ? "−Rp" : "Rp") + abs(account.balance).formattedAsDigits())
    }
    private var isCardExpense: Bool { style.type == .expense && account?.isCreditCard == true }
    /// The plan that will actually be saved: only new card expenses can be split.
    private var planMonths: Int { isCardExpense ? installmentMonths : 0 }
    /// New expenses can become a recurring bill, unless they're already split into installments.
    private var canRepeat: Bool { style.type == .expense && planMonths == 0 }
    private var repeatToSave: CardSubscription.Frequency? { canRepeat ? repeatFrequency : nil }
    private var categoryKind: CategoryType { style.type == .income ? .income : .expense }
    /// The picker's categories in the user's order, without hidden ones and Penyesuaian Saldo.
    private var typeCategories: [Category] {
        let lists = categories.filter { $0.type == categoryKind && !CategoryCatalog.isSystem($0) }.arranged(by: preferences)
        return lists.shown
    }

    var body: some View {
        Group {
            if activeAccounts.isEmpty {
                EmptyWalletView(onClose: { dismiss() }, onAdd: {
                    dismiss()
                    NotificationCenter.default.post(name: .openAddWallet, object: nil)
                })
            } else {
                form
            }
        }
        .background(Color.appBackground)
        .onAppear(perform: setUp)
        .task { await loadBudgetData() }
        .task { await loadPreferences() }
        .alert("Gagal menyimpan", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) { if closesAfterAlert { dismiss() } }
        } message: { Text(errorMessage ?? "") }
    }

    private var form: some View {
        VStack(spacing: 0) {
            panel
            rows
                .padding(.top, isCompact ? 4 : 10)
            Spacer(minLength: isCompact ? 4 : 12)
            // The system keyboard replaces the number pad while typing a note.
            if !noteFocused {
                AmountPad(color: panelColor, isEnabled: amount > 0 && (isTransfer || category != nil) && assetError == nil, isSaving: isSaving, onPress: press, onSave: save,
                          keyHeight: isCompact ? 46 : 52)
                    .animation(.easeInOut(duration: 0.4), value: typeIndex)
                    .disabled(isSaving || done != nil)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
            }
        }
        .onGeometryChange(for: Bool.self, of: { $0.size.height < 720 }) { isCompact = $0 }
        .simultaneousGesture(TapGesture().onEnded { hideRepeatTip() })
        .sheet(isPresented: $showsRepeatMenu) { repeatSheet }
        .onChange(of: date) { _, _ in startsPeriod = nil }
        .onChange(of: category?.id) { _, _ in startsPeriod = nil }
        .sheet(isPresented: $showsPeriodChoice) {
            EarlySalarySheet(date: date) { startsPeriod = $0; save() }
        }
        .sheet(item: $sheet) { pickerSheet($0) }
    }

    // MARK: - Setup and data

    private func setUp() {
        guard account == nil else { return }
        if let mode = initialAssetMode, let wallet = initialAccount, wallet.isInvestment {
            typeIndex = Self.types.firstIndex { $0.type == .transfer } ?? 0
            assetMode = mode
            account = mode == .withdraw ? wallet : cashWallets.first ?? activeAccounts.first { !$0.isInvestment }
            target = mode == .withdraw ? cashWallets.first : wallet
        } else {
            typeIndex = Self.types.firstIndex { $0.type == initialType } ?? 0
            account = initialAccount.flatMap { $0.isInvestment ? nil : $0 } ?? WalletRules.spendingSources(activeAccounts).first ?? activeAccounts.first
            target = targetAccounts.first { $0.id != account?.id }
        }
        Task {
            try? await Task.sleep(for: .milliseconds(120))
            isEntered = true
        }
    }

    private func loadPreferences() async {
        guard let loaded = try? await SupabaseRepository.shared.fetchCategoryPreferences() else { return }
        preferences = loaded
    }

    private func loadBudgetData() async {
        async let budgets = SupabaseRepository.shared.fetchBudgets(userId: userId)
        async let transactions = TransactionStore.shared.fetchAll(userId: userId)
        monthlyBudget = ((try? await budgets) ?? []).filter(\.isActive).reduce(0) { $0 + $1.amount }
        let all = (try? await transactions) ?? []
        history = all
        expenses = all.filter { $0.type == .expense }
    }

    private var calendar: Calendar { .current }

    private var dailyBudget: Double {
        let days = calendar.range(of: .day, in: .month, for: date)?.count ?? 30
        return monthlyBudget / Double(days)
    }

    private var spentOnDate: Double {
        expenses.filter { calendar.isDate($0.date, inSameDayAs: date) }.reduce(0) { $0 + $1.amount }
    }

    // MARK: - Panel

    private var panel: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack {
                    Button("Batal") { dismiss() }
                        .font(.app(17))
                    Spacer()
                    repeatControl
                }
                if allowedTypes.count > 1 {
                    typeDots
                }
            }
            .frame(height: isCompact ? 40 : 44)
            .padding(.horizontal, 20)
            .zIndex(1)

            VStack(spacing: 0) {
                typeCarousel
                    .padding(.top, 4)
                amountText
                    .padding(.top, isCompact ? 4 : 12)
                if showsAssetModes {
                    assetModeControl
                        .padding(.horizontal, 20)
                        .padding(.top, isCompact ? 8 : 14)
                }
                info
                    .frame(height: isCompact ? 32 : (showsAssetModes ? 30 : 54), alignment: .top)
                    .padding(.horizontal, 24)
                    .padding(.top, isCompact ? 8 : (showsAssetModes ? 10 : 16))
            }
            .opacity(done == nil ? 1 : 0)
            .scaleEffect(done == nil ? 1 : 0.97)
            .offset(y: done == nil ? 0 : -14)
            .animation(.settle(0.42), value: done == nil)
            .overlay(alignment: .top) { doneOverlay }
        }
        .padding(.bottom, isCompact ? 12 : 18)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .background {
            UnevenRoundedRectangle(bottomLeadingRadius: 32, bottomTrailingRadius: 32)
                .fill(panelColor)
                .animation(.easeInOut(duration: 0.45), value: typeIndex)
                .animation(.easeInOut(duration: 0.45), value: assetMode)
                .ignoresSafeArea(edges: .top)
        }
        .contentShape(Rectangle())
        .gesture(typeSwipe)
    }

    private var typeCarousel: some View {
        GeometryReader { geo in
            let itemWidth: CGFloat = 180
            HStack(spacing: 0) {
                ForEach(Self.types.indices, id: \.self) { i in
                    let isCurrent = i == typeIndex
                    HStack(spacing: 8) {
                        Image(systemName: Self.types[i].icon).font(.system(size: 17, weight: .bold))
                        Text(Self.types[i].label)
                    }
                    .font(.app(22, weight: .bold))
                    .frame(width: itemWidth, height: 44)
                    .opacity(isCurrent ? 1 : allowedTypes.contains(i) ? 0.45 : locksType ? 0 : 0.15)
                    .scaleEffect(isCurrent ? 1 : 0.8)
                    .animation(.settle(0.38), value: typeIndex)
                    .contentShape(Rectangle())
                    .onTapGesture { setType(i) }
                    .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
                }
            }
            .offset(x: (geo.size.width - itemWidth) / 2 - CGFloat(typeIndex) * itemWidth + dragX)
        }
        .frame(height: isCompact ? 38 : 44)
        .clipped()
    }

    /// Swiping anywhere on the coloured panel switches type, not just on the title.
    private var typeSwipe: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                guard done == nil else { return }
                var dx = value.translation.width
                if (typeIndex == allowedTypes.lowerBound && dx > 0) || (typeIndex == allowedTypes.upperBound && dx < 0) { dx *= 0.3 }
                dragX = dx
            }
            .onEnded { _ in
                let dx = dragX
                let next = dx < -40 ? typeIndex + 1 : dx > 40 ? typeIndex - 1 : typeIndex
                withAnimation(.settle(0.46)) { dragX = 0 }
                setType(min(max(next, allowedTypes.lowerBound), allowedTypes.upperBound))
            }
    }

    private var typeDots: some View {
        HStack(spacing: 6) {
            ForEach(Self.types.indices, id: \.self) { i in
                Capsule()
                    .fill(.white)
                    .frame(width: i == typeIndex ? 18 : 6, height: 6)
                    .opacity(i == typeIndex ? 1 : 0.5)
            }
        }
        .animation(.settle(0.3), value: typeIndex)
        .accessibilityHidden(true)
    }

    private var amountText: some View {
        HStack(alignment: .top, spacing: 4) {
            Text((amount > 0 ? style.sign : "") + "Rp")
                .font(.app(22))
                .opacity(0.75)
                .padding(.top, 8)
            Text(amount > 0 ? Double(amount).formattedAsDigits() : "0")
                .font(.app(isCompact ? 44 : 56, weight: .light))
                .tracking(-2)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .contentTransition(.numericText())
        }
        .monospacedDigit()
        .padding(.horizontal, 24)
        .opacity(amount > 0 ? 1 : 0.55)
        .scaleEffect(isBumped ? 1.04 : 1)
        .offset(x: shakeX)
        .animation(.easeOut(duration: 0.12), value: isBumped)
        .animation(.easeOut(duration: 0.06), value: shakeX)
        .accessibilityElement()
        .accessibilityLabel("Nominal Rp\(amount)")
    }

    /// Budget strip for expenses, new balance for income, route for transfers; they crossfade.
    private var info: some View {
        ZStack {
            budgetStrip.opacity(style.type == .expense && overBalanceWarning == nil ? 1 : 0)
            if let overBalanceWarning {
                Label(overBalanceWarning, systemImage: "exclamationmark.circle.fill")
                    .font(.app(13, weight: .bold))
                    .foregroundStyle(panelColor)
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background(.white, in: Capsule())
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .opacity(style.type == .expense ? 1 : 0)
            }
            Label(incomeText, systemImage: "wallet.bifold")
                .font(.app(15, weight: .medium))
                .monospacedDigit()
                .opacity(style.type == .income ? 1 : 0)
            Group {
                if let assetError {
                    Label(assetError, systemImage: "exclamationmark.circle.fill")
                        .font(.app(13, weight: .bold))
                        .foregroundStyle(panelColor)
                        .padding(.horizontal, 12)
                        .frame(height: 26)
                        .background(.white, in: Capsule())
                } else {
                    HStack(spacing: 10) {
                        walletChip(account)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 13, weight: .bold))
                            .opacity(0.7)
                        walletChip(target)
                    }
                    .font(.app(15, weight: .medium))
                }
            }
            .opacity(isTransfer ? 1 : 0)
        }
        .animation(.easeInOut(duration: 0.3), value: typeIndex)
    }

    private var assetModeControl: some View {
        let modes: [(AssetMode?, String)] = [(nil, L("Antar dompet")), (.deposit, L("Setor ke aset")), (.withdraw, L("Tarik dari aset"))]
        return HStack(spacing: 0) {
            ForEach(modes.indices, id: \.self) { i in
                let on = assetMode == modes[i].0
                Button { setAssetMode(modes[i].0) } label: {
                    Text(modes[i].1)
                        .font(.app(13, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(on ? panelColor : .white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 30)
                        .background(on ? Color.white : .clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.black.opacity(0.2), in: Capsule())
        .animation(.easeInOut(duration: 0.24), value: assetMode)
    }

    private var incomeText: String { incomeMessage(done: false) }

    /// "Saldo X jadi Rp…" while typing, "Saldo X sekarang Rp…" once saved.
    private func incomeMessage(done: Bool) -> String {
        guard let account else { return "" }
        let next = account.balance + Double(amount)
        let money = (next < 0 ? "−Rp" : "Rp") + next.formattedAsDigits()
        return done ? L("Saldo %@ sekarang %@", account.name, money) : L("Saldo %@ jadi %@", account.name, money)
    }

    private func walletChip(_ account: Account?) -> some View {
        HStack(spacing: 6) {
            WalletSwatch(account: account, width: 16, height: 11)
            Text(account?.name ?? L("Pilih"))
                .lineLimit(1)
        }
    }

    private var budgetStrip: some View {
        let daily = dailyBudget
        let spent = spentOnDate
        let typed = style.type == .expense ? Double(amount) : 0
        let left = daily - spent - typed
        let before = daily > 0 ? Int((min(1, spent / daily) * 30).rounded()) : 0
        let after = daily > 0 ? Int((min(1, (spent + typed) / daily) * 30).rounded()) : 0
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(L("Sisa budget %@", TransactionDates.dayShort(date)))
                    .font(.app(13))
                    .opacity(0.85)
                Spacer()
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 14))
                        .opacity(left < 0 && daily > 0 ? 1 : 0)
                    Text(daily <= 0 ? "—" : left < 0 ? L("Lewat Rp%@", (-left).formattedAsDigits()) : "Rp" + left.formattedAsDigits())
                        .font(.app(15, weight: .semibold))
                        .contentTransition(.numericText())
                }
                .animation(.easeInOut(duration: 0.2), value: left < 0)
            }
            HStack(spacing: 2) {
                ForEach(0..<30, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(i < before ? Color.white : i < after ? Color.white.opacity(0.5) : Color.black.opacity(0.18))
                        .animation(.easeInOut(duration: 0.22).delay(Double(i) * 0.008), value: after)
                        .animation(.easeInOut(duration: 0.22).delay(Double(i) * 0.008), value: before)
                }
            }
            .frame(height: 6)
            .padding(.top, 8)
            if !isCompact {
                Text(budgetFootnote(daily: daily, spent: spent, typed: typed))
                    .font(.app(12))
                    .opacity(0.75)
                    .padding(.top, 7)
            }
        }
        .monospacedDigit()
    }

    private func budgetFootnote(daily: Double, spent: Double, typed: Double) -> String {
        guard daily > 0 else { return L("Belum ada budget bulan ini") }
        let perDay = "Rp" + daily.formattedAsDigits()
        return typed > 0
            ? L("Sebelumnya Rp%@ · budget %@/hari", max(0, daily - spent).formattedAsDigits(), perDay)
            : L("Budget harian %@", perDay)
    }

    @ViewBuilder
    private var doneOverlay: some View {
        let isDone = done != nil
        VStack(spacing: 8) {
            Circle()
                .fill(.white)
                .frame(width: 64, height: 64)
                .overlay {
                    Image(systemName: "checkmark")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(panelColor)
                }
                .scaleEffect(isDone ? 1 : 0.4)
                .animation(.timingCurve(0.3, 1.5, 0.5, 1, duration: 0.56), value: isDone)
            Text(done?.title ?? "")
                .font(.app(20, weight: .semibold))
                .padding(.top, 6)
            Text(done?.detail ?? "")
                .font(.app(14))
                .opacity(0.85)
            Text(done?.footnote ?? "")
                .font(.app(13))
                .opacity(0.75)
        }
        .monospacedDigit()
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .padding(.top, 14)
        .opacity(isDone ? 1 : 0)
        .animation(.easeInOut(duration: 0.3), value: isDone)
        .allowsHitTesting(false)
    }

    // MARK: - Repeat (Ulangi)

    /// Only new expenses can repeat; a card's installment excludes it.
    private var showsRepeat: Bool { style.type == .expense }

    private static let repeatOptions: [(CardSubscription.Frequency?, String)] = [(nil, "Tidak"), (.monthly, "Tiap bulan"), (.yearly, "Tiap tahun")]

    /// The ↻ icon in the top corner, or a white pill with the next date once it's on.
    @ViewBuilder
    private var repeatControl: some View {
        if showsRepeat {
            let isOn = repeatToSave != nil
            Button {
                hideRepeatTip()
                if planMonths > 0 {
                    flashRepeatBubble(L("Matikan cicilan dulu"))
                } else {
                    showsRepeatMenu = true
                }
            } label: {
                Group {
                    if isOn {
                        Label(TransactionDates.dayMonth.string(from: nextRepeatDate), systemImage: "repeat")
                            .font(.app(14, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(style.color)
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(.white, in: Capsule())
                    } else {
                        Image(systemName: "repeat")
                            .font(.system(size: 17, weight: .bold))
                            .frame(width: 36, height: 36)
                            .background(.white.opacity(0.2), in: Circle())
                    }
                }
                .opacity(planMonths > 0 ? 0.45 : 1)
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityLabel(isOn ? L("Ulangi, berikutnya %@", TransactionDates.dayMonth.string(from: nextRepeatDate)) : L("Ulangi"))
            .overlay(alignment: .topTrailing) { repeatBubbles }
            .onAppear(perform: showRepeatTipOnce)
        }
    }

    /// The dark bubble under the icon: the one-time tooltip, or a short reason.
    @ViewBuilder
    private var repeatBubbles: some View {
        let text = repeatBubble ?? (showsRepeatTip ? L("Jadikan tagihan berulang") : nil)
        if let text, !showsRepeatMenu {
            Text(text)
                .font(.app(14, weight: .semibold))
                .foregroundStyle(.white)
                .fixedSize()
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Color(hex: "111111"), in: RoundedRectangle(cornerRadius: 12))
                .shadow(color: .black.opacity(0.25), radius: 12, y: 8)
                .offset(y: 46)
                .transition(.opacity.combined(with: .offset(y: -4)))
                .allowsHitTesting(false)
                .zIndex(5)
        }
    }

    private func showRepeatTipOnce() {
        guard !seenRepeatTip else { return }
        seenRepeatTip = true
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.easeOut(duration: 0.25)) { showsRepeatTip = true }
            try? await Task.sleep(for: .seconds(5))
            hideRepeatTip()
        }
    }

    private func hideRepeatTip() {
        guard showsRepeatTip else { return }
        withAnimation(.easeOut(duration: 0.2)) { showsRepeatTip = false }
    }

    private func flashRepeatBubble(_ text: String) {
        withAnimation(.easeOut(duration: 0.2)) { repeatBubble = text }
        Task {
            try? await Task.sleep(for: .seconds(2))
            withAnimation(.easeOut(duration: 0.2)) { repeatBubble = nil }
        }
    }

    /// Bottom sheet from the ↻ icon (Pengingat Tagihan 4b): pick Tidak / Tiap bulan / Tiap tahun.
    private var repeatSheet: some View {
        RepeatChoiceSheet(selected: repeatFrequency, amount: Double(amount), accountName: account?.name, date: repeatDate,
                          onSelect: { value in withAnimation(.settle(0.3)) { repeatFrequency = value } },
                          onDone: { showsRepeatMenu = false })
    }

    private static var longDate: DateFormatter {
        let f = DateFormatter()
        f.locale = AppLanguage.locale
        f.dateFormat = "EEEE, d MMM yyyy"
        return f
    }

    // MARK: - Rows

    private var rows: some View {
        VStack(spacing: 0) {
            if isTransfer {
                row(.account, label: L("Dari"), value: account?.name ?? L("Pilih"), wallet: account,
                    sub: account?.isCreditCard == true ? L("Tarik tunai: ada biaya dan bunga") : nil,
                    isLocked: assetMode == .withdraw, isAsset: account?.isInvestment == true, index: 0)
                row(.target, label: L("Ke"), value: target?.name ?? L("Pilih"), wallet: target,
                    isLocked: assetMode == .deposit, isAsset: target?.isInvestment == true, index: 1)
            } else {
                row(.category, label: L("Kategori"), value: category?.name ?? L("Belum dipilih"),
                    categoryMark: category, isPlaceholder: category == nil, index: 0)
                row(.account, label: L("Dompet"), value: account?.name ?? L("Pilih"), wallet: account,
                    sub: isCardExpense && planMonths == 0 ? account.map(billingText) : nil, index: 1)
                if isCardExpense, let account {
                    row(.installment, label: L("Cicilan"), value: installmentMonths == 0 ? L("Tidak") : L("%lld bulan", installmentMonths),
                        icon: "calendar.badge.clock", iconColor: .appTextSecondary,
                        sub: planMonths > 0 ? planText(card: account) : nil, index: 1)
                }
            }
            row(.date, label: L("Tanggal"), value: dateValue, icon: "calendar", iconColor: .appTextSecondary, index: 2)

            HStack(spacing: 12) {
                Text("Catatan")
                    .font(.app(15))
                    .foregroundStyle(Color.appTextSecondary)
                    .frame(width: 76, alignment: .leading)
                TextField("Opsional", text: $note)
                    .font(.app(16, weight: .medium))
                    .foregroundStyle(Color.appText)
                    .submitLabel(.done)
                    .focused($noteFocused)
                    .onSubmit { noteFocused = false }
            }
            .frame(height: rowHeight)
            .padding(.leading, 24)
            .padding(.trailing, 20)
            .rise(isEntered, y: 14, delay: 0.38, fade: 0.4, move: 0.5)
        }
        .opacity(done == nil ? 1 : 0)
        .animation(.easeInOut(duration: 0.3), value: done == nil)
    }

    private func row(_ kind: PickerKind, label: String, value: String, wallet: Account? = nil,
                     icon: String? = nil, iconColor: Color = .appTextSecondary, categoryMark: Category? = nil, sub: String? = nil,
                     isPlaceholder: Bool = false, isLocked: Bool = false, isAsset: Bool = false, index: Int) -> some View {
        Button {
            if done == nil { sheet = kind }
        } label: {
            DetailRow(label: label, value: value, wallet: wallet, categoryMark: categoryMark, icon: icon, iconColor: iconColor, sub: sub,
                      showsChevron: true, isLocked: isLocked, isAsset: isAsset, height: rowHeight, isPlaceholder: isPlaceholder)
                .background(flashed.contains(kind) ? style.color.opacity(0.1) : .clear)
                .animation(.easeInOut(duration: 0.45), value: flashed)
                .offset(x: kind == .category ? categoryShakeX : 0)
                .animation(.easeOut(duration: 0.06), value: categoryShakeX)
        }
        .buttonStyle(.plain)
        .rise(isEntered, y: 14, delay: 0.2 + Double(index) * 0.06, fade: 0.4, move: 0.5)
    }

    private var rowHeight: CGFloat { isCompact ? 46 : 48 }

    private var nextRepeatDate: Date { repeatDate(repeatFrequency ?? .monthly) }

    /// The bill after this one: a period on from the transaction, and never a day that is already
    /// past, so saving doesn't post extra transactions by itself.
    private func repeatDate(_ frequency: CardSubscription.Frequency) -> Date {
        let component: Calendar.Component = frequency == .yearly ? .year : .month
        let today = calendar.startOfDay(for: Date())
        var next = calendar.startOfDay(for: date)
        repeat {
            next = calendar.date(byAdding: component, value: 1, to: next) ?? today.addingTimeInterval(86_400)
        } while next <= today
        return next
    }

    private func billingText(card: Account) -> String {
        // A card declines what its limit can't hold; Saku still records it, but says so.
        if let available = card.availableCredit, amount > 0, Double(amount) > max(available, 0) {
            return L("Melebihi sisa limit %@", max(available, 0).formattedAsCurrency())
        }
        let billing = CreditStatement.billing(forPurchaseOn: date, card: card)
        return L("Tagihan %@ · bayar %@", TransactionDates.dayMonth.string(from: billing.statement), TransactionDates.dayMonth.string(from: billing.due))
    }

    private func planText(card: Account) -> String {
        let monthly = Double(amount) / Double(max(1, planMonths))
        let billing = CreditStatement.billing(forPurchaseOn: date, card: card)
        return L("Rp%@/bulan · mulai tagihan %@", monthly.formattedAsDigits(), TransactionDates.dayMonth.string(from: billing.statement))
    }

    private var dateValue: String {
        let name = TransactionDates.dayName(date)
        return calendar.isDateInToday(date) || calendar.isDateInYesterday(date)
            ? name + " · " + TransactionDates.dayMonth.string(from: date)
            : name
    }

    // MARK: - Numpad

    private func press(_ key: String) {
        guard done == nil, let next = NumberPad.apply(key, to: amount) else { return }
        withAnimation(.snappy(duration: 0.2)) { amount = next }
        isBumped = true
        Task {
            try? await Task.sleep(for: .milliseconds(90))
            isBumped = false
        }
    }

    // MARK: - Type and pickers

    private func setType(_ index: Int) {
        guard done == nil, index != typeIndex, allowedTypes.contains(index) else { return }
        withAnimation(.settle(0.46)) { typeIndex = index }
        if !isTransfer {
            assetMode = nil
            category = nil
            // Leaving a transfer that started from an investment wallet: spending can't sit there.
            if account?.isInvestment == true { account = sourceAccounts.first }
        } else if target == nil || target?.id == account?.id {
            target = targetAccounts.first { $0.id != account?.id }
        }
        flash([.category, .account, .target, .date])
    }

    private func flash(_ kinds: Set<PickerKind>) {
        flashed = kinds
        Task {
            try? await Task.sleep(for: .milliseconds(650))
            flashed = []
        }
    }

    /// Applies a pick, then closes the sheet and flashes the row it changed.
    private func pick(_ kind: PickerKind, _ apply: () -> Void) {
        apply()
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            sheet = nil
            flash(kind == .category || kind == .date ? [kind] : isTransfer ? [.account, .target] : [kind])
        }
    }

    @ViewBuilder
    private func pickerSheet(_ kind: PickerKind) -> some View {
        switch kind {
        case .category:
            CategoryPickerSheet(title: sheetTitle(kind), categories: typeCategories, selectedId: category?.id,
                                frequentIds: frequentCategoryIds, onDone: { sheet = nil }) { cat in
                pick(.category) { category = cat }
            }
        case .account, .target:
            walletSheet(kind)
        case .installment:
            InstallmentChoiceSheet(selected: installmentMonths,
                                   onSelect: { months in withAnimation(.settle(0.3)) { installmentMonths = months } },
                                   onDone: { sheet = nil })
        default:
            optionSheet(kind)
        }
    }

    /// The wallet sheet. With an investment wallet around it explains the locks: where a deposit starts, where a
    /// withdrawal ends, and why expenses and income can't use an asset.
    private func walletSheet(_ kind: PickerKind) -> some View {
        var list = kind == .target ? targetAccounts : sourceAccounts
        var disabled: [String: String] = [:]
        var kasNote: String?
        var investmentNote: String?
        var footer: WalletPickerSheet.Footer?
        if isTransfer && hasInvestments {
            switch (kind, assetMode) {
            case (.account, .deposit): kasNote = L("Setor ke aset: sumber selalu dompet kas.")
            case (.account, .withdraw): investmentNote = L("Tarik dari aset: sumber dikunci ke dompet Investasi.")
            case (.account, nil): list = activeAccounts; investmentNote = L("Dompet Investasi hanya bisa jadi sumber untuk Tarik dari aset.")
            case (_, .deposit): investmentNote = L("Setor ke aset: tujuan dikunci ke dompet Investasi.")
            case (_, .withdraw):
                list = cashWallets + investmentWallets
                investmentWallets.forEach { disabled[$0.id] = L("Tidak bisa antar Investasi") }
            default:
                list = cashWallets + investmentWallets
                if let account { disabled[account.id] = L("Dompet sumber") }
                investmentNote = L("Memilih dompet Investasi mengubah transfer ini jadi Setor ke aset.")
            }
        } else if !isTransfer && hasInvestments {
            let kindText = style.type == .income ? L("pemasukan") : L("pengeluaran")
            footer = .init(text: L("Dompet Investasi tidak muncul di sini karena tidak bisa dipakai untuk %@.", kindText),
                           actionTitle: L("Pakai uang aset? Catat Tarik dari aset")) {
                sheet = nil
                if let i = Self.types.firstIndex(where: { $0.type == .transfer }) { setType(i) }
                setAssetMode(.withdraw)
            }
        }
        return WalletPickerSheet(title: sheetTitle(kind), accounts: list,
                                 selectedId: kind == .target ? target?.id : account?.id,
                                 mainId: activeAccounts.first(where: \.isDefault)?.id,
                                 recentIds: recentWalletIds(among: list), onDone: { sheet = nil },
                                 onPick: { acc in pick(kind) { choose(acc, for: kind) } },
                                 disabled: disabled, kasNote: kasNote, investmentNote: investmentNote, footer: footer)
    }

    /// The last three wallets used, newest first.
    private func recentWalletIds(among list: [Account]) -> [String] {
        let allowed = Set(list.map(\.id))
        var seen: [String] = []
        for txn in history.newestFirst() {
            for id in [txn.accountId] + [txn.counterpartyAccountId].compactMap({ $0 }) where allowed.contains(id) && !seen.contains(id) {
                seen.append(id)
            }
            if seen.count >= 3 { break }
        }
        return seen
    }

    /// The categories used most for this kind of transaction, most used first.
    private var frequentCategoryIds: [String] {
        let allowed = Set(typeCategories.map(\.id))
        let counts = history.filter { $0.type == style.type }
            .compactMap(\.categoryId).filter(allowed.contains)
            .reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        return counts.sorted { $0.value > $1.value }.prefix(3).map(\.key)
    }

    @ViewBuilder
    private func optionSheet(_ kind: PickerKind) -> some View {
        PickerSheet(title: sheetTitle(kind), actionTitle: nil, onDone: { sheet = nil }) {
            switch kind {
            case .category, .account, .target, .installment:
                EmptyView()
            case .date:
                DayPicker(selected: date, color: style.color) { day in
                    pick(.date) { date = keepingTime(of: date, on: day) }
                }
            }
        }
    }

    private func sheetTitle(_ kind: PickerKind) -> String {
        switch kind {
        case .category: L("Kategori")
        case .account: isTransfer ? L("Dari dompet") : L("Dompet")
        case .target: L("Ke dompet")
        case .date: L("Tanggal")
        case .installment: L("Cicilan 0%")
        }
    }

    /// Picking the other side of a transfer swaps the two wallets; picking an investment wallet turns it into
    /// a deposit or withdrawal.
    private func choose(_ acc: Account, for kind: PickerKind) {
        if kind == .target {
            if acc.isInvestment {
                assetMode = .deposit
                if account?.isInvestment != false { account = cashWallets.first }
                target = acc
            } else {
                if acc.id == account?.id { account = target }
                target = acc
            }
        } else if acc.isInvestment, isTransfer {
            assetMode = .withdraw
            account = acc
            if target?.isInvestment != false { target = cashWallets.first }
        } else {
            if isTransfer, acc.id == target?.id {
                target = account.flatMap { WalletRules.canTransfer(from: acc, to: $0) ? $0 : nil }
                    ?? WalletRules.transferTargets(from: acc, in: activeAccounts).first
            }
            account = acc
        }
    }

    /// The three-way switch under the amount: between wallets, deposit to an asset, withdraw from an asset.
    private func setAssetMode(_ mode: AssetMode?) {
        guard done == nil, mode != assetMode else { return }
        withAnimation(.settle(0.4)) {
            assetMode = mode
            switch mode {
            case nil:
                if account?.isInvestment != false { account = cashWallets.first ?? activeAccounts.first { !$0.isInvestment } }
                target = cashWallets.first { $0.id != account?.id }
            case .deposit:
                if account?.isInvestment != false { account = cashWallets.first }
                target = investmentWallets.first
            case .withdraw:
                account = investmentWallets.first
                target = cashWallets.first
            }
        }
    }

    /// Moves `date` to `day` but keeps its time, so edits don't reset a recorded time to midnight.
    private func keepingTime(of date: Date, on day: Date) -> Date {
        let time = calendar.dateComponents([.hour, .minute, .second], from: date)
        return calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: time.second ?? 0, of: day) ?? day
    }

    // MARK: - Save

    private func save() {
        guard done == nil, !isSaving else { return }
        guard amount > 0 else {
            shake($shakeX)
            return
        }
        guard let account else { return }
        guard isTransfer || category != nil else {
            shake($categoryShakeX)
            return
        }
        if isTransfer, target == nil || target?.id == account.id {
            errorMessage = L("Pilih dompet tujuan yang berbeda.")
            return
        }
        if let assetError {
            errorMessage = assetError
            shake($shakeX)
            return
        }
        // an early salary: the user says whether the new period starts on its date before anything is saved
        if !isTransfer, startsPeriod == nil, EarlySalary.applies(type: style.type, category: category, date: date) {
            showsPeriodChoice = true
            return
        }
        let value = Double(amount)
        let noteText = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let description = noteText.isEmpty ? nil : noteText
        let summary = doneSummary(amount: value, account: account)
        isSaving = true
        Task {
            do {
                if isTransfer, let target {
                    _ = try await SupabaseRepository.shared.createTransfer(
                        primaryAccountId: account.id, counterpartyAccountId: target.id,
                        amount: value, description: description, note: nil, date: date
                    )
                } else {
                    let created = try await SupabaseRepository.shared.createTransaction(
                        accountId: account.id, categoryId: category?.id,
                        amount: value, type: style.type, description: description, note: nil,
                        date: date, userId: userId, isCreditAccount: account.isCreditCard, startsPeriod: startsPeriod == true
                    )
                    if planMonths > 0 {
                        do {
                            try await SupabaseRepository.shared.createInstallment(
                                accountId: account.id, transactionId: created.id, months: planMonths
                            )
                        } catch {
                            isSaving = false
                            onSave()
                            NotificationCenter.default.post(name: .dataDidChange, object: nil)
                            closesAfterAlert = true
                            errorMessage = L("Pengeluaran tersimpan, tapi cicilan gagal dibuat. %@", error.localizedDescription)
                            return
                        }
                    }
                    if let frequency = repeatToSave {
                        do {
                            await NotificationManager.shared.requestPermissionIfNeeded()
                            let bill = try await SupabaseRepository.shared.createSubscription(
                                accountId: account.id, name: description ?? category?.name ?? "Tagihan", amount: value,
                                frequency: frequency, nextBillingDate: Self.dayString(nextRepeatDate),
                                categoryId: category?.id, note: nil, sourceTransactionId: created.id
                            )
                            await NotificationManager.shared.schedule(for: bill)
                        } catch {
                            isSaving = false
                            onSave()
                            NotificationCenter.default.post(name: .dataDidChange, object: nil)
                            closesAfterAlert = true
                            errorMessage = L("Pengeluaran tersimpan, tapi tagihan berulangnya gagal dibuat. %@", error.localizedDescription)
                            return
                        }
                    }
                }
                isSaving = false
                done = summary
                onSave()
                NotificationCenter.default.post(name: .dataDidChange, object: nil)
                try? await Task.sleep(for: .seconds(1.5))
                dismiss()
            } catch is CancellationError {
                isSaving = false
            } catch {
                isSaving = false
                // K44: a new record refused because access is gone or the Workspace turned read-only is kept as a draft
                if WorkspaceStore.isRejection(error) {
                    // the draft first: reloading the Workspace list rebuilds the whole app and closes this screen
                    saveAsDraft(amount: value, description: description)
                    _ = await WorkspaceStore.shared.handleRejection(error, quiet: true)
                    return
                }
                errorMessage = error.localizedDescription
            }
        }
    }

    /// K44: nothing is typed twice. The draft has no wallet or category (they belonged to the Workspace we lost) and lands in the default Workspace.
    private func saveAsDraft(amount: Double, description: String?) {
        var draft = Draft()
        draft.kind = isTransfer ? .transfer : (style.type == .income ? .income : .expense)
        draft.amount = amount
        draft.title = description ?? category?.name ?? ""
        draft.date = date
        DraftStore.shared.add([draft])
        NotificationCenter.default.post(name: .dataDidChange, object: nil)
        WorkspaceStore.shared.tell(.draftSaved)
        dismiss()
    }

    private static func dayString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }

    /// "Total aset jadi Rp… · bukan pengeluaran" for a deposit, "Saldo kas jadi Rp… · bukan pemasukan" for a withdrawal.
    private func transferFootnote(from account: Account, value: Double) -> String {
        let now = WealthSummary(accounts: accounts)
        switch assetMode {
        case .deposit?: return L("Total aset jadi Rp%@ · bukan pengeluaran", (now.assets + value).formattedAsDigits())
        case .withdraw?: return L("Saldo kas jadi Rp%@ · bukan pemasukan", (now.cash + value).formattedAsDigits())
        case nil: return "\(account.name) → \(target?.name ?? "")"
        }
    }

    private func doneSummary(amount value: Double, account: Account) -> DoneSummary {
        let money = style.sign + "Rp" + value.formattedAsDigits()
        let day = TransactionDates.dayName(date)
        let detail = isTransfer
            ? money + " · " + day
            : money + " · " + (category?.name ?? L("Tanpa kategori")) + " · " + day
        let footnote: String
        switch style.type {
        case .expense:
            let left = dailyBudget - spentOnDate - value
            footnote = dailyBudget <= 0 ? ""
                : (left < 0 ? L("Lewat budget %@: Rp%@", TransactionDates.dayShort(date), abs(left).formattedAsDigits()) : L("Sisa budget %@: Rp%@", TransactionDates.dayShort(date), abs(left).formattedAsDigits()))
        case .income:
            footnote = incomeMessage(done: true)
        default:
            footnote = transferFootnote(from: account, value: value)
        }
        let title: String
        switch assetMode {
        case .deposit?: title = L("Setor ke aset tersimpan")
        case .withdraw?: title = L("Tarik dari aset tersimpan")
        case nil: title = L("%@ tersimpan", style.label)
        }
        return DoneSummary(title: title, detail: detail, footnote: footnote)
    }

    private func shake(_ offset: Binding<CGFloat>) {
        Task {
            for x in [-10, 9, -6, 4, 0] as [CGFloat] {
                offset.wrappedValue = x
                try? await Task.sleep(for: .milliseconds(60))
            }
        }
    }
}

/// One form row: grey label, optional wallet swatch or icon, value, optional chevron.
struct DetailRow: View {
    let label: String
    let value: String
    var wallet: Account?
    /// A category shows as its colour chip with the icon inside.
    var categoryMark: Category?
    var icon: String?
    var iconColor: Color = .appTextSecondary
    /// A small grey line under the value.
    var sub: String?
    var showsChevron = false
    /// A lock in place of the chevron, and a small "Aset" tag after the value (investment wallets).
    var isLocked = false
    var isAsset = false
    var height: CGFloat = 52
    /// Nothing chosen yet: the value reads grey.
    var isPlaceholder = false
    var placeholderColor: Color = .appTextTertiary
    /// The hairline under the row; the detail page leaves it out.
    var showsSeparator = true

    var body: some View {
        HStack(spacing: 12) {
            Text(label)
                .font(.app(15))
                .foregroundStyle(Color.appTextSecondary)
                .frame(width: 76, alignment: .leading)
            HStack(spacing: 8) {
                if let wallet {
                    WalletSwatch(account: wallet, width: 24, height: 17)
                }
                if let categoryMark {
                    CategorySwatch(category: categoryMark, style: .chip)
                }
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 17))
                        .foregroundStyle(iconColor)
                }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 8) {
                        Text(value)
                            .font(.app(16, weight: .medium))
                            .foregroundStyle(isPlaceholder ? placeholderColor : Color.appText)
                            .lineLimit(1)
                        if isAsset {
                            Label(L("Aset"), systemImage: "chart.line.uptrend.xyaxis")
                                .font(.app(11, weight: .bold))
                                .foregroundStyle(Color.appInvestment)
                                .padding(.horizontal, 7)
                                .frame(height: 20)
                                .background(Color.appInvestmentTint, in: Capsule())
                                .fixedSize()
                        }
                    }
                    if let sub {
                        Text(sub)
                            .font(.app(12))
                            .foregroundStyle(Color.appTextSecondary)
                            .monospacedDigit()
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: isLocked ? "lock" : "chevron.right")
                .font(.system(size: isLocked ? 14 : 13, weight: .semibold))
                .foregroundStyle(Color(light: 0xC7C7CC, dark: 0x505050))
                .opacity(showsChevron ? 1 : 0)
                .animation(.easeInOut(duration: 0.25), value: showsChevron)
        }
        .frame(height: height)
        .padding(.leading, 24)
        .padding(.trailing, 20)
        .overlay(alignment: .bottom) {
            if showsSeparator { Rectangle().fill(Color.appSeparator).frame(height: 1) }
        }
        .contentShape(Rectangle())
    }
}

/// Adding a transaction before any wallet exists: say why, and offer the one thing that fixes it.
struct EmptyWalletView: View {
    let onClose: () -> Void
    let onAdd: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: onClose) {
                    Text(L("Batal")).font(.app(16)).foregroundStyle(Color.appTextSecondary).frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                Spacer()
            }
            .padding(.horizontal, 24).padding(.top, 12)
            Spacer()
            EmptyMessage(icon: "wallet.bifold", title: L("Belum ada dompet"),
                         message: L("Tambah dompet dulu, lalu catat transaksimu."))
                .padding(.horizontal, 24)
            EmptyStateButton(title: L("Tambah dompet"), action: onAdd).padding(.top, 24)
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
