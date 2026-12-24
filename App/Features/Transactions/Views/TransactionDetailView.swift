import SwiftUI

/// Transaction detail on the same `TransactionForm` as the add page, without the keypad until the amount is tapped.
/// Delete can be undone for a few seconds.
///
/// Everything edits in place: changes wait in the draft fields until Simpan.
struct TransactionDetailView: View {
    @EnvironmentObject private var authViewModel: AuthViewModel
    @ObservedObject private var workspace = WorkspaceStore.shared
    @Environment(\.dismiss) private var dismiss

    let categories: [Category]
    var isEditable = true
    /// The budget period this was opened from, which makes it a sheet: short to look, full to change. nil is the normal page.
    let course: BudgetCourse?
    let onUpdate: ((Transaction) -> Void)?

    @State private var txn: Transaction
    @State private var accounts: [Account]
    /// nil until loaded.
    @State private var budgets: [Budget]?
    @State private var allTransactions = TransactionStore.shared.transactions
    /// The 0% plan this card purchase is split into, if any.
    @State private var installment: CardInstallment?
    /// The recurring bill made from this transaction (Enhancement "Cicilan dan berulang setelah transaksi"), if any.
    @State private var subscription: CardSubscription?
    @State private var planKind: TransactionPlanSheet.Kind?
    @State private var payoffItem: RunningInstallment?

    // Draft: what the rows show; `txn` stays the saved version until Simpan.
    @State private var amount = 0
    @State private var categoryId: String?
    @State private var accountId: String?
    @State private var targetId: String?
    @State private var date = Date()
    @State private var note = ""
    @State private var isEditingAmount = false
    /// The type being edited (expense or income can switch), and the installment / recurring bill waiting for Simpan.
    @State private var draftType: Transaction.TransactionType
    @State private var draftRepeat: CardSubscription.Frequency?
    @State private var draftMonths = 0
    @State private var showsRepeatSheet = false
    @State private var showsInstallmentSheet = false
    /// Simpan was tapped without a category.
    @State private var asksForCategory = false
    @State private var sheet: TransactionField?
    @State private var preferences: [CategoryPreference] = []
    @State private var isSaving = false
    @State private var isConfirmingDiscard = false
    @State private var errorMessage: String?
    @State private var shakeX: CGFloat = 0
    @State private var categoryShakeX: CGFloat = 0
    @FocusState private var noteFocused: Bool
    // Sheet only
    @State private var isShort: Bool
    /// Just saved into another budget or period: the pocket keeps showing that one while the sheet closes.
    @State private var hasMoved = false
    /// It has been full once, so the short height waits until the form has folded back.
    @State private var hasBeenFull = false
    @State private var formHeight: CGFloat = 0
    @State private var bottomHeight: CGFloat = 0
    /// As tall as the short content; measured only while the sheet is short.
    @State private var shortHeight: CGFloat = 0

    init(transaction: Transaction, categories: [Category], accounts: [Account], isEditable: Bool = true, course: BudgetCourse? = nil, onUpdate: ((Transaction) -> Void)? = nil) {
        self.categories = categories
        self.isEditable = isEditable
        self.course = course
        _isShort = State(initialValue: course != nil)
        self.onUpdate = onUpdate
        _txn = State(initialValue: transaction)
        _accounts = State(initialValue: accounts)
        _draftType = State(initialValue: transaction.type)
        _amount = State(initialValue: Int(transaction.amount))
        _categoryId = State(initialValue: transaction.categoryId)
        _accountId = State(initialValue: transaction.accountId)
        _targetId = State(initialValue: transaction.counterpartyAccountId)
        _date = State(initialValue: transaction.date)
        _note = State(initialValue: transaction.description ?? "")
    }

    private struct PlanSheetID: Identifiable {
        let kind: TransactionPlanSheet.Kind
        var id: Int { kind == .installment ? 0 : 1 }
    }

    private var category: Category? { categories.first { $0.id == categoryId } }
    private var account: Account? { accounts.first { $0.id == accountId } }
    private var counterparty: Account? { accounts.first { $0.id == targetId } }
    /// The wallet the saved transaction sits on: installments and bills belong to it, not to a draft pick.
    private var savedAccount: Account? { accounts.first { $0.id == txn.accountId } }
    private var isTransfer: Bool { draftType == .transfer }
    private var isAdjustment: Bool { draftType == .adjustment }
    private var outlook: TransactionOutlook {
        TransactionOutlook(type: draftType, amount: Double(amount), date: date, account: account, target: isTransfer ? counterparty : nil,
                           categoryId: categoryId, budgets: budgets, transactions: allTransactions, saved: txn, asksForCategory: asksForCategory)
    }

    private var signedAdjustment: Double { txn.delta ?? txn.amount }
    private var shownAmount: Int { isAdjustment ? Int(abs(signedAdjustment)) : amount }
    private var sign: String { isAdjustment ? (signedAdjustment < 0 ? "−" : "+") : "" }
    private var frequent: [Category] { typeCategories.mostUsed(for: draftType, in: allTransactions) }

    /// Only expense and income can turn into each other; any other type is named instead.
    private var canSwitchType: Bool { canChange && (txn.type == .expense || txn.type == .income) }
    private var title: String {
        switch txn.type {
        case .expense: L("Pengeluaran")
        case .income: L("Pemasukan")
        case .transfer: L("Transfer")
        case .adjustment: L("Penyesuaian saldo")
        case .cardPayment: L("Bayar tagihan")
        }
    }

    private var dateText: String {
        ([TransactionDates.dayName(date, weekday: false)] + [TransactionDates.timeOfDay(date)].compactMap { $0 }).joined(separator: ", ")
    }

    var body: some View {
        VStack(spacing: 0) {
            TransactionForm(isClosing: false, types: canSwitchType ? [.expense, .income] : [], title: title,
                            outlook: outlook, amount: shownAmount,
                            sign: sign, isTyping: isEditingAmount,
                            category: category, frequent: frequent, dateText: dateText,
                            note: $note, noteFocused: $noteFocused, isReadOnly: !canChange, showsMovedAmounts: true,
                            amountShake: shakeX, categoryShake: categoryShakeX, glance: glance, onLeave: close, onType: setType,
                            onAmount: canChange ? { startTyping() } : nil, onCategory: { categoryId = $0.id }, onOpen: { noteFocused = false; sheet = $0 }) {
                if draftType == .expense, !isEditingAmount { plans }
            }
            if isEditingAmount {
                AmountPad(color: .appPrimary, isEnabled: amount > 0, onPress: press,
                          onSave: { withAnimation(.settle(0.3)) { isEditingAmount = false } }, title: "Selesai")
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if !noteFocused {
                if isDirty {
                    footer.transition(.move(edge: .bottom).combined(with: .opacity))
                } else {
                    recorderAndDelete.transition(.opacity)
                }
            }
        }
        .modifier(SheetBehavior(isOn: course != nil, detents: detents, detent: detent, isLocked: isDirty,
                                onTap: isShort && canChange ? { isShort = false } : nil, onClose: close))
        .task(id: [formHeight, bottomHeight, isShort ? 1 : 0]) { await measureShort() }
        .onChange(of: isShort) { _, short in
            if short { isEditingAmount = false; noteFocused = false } else { hasBeenFull = true }
        }
        .animation(.settle(0.35), value: isDirty)
        .animation(.settle(0.3), value: noteFocused)
        .fillsBehindKeyboard()
        .confirmDialog(isPresented: $isConfirmingDiscard, icon: "arrow.uturn.backward", destructive: true,
                       title: L("Buang perubahan?"), message: L("Perubahan yang belum disimpan akan hilang."),
                       confirmTitle: L("Buang")) { isConfirmingDiscard = false; dismiss() }
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .background(KeepSwipeBack(isOn: !isDirty))
        .hidesTabBarWhilePushed()
        .onChange(of: categoryId) { _, _ in asksForCategory = false }
        .task { await loadContext() }
        .task { preferences = (try? await SupabaseRepository.shared.fetchCategoryPreferences()) ?? [] }
        .sheet(item: Binding(get: { planKind.map(PlanSheetID.init) }, set: { planKind = $0?.kind })) { id in
            if let savedAccount, let userId = authViewModel.currentUser?.id {
                TransactionPlanSheet(kind: id.kind, txn: txn, account: savedAccount, category: categories.first { $0.id == txn.categoryId }, plan: installment,
                                     subscription: nil, userId: userId, onDone: {})
            }
        }
        .sheet(isPresented: $showsInstallmentSheet) {
            InstallmentChoiceSheet(selected: draftMonths,
                                   onSelect: { months in withAnimation(.settle(0.3)) { draftMonths = months } },
                                   onDone: { showsInstallmentSheet = false })
        }
        .sheet(isPresented: $showsRepeatSheet) {
            RepeatChoiceSheet(selected: draftRepeat, amount: Double(amount), accountName: account?.name,
                              date: { RepeatChoiceSheet.nextDate(from: date, $0) },
                              onSelect: { value in withAnimation(.settle(0.3)) { draftRepeat = value } },
                              onDone: { showsRepeatSheet = false })
        }
        .sheet(item: $payoffItem) { item in
            if let card = savedAccount, let userId = authViewModel.currentUser?.id {
                InstallmentPayoffSheet(item: item, card: card, wallets: accounts.filter { $0.isActive && !$0.isCreditCard && !$0.isInvestment },
                                       categories: categories, userId: userId, onDone: { Task { await loadContext() } })
            }
        }
        .sheet(item: $sheet) { pickerSheet($0) }
        .alert("Gagal menyimpan", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorMessage ?? "") }
    }

    // MARK: - Sheet

    private var glance: TransactionGlance? {
        guard let course else { return nil }
        let isSame = draftType == txn.type && amount == Int(txn.amount) && categoryId == txn.categoryId && abs(date.timeIntervalSince(txn.date)) < 1
        return TransactionGlance(isShort: isShort, title: txn.shortName ?? title, share: isSame && !hasMoved ? course.share(of: txn) : nil,
                                 onOpen: canChange ? { isShort = false } : nil, onHeight: { formHeight = $0 })
    }

    private var shortDetent: PresentationDetent { shortHeight > 0 ? .height(shortHeight) : .medium }
    /// With changes waiting it can't get smaller; without the right to change anything it can't get bigger.
    private var detents: Set<PresentationDetent> {
        !canChange ? [shortDetent] : isDirty && !isShort ? [.large] : [shortDetent, .large]
    }
    private var detent: Binding<PresentationDetent> {
        Binding(get: { isShort ? shortDetent : .large }, set: { isShort = $0 != .large })
    }

    private func measureShort() async {
        guard isShort, formHeight > 0 else { return }
        if hasBeenFull { try? await Task.sleep(for: .milliseconds(500)) }
        guard !Task.isCancelled else { return }
        // the system adds the bottom safe area to a detent's height itself
        let height = ceil(TransactionGlance.topBarHeight + formHeight + bottomHeight)
        if abs(height - shortHeight) >= 1 { shortHeight = height }
    }

    // MARK: - Data

    private func loadContext() async {
        guard let userId = authViewModel.currentUser?.id else { return }
        async let fetchedAccounts = SupabaseRepository.shared.fetchAccounts(userId: userId)
        async let fetchedBudgets = SupabaseRepository.shared.fetchBudgets(userId: userId)
        // The month of this transaction and everything since come from the shared store, not a download of the whole history.
        let store = TransactionStore.shared
        try? await store.ensureLoaded(userId: userId, since: PaydayCycle.current.period(containing: txn.date).start)
        if let fetched = try? await fetchedAccounts { accounts = fetched }
        budgets = (try? await fetchedBudgets) ?? budgets
        allTransactions = store.transactions
        var plan: CardInstallment?
        if txn.type == .expense, let card = savedAccount, card.isCreditCard {
            plan = (try? await SupabaseRepository.shared.fetchInstallments(accountIds: [card.id]))?
                .first { $0.transactionId == txn.id }
        }
        let bill = txn.type == .expense ? (try? await SupabaseRepository.shared.fetchSubscription(sourceTransactionId: txn.id)) ?? nil : nil
        // together with the draft: one without the other counts as an unsaved change, and Simpan flashed by
        installment = plan
        subscription = bill
        draftMonths = savedMonths
        draftRepeat = savedRepeat
    }

    // MARK: - Installment and recurring from here (C1)

    private var runningPlan: RunningInstallment? {
        guard let installment else { return nil }
        return RunningInstallments.compute(installments: [installment], transactions: [txn], accounts: accounts, periodEnd: Date()).first
    }

    private var savedMonths: Int { installment?.months ?? 0 }
    private var savedRepeat: CardSubscription.Frequency? { subscription?.isActive == true ? subscription?.frequency : nil }

    private func openInstallment() {
        if let installment, !installment.isUntouchedByBilling(billed: billedParts(of: installment)) {
            planKind = .installment   // part of it is billed: only the explanation
        } else {
            showsInstallmentSheet = true
        }
    }

    private func billedParts(of plan: CardInstallment) -> Int {
        savedAccount.map { CreditStatement.billedParts(of: plan, purchaseDate: txn.date, card: $0) } ?? 0
    }

    // MARK: - Ulangi, Cicil and the installment under them

    @ViewBuilder private var plans: some View {
        if txn.isRecurring {
            Label(txn.recurringName.map { L("Dari tagihan berulang %@", $0) } ?? L("Dari tagihan berulang"), systemImage: "repeat")
                .font(.app(15))
                .foregroundStyle(Color.appTextSecondary)
                .frame(minHeight: 44)
                .padding(.top, isShort ? 0 : 8)
        } else if canChange {
            TransactionPlanButtons(frequency: draftRepeat, months: draftMonths,
                                   installmentText: account?.isCreditCard == true ? (draftMonths > 0 ? L("Cicil %lld bulan", draftMonths) : L("Cicil")) : nil,
                                   date: date, onRepeat: { showsRepeatSheet = true }, onInstallment: openInstallment)
                .padding(.top, 8)
                .folded(course == nil ? nil : isShort)
        }
        if installment != nil, draftMonths > 0 { installmentProgress.padding(.top, 18) }
    }

    /// The monthly part, a segment per month (green once billed) and the next bill.
    private var installmentProgress: some View {
        let running = runningPlan
        let billed = running?.billedParts ?? draftMonths
        let next = running.flatMap { $0.billingDates.indices.contains(billed) ? $0.billingDates[billed] : nil }
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text.strong("Rp" + (Double(amount) / Double(draftMonths)).formattedAsDigits()).font(.app(17)) + Text(verbatim: " " + L("per bulan"))
                Spacer(minLength: 12)
                Text(L("%1$lld dari %2$lld ditagih", billed, draftMonths))
            }
            SegmentBar(value: Double(billed) / Double(draftMonths), count: draftMonths, height: 10, spacing: draftMonths > 12 ? 2 : draftMonths > 6 ? 3 : 4)
                .padding(.top, 12)
            HStack {
                Text(running == nil ? L("Semua sudah ditagih") : next.map { L("Berikutnya %@", TransactionDates.dayMonth.string(from: $0)) } ?? "")
                Spacer(minLength: 12)
                if isEditable, let running, running.settlement == nil, running.remainingParts > 0 {
                    Button { payoffItem = running } label: {
                        Text(L("Lunasi lebih cepat")).font(.app(15, weight: .semibold)).foregroundStyle(Color.appPrimaryText)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(minHeight: 44)
            .padding(.top, 4)
        }
        .font(.app(15))
        .foregroundStyle(Color.appTextSecondary)
        .monospacedDigit()
        .lineLimit(1)
    }

    // MARK: - Type

    /// The category belongs to the type it was picked for: another type starts without one, the stored type gets its own back.
    private func setType(_ new: Transaction.TransactionType) {
        guard new != draftType else { return }
        noteFocused = false
        withAnimation(.settle(0.3)) {
            draftType = new
            let isStored = new == txn.type
            categoryId = isStored ? txn.categoryId : nil
            draftRepeat = isStored ? savedRepeat : nil
            draftMonths = isStored && account?.isCreditCard == true ? savedMonths : 0
        }
    }

    private func startTyping() {
        noteFocused = false
        withAnimation(.settle(0.3)) { isEditingAmount = true }
    }

    /// Balance adjustments and card payments have no rows to edit; so does a Workspace you can only read.
    private var canEdit: Bool { !isAdjustment && txn.type != .cardPayment }
    private var canChange: Bool { isEditable && canEdit }

    // MARK: - Draft

    private var isDirty: Bool {
        guard canChange else { return false }
        let saved = (txn.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return draftType != txn.type || draftRepeat != savedRepeat || draftMonths != savedMonths || Int(txn.amount) != amount || categoryId != txn.categoryId || accountId != txn.accountId
            || (isTransfer && targetId != txn.counterpartyAccountId) || abs(date.timeIntervalSince(txn.date)) >= 1
            || note.trimmingCharacters(in: .whitespacesAndNewlines) != saved
    }

    private func close() {
        if isDirty { isConfirmingDiscard = true } else { dismiss() }
    }

    private func resetDraft(to saved: Transaction) {
        draftType = saved.type
        draftRepeat = savedRepeat
        draftMonths = savedMonths
        amount = Int(saved.amount)
        categoryId = saved.categoryId
        accountId = saved.accountId
        targetId = saved.counterpartyAccountId
        date = saved.date
        note = saved.description ?? ""
    }

    /// Batal: the rows go back to what is saved and the page stays.
    private func discardDraft() {
        withAnimation(.settle(0.3)) { resetDraft(to: txn) }
    }

    private func press(_ key: String) {
        guard let next = NumberPad.apply(key, to: amount) else { return }
        withAnimation(.snappy(duration: 0.2)) { amount = next }
    }

    // MARK: - Choices

    private var activeAccounts: [Account] { accounts.filter(\.isActive).sorted { $0.isDefault && !$1.isDefault } }
    private var cashWallets: [Account] { activeAccounts.filter { !$0.isInvestment && !$0.isCreditCard } }
    private var investmentWallets: [Account] { activeAccounts.filter(\.isInvestment) }

    /// A transfer to or from an investment wallet keeps that side locked to the right kind of wallet.
    private enum AssetMode { case deposit, withdraw }
    private var assetMode: AssetMode? {
        if savedAccount?.isInvestment == true { return .withdraw }
        if accounts.first(where: { $0.id == txn.counterpartyAccountId })?.isInvestment == true { return .deposit }
        return nil
    }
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

    /// The picker's categories in the user's order; a hidden one stays when this transaction already uses it.
    private var typeCategories: [Category] {
        let kind: CategoryType = draftType == .income ? .income : .expense
        let lists = categories.filter { $0.type == kind && !CategoryCatalog.isSystem($0) }.arranged(by: preferences)
        var shown = lists.shown
        if let id = txn.categoryId, let kept = lists.hidden.first(where: { $0.id == id }) { shown.append(kept) }
        return shown
    }

    /// Who recorded it (K17), plus the editor when someone else changed it last (K24), and the way out.
    @ViewBuilder private var recorderAndDelete: some View {
        let by = workspace.showsAttribution ? workspace.member(txn.recorderId) : nil
        if isEditable || by != nil {
            HStack(spacing: 12) {
                if let by {
                    let editor = workspace.member(txn.updatedBy).flatMap { $0.id == by.id ? nil : $0 }
                    Text(L("Dicatat %@", editor.map { L("%@ · diubah %@", by.name, $0.name) } ?? by.name))
                        .font(.app(14)).foregroundStyle(Color.appTextSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if isEditable {
                    Button { startDelete() } label: {
                        Text(L("Hapus transaksi")).font(.app(15)).foregroundStyle(Color.appError)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .opacity(isShort ? 0 : 1)
                    .allowsHitTesting(!isShort)
                    .accessibilityHidden(isShort)
                }
            }
            .frame(height: isShort ? (by == nil ? 0 : 44) : nil)
            .padding(.horizontal, 24)
            .padding(.bottom, 8)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomHeight = $0 }
            .animation(.easeOut(duration: 0.25), value: isShort)
        }
    }

    // MARK: - Pickers

    @ViewBuilder private func pickerSheet(_ kind: TransactionField) -> some View {
        switch kind {
        case .category:
            CategoryPickerSheet(title: L("Kategori"), categories: typeCategories, selectedId: categoryId, frequentIds: [],
                                onDone: { sheet = nil }) { cat in
                categoryId = cat.id
                closeSheet()
            }
        case .account, .target:
            WalletPickerSheet(title: kind == .target ? L("Ke dompet") : (isTransfer ? L("Dari dompet") : L("Dompet")),
                              accounts: kind == .target ? targetAccounts : sourceAccounts,
                              selectedId: kind == .target ? targetId : accountId,
                              mainId: activeAccounts.first(where: \.isDefault)?.id, recentIds: [],
                              onDone: { sheet = nil }, onPick: { acc in
                choose(acc, for: kind)
                closeSheet()
            })
        case .date:
            PickerSheet(title: L("Tanggal"), actionTitle: nil, onDone: { sheet = nil }) {
                DayPicker(selected: date, color: .appPrimary) { day in
                    date = keepingTime(of: date, on: day)
                    closeSheet()
                }
            }
        }
    }

    private func closeSheet() {
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            sheet = nil
        }
    }

    /// Picking the other side of a transfer swaps the two wallets.
    private func choose(_ acc: Account, for kind: TransactionField) {
        if kind == .target {
            if acc.id == accountId { accountId = targetId }
            targetId = acc.id
        } else {
            if isTransfer, acc.id == targetId {
                targetId = account.flatMap { WalletRules.canTransfer(from: acc, to: $0) ? $0.id : nil }
                    ?? WalletRules.transferTargets(from: acc, in: activeAccounts).first?.id
            }
            accountId = acc.id
            // only a card can split a purchase; the stored card gets its plan back
            if !acc.isCreditCard { draftMonths = 0 } else if acc.id == txn.accountId, draftType == txn.type, draftRepeat == nil { draftMonths = savedMonths }
        }
    }

    /// Moves `date` to `day` but keeps its time, so edits don't reset a recorded time to midnight.
    private func keepingTime(of date: Date, on day: Date) -> Date {
        let calendar = Calendar.current
        let time = calendar.dateComponents([.hour, .minute, .second], from: date)
        return calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: time.second ?? 0, of: day) ?? day
    }

    // MARK: - Save

    /// Same wobble as the add page: the field that blocks Simpan shakes instead of an alert.
    private func shake(_ offset: Binding<CGFloat>) {
        Task {
            for x in [-10, 9, -6, 4, 0] as [CGFloat] {
                offset.wrappedValue = x
                try? await Task.sleep(for: .milliseconds(60))
            }
        }
    }

    private func save() {
        guard isDirty, !isSaving else { return }
        guard amount > 0 else { shake($shakeX); return }
        guard let account else { return }
        guard isTransfer || categoryId != nil else { asksForCategory = true; shake($categoryShakeX); return }
        if isTransfer, targetId == nil || targetId == account.id {
            errorMessage = L("Pilih dompet tujuan yang berbeda.")
            return
        }
        // A transfer into or out of an asset can't exceed what the source holds; the sentence says how much fits.
        guard outlook.assetMost == nil else { shake($shakeX); return }
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        isSaving = true
        Task {
            do {
                let updated = try await SupabaseRepository.shared.updateTransaction(
                    id: txn.id, accountId: account.id, counterpartyAccountId: isTransfer ? targetId : nil,
                    categoryId: isTransfer ? nil : categoryId, amount: Double(amount), type: draftType,
                    description: trimmed.isEmpty ? nil : trimmed, note: txn.note, date: date)
                try await applyPlans(to: updated, wallet: account)
                let stays = updated.type == .expense && updated.categoryId == txn.categoryId
                    && course.map { updated.date >= $0.interval.start && updated.date < $0.interval.end } ?? true
                hasMoved = !stays
                txn = updated
                isSaving = false
                onUpdate?(updated)
                NotificationCenter.default.post(name: .dataDidChange, object: nil)
                ToastCenter.shared.show(L("Perubahan tersimpan"), icon: .success)
                if course != nil {
                    // moved out of the budget and period on show: nothing left to see here
                    guard stays else { dismiss(); return }
                    if !isDirty { isShort = true }
                }
                let isWaiting = isDirty
                await loadContext()
                resetDraft(to: updated)
                // an installment or bill counts as saved only once it is loaded back
                if course != nil, isWaiting { isShort = true }
            } catch is CancellationError {
                isSaving = false
            } catch {
                isSaving = false
                // A8 (7): another member deleted this record meanwhile
                let text = String(describing: error)
                if text.contains("PGRST116") || text.contains("transaction_not_found") || text.contains("0 rows") || text.contains("Transaction not found") {
                    ToastCenter.shared.show(L("Catatan ini sudah dihapus oleh anggota lain."), icon: .error)
                    dismiss()
                    return
                }
                errorMessage = error.localizedDescription
            }
        }
    }

    /// The installment and the recurring bill held until Simpan: written now, after the transaction itself.
    private func applyPlans(to updated: Transaction, wallet: Account) async throws {
        let repo = SupabaseRepository.shared
        if draftRepeat != savedRepeat {
            if let frequency = draftRepeat {
                await NotificationManager.shared.requestPermissionIfNeeded()
                let day = CardInstallment.dateOnly.string(from: RepeatChoiceSheet.nextDate(from: updated.date, frequency))
                let bill: CardSubscription
                if let existing = subscription {
                    bill = try await repo.updateSubscription(id: existing.id, name: existing.name, amount: existing.amount, frequency: frequency,
                                                             nextBillingDate: day, isActive: true, categoryId: existing.categoryId, note: existing.note)
                } else {
                    bill = try await repo.createSubscription(accountId: wallet.id, name: updated.displayNote ?? category?.name ?? "Tagihan", amount: updated.amount,
                                                             frequency: frequency, nextBillingDate: day, categoryId: updated.categoryId, note: nil, sourceTransactionId: updated.id)
                }
                await NotificationManager.shared.schedule(for: bill)
            } else if let existing = subscription {
                _ = try await repo.updateSubscription(id: existing.id, name: existing.name, amount: existing.amount, frequency: existing.frequency,
                                                      nextBillingDate: existing.nextBillingDate, isActive: false, categoryId: existing.categoryId, note: existing.note)
                await NotificationManager.shared.cancel(for: existing)
            }
        }
        if draftMonths != savedMonths {
            if draftMonths == 0 {
                if let installment { try await repo.deleteInstallment(id: installment.id) }
            } else if let installment {
                try await repo.updateInstallmentMonths(id: installment.id, months: draftMonths)
            } else {
                try await repo.createInstallment(accountId: wallet.id, transactionId: updated.id, months: draftMonths,
                                                 startsFrom: InstallmentConversion.startsFrom(purchaseDate: updated.date, card: wallet))
            }
        }
    }

    // MARK: - Footer

    /// Shown once something changed. Batal puts the rows back and stays on the page.
    private var footer: some View {
        SmartSheetFooter(primary: L("Simpan"), isBusy: isSaving, secondary: L("Batal"),
                         onPrimary: save, onSecondary: discardDraft)
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, Self.footerBottomPadding)
    }

    // MARK: - Delete

    /// No question first: the transaction leaves every list at once and the screen closes. Urungkan, for 3.8 s, brings it
    /// back; the real delete runs when the toast ends. The task is captured here, not read from state, because this
    /// screen is gone by the time Urungkan is tapped.
    private func startDelete() {
        let id = txn.id
        PendingDeletes.add(id)
        let hidden = TransactionStore.shared.hide(id: id)
        let task = Task {
            try? await Task.sleep(for: .seconds(3.8))
            guard !Task.isCancelled else { return }
            do {
                try await SupabaseRepository.shared.softDeleteTransaction(id: id)
                PendingDeletes.remove(id)
                NotificationCenter.default.post(name: .dataDidChange, object: nil)
            } catch {
                PendingDeletes.remove(id)
                if let hidden { TransactionStore.shared.restore(hidden) }
                NotificationCenter.default.post(name: .dataDidChange, object: nil)
                ToastCenter.shared.show(L("Gagal menghapus"), icon: .error)
            }
        }
        ToastCenter.shared.show(L("Transaksi dihapus"), icon: .trash, undo: .init(run: {
            task.cancel()
            PendingDeletes.remove(id)
            if let hidden { TransactionStore.shared.restore(hidden) }
            NotificationCenter.default.post(name: .dataDidChange, object: nil)
        }), duration: 3.8)
        dismiss()
    }
}

private extension TransactionGlance {
    /// The form's header: 44 and the 8 above it.
    static let topBarHeight: CGFloat = 52
}

/// What makes the detail a sheet: its two heights, a tap that opens it, and unsaved changes that hold it open.
private struct SheetBehavior: ViewModifier {
    let isOn: Bool
    let detents: Set<PresentationDetent>
    let detent: Binding<PresentationDetent>
    let isLocked: Bool
    /// nil while a tap belongs to the form.
    let onTap: (() -> Void)?
    let onClose: () -> Void

    func body(content: Content) -> some View {
        if isOn {
            content
                .contentShape(Rectangle())
                .gesture(TapGesture().onEnded { onTap?() }, including: onTap == nil ? .subviews : .all)
                .presentationDetents(detents, selection: detent)
                .presentationDragIndicator(.visible)
                .interactiveDismissDisabled(isLocked)
                .background(DismissAttempt(onAttempt: onClose))
                .accessibilityAction(.escape, onClose)
        } else {
            content
        }
    }
}

/// SwiftUI can hold a sheet open but doesn't say that someone tried to close it; UIKit's delegate does. SwiftUI's own
/// delegate stays in charge of everything else.
private struct DismissAttempt: UIViewControllerRepresentable {
    let onAttempt: () -> Void

    final class Delegate: NSObject, UISheetPresentationControllerDelegate {
        nonisolated(unsafe) weak var original: (any UIAdaptivePresentationControllerDelegate)?
        var onAttempt: () -> Void = {}

        func presentationControllerDidAttemptToDismiss(_ controller: UIPresentationController) {
            original?.presentationControllerDidAttemptToDismiss?(controller)
            onAttempt()
        }

        nonisolated override func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || original?.responds(to: selector) == true
        }
        nonisolated override func forwardingTarget(for selector: Selector!) -> Any? { original }
    }

    final class Host: UIViewController {
        let delegate = Delegate()

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            attach()
        }

        func attach() {
            var top: UIViewController = self
            while let parent = top.parent { top = parent }
            guard let sheet = top.sheetPresentationController, sheet.delegate !== delegate else { return }
            delegate.original = sheet.delegate
            sheet.delegate = delegate
        }
    }

    func makeUIViewController(context: Context) -> Host { Host() }
    func updateUIViewController(_ host: Host, context: Context) {
        host.delegate.onAttempt = onAttempt
        if host.viewIfLoaded?.window != nil { host.attach() }
    }
}

/// A page with its own header hides the system bar, which also switches the swipe back off: turn it back on.
struct KeepSwipeBack: UIViewControllerRepresentable {
    /// False while there are unsaved changes, so a swipe cannot drop them.
    let isOn: Bool

    /// Answers for both back gestures while the page is up: the one from the edge and, on iOS 26, the one that starts
    /// inside the page. UIKit refuses the second one when the back button is hidden.
    final class Host: UIViewController, UIGestureRecognizerDelegate {
        var isOn = true
        private weak var stack: UINavigationController?
        private weak var contentDelegate: UIGestureRecognizerDelegate?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard stack == nil, let navigationController else { return }
            stack = navigationController
            navigationController.interactivePopGestureRecognizer?.delegate = self
            navigationController.interactivePopGestureRecognizer?.isEnabled = true
            if #available(iOS 26, *) {
                contentDelegate = navigationController.interactiveContentPopGestureRecognizer?.delegate
                navigationController.interactiveContentPopGestureRecognizer?.delegate = self
                navigationController.interactiveContentPopGestureRecognizer?.isEnabled = true
            }
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            stack?.interactivePopGestureRecognizer?.delegate = stack
            if #available(iOS 26, *) { stack?.interactiveContentPopGestureRecognizer?.delegate = contentDelegate }
            stack = nil
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard isOn, let stack, stack.viewControllers.count > 1, stack.transitionCoordinator == nil else { return false }
            guard gesture !== stack.interactivePopGestureRecognizer, let pan = gesture as? UIPanGestureRecognizer else { return true }
            // inside the page only from its left margin: the type swipe and the pockets own the rest
            return pan.location(in: pan.view).x - pan.translation(in: pan.view).x < 44
        }
    }
    func makeUIViewController(context: Context) -> Host { Host() }
    func updateUIViewController(_ host: Host, context: Context) { host.isOn = isOn }
}
