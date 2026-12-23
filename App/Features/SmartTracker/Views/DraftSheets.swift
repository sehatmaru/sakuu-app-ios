import SwiftUI

extension Draft {
    /// Fixing a draft the parser could not read: the user's words give way to what they fill in.
    mutating func clearUnreadable() {
        guard isUnreadable else { return }
        isUnreadable = false
        title = ""
    }

    /// Another type has other categories and maybe no destination: both are picked again.
    mutating func change(to picked: Kind) {
        guard kind != picked else { return }
        kind = picked
        categoryId = nil
        counterpartyAccountId = nil
        needsInvestmentWallet = false
    }
}

/// The picker sheets of one draft field, the same ones Tambah transaksi uses (tipe, kategori, dompet, tanggal,
/// nominal). Shared by Konfirmasi transaksi and the Catat cepat result sheet.
struct DraftFieldSheet: View {
    enum Kind { case type, category, wallet, target, date, amount, installment, repeats }

    let draft: Draft
    let kind: Kind
    let accounts: [Account]
    let categories: [Category]
    /// Applies a change to the draft the sheet was opened for.
    let edit: ((inout Draft) -> Void) -> Void
    let close: () -> Void
    /// Hidden categories stay out of the category sheet.
    @State private var preferences: [CategoryPreference] = []

    private func offeredCategories(_ type: CategoryType) -> [Category] {
        categories.filter { $0.type == type && !CategoryCatalog.isSystem($0) }.offered(by: preferences, keeping: draft.categoryId)
    }

    var body: some View {
        content
            .task { preferences = (try? await SupabaseRepository.shared.fetchCategoryPreferences()) ?? preferences }
            // Kategori, Dompet and Tanggal open half height and drag up to full; Tipe and Nominal fit their content.
            .environment(\.fixedSheetDetents, kind != .type && kind != .amount)
    }

    /// A short list of options; picking one applies it and closes.
    @ViewBuilder private var content: some View {
        switch kind {
        case .type:
            DraftTypeSheet(selected: draft.kind, onDone: close) { picked in
                edit { $0.change(to: picked) }
                close()
            }
        case .category:
            let type: CategoryType = draft.kind == .income ? .income : .expense
            CategoryPickerSheet(title: L("Kategori"), categories: offeredCategories(type),
                                selectedId: draft.categoryId, frequentIds: frequentCategoryIds(type), onDone: close) { category in
                edit { $0.categoryId = category.id }
                close()
            }
        case .wallet:
            walletSheet(accounts.filter { $0.isActive && !$0.isInvestment }, selected: draft.accountId,
                        title: draft.kind == .transfer ? L("Dari dompet") : L("Dompet")) { account in
                edit { d in
                    d.accountId = account.id
                    if d.counterpartyAccountId == account.id { d.counterpartyAccountId = nil }
                }
            }
        case .target:
            let source = accounts.first { $0.id == draft.accountId }
            walletSheet(WalletRules.transferTargets(from: source, in: accounts), selected: draft.counterpartyAccountId,
                        title: L("Ke dompet")) { account in
                edit { $0.counterpartyAccountId = account.id; $0.needsInvestmentWallet = false }
            }
        case .date:
            PickerSheet(title: L("Tanggal"), actionTitle: nil, onDone: close) {
                DayPicker(selected: draft.date, color: .stGreen) { day in
                    edit { $0.date = Self.keepingTime(of: $0.date, on: day) }
                    close()
                }
            }
        case .installment:
            InstallmentChoiceSheet(selected: draft.installmentMonths ?? 0, onSelect: { months in
                edit { d in
                    d.installmentMonths = months == 0 ? nil : months
                    if months > 0 { d.repeatFrequency = nil }
                }
            }, onDone: close)
        case .repeats:
            RepeatChoiceSheet(selected: draft.repeatFrequency, amount: draft.amount ?? 0,
                              date: { RepeatChoiceSheet.nextDate(from: draft.date, $0) },
                              onSelect: { value in
                                  edit { d in
                                      d.repeatFrequency = value
                                      if value != nil { d.installmentMonths = nil }
                                  }
                              }, onDone: close)
        case .amount:
            DraftAmountSheet(amount: Int(draft.amount ?? 0)) { value in
                edit { d in
                    d.clearUnreadable()
                    d.amount = value > 0 ? Double(value) : nil
                }
            } onDone: { close() }
        }
    }

    private func walletSheet(_ list: [Account], selected: String?, title: String, onPick: @escaping (Account) -> Void) -> some View {
        WalletPickerSheet(title: title, accounts: list, selectedId: selected,
                          mainId: accounts.first(where: \.isDefault)?.id, recentIds: frequentWalletIds(among: list),
                          recentTitle: L("Sering dipakai"), onDone: close, onPick: { account in onPick(account); close() })
    }

    /// What was recorded in the last 30 days; the sheets list the three most used.
    private var lastMonth: [Transaction] {
        let from = Calendar.current.date(byAdding: .day, value: -30, to: Date()) ?? Date()
        return TransactionStore.shared.transactions.filter { $0.date >= from }
    }

    private func frequentCategoryIds(_ type: CategoryType) -> [String] {
        let allowed = Set(offeredCategories(type).map(\.id))
        let kind: Transaction.TransactionType = type == .income ? .income : .expense
        let counts = lastMonth.filter { $0.type == kind }.compactMap(\.categoryId).filter(allowed.contains)
            .reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        return counts.sorted { $0.value > $1.value }.prefix(3).map(\.key)
    }

    private func frequentWalletIds(among list: [Account]) -> [String] {
        let allowed = Set(list.map(\.id))
        let counts = lastMonth.flatMap { [$0.accountId, $0.counterpartyAccountId].compactMap { $0 } }.filter(allowed.contains)
            .reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        return counts.sorted { $0.value > $1.value }.prefix(3).map(\.key)
    }

    /// Moves `date` to `day` but keeps its time.
    private static func keepingTime(of date: Date, on day: Date) -> Date {
        let calendar = Calendar.current
        let time = calendar.dateComponents([.hour, .minute, .second], from: date)
        return calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: time.second ?? 0, of: day) ?? day
    }
}

/// Pengeluaran, Pemasukan or Transfer, in the style of the wallet and category sheets.
struct DraftTypeSheet: View {
    let selected: Draft.Kind
    let onDone: () -> Void
    let onPick: (Draft.Kind) -> Void

    private let kinds: [(kind: Draft.Kind, title: String, detail: String, icon: String, color: Color)] = [
        (.expense, "Pengeluaran", "Uang keluar dari dompet", "arrow.up.right", .stExpense),
        (.income, "Pemasukan", "Uang masuk ke dompet", "arrow.down.left", .stGreen),
        (.transfer, "Transfer", "Pindah uang antar dompet", "arrow.left.arrow.right", .stTransfer)]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("Tipe transaksi")).font(.app(22, weight: .bold)).tracking(-0.3)
                .padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 8)
            ForEach(kinds, id: \.kind) { item in
                let isOn = item.kind == selected
                Button { onPick(item.kind) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: item.icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(item.color)
                            .frame(width: 44, height: 44).background(item.color.opacity(0.12), in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L(item.title)).font(.app(16, weight: .medium))
                            Text(L(item.detail)).font(.app(13)).foregroundStyle(Color.appTextSecondary)
                        }
                        Spacer()
                        if isOn { Image(systemName: "checkmark").font(.system(size: 16, weight: .bold)).foregroundStyle(Color.appPrimary) }
                    }
                    .padding(.horizontal, 24).frame(height: 68)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .foregroundStyle(Color.appText)
        .padding(.bottom, 16)
        .filterSheet()
    }
}

/// Nominal: big amount and the number pad, like the budget sheet. The first key replaces the shown amount.
struct DraftAmountSheet: View {
    @State private var amount: Int
    @State private var isFresh = true
    let onChange: (Int) -> Void
    let onDone: () -> Void

    init(amount: Int, onChange: @escaping (Int) -> Void, onDone: @escaping () -> Void) {
        _amount = State(initialValue: amount)
        self.onChange = onChange
        self.onDone = onDone
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 4) {
                Text("Rp").font(.app(26)).foregroundStyle(Color.appTextSecondary).padding(.top, 10)
                Text(Double(amount).formattedAsDigits())
                    .font(.app(72, weight: .light)).tracking(-2.5)
                    .foregroundStyle(amount > 0 ? Color.appText : Color(light: 0xC7C7CC, dark: 0x505050))
                    .lineLimit(1).minimumScaleFactor(0.4).contentTransition(.numericText())
            }
            .monospacedDigit()
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            AmountPad(color: .stGreen, isEnabled: amount > 0, onPress: press, onSave: onDone, title: "Terapkan")
                .padding(.horizontal, 12).padding(.bottom, 16)
        }
        .foregroundStyle(Color.appText)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.appBackground)
        .presentationDetents([.medium])
    }

    private func press(_ key: String) {
        guard let next = NumberPad.apply(key, to: isFresh ? 0 : amount) else { return }
        isFresh = false
        withAnimation(.snappy(duration: 0.2)) { amount = next }
        onChange(next)
    }
}
