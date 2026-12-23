import SwiftUI

/// Every filter of the search in one sheet whose content changes, instead of sheets on top of each other; only wallets
/// open the picker every form has. The choices count only once the button is tapped; dragging the sheet down drops them.
struct TransactionFilterSheet: View {
    let categories: [Category]
    /// Empty when the wallets are not shared: then nobody has to be picked.
    let members: [WorkspaceMember]
    let accounts: [Account]
    let recentWalletIds: [String]
    /// The whole history is still on its way, so there is no count yet.
    let isLoading: Bool
    /// How many transactions a set of filters leaves, with the word typed in the field.
    let count: (TransactionFilter) -> Int
    let onApply: (TransactionFilter) -> Void

    private enum Page { case main, type, category, recorder, dates, range }

    @State private var draft: TransactionFilter
    @State private var page = Page.main
    @State private var showsWallets = false
    /// The range calendar waits for its second tap.
    @State private var isRangeOpen = false
    @State private var gridHeight: CGFloat = 0
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(filter: TransactionFilter, categories: [Category], members: [WorkspaceMember], accounts: [Account],
         recentWalletIds: [String], isLoading: Bool,
         count: @escaping (TransactionFilter) -> Int, onApply: @escaping (TransactionFilter) -> Void) {
        self.categories = categories
        self.members = members
        self.accounts = accounts
        self.recentWalletIds = recentWalletIds
        self.isLoading = isLoading
        self.count = count
        self.onApply = onApply
        _draft = State(initialValue: filter)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            title
            Group {
                switch page {
                case .main: main
                case .type: types
                case .category: categoryGrid
                case .recorder: recorders
                case .dates: dates
                case .range: range
                }
            }
            .id(page)
            // the old page leaves at once, so the sheet takes the new one's height straight away
            .transition(.asymmetric(insertion: .opacity, removal: .identity))
        }
        .foregroundStyle(Color.appText)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .filterSheet { footer }
        .background(Color.appBackground)
        .sheet(isPresented: $showsWallets) {
            WalletPickerSheet(title: Lx("Dompet", en: "Wallet"), accounts: accounts, selectedId: draft.accountId,
                              mainId: accounts.first(where: \.isDefault)?.id, recentIds: recentWalletIds, onDone: { showsWallets = false },
                              onPick: { account in
                                  draft.accountId = draft.accountId == account.id ? nil : account.id
                                  showsWallets = false
                              })
        }
    }

    private func go(_ page: Page) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.26)) { self.page = page }
    }

    // MARK: Title and footer

    private var titleText: String {
        switch page {
        case .main: L("Filter")
        case .type: L("Jenis")
        case .category: L("Kategori")
        case .recorder: L("Dicatat oleh")
        case .dates: L("Tanggal")
        case .range: L("Pilih rentang")
        }
    }

    private var title: some View {
        HStack(spacing: 0) {
            if page != .main {
                Button { go(page == .range ? .dates : .main) } label: {
                    Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(RowPressStyle())
                .padding(.leading, -14)
                .accessibilityLabel(L("Kembali"))
            }
            Text(titleText).font(.app(22, weight: .bold)).tracking(-0.3).accessibilityAddTraits(.isHeader)
        }
        .frame(height: 44)
        .padding(.horizontal, 24)
        .padding(.bottom, 4)
    }

    @ViewBuilder private var footer: some View {
        switch page {
        case .main:
            button(secondary: draft.hasActiveFilters ? L("Reset") : nil) { draft.reset() }
        case .category:
            button(secondary: draft.categoryCount > 0 ? Lx("Hapus", en: "Clear") : nil) {
                draft.expenseCategoryIds = []
                draft.incomeCategoryIds = []
            }
        case .range:
            button(note: draft.datePreset == nil ? draft.rangeLabel() : nil)
        case .type, .recorder, .dates:
            Color.clear.frame(height: 0)
        }
    }

    private func button(secondary: String? = nil, note: String? = nil, onSecondary: @escaping () -> Void = {}) -> some View {
        let found = isLoading ? 0 : count(draft)
        return SmartSheetFooter(primary: found > 0 || isLoading ? L("Tampilkan %lld transaksi", found) : L("Tidak ada hasil"),
                                isBusy: isLoading, isEnabled: found > 0, secondary: secondary, note: note, onPrimary: {
            onApply(draft)
            dismiss()
        }, onSecondary: onSecondary)
        .contentTransition(.numericText())
    }

    // MARK: Rows

    private func row(_ title: String, value: String? = nil, unset: String, to page: Page) -> some View {
        row(title, value: value, unset: unset) { go(page) }
    }

    private func row(_ title: String, value: String?, unset: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).scaledFont(16)
                Spacer(minLength: 12)
                Text(value ?? unset)
                    .scaledFont(16, weight: value == nil ? .regular : .medium)
                    .foregroundStyle(value == nil ? Color.appTextSecondary : Color.appPrimaryText)
                    .lineLimit(1)
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.appTextTertiary)
            }
            .line()
        }
        .buttonStyle(RowPressStyle())
    }

    private func option(_ title: String, isPicked: Bool, avatar: AnyView? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                avatar
                Text(title).scaledFont(16, weight: isPicked ? .semibold : .regular)
                Spacer(minLength: 12)
                if isPicked {
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.appPrimary)
                }
            }
            .line()
        }
        .buttonStyle(RowPressStyle())
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    private var main: some View {
        VStack(spacing: 0) {
            row(L("Jenis"), value: draft.transactionTypes.first.map(TransactionFilter.typeLabel), unset: L("Semua"), to: .type)
            row(L("Kategori"), value: draft.categoryLabel { id in categories.first { $0.id == id }?.name }, unset: L("Semua"), to: .category)
            row(Lx("Dompet", en: "Wallet"), value: draft.accountId.flatMap { id in accounts.first { $0.id == id }?.name }, unset: L("Semua")) { showsWallets = true }
            if !members.isEmpty {
                row(L("Dicatat oleh"), value: draft.recorderId.flatMap { id in members.first { isMember($0, id) } }.map(name), unset: L("Semua"), to: .recorder)
            }
            row(L("Tanggal"), value: draft.dateLabel(), unset: L("Kapan saja"), to: .dates)
            Toggle(isOn: $draft.recurringOnly) { Text(L("Hanya yang berulang")).scaledFont(16) }
                .tint(.appPrimary)
                .line(isLast: true)
        }
    }

    private var types: some View {
        VStack(spacing: 0) {
            option(L("Semua"), isPicked: draft.transactionTypes.isEmpty) { draft.transactionTypes = []; go(.main) }
            ForEach([Transaction.TransactionType.income, .expense, .transfer], id: \.self) { type in
                option(TransactionFilter.typeLabel(type), isPicked: draft.transactionTypes == [type]) { draft.transactionTypes = [type]; go(.main) }
            }
        }
    }

    private func isMember(_ member: WorkspaceMember, _ id: String) -> Bool { member.profileId.uuidString.lowercased() == id.lowercased() }
    private func name(_ member: WorkspaceMember) -> String { member.isMe ? Lx("Kamu", en: "You") : member.name }

    private var recorders: some View {
        VStack(spacing: 0) {
            option(L("Semua anggota"), isPicked: draft.recorderId == nil,
                   avatar: AnyView(Image(systemName: "person.2").font(.system(size: 14)).foregroundStyle(Color.appTextSecondary)
                       .frame(width: 32, height: 32).background(Color.appSheetField, in: Circle()))) { draft.recorderId = nil; go(.main) }
            ForEach(members) { member in
                option(name(member), isPicked: draft.recorderId.map { isMember(member, $0) } ?? false, avatar: AnyView(MemberAvatar(member: member, size: 32))) {
                    draft.recorderId = member.profileId.uuidString.lowercased()
                    go(.main)
                }
            }
        }
    }

    private var dates: some View {
        VStack(spacing: 0) {
            option(L("Kapan saja"), isPicked: !draft.hasDates) { draft.setDates(nil); go(.main) }
            ForEach(TransactionFilter.DatePreset.allCases, id: \.self) { preset in
                option(preset.title, isPicked: draft.datePreset == preset) { draft.setDates(preset); go(.main) }
            }
            row(L("Pilih rentang"), value: draft.datePreset == nil ? draft.rangeLabel() : nil, unset: "", to: .range)
        }
    }

    private var range: some View {
        RangeCalendar(from: draft.datePreset == nil ? draft.dateFrom : nil, to: draft.datePreset == nil ? draft.dateTo : nil) { day in
            UISelectionFeedbackGenerator().selectionChanged()
            isRangeOpen = draft.tapRange(day, isOpen: isRangeOpen)
        }
        .padding(.horizontal, 24)
    }

    // MARK: Categories

    private var categoryGrid: some View {
        // the grid scrolls inside the sheet, so the button under it stays in reach
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                group(L("Pengeluaran"), categories.filter { $0.type == .expense }, ids: $draft.expenseCategoryIds)
                group(L("Pemasukan"), categories.filter { $0.type == .income }, ids: $draft.incomeCategoryIds)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { gridHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .frame(height: min(gridHeight == 0 ? .infinity : gridHeight, UIScreen.main.bounds.height * 0.52))
    }

    @ViewBuilder private func group(_ title: String, _ items: [Category], ids: Binding<Set<String>>) -> some View {
        if !items.isEmpty {
            Text(title).font(.app(13)).foregroundStyle(Color.appTextSecondary)
                .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 10)
                .accessibilityAddTraits(.isHeader)
            if typeSize.isAccessibilitySize {
                ForEach(items) { item in
                    option(item.name, isPicked: ids.wrappedValue.contains(item.id)) { ids.wrappedValue.formSymmetricDifference([item.id]) }
                }
            } else {
                Grid(alignment: .top, horizontalSpacing: 6, verticalSpacing: 14) {
                    ForEach(Array(stride(from: 0, to: items.count, by: 4)), id: \.self) { first in
                        GridRow {
                            ForEach(0..<4, id: \.self) { column in
                                if items.indices.contains(first + column) {
                                    tile(items[first + column], ids: ids)
                                } else {
                                    Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 12)
            }
        }
    }

    private func tile(_ category: Category, ids: Binding<Set<String>>) -> some View {
        let isPicked = ids.wrappedValue.contains(category.id)
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            ids.wrappedValue.formSymmetricDifference([category.id])
        } label: {
            VStack(spacing: 7) {
                Image(systemName: category.icon ?? "tag").font(.system(size: 20))
                    .foregroundStyle(isPicked ? Color.appBackground : Color.appText)
                    .frame(width: 54, height: 54)
                    .background(isPicked ? Color.appText : Color.appSheetField, in: Circle())
                Text(category.name).font(.app(12, weight: isPicked ? .semibold : .regular))
                    .multilineTextAlignment(.center).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .top)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }
}

private extension View {
    /// A row of the sheet: 52 high with a hairline under it.
    func line(isLast: Bool = false) -> some View {
        frame(minHeight: 52)
            .contentShape(Rectangle())
            .overlay(alignment: .bottom) { if !isLast { Rectangle().fill(Color.appSeparator).frame(height: 1) } }
            .padding(.horizontal, 24)
    }
}

/// A month with a range marked in it: the first tap is its start, the second its end. Days to come can't be picked.
struct RangeCalendar: View {
    let from: Date?
    let to: Date?
    let onTap: (Date) -> Void

    @State private var month: Date
    private var calendar: Calendar { .current }

    init(from: Date?, to: Date?, onTap: @escaping (Date) -> Void) {
        self.from = from
        self.to = to
        self.onTap = onTap
        _month = State(initialValue: TransactionStore.monthStart(to ?? Date()))
    }

    /// The month's days, with nil before the 1st up to Monday and after the last day up to Sunday.
    private var weeks: [[Date?]] {
        let count = calendar.range(of: .day, in: .month, for: month)?.count ?? 30
        let lead = (calendar.component(.weekday, from: month) + 5) % 7
        var cells: [Date?] = Array(repeating: nil, count: lead)
        cells += (0..<count).map { calendar.date(byAdding: .day, value: $0, to: month) }
        cells += Array(repeating: nil, count: (7 - cells.count % 7) % 7)
        return stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<$0 + 7]) }
    }

    var body: some View {
        let today = calendar.startOfDay(for: Date())
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text(TransactionDates.formatter("MMMM yyyy").string(from: month)).font(.app(16, weight: .semibold))
                Spacer()
                arrow("chevron.left", L("Bulan sebelumnya"), -1)
                arrow("chevron.right", L("Bulan berikutnya"), 1)
                    .disabled(calendar.isDate(month, equalTo: today, toGranularity: .month))
                    .padding(.trailing, -14)
            }
            HStack(spacing: 0) {
                ForEach(StatistikMoney.weekdays.indices, id: \.self) { index in
                    Text(StatistikMoney.weekdays[index].short).font(.app(12)).foregroundStyle(Color.appTextSecondary).frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, 6)
            .accessibilityHidden(true)
            VStack(spacing: 2) {
                ForEach(weeks.indices, id: \.self) { row in
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { column in
                            if let day = weeks[row][column] { cell(day, today: today) } else { Color.clear.frame(maxWidth: .infinity, maxHeight: 42) }
                        }
                    }
                    .frame(height: 42)
                }
            }
        }
    }

    private func arrow(_ icon: String, _ label: String, _ offset: Int) -> some View {
        Button { month = calendar.date(byAdding: .month, value: offset, to: month) ?? month } label: {
            Image(systemName: icon).font(.system(size: 15, weight: .semibold)).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
        .accessibilityLabel(label)
    }

    private func cell(_ day: Date, today: Date) -> some View {
        let isStart = day == from, isEnd = day == to
        let isInside = from.map { day >= $0 } == true && to.map { day <= $0 } == true
        let isEdge = isStart || isEnd
        let left: CGFloat = isStart ? 11 : 0, right: CGFloat = isEnd ? 11 : 0
        return Button { onTap(day) } label: {
            Text("\(calendar.component(.day, from: day))")
                .font(.app(16, weight: isEdge ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(isEdge ? Color.appBackground : day > today ? Color.appTextTertiary : Color.appText)
                .frame(maxWidth: .infinity, minHeight: 42)
                .background {
                    if isInside {
                        UnevenRoundedRectangle(topLeadingRadius: left, bottomLeadingRadius: left, bottomTrailingRadius: right, topTrailingRadius: right)
                            .fill(isEdge ? Color.appText : Color.appSheetField)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(day > today)
        .accessibilityLabel(TransactionDates.formatter("EEEE, d MMMM yyyy").string(from: day))
        .accessibilityAddTraits(isInside ? .isSelected : [])
    }
}
