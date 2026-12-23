import SwiftUI

/// Manual entry: `TransactionForm` over a numpad with Simpan. The pocket and the sentence show what the typed amount
/// leaves of the budget or the wallet.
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

    @State private var type: Transaction.TransactionType = .expense
    @State private var amount = 0
    @State private var shakeX: CGFloat = 0
    @State private var categoryShakeX: CGFloat = 0
    @State private var category: Category?
    /// Simpan was tapped without a category.
    @State private var asksForCategory = false
    @State private var showsPeriodChoice = false
    @State private var startsPeriod: Bool?
    @State private var account: Account?
    @State private var target: Account?
    /// Starts at the current instant, not midnight, so the hour of the entry is recorded and
    /// can be shown in the transaction lists (SAKU-770). Editing keeps the stored date.
    @State private var date = Date()
    @State private var note = ""
    @FocusState private var noteFocused: Bool
    @State private var sheet: TransactionField?
    @State private var isSaving = false
    /// The outlook at the moment it was saved: the wallets refresh behind the page and would count it twice.
    @State private var savedOutlook: TransactionOutlook?
    @State private var errorMessage: String?
    /// nil until loaded.
    @State private var budgets: [Budget]?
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
    @State private var showsInstallmentMenu = false
    private var isTransfer: Bool { type == .transfer }
    private var activeAccounts: [Account] {
        accounts.filter(\.isActive).sorted { $0.isDefault && !$1.isDefault }
    }
    private var hasInvestments: Bool { activeAccounts.contains(where: \.isInvestment) }
    private var cashWallets: [Account] { activeAccounts.filter { !$0.isInvestment && !$0.isCreditCard } }
    private var investmentWallets: [Account] { activeAccounts.filter(\.isInvestment) }
    /// Follows the wallets: an investment wallet on either side makes the transfer a deposit or a withdrawal.
    private var assetMode: AssetMode? {
        guard isTransfer else { return nil }
        return account?.isInvestment == true ? .withdraw : target?.isInvestment == true ? .deposit : nil
    }
    private var targetAccounts: [Account] { WalletRules.transferTargets(from: account, in: activeAccounts) }
    private var outlook: TransactionOutlook {
        savedOutlook ?? TransactionOutlook(type: type, amount: Double(amount), date: date, account: account, target: isTransfer ? target : nil,
                                           categoryId: category?.id, budgets: budgets, transactions: history, asksForCategory: asksForCategory)
    }
    private var isCardExpense: Bool { type == .expense && account?.isCreditCard == true }
    /// The plan that will actually be saved: only new card expenses can be split.
    private var planMonths: Int { isCardExpense ? installmentMonths : 0 }
    /// New expenses can become a recurring bill, unless they're already split into installments.
    private var canRepeat: Bool { type == .expense && planMonths == 0 }
    private var repeatToSave: CardSubscription.Frequency? { canRepeat ? repeatFrequency : nil }
    private var categoryKind: CategoryType { type == .income ? .income : .expense }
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
        .fillsBehindKeyboard()
        .onAppear(perform: setUp)
        .task { await loadBudgetData() }
        .task { await loadPreferences() }
        .alert("Gagal menyimpan", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) { if closesAfterAlert { dismiss() } }
        } message: { Text(errorMessage ?? "") }
    }

    private var form: some View {
        VStack(spacing: 0) {
            TransactionForm(isClosing: true, types: locksType ? [] : [.expense, .income, .transfer], title: L("Transfer"),
                            outlook: outlook, amount: amount, isTyping: !noteFocused, category: category, frequent: typeCategories.mostUsed(for: type, in: history),
                            dateText: TransactionDates.dayName(date, weekday: false), note: $note, noteFocused: $noteFocused,
                            doneText: repeatToSave.map { Text.filling(L("Dicatat lagi %1$@."), (RepeatChoiceSheet.shortDate(RepeatChoiceSheet.nextDate(from: date, $0), $0), true)) },
                            amountShake: shakeX, categoryShake: categoryShakeX,
                            onLeave: { dismiss() }, onType: setType, onAmount: { noteFocused = false },
                            onCategory: { category = $0 }, onSwap: { (account, target) = (target, account) }, onOpen: { noteFocused = false; sheet = $0 }) { EmptyView() }
            // The system keyboard replaces the number pad while typing a note.
            if !noteFocused {
                VStack(spacing: isCompact ? 2 : 8) {
                    if type == .expense { planButtons.padding(.horizontal, 24) }
                    AmountPad(color: .appPrimary, isEnabled: amount > 0 && (isTransfer || category != nil) && outlook.assetMost == nil, isSaving: isSaving,
                              onPress: press, onSave: save, keyHeight: isCompact ? 46 : 52)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 4)
                }
                .disabled(isSaving || isDone)
                .opacity(isDone ? 0 : 1)
                .animation(.easeOut(duration: 0.25), value: isDone)
            }
        }
        .onGeometryChange(for: Bool.self, of: { $0.size.height < 720 }) { isCompact = $0 }
        .onChange(of: date) { _, _ in startsPeriod = nil }
        .onChange(of: category?.id) { _, _ in startsPeriod = nil; asksForCategory = false }
        .sheet(isPresented: $showsPeriodChoice) {
            EarlySalarySheet(date: date) { startsPeriod = $0; save() }
        }
        .sheet(isPresented: $showsRepeatMenu) {
            RepeatChoiceSheet(selected: repeatFrequency, amount: Double(amount), accountName: account?.name,
                              date: { RepeatChoiceSheet.nextDate(from: date, $0) },
                              onSelect: { value in withAnimation(.settle(0.3)) { repeatFrequency = value } },
                              onDone: { showsRepeatMenu = false })
        }
        .sheet(isPresented: $showsInstallmentMenu) {
            InstallmentChoiceSheet(selected: installmentMonths,
                                   onSelect: { months in withAnimation(.settle(0.3)) { installmentMonths = months } },
                                   onDone: { showsInstallmentMenu = false })
        }
        .sheet(item: $sheet) { pickerSheet($0) }
        .toastHost()
    }

    private var isDone: Bool { savedOutlook != nil }

    private var planButtons: some View {
        TransactionPlanButtons(frequency: repeatToSave, months: planMonths, installmentText: isCardExpense ? installmentText : nil, date: date,
                               onRepeat: { showsRepeatMenu = true }, onInstallment: { showsInstallmentMenu = true })
    }

    private var installmentText: String {
        guard planMonths > 0 else { return L("Cicil") }
        guard amount > 0 else { return L("Cicil %lld bulan", planMonths) }
        return L("Cicil %1$lld × %2$@", planMonths, (Double(amount) / Double(planMonths)).abbreviatedRupiah())
    }

    // MARK: - Setup and data

    private func setUp() {
        guard account == nil else { return }
        history = TransactionStore.shared.transactions
        if let mode = initialAssetMode, let wallet = initialAccount, wallet.isInvestment {
            type = .transfer
            account = mode == .withdraw ? wallet : cashWallets.first ?? activeAccounts.first { !$0.isInvestment }
            target = mode == .withdraw ? cashWallets.first : wallet
        } else {
            type = initialType
            account = initialAccount.flatMap { $0.isInvestment ? nil : $0 } ?? WalletRules.spendingSources(activeAccounts).first ?? activeAccounts.first
            target = targetAccounts.first { $0.id != account?.id && !$0.isInvestment } ?? targetAccounts.first
        }
    }

    private func loadPreferences() async {
        guard let loaded = try? await SupabaseRepository.shared.fetchCategoryPreferences() else { return }
        preferences = loaded
    }

    private func loadBudgetData() async {
        async let fetched = SupabaseRepository.shared.fetchBudgets(userId: userId)
        async let transactions = TransactionStore.shared.fetchAll(userId: userId)
        if let all = try? await transactions { history = all }
        budgets = try? await fetched
    }

    private var calendar: Calendar { .current }

    // MARK: - Numpad

    private func press(_ key: String) {
        guard !isDone, let next = NumberPad.apply(key, to: amount) else { return }
        withAnimation(.snappy(duration: 0.2)) { amount = next }
    }

    // MARK: - Type and pickers

    private func setType(_ new: Transaction.TransactionType) {
        guard !isDone, new != type, !locksType else { return }
        withAnimation(.settle(0.3)) { type = new }
        if !isTransfer {
            category = nil
            // Leaving a transfer that started from an investment wallet: spending can't sit there.
            if account?.isInvestment == true { account = WalletRules.spendingSources(activeAccounts).first }
        } else if target == nil || target?.id == account?.id || target?.isInvestment == true {
            target = targetAccounts.first { !$0.isInvestment } ?? targetAccounts.first
        }
    }

    /// Applies a pick, then closes the sheet.
    private func pick(_ apply: () -> Void) {
        withAnimation(.settle(0.3)) { apply() }
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            sheet = nil
        }
    }

    @ViewBuilder
    private func pickerSheet(_ kind: TransactionField) -> some View {
        switch kind {
        case .category:
            CategoryPickerSheet(title: sheetTitle(kind), categories: typeCategories, selectedId: category?.id,
                                frequentIds: typeCategories.mostUsedIds(for: type, in: history), onDone: { sheet = nil }) { cat in
                pick { category = cat }
            }
        case .account, .target:
            walletSheet(kind)
        default:
            optionSheet(kind)
        }
    }

    /// The wallet sheet. With an investment wallet around it explains the locks: where a deposit starts, where a
    /// withdrawal ends, and why expenses and income can't use an asset.
    private func walletSheet(_ kind: TransactionField) -> some View {
        // a card or an asset can only be picked where `WalletRules` lets it stand
        var list = isTransfer ? activeAccounts : WalletRules.spendingSources(activeAccounts)
        if kind == .target { list = targetAccounts }
        var disabled: [String: String] = [:]
        var kasNote: String?
        var investmentNote: String?
        var footer: WalletPickerSheet.Footer?
        if isTransfer && hasInvestments {
            switch (kind, assetMode) {
            case (.account, .deposit): list = cashWallets; kasNote = L("Setor ke aset: sumber selalu dompet kas.")
            case (.account, _): investmentNote = L("Dompet Investasi hanya bisa jadi sumber untuk Tarik dari aset.")
            case (_, .withdraw):
                list = cashWallets + investmentWallets
                investmentWallets.forEach { disabled[$0.id] = L("Tidak bisa antar Investasi") }
            default:
                list = cashWallets + investmentWallets
                if let account { disabled[account.id] = L("Dompet sumber") }
                investmentNote = L("Memilih dompet Investasi mengubah transfer ini jadi Setor ke aset.")
            }
        } else if !isTransfer && hasInvestments {
            let kindText = type == .income ? L("pemasukan") : L("pengeluaran")
            footer = .init(text: L("Dompet Investasi tidak muncul di sini karena tidak bisa dipakai untuk %@.", kindText),
                           actionTitle: L("Pakai uang aset? Catat Tarik dari aset")) {
                sheet = nil
                setType(.transfer)
                account = investmentWallets.first
                target = cashWallets.first
            }
        }
        return WalletPickerSheet(title: sheetTitle(kind), accounts: list,
                                 selectedId: kind == .target ? target?.id : account?.id,
                                 mainId: activeAccounts.first(where: \.isDefault)?.id,
                                 recentIds: recentWalletIds(among: list), onDone: { sheet = nil },
                                 onPick: { acc in pick { choose(acc, for: kind) } },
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

    @ViewBuilder
    private func optionSheet(_ kind: TransactionField) -> some View {
        PickerSheet(title: sheetTitle(kind), actionTitle: nil, onDone: { sheet = nil }) {
            switch kind {
            case .category, .account, .target:
                EmptyView()
            case .date:
                DayPicker(selected: date, color: .appPrimary) { day in
                    pick { date = keepingTime(of: date, on: day) }
                }
            }
        }
    }

    private func sheetTitle(_ kind: TransactionField) -> String {
        switch kind {
        case .category: L("Kategori")
        case .account: isTransfer ? L("Dari dompet") : L("Dompet")
        case .target: L("Ke dompet")
        case .date: L("Tanggal")
        }
    }

    /// Picking the other side of a transfer swaps the two wallets; an investment wallet only trades with a cash wallet.
    private func choose(_ acc: Account, for kind: TransactionField) {
        if kind == .target {
            if acc.isInvestment {
                if account == nil || account?.isInvestment == true || account?.isCreditCard == true { account = cashWallets.first }
            } else if acc.id == account?.id {
                account = target
            }
            target = acc
        } else if acc.isInvestment, isTransfer {
            account = acc
            if target?.isInvestment != false { target = cashWallets.first }
        } else {
            if isTransfer, acc.id == target?.id {
                target = account.flatMap { WalletRules.canTransfer(from: acc, to: $0) ? $0 : nil }
                    ?? WalletRules.transferTargets(from: acc, in: activeAccounts).first
            }
            account = acc
            if !acc.isCreditCard { installmentMonths = 0 }
        }
    }

    /// Moves `date` to `day` but keeps its time, so edits don't reset a recorded time to midnight.
    private func keepingTime(of date: Date, on day: Date) -> Date {
        let time = calendar.dateComponents([.hour, .minute, .second], from: date)
        return calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: time.second ?? 0, of: day) ?? day
    }

    // MARK: - Save

    private func save() {
        guard !isDone, !isSaving else { return }
        guard amount > 0 else {
            shake($shakeX)
            return
        }
        guard let account else { return }
        guard isTransfer || category != nil else {
            asksForCategory = true
            shake($categoryShakeX)
            return
        }
        if isTransfer, target == nil || target?.id == account.id {
            errorMessage = L("Pilih dompet tujuan yang berbeda.")
            return
        }
        // the sentence already says how much fits
        guard outlook.assetMost == nil else {
            shake($shakeX)
            return
        }
        // an early salary: the user says whether the new period starts on its date before anything is saved
        if !isTransfer, startsPeriod == nil, EarlySalary.applies(type: type, category: category, date: date) {
            showsPeriodChoice = true
            return
        }
        let value = Double(amount)
        let noteText = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let description = noteText.isEmpty ? nil : noteText
        var summary = outlook
        summary.isDone = true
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
                        amount: value, type: type, description: description, note: nil,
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
                                frequency: frequency, nextBillingDate: Self.dayString(RepeatChoiceSheet.nextDate(from: date, frequency)),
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
                savedOutlook = summary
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
        draft.kind = isTransfer ? .transfer : (type == .income ? .income : .expense)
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
