import SwiftUI

/// Tagihan baru and Tagihan berulang: a wallet's monthly or yearly bill, laid out like Tambah transaksi. A stored bill opens
/// without the pad and is changed in place.
struct AddSubscriptionView: View {
    let categories: [Category]
    let account: Account
    /// The wallet's bills when the form opened, for the totals and the dots; kept fixed so the reload after saving doesn't
    /// count the new one twice.
    @State private var subscriptions: [CardSubscription]
    /// The category of every wallet's bills, one per bill.
    let usedCategoryIds: [String]
    let existing: CardSubscription?
    /// What to say, and the bill that was added.
    let onDone: (_ toast: String, _ added: CardSubscription?) -> Void

    private struct Fields: Equatable {
        var amount = 0
        var name = ""
        var categoryId: String?
        var day: Int
        var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    }
    private enum Missing { case amount, name }
    private enum Sheet: Identifiable {
        case category, day
        var id: Self { self }
    }

    private let original: Fields
    @State private var fields: Fields
    @State private var preferences: [CategoryPreference] = []
    /// The pad of a stored bill; a new one always has it.
    @State private var isTyping = false
    /// The first digit replaces the stored amount.
    @State private var isFresh = true
    /// What Simpan was tapped without.
    @State private var missing: Missing?
    @State private var amountShake: CGFloat = 0
    @State private var nameShake: CGFloat = 0
    /// A category picked in the sheet keeps the fourth place while the form is open.
    @State private var guest: Category?
    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var sheet: Sheet?
    @State private var isConfirmingDelete = false
    @State private var isConfirmingDiscard = false
    @State private var isCompact = false
    @FocusState private var nameFocused: Bool
    @AppStorage("isBalanceVisible") private var isBalanceVisible = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(categories: [Category], account: Account, subscriptions: [CardSubscription], usedCategoryIds: [String],
         existing: CardSubscription? = nil, day: Int? = nil, onDone: @escaping (String, CardSubscription?) -> Void) {
        self.categories = categories
        self.account = account
        _subscriptions = State(initialValue: subscriptions)
        self.usedCategoryIds = usedCategoryIds
        self.existing = existing
        self.onDone = onDone
        let fields = Fields(amount: Int(existing?.amount ?? 0), name: existing?.name ?? "", categoryId: existing?.categoryId,
                            day: existing.flatMap(Self.day) ?? day ?? Calendar.current.component(.day, from: Date()))
        original = fields
        _fields = State(initialValue: fields)
    }

    // MARK: Derived

    private var expenseCategories: [Category] { categories.filter { $0.type == .expense } }
    /// Hidden categories are left out, except the one already chosen.
    private var offeredCategories: [Category] { expenseCategories.offered(by: preferences, keeping: fields.categoryId) }
    private var category: Category? { expenseCategories.first { $0.id == fields.categoryId } }
    private var frequency: CardSubscription.Frequency { existing?.frequency ?? .monthly }
    private var others: [CardSubscription] { subscriptions.filter { $0.id != existing?.id } }
    private var othersMonthly: Double { others.filter(\.isActive).reduce(0) { $0 + $1.monthlyAmount } }
    private var newMonthly: Double { frequency == .yearly ? Double(fields.amount) / 12 : Double(fields.amount) }
    private var totalAfter: Double { othersMonthly + newMonthly }

    private static func day(of bill: CardSubscription) -> Int? {
        bill.nextBillingDateAsDate.map { Calendar.current.component(.day, from: $0) }
    }

    /// Credit cards only: the month's bills wouldn't fit in what's left of the limit.
    private var isOverLimit: Bool {
        guard fields.amount > 0, let available = account.availableCredit else { return false }
        return totalAfter > available
    }

    private var isValid: Bool { fields.amount > 0 && !isOverLimit && !fields.trimmedName.isEmpty }
    private var isDirty: Bool { existing != nil && fields != original }
    private var showsPad: Bool { (existing == nil || isTyping) && !nameFocused }

    // MARK: Body

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    hero
                    sentence
                        .font(.app(15)).lineSpacing(2).monospacedDigit()
                        .foregroundStyle(Color.appTextSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 42, alignment: .topLeading)
                        .padding(.top, 10)
                    CategoryPockets(categories: offeredCategories.mostUsed(among: usedCategoryIds).pocketRow(with: outside ?? guest),
                                    selectedId: fields.categoryId, onPick: { fields.categoryId = $0.id }, onMore: { open(.category) }) { pocket($0, width: 50) }
                        .padding(.top, 10)
                    FieldRow(icon: "tag") {
                        TextField(L("Nama tagihan, misalnya Netflix"), text: $fields.name)
                            .focused($nameFocused)
                            .onChange(of: fields.name) { _, name in if name.count > 40 { fields.name = String(name.prefix(40)) } }
                    }
                    .offset(x: nameShake)
                    .animation(.easeOut(duration: 0.06), value: nameShake)
                    .padding(.top, 12)
                    Button { open(.day) } label: {
                        FieldRow(icon: "calendar") {
                            Text(frequency == .yearly ? L("Tiap tahun, %@", TransactionDates.dayMonth.string(from: nextBillingDate)) : L("Tiap tanggal %lld", fields.day))
                        }
                    }
                    .buttonStyle(RowPressStyle())
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .containerRelativeFrame(.horizontal)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .disabled(isSaving)
            bottomBar
        }
        .onGeometryChange(for: Bool.self, of: { $0.size.height < 720 }) { isCompact = $0 }
        .animation(reduceMotion ? nil : .settle(0.35), value: isDirty)
        .animation(reduceMotion ? nil : .settle(0.3), value: nameFocused)
        .fillsBehindKeyboard()
        .onChange(of: fields.categoryId, initial: true) { _, _ in if let outside { guest = outside } }
        .onChange(of: nameFocused) { _, isOn in if isOn { isTyping = false } }
        .task { preferences = (try? await SupabaseRepository.shared.fetchCategoryPreferences()) ?? preferences }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .category:
                CategoryPickerSheet(title: L("Kategori"), categories: offeredCategories, selectedId: fields.categoryId, frequentIds: [],
                                    onDone: { self.sheet = nil }) { category in
                    fields.categoryId = category.id
                    Task { try? await Task.sleep(for: .milliseconds(200)); self.sheet = nil }
                }
            case .day:
                FittedSheet(title: L("Tanggal tagih")) {
                    DayGrid(day: fields.day, busy: Set(others.compactMap(Self.day)), onPick: { fields.day = $0 }) { self.sheet = nil }
                        .padding(.horizontal, 24).padding(.bottom, 8)
                }
            }
        }
        .confirmationDialog("Hapus tagihan ini?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
            Button("Hapus tagihan", role: .destructive) { delete() }
            Button("Batal", role: .cancel) {}
        } message: {
            Text("Tagihan berikutnya tidak akan dicatat lagi.")
        }
        .confirmDialog(isPresented: $isConfirmingDiscard, icon: "arrow.uturn.backward", destructive: true,
                       title: L("Buang perubahan?"), message: L("Perubahan yang belum disimpan akan hilang."), confirmTitle: L("Buang")) {
            isConfirmingDiscard = false
            dismiss()
        }
    }

    private var topBar: some View {
        HStack {
            Button { if isDirty { isConfirmingDiscard = true } else { dismiss() } } label: {
                Image(systemName: "chevron.left").font(.system(size: 20)).foregroundStyle(Color.appText)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isSaving)
            .accessibilityLabel(L("Kembali"))
            Spacer()
        }
        .overlay {
            Text(existing == nil ? L("Tagihan baru") : L("Tagihan berulang"))
                .font(.app(17, weight: .semibold)).foregroundStyle(Color.appText).accessibilityAddTraits(.isHeader)
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    private var hero: some View {
        HStack(spacing: 12) {
            Button {
                nameFocused = false
                guard existing != nil, !isTyping else { return }
                isFresh = true
                withAnimation(reduceMotion ? nil : .settle(0.3)) { isTyping = true }
            } label: {
                FormAmount(amount: fields.amount, isTyping: showsPad).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .offset(x: amountShake)
            .animation(.easeOut(duration: 0.06), value: amountShake)
            .accessibilityLabel(L("Nominal Rp%@", fields.amount.formatted()))
            Spacer(minLength: 0)
            Button { open(.category) } label: { pocket(category, width: 72).contentShape(Rectangle()) }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel(category.map { L("Kategori %@", $0.name) } ?? L("Pilih kategori"))
        }
        .frame(minHeight: 72)
    }

    private func pocket(_ category: Category?, width: CGFloat) -> BudgetPocket {
        BudgetPocket(icon: category.map { $0.icon ?? "tag" }, left: 0, color: .appPrimary, width: width, isPlain: category == nil)
    }

    /// The chosen category when it is not one of the four.
    private var outside: Category? {
        let row = offeredCategories.mostUsed(among: usedCategoryIds)
        return category.flatMap { picked in row.contains { $0.id == picked.id } ? nil : picked }
    }

    // MARK: Sentence

    private func money(_ amount: Double) -> String { TransactionOutlook.money(amount, isVisible: isBalanceVisible) }

    private var sentence: Text {
        if let errorMessage { return Text(errorMessage).foregroundStyle(Color.appError) }
        if existing?.isActive == false {
            return .strong(L("Dijeda."), .appWarning) + Text(verbatim: " " + L("Tidak dicatat sampai diaktifkan lagi."))
        }
        if missing == .amount, fields.amount == 0 { return .strong(L("Isi nominalnya dulu."), .appWarning) }
        if missing == .name, fields.trimmedName.isEmpty { return .strong(L("Tulis namanya dulu."), .appWarning) }
        if isOverLimit, let available = account.availableCredit {
            return .filling(L("%1$@ %2$@. Lebih %3$@."), [.strong(L("Melebihi sisa limit %1$@", account.name), .appError),
                                                           Text(verbatim: money(available)), Text(verbatim: money(totalAfter - available))])
        }
        if fields.amount > 0 {
            let total = isBalanceVisible ? totalAfter.abbreviatedRupiah().replacingOccurrences(of: " ", with: "\u{00A0}") : hiddenAmount
            return .filling(L("Dicatat sendiri dari %1$@. Total jadi %2$@ sebulan."), (account.name, false), ("Rp" + total, true))
        }
        return Text(frequency == .yearly ? L("Dicatat sendiri dari %@ tiap tahun.", account.name)
                                         : L("Dicatat sendiri dari %1$@ tiap tanggal %2$lld.", account.name, fields.day))
    }

    // MARK: Bottom

    @ViewBuilder private var bottomBar: some View {
        if showsPad {
            AmountPad(color: .appPrimary, isEnabled: existing != nil || isValid, isSaving: isSaving, onPress: press, onSave: {
                if existing == nil { save() } else { withAnimation(reduceMotion ? nil : .settle(0.3)) { isTyping = false } }
            }, keyHeight: isCompact ? 46 : 52, title: existing == nil ? "Simpan" : "Selesai")
                .disabled(isSaving)
                .padding(.horizontal, 12)
                .padding(.bottom, 4)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if let existing, !nameFocused {
            Group {
                if isDirty {
                    SmartSheetFooter(primary: L("Simpan"), isBusy: isSaving, dimmed: !isValid, secondary: L("Batal"), onPrimary: save) {
                        errorMessage = nil
                        missing = nil
                        withAnimation(reduceMotion ? nil : .settle(0.3)) { fields = original }
                    }
                } else {
                    HStack {
                        textButton(existing.isActive ? L("Jeda") : L("Aktifkan"), .appTextSecondary, action: togglePause)
                        Spacer()
                        textButton(L("Hapus tagihan"), .appError) { isConfirmingDelete = true }
                    }
                    .disabled(isSaving)
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .transition(.opacity)
        }
    }

    private func textButton(_ title: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.app(15)).foregroundStyle(color).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Logic

    private func open(_ next: Sheet) {
        nameFocused = false
        sheet = next
    }

    private func press(_ key: String) {
        guard let next = NumberPad.apply(key, to: isFresh ? 0 : fields.amount) else { return }
        isFresh = false
        withAnimation(.snappy(duration: 0.2)) { fields.amount = next }
    }

    private var nextBillingDate: Date { Self.nextDate(day: fields.day, for: existing, from: Date()) }

    /// The next date on `day` from today (today included), clamped to short months. A stored bill whose day was not changed
    /// keeps its date, and a yearly one keeps its month.
    static func nextDate(day: Int, for bill: CardSubscription?, from now: Date) -> Date {
        guard let bill, let date = bill.nextBillingDateAsDate else { return nextOccurrence(ofDay: day, from: now) }
        let calendar = Calendar.current
        if calendar.component(.day, from: date) == day { return date }
        guard bill.frequency == .yearly else { return nextOccurrence(ofDay: day, from: now) }
        var parts = calendar.dateComponents([.year, .month], from: date)
        let today = calendar.startOfDay(for: now)
        while true {
            parts.day = 1
            guard let month = calendar.date(from: parts), let range = calendar.range(of: .day, in: .month, for: month) else { return date }
            parts.day = min(day, range.count)
            if let next = calendar.date(from: parts), next >= today { return next }
            parts.year? += 1
        }
    }

    static func nextOccurrence(ofDay day: Int, from now: Date) -> Date {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        for offset in 0...1 {
            guard let month = calendar.date(byAdding: .month, value: offset, to: today),
                  let range = calendar.range(of: .day, in: .month, for: month) else { continue }
            var parts = calendar.dateComponents([.year, .month], from: month)
            parts.day = min(day, range.count)
            if let date = calendar.date(from: parts), date >= today { return date }
        }
        return today
    }

    private func dateString(_ date: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: date)
    }

    /// The chosen category, or "Lainnya" when none was picked.
    private var savedCategoryId: String? {
        fields.categoryId ?? expenseCategories.first { $0.name.localizedCaseInsensitiveCompare("Lainnya") == .orderedSame }?.id
    }

    /// Why Simpan won't go: the sentence says it and the field shakes.
    private func blocked() {
        if fields.amount == 0 {
            missing = .amount
            $amountShake.wobble()
        } else if isOverLimit {
            $amountShake.wobble()
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        } else {
            missing = .name
            $nameShake.wobble()
            Task { try? await Task.sleep(for: .milliseconds(300)); nameFocused = true }
        }
    }

    private func save() {
        guard !isSaving else { return }
        guard isValid else { return blocked() }
        let nextDate = dateString(nextBillingDate)
        run(L("Gagal menyimpan. Coba lagi.")) {
            await NotificationManager.shared.requestPermissionIfNeeded()
            let saved: CardSubscription
            if let existing {
                saved = try await SupabaseRepository.shared.updateSubscription(
                    id: existing.id, name: fields.trimmedName, amount: Double(fields.amount), frequency: frequency,
                    nextBillingDate: nextDate, isActive: existing.isActive, categoryId: savedCategoryId,
                    note: existing.note, previousAmount: existing.amount)
            } else {
                saved = try await SupabaseRepository.shared.createSubscription(
                    accountId: account.id, name: fields.trimmedName, amount: Double(fields.amount), frequency: .monthly,
                    nextBillingDate: nextDate, categoryId: savedCategoryId, note: nil)
            }
            await NotificationManager.shared.schedule(for: saved)
            return existing == nil ? (L("Tagihan ditambahkan"), saved) : (L("Perubahan disimpan"), nil)
        }
    }

    private func togglePause() {
        guard let existing, !isSaving else { return }
        run(L("Gagal menyimpan. Coba lagi.")) {
            let saved = try await SupabaseRepository.shared.updateSubscription(
                id: existing.id, name: existing.name, amount: existing.amount, frequency: existing.frequency,
                nextBillingDate: existing.nextBillingDate, isActive: !existing.isActive,
                categoryId: existing.categoryId, note: existing.note)
            if saved.isActive {
                await NotificationManager.shared.schedule(for: saved)
            } else {
                await NotificationManager.shared.cancel(for: existing)
            }
            return (saved.isActive ? L("Tagihan diaktifkan") : L("Tagihan dijeda"), nil)
        }
    }

    private func delete() {
        guard let existing, !isSaving else { return }
        run(L("Gagal menghapus. Coba lagi.")) {
            try await SupabaseRepository.shared.deleteSubscription(id: existing.id)
            await NotificationManager.shared.cancel(for: existing)
            return (L("Tagihan dihapus"), nil)
        }
    }

    /// Does the work, then closes the form; when it fails the sentence says so and nothing typed is lost.
    private func run(_ failure: String, _ work: @escaping () async throws -> (String, CardSubscription?)) {
        isSaving = true
        errorMessage = nil
        Task {
            do {
                let (toast, added) = try await work()
                isSaving = false
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                onDone(toast, added)
                NotificationCenter.default.post(name: .dataDidChange, object: nil)
                dismiss()
            } catch is CancellationError {
                isSaving = false
            } catch {
                isSaving = false
                errorMessage = failure
            }
        }
    }
}
