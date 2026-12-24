import SwiftUI

/// What a tap on the form opens.
enum TransactionField: String, Identifiable {
    case category, account, target, date
    var id: String { rawValue }
}

extension [Category] {
    /// The four pockets under the amount: used most for this type first, then the rest of the user's list.
    func mostUsed(for type: Transaction.TransactionType, in history: [Transaction]) -> [Category] {
        leading(with: mostUsedIds(for: type, in: history))
    }

    /// The same from the categories of anything else, one id per use.
    func mostUsed(among ids: [String]) -> [Category] { leading(with: mostUsedIds(among: ids)) }

    /// The four in the row. One picked outside them takes the last place.
    func pocketRow(with extra: Category?) -> [Category] {
        var row = Array(prefix(4))
        guard let extra, !row.contains(where: { $0.id == extra.id }) else { return row }
        if row.count == 4 { row[3] = extra } else { row.append(extra) }
        return row
    }

    private func leading(with ids: [String]) -> [Category] {
        let top = ids.compactMap { id in first { $0.id == id } }
        return top + filter { item in !top.contains { $0.id == item.id } }.prefix(4 - top.count)
    }

    func mostUsedIds(for type: Transaction.TransactionType, in history: [Transaction]) -> [String] {
        mostUsedIds(among: history.filter { $0.type == type }.compactMap(\.categoryId))
    }

    private func mostUsedIds(among ids: [String]) -> [String] {
        let allowed = Set(map(\.id))
        let counts = ids.filter(allowed.contains)
            .reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        return counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(4).map(\.key)
    }
}

/// The form inside the sheet of the budget page: short to see what the expense did to the budget, full to change it.
/// The amount, its pocket and the sentence stay where they are; everything else folds away around them.
struct TransactionGlance {
    let isShort: Bool
    /// The short sheet's title.
    let title: String
    /// nil once something that changes it is being edited: the pocket and the sentence then follow `outlook`.
    let share: BudgetCourse.Share?
    /// nil when the transaction can only be read.
    let onOpen: (() -> Void)?
    /// Height of everything that scrolls.
    let onHeight: (CGFloat) -> Void
}

/// The page both Tambah and Detail transaksi are made of: type, amount with its pocket, one sentence, categories (or the
/// two wallets of a transfer), wallet and date, note. What comes under the note is each page's own.
struct TransactionForm<More: View>: View {
    let isClosing: Bool
    /// The types to choose from; empty shows `title` instead.
    let types: [Transaction.TransactionType]
    var title = ""
    let outlook: TransactionOutlook
    let amount: Int
    var sign = ""
    let isTyping: Bool
    let category: Category?
    /// The four used most for this type.
    let frequent: [Category]
    let dateText: String
    @Binding var note: String
    var noteFocused: FocusState<Bool>.Binding
    var isReadOnly = false
    /// Replaces the sentence once saved, e.g. the next date of a recurring bill.
    var doneText: Text?
    /// A stored transfer shows what moved, not the balances.
    var showsMovedAmounts = false
    var amountShake: CGFloat = 0
    var categoryShake: CGFloat = 0
    /// Only in the budget page's sheet; nil is the normal page.
    var glance: TransactionGlance?
    let onLeave: () -> Void
    var onType: (Transaction.TransactionType) -> Void = { _ in }
    var onAmount: (() -> Void)?
    var onCategory: (Category) -> Void = { _ in }
    var onSwap: (() -> Void)?
    let onOpen: (TransactionField) -> Void
    @ViewBuilder var more: More

    @AppStorage("isBalanceVisible") private var isBalanceVisible = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragX: CGFloat = 0
    /// A category picked in the sheet keeps the fourth place while the page is open.
    @State private var guest: Category?
    /// The pocket in the sheet starts at what was left before the expense and drops once.
    @State private var hasPoured = false

    private var type: Transaction.TransactionType { outlook.type }
    private var isTransfer: Bool { type == .transfer }
    private var isDone: Bool { outlook.isDone }
    private var isShort: Bool { glance?.isShort == true }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    hero
                    if type != .adjustment {
                        sentence
                            .font(.app(15))
                            .foregroundStyle(Color.appTextSecondary)
                            .lineSpacing(2)
                            .monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 42, alignment: .topLeading)
                            .padding(.top, 10)
                            .accessibilityActions { openAction }
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        if isTransfer {
                            TransferWallets(outlook: outlook, isVisible: isBalanceVisible, showsMoved: showsMovedAmounts,
                                            isReadOnly: isReadOnly, onSwap: onSwap) { onOpen($0 ? .account : .target) }
                                .padding(.top, 10)
                        } else if isReadOnly {
                            // an adjustment is already named in the title
                            if let category, type != .adjustment { readOnlyCategory(category).padding(.top, 6).folded(glance?.isShort) }
                        } else {
                            categoryRow.offset(x: categoryShake).padding(.top, 10).folded(glance?.isShort)
                        }
                        fields.padding(.top, 12)
                        more
                    }
                    .opacity(isDone ? 0 : 1)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.25), value: isDone)
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
                // exactly as wide as the screen: a long note can't make the page scroll sideways
                .containerRelativeFrame(.horizontal)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { glance?.onHeight($0) }
                .animation(reduceMotion ? nil : .settle(0.42), value: isShort)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .disabled(isDone)
        .task {
            guard glance != nil else { return }
            try? await Task.sleep(for: .milliseconds(250))
            hasPoured = true
        }
        .onChange(of: category?.id, initial: true) { _, _ in
            if let category, !frequent.contains(where: { $0.id == category.id }) { guest = category }
        }
    }

    // MARK: Type

    private var topBar: some View {
        ZStack {
            // a sheet closes by dragging it down
            if glance == nil { HStack {
                Button(action: onLeave) {
                    Image(systemName: isClosing ? "xmark" : "chevron.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.appText)
                        .frame(width: 44, height: 44)
                        .glassCircle()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isClosing ? L("Tutup") : L("Kembali"))
                Spacer()
            } }
            Group {
                if types.isEmpty {
                    Text(title).font(.app(17, weight: .semibold)).foregroundStyle(Color.appText).accessibilityAddTraits(.isHeader)
                } else {
                    TransactionTypeTabs(types: types, selected: type, onPick: onType)
                }
            }
            .opacity(isShort ? 0 : 1)
            .allowsHitTesting(!isShort)
            .accessibilityHidden(isShort)
            if let glance {
                Text(glance.title).font(.app(17, weight: .semibold)).foregroundStyle(Color.appText).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityActions { openAction }
                    .opacity(isShort ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(!isShort)
            }
        }
        .frame(minHeight: 44)
        .animation(.easeOut(duration: 0.2), value: isShort)
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    @ViewBuilder private var openAction: some View {
        if isShort, let open = glance?.onOpen { Button(L("Ubah transaksi"), action: open) }
    }

    /// Swiping the amount goes to the type next to it; the first and last ones resist.
    private var typeSwipe: some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { value in
                guard let index = types.firstIndex(of: type), abs(value.translation.width) > abs(value.translation.height) else { return }
                let dx = value.translation.width
                dragX = (index == 0 && dx > 0) || (index == types.count - 1 && dx < 0) ? dx * 0.3 : dx
            }
            .onEnded { _ in
                let dx = dragX
                withAnimation(reduceMotion ? nil : .settle(0.46)) { dragX = 0 }
                guard let index = types.firstIndex(of: type), abs(dx) > 40 else { return }
                let next = dx < 0 ? index + 1 : index - 1
                if types.indices.contains(next) { onType(types[next]) }
            }
    }

    // MARK: Amount

    private var hero: some View {
        HStack(alignment: .center, spacing: 12) {
            number
                .offset(x: amountShake)
                .animation(.easeOut(duration: 0.06), value: amountShake)
                .contentShape(Rectangle())
                // a tap, not a Button: a swipe that starts on the amount still switches the type
                .onTapGesture { onAmount?() }
                .accessibilityActions { openAction }
            Spacer(minLength: 0)
            if let bigPocket {
                Button { onOpen(.category) } label: { bigPocket.contentShape(Rectangle()) }
                    .buttonStyle(PressScaleStyle())
                    .disabled(isReadOnly)
                    .keyframeAnimator(initialValue: 1.0, trigger: isDone) { view, scale in
                        view.scaleEffect(reduceMotion ? 1 : scale)
                    } keyframes: { _ in
                        CubicKeyframe(0.86, duration: 0.12)
                        SpringKeyframe(1, duration: 0.5, spring: .bouncy)
                    }
                    .accessibilityLabel(category.map { L("Kategori %@", $0.name) } ?? L("Pilih kategori"))
                    .accessibilityRemoveTraits(isShort ? .isButton : [])
            }
        }
        .offset(x: dragX * 0.3)
        .frame(minHeight: 72)
        .contentShape(Rectangle())
        .simultaneousGesture(typeSwipe, including: types.isEmpty || isDone ? .subviews : .all)
        .allowsHitTesting(!isShort)
    }

    private var number: some View {
        let isIncome = type == .income
        return FormAmount(amount: amount, sign: isIncome && amount > 0 ? "+" : sign, tint: isIncome ? .appPrimaryText : nil, isTyping: isTyping, hidesCursor: isDone)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Nominal Rp%@", amount.formatted()))
        .accessibilityAddTraits(onAmount == nil ? [] : .isButton)
    }

    private var bigPocket: AnyView? {
        switch type {
        case .expense: AnyView(glance?.share.map(sharePocket) ?? outlook.pocket(for: category, width: 72))
        case .income: AnyView(IncomePocket(card: outlook.account?.walletColor ?? .appBorder, isIn: amount > 0))
        default: nil
        }
    }

    private func sharePocket(_ share: BudgetCourse.Share) -> BudgetPocket {
        let before = BudgetFigures(amount: share.limit, spent: share.before, isVisible: true)
        let after = BudgetFigures(amount: share.limit, spent: share.after, isVisible: true)
        return BudgetPocket(icon: category.map { $0.icon ?? "tag" }, left: hasPoured || reduceMotion ? after.left : before.left, color: after.color,
                            width: 72, duration: 0.7, usedFrom: before.left)
    }

    // MARK: Sentence

    private var sentence: Text {
        if let share = glance?.share { return share.text(category: category?.name ?? "", isVisible: isBalanceVisible) }
        let text = outlook.text(category: category?.name ?? "", isVisible: isBalanceVisible)
        return isDone ? Text.strong(L("Tersimpan.")) + Text(verbatim: " ") + (doneText ?? text) : text
    }

    // MARK: Categories

    private var shownCategories: [Category] {
        let isOutside = category.map { picked in !frequent.prefix(4).contains { $0.id == picked.id } } ?? false
        let extra = isOutside ? category : guest
        return frequent.pocketRow(with: extra?.type == (type == .income ? .income : .expense) ? extra : nil)
    }

    private var categoryRow: some View {
        CategoryPockets(categories: shownCategories, selectedId: category?.id, onPick: onCategory, onMore: { onOpen(.category) }) { item in
            type == .income ? BudgetPocket(icon: item.icon ?? "tag", left: 1, color: .appPrimary, width: 50, duration: 0.35) : outlook.pocket(for: item, width: 50)
        }
        .animation(.easeOut(duration: 0.06), value: categoryShake)
    }

    private func readOnlyCategory(_ category: Category) -> some View {
        HStack(spacing: 10) {
            CategorySwatch(category: category)
            Text(category.name).font(.app(16, weight: .medium)).foregroundStyle(Color.appText).lineLimit(1)
        }
        .frame(minHeight: 46)
    }

    // MARK: Wallet, date, note

    private var fields: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                if !isTransfer {
                    field(outlook.account?.name ?? L("Pilih"), .account) { WalletSwatch(account: outlook.account, width: 20, height: 14) }
                    Spacer(minLength: 0)
                }
                field(dateText, .date) { Image(systemName: "calendar").font(.system(size: 17)).foregroundStyle(Color.appTextSecondary) }
                    // a long wallet name gives way first
                    .layoutPriority(1)
                if isTransfer { Spacer(minLength: 0) }
            }
            if !isReadOnly || !note.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "pencil").font(.system(size: 17))
                        .foregroundStyle(noteFocused.wrappedValue ? Color.appPrimary : .appTextSecondary)
                        .frame(width: 22)
                    if isReadOnly {
                        Text(note).padding(.vertical, 12)
                    } else {
                        TextField(L("Tulis catatan"), text: $note)
                            .submitLabel(.done)
                            .focused(noteFocused)
                            .onSubmit { noteFocused.wrappedValue = false }
                            .frame(maxHeight: .infinity)
                    }
                }
                .font(.app(16, weight: .medium))
                .foregroundStyle(Color.appText)
                .frame(minHeight: 46)
                .folded(glance?.isShort)
            }
        }
    }

    private func field(_ value: String, _ kind: TransactionField, @ViewBuilder icon: () -> some View) -> some View {
        Button { onOpen(kind) } label: {
            HStack(spacing: 10) {
                icon().frame(width: 22)
                Text(value).font(.app(16, weight: .medium)).foregroundStyle(Color.appText).monospacedDigit().lineLimit(1)
                if !isReadOnly, !isShort {
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.appTextTertiary)
                }
            }
            .frame(minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // not `.disabled`: that greys out text that is only there to be read
        .allowsHitTesting(!isReadOnly && !isShort)
        .accessibilityRemoveTraits(isReadOnly || isShort ? .isButton : [])
    }
}

// MARK: - Type

/// Keluar, Masuk, Transfer: words with a stitched line under the chosen one.
struct TransactionTypeTabs: View {
    let types: [Transaction.TransactionType]
    let selected: Transaction.TransactionType
    let onPick: (Transaction.TransactionType) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var stitch

    var body: some View {
        HStack(spacing: 4) { ForEach(types, id: \.self) { button($0) } }
            .animation(reduceMotion ? nil : .settle(0.3), value: selected)
    }

    private func button(_ item: Transaction.TransactionType) -> some View {
        let isOn = item == selected
        return Button { onPick(item) } label: {
            Text(Self.name(item))
                .font(.app(16, weight: isOn ? .semibold : .medium))
                .foregroundStyle(isOn ? Color.appText : .appTextSecondary)
                .overlay(alignment: .bottom) {
                    if isOn {
                        DashedLine().stroke(Color.appPrimary, style: StrokeStyle(lineWidth: 2.5, dash: [6, 4]))
                            .frame(height: 2.5)
                            .matchedGeometryEffect(id: "stitch", in: stitch)
                            .offset(y: 6)
                    }
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private static func name(_ type: Transaction.TransactionType) -> String {
        switch type {
        case .expense: Lx("Keluar", en: "Out")
        case .income: Lx("Masuk", en: "In")
        default: L("Transfer")
        }
    }
}

// MARK: - Amount and categories

extension TransactionOutlook {
    /// The pocket of an expense category: what its budget still holds after this expense.
    func pocket(for category: Category?, width: CGFloat, plainFill: Color = .appFill) -> BudgetPocket {
        let icon = category.map { $0.icon ?? "tag" }
        guard let use = budgetUse else {
            return BudgetPocket(icon: icon, left: 0, color: .appPrimary, width: width, duration: 0.35, isPlain: true, plainFill: plainFill)
        }
        let figures = BudgetFigures(amount: use.amount, spent: use.spent, isVisible: true)
        return BudgetPocket(icon: icon, left: figures.left, color: figures.color, width: width, duration: 0.35)
    }
}

/// The thin number at the top of a form: the longer, the smaller, so the pocket beside it keeps its place.
struct FormAmount: View {
    let amount: Int
    var sign = ""
    /// nil is ink, with a grey Rp and a grey zero.
    var tint: Color?
    let isTyping: Bool
    var hidesCursor = false
    /// nil follows the steps of the form pages.
    var fixedSize: CGFloat?

    var body: some View {
        let size: CGFloat = fixedSize ?? (amount >= 100_000_000 ? 36 : amount >= 10_000_000 ? 41 : amount >= 1_000_000 ? 46 : 54)
        HStack(alignment: .top, spacing: 0) {
            Text(sign + "Rp")
                .font(.app(size < 36 ? 16 : 21)).foregroundStyle(tint ?? .appTextSecondary)
                // keeps Rp at the top of the digits when they get much smaller
                .padding(.top, size < 41 && fixedSize != nil ? 31 - size * 0.42 : 9).padding(.trailing, 4)
            HStack(spacing: 3) {
                Text(Double(amount).formattedAsDigits())
                    .font(.app(size, weight: .ultraLight))
                    .tracking(-2.2)
                    .foregroundStyle(amount == 0 ? Color.appTextTertiary : tint ?? .appText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText())
                if isTyping { AmountCursor().opacity(hidesCursor ? 0 : 1) }
            }
            .frame(height: 62)
        }
        .monospacedDigit()
    }
}

/// Up to four categories as pockets of 50, and "Lainnya". The picked one stands 4 higher in the pocket its form gives it.
struct CategoryPockets: View {
    let categories: [Category]
    let selectedId: String?
    let onPick: (Category) -> Void
    let onMore: () -> Void
    var width: CGFloat = 50
    var plainFill = Color.appFill
    /// Goes up to make the pockets jump one after another, to ask for a category.
    var hop = 0
    let picked: (Category) -> BudgetPocket
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(categories.enumerated()), id: \.element.id) { index, item in
                let isOn = item.id == selectedId
                button(isOn ? picked(item) : BudgetPocket(icon: item.icon ?? "tag", left: 0, color: .appPrimary, width: width, isPlain: true, plainFill: plainFill),
                       item.name, isOn: isOn, place: index) { onPick(item) }
            }
            button(BudgetPocket(icon: "chevron.down", left: nil, color: .appPrimary, width: width), moreName, isOn: false, place: categories.count, action: onMore)
                .accessibilityLabel(L("Semua kategori"))
            ForEach(min(categories.count, 4)..<4, id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
        }
        .padding(.horizontal, -10)
    }

    /// A category of the user's own may be called "Lainnya" too.
    private var moreName: String {
        let name = Lx("Lainnya", en: "More")
        return categories.contains { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame } ? L("Semua") : name
    }

    private func button(_ pocket: BudgetPocket, _ name: String, isOn: Bool, place: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: width < 50 ? 4 : 7) {
                pocket.offset(y: isOn ? -4 : 0)
                    .keyframeAnimator(initialValue: CGFloat(0), trigger: hop) { view, y in
                        view.offset(y: reduceMotion ? 0 : y)
                    } keyframes: { _ in
                        LinearKeyframe(0, duration: 0.01 + 0.055 * Double(place))
                        CubicKeyframe(-9, duration: 0.17)
                        CubicKeyframe(0, duration: 0.21)
                    }
                Text(name)
                    .font(.app(12, weight: isOn ? .semibold : .regular))
                    .foregroundStyle(isOn ? Color.appText : .appTextSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.horizontal, 2)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 4)
            .contentShape(Rectangle())
            .animation(reduceMotion ? nil : .settle(0.3), value: isOn)
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Folding

private struct Folded: ViewModifier {
    let isFolded: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isFolded ? 0 : 1)
            .animation(.easeOut(duration: 0.25), value: isFolded)
            .frame(height: isFolded ? 0 : nil, alignment: .top)
            // up and down only: the category row reaches past the page margin
            .mask { Rectangle().padding(.horizontal, -24) }
            .allowsHitTesting(!isFolded)
            .accessibilityHidden(isFolded)
    }
}

extension View {
    /// Closed to no height, or open. nil leaves the view as it is.
    @ViewBuilder func folded(_ isFolded: Bool?) -> some View {
        if let isFolded { modifier(Folded(isFolded: isFolded)) } else { self }
    }
}

// MARK: - Ulangi and Cicil

/// Two text buttons for an expense: a recurring bill or a 0% installment. One turns the other off.
struct TransactionPlanButtons: View {
    let frequency: CardSubscription.Frequency?
    let months: Int
    /// nil leaves the installment out: only a card can split a purchase.
    let installmentText: String?
    let date: Date
    let onRepeat: () -> Void
    let onInstallment: () -> Void

    var body: some View {
        HStack(spacing: 26) {
            button("repeat", repeatText, isOn: frequency != nil, isDimmed: months > 0) {
                if months > 0 { ToastCenter.shared.show(L("Matikan cicilan dulu"), icon: .error) } else { onRepeat() }
            }
            if let installmentText {
                button("chart.pie", installmentText, isOn: months > 0, isDimmed: frequency != nil) {
                    if frequency != nil { ToastCenter.shared.show(L("Matikan berulangnya dulu"), icon: .error) } else { onInstallment() }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var repeatText: String {
        guard let frequency else { return L("Ulangi") }
        return (frequency == .yearly ? L("Tiap tahun") : L("Tiap bulan")) + ", "
            + RepeatChoiceSheet.shortDate(RepeatChoiceSheet.nextDate(from: date, frequency), frequency)
    }

    private func button(_ icon: String, _ text: String, isOn: Bool, isDimmed: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 16))
                Text(text).font(.app(15, weight: isOn ? .semibold : .regular)).monospacedDigit().lineLimit(1)
            }
            .foregroundStyle(isOn ? Color.appPrimaryText : isDimmed ? .appTextTertiary : .appTextSecondary)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Transfer

/// The two wallets of a transfer as cards, and the button between them that turns the direction around.
struct TransferWallets: View {
    let outlook: TransactionOutlook
    let isVisible: Bool
    let showsMoved: Bool
    let isReadOnly: Bool
    /// nil: only an arrow, nothing to swap.
    let onSwap: (() -> Void)?
    /// A low card with only the names; an empty side is an outline. nil is the full card with balances.
    var compactHeight: CGFloat?
    /// true for the wallet the money leaves.
    let onPick: (Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Side: Identifiable {
        let isSource: Bool
        let wallet: Account?
        var id: String { wallet?.id ?? (isSource ? "from" : "to") }
    }

    private var canSwap: Bool {
        guard let from = outlook.account, let to = outlook.target else { return false }
        return WalletRules.canTransfer(from: to, to: from)
    }

    var body: some View {
        HStack(spacing: 8) {
            ForEach([Side(isSource: true, wallet: outlook.account), Side(isSource: false, wallet: outlook.target)]) { card($0) }
        }
        .overlay {
            if let onSwap {
                Button { withAnimation(reduceMotion ? nil : .settle(0.36)) { onSwap() } } label: {
                    knob("arrow.left.arrow.right", size: 44).opacity(canSwap ? 1 : 0.6)
                }
                .buttonStyle(PressScaleStyle())
                .disabled(!canSwap)
                .accessibilityLabel(L("Tukar arah"))
            } else {
                knob("chevron.right", size: 36).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }

    private func knob(_ symbol: String, size: CGFloat) -> some View {
        Image(systemName: symbol).font(.system(size: size * 0.38, weight: .semibold))
            .foregroundStyle(Color(hex: "1C1C1E").opacity(canSwap || onSwap == nil ? 1 : 0.35))
            .frame(width: size, height: size)
            .background(.white, in: Circle())
    }

    private func card(_ side: Side) -> some View {
        let isOutline = compactHeight != nil && side.wallet == nil
        let color = side.wallet?.walletColor ?? (isOutline ? .clear : .appFill)
        let ink = side.wallet == nil ? (isOutline ? Color.appTextSecondary : .appText) : color.isLight ? Color(hex: "1C1C1E") : .white
        return Button { onPick(side.isSource) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(side.isSource ? L("Dari") : L("Ke")).font(.app(13)).opacity(0.8)
                Text(side.wallet?.name ?? (isOutline ? L("Pilih dompet") : L("Pilih")))
                    .font(.app(16, weight: isOutline ? .medium : .semibold)).lineLimit(compactHeight == nil ? 2 : 1).multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                if let wallet = side.wallet, compactHeight == nil {
                    if !showsMoved { Text(label(wallet)).font(.app(12)).opacity(0.8) }
                    Text(value(wallet, isSource: side.isSource))
                        .font(.app(15, weight: .semibold))
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                        .contentTransition(.numericText())
                }
            }
            .foregroundStyle(ink)
            .padding(.vertical, compactHeight == nil ? 14 : 10)
            .padding(.leading, side.isSource ? 16 : 30)
            .padding(.trailing, side.isSource ? 26 : 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: compactHeight ?? 122)
            .background(color, in: RoundedRectangle(cornerRadius: 18))
            .overlay { if isOutline { RoundedRectangle(cornerRadius: 18).strokeBorder(Color.appBorder, lineWidth: 1.5) } }
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(PressScaleStyle())
        .disabled(isReadOnly)
        .accessibilityElement(children: .combine)
    }

    private func label(_ wallet: Account) -> String {
        let isAfter = outlook.amount > 0
        return wallet.isCreditCard ? (isAfter ? L("Utang jadi") : L("Utang")) : (isAfter ? L("Saldo jadi") : L("Saldo"))
    }

    private func value(_ wallet: Account, isSource: Bool) -> String {
        if showsMoved { return (isSource ? "−Rp" : "+Rp") + outlook.amount.formattedAsDigits() }
        let after = outlook.balanceAfter(wallet)
        return TransactionOutlook.money(wallet.isCreditCard ? max(-after, 0) : after, isVisible: isVisible)
    }
}

// MARK: - Income pocket

/// A green pocket with the receiving wallet's card above it; the card slides in once there is an amount.
struct IncomePocket: View {
    let card: Color
    let isIn: Bool
    var width: CGFloat = 72
    /// What the pocket lies on, for the line that separates it from the card.
    var surface = Color.appBackground
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5).fill(card)
                .overlay(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: 1.5).fill(.white.opacity(0.6)).frame(width: 9, height: 6).offset(x: 5, y: 6)
                }
                .frame(width: 46, height: 34)
                .offset(x: 9, y: isIn ? 4 : -2)
                .animation(reduceMotion ? nil : .settle(0.35), value: isIn)
            PocketOutline().fill(Color.appPrimary)
                .overlay { PocketOutline().stroke(surface, lineWidth: 1.5) }
                .frame(width: 64, height: 49)
                .offset(y: 14)
            DashedLine().stroke(Color.appStitch, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 4]))
                .frame(width: 46, height: 2)
                .offset(x: 9, y: 21)
            Image(systemName: "arrow.down").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                .frame(width: 64).offset(y: 30)
        }
        .frame(width: 64, height: 64, alignment: .topLeading)
        .scaleEffect(width / 64)
        .frame(width: width, height: width)
        .accessibilityHidden(true)
    }
}

// MARK: - The sentence in words

extension Text {
    static func strong(_ text: String, _ color: Color = .appText) -> Text {
        Text(verbatim: text).fontWeight(.semibold).foregroundStyle(color)
    }
}

extension BudgetCourse.Share {
    func text(category: String, isVisible: Bool) -> Text {
        let part: (Int) -> String = { $0 == 0 ? L("kurang dari 1%") : "\($0)%" }
        switch line {
        case .alreadyOver(let over):
            return .filling(L("Budget sudah lewat %1$@ sebelum ini."), (TransactionOutlook.money(over, isVisible: isVisible), true))
        case .alreadyUsedUp:
            return Text(L("Budget sudah habis sebelum ini."))
        case .tips(let percent):
            // the end has its own colour, so it is put in apart from the percentage
            let halves = L("Memakai %1$@, lalu %2$@.").components(separatedBy: "%2$@")
            return .filling(halves[0], (part(percent), true)) + .strong(L("budgetnya lewat"), .appError) + Text(verbatim: halves.last ?? "")
        case .uses(let percent):
            return .filling(L("Memakai %1$@ dari budget %2$@."), (part(percent), true), (category, false))
        }
    }
}

extension TransactionOutlook {
    static func money(_ value: Double, isVisible: Bool) -> String {
        (value < 0 ? "−Rp" : "Rp") + (isVisible ? abs(value).formattedAsDigits() : hiddenAmount)
    }

    func text(category: String, isVisible: Bool) -> Text {
        let wallet = account?.name ?? ""
        let money: (Double) -> String = { Self.money($0, isVisible: isVisible) }
        let plain: (String) -> Text = { Text(verbatim: " " + $0) }
        // "after this" only while something is being typed that isn't saved yet
        let isAhead = saved == nil && amount > 0 && !isDone
        let stillSaves = plain(L("Tetap bisa disimpan."))
        let notExpense = plain(L("Tidak dihitung sebagai pengeluaran."))

        switch line {
        case .none:
            return Text(verbatim: "")
        case .pickCategory:
            return .strong(L("Pilih kategorinya dulu."), .appWarning)
        case .overLimit(let left):
            return .strong(L("Melebihi sisa limit %1$@", wallet), .appWarning) + plain(money(left) + ".") + stillSaves
        case .belowZero(let after):
            return .strong(L("Saldo %1$@ jadi %2$@.", wallet, money(after)), .appWarning) + stillSaves
        case .dayLeft(let left):
            return .filling(isAhead ? L("%1$@ masih bisa pakai %2$@ setelah ini.") : L("%1$@ masih bisa pakai %2$@."),
                            (TransactionDates.dayName(date, weekday: false), false), (money(left), true))
        case .dayOver(let over):
            return .strong(L("Lewat %@", money(over)), .appWarning) + plain(L("dari budget %@.", TransactionDates.dayShort(date)))
        case .noBudgets:
            return Text(verbatim: L("Belum ada budget periode ini."))
        case .noCategoryBudget:
            return Text(verbatim: L("Belum ada budget untuk %@.", category))
        case .outsidePeriod:
            return Text(verbatim: L("Tidak mengurangi budget periode ini."))
        case .left(let left):
            return .filling(isAhead ? L("Sisa budget %1$@ %2$@ setelah ini.") : L("Sisa budget %1$@ %2$@."), (category, false), (money(left), true))
        case .over(let over):
            return .filling(L("Budget %1$@ lewat %2$@."), (category, false), (money(over), true), strong: .appError)
        case .balance(let balance, let isNew):
            return .filling(isNew ? L("Saldo %1$@ jadi %2$@.") : L("Saldo %1$@ sekarang %2$@."), (wallet, false), (money(balance), true))
        case .overAsset(let most):
            return .strong(L(account?.isInvestment == true ? "Melebihi nilai %1$@." : "Melebihi saldo %1$@.", wallet), .appError)
                + plain(L("Paling banyak %@.", money(most)))
        case .transferBelowZero:
            return .strong(L("Saldo %1$@ jadi minus.", wallet), .appWarning) + stillSaves
        case .cashAdvance:
            return .strong(L("Tarik tunai dari kartu kredit."), .appWarning) + plain(L("Biasanya ada biaya dan bunga."))
        case .deposit:
            return .strong(L("Setor ke aset") + ".") + notExpense
        case .withdraw:
            return .strong(L("Tarik dari aset") + ".") + plain(L("Tidak dihitung sebagai pemasukan."))
        case .cardBill:
            return .strong(L("Bayar tagihan kartu.")) + notExpense
        case .betweenWallets:
            return Text(verbatim: L("Antar dompet") + ".") + notExpense
        }
    }
}
