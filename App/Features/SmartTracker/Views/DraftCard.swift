import SwiftUI

// MARK: - What a draft still needs

/// One thing to know about a draft. The card says the first one, the sheet lists them all.
struct DraftIssue: Identifiable, Equatable {
    enum Kind { case failed, similar, check, incomplete, expiring }
    let kind: Kind
    /// A whole sentence with its full stop.
    let title: String
    let detail: String
    var id: Kind { kind }

    var color: Color { kind == .failed ? .appError : .appWarning }
    var icon: String {
        switch kind {
        case .failed: "exclamationmark.circle"
        case .similar: "doc.on.doc"
        case .check: "eye"
        case .incomplete: "square.dashed"
        case .expiring: "clock"
        }
    }
}

extension Draft {
    /// What is missing in the order the card shows it, top to bottom.
    var steps: [Missing] { [.amount, .category, .account, .counterparty].filter(missing.contains) }

    /// "Nominal, kategori, dan dompet"; nil when nothing is missing.
    var missingNames: String? {
        guard !steps.isEmpty else { return nil }
        let names = steps.map {
            switch $0 {
            case .amount: L("nominal")
            case .category: Lx("kategori", en: "category")
            case .account: L("dompet")
            case .counterparty: L("dompet tujuan")
            }
        }
        let formatter = ListFormatter()
        formatter.locale = AppLanguage.locale
        let list = formatter.string(from: names) ?? names.joined(separator: ", ")
        return list.prefix(1).uppercased() + list.dropFirst()
    }

    /// Whole days until it is thrown away, only in the last three.
    func daysLeft(now: Date = Date()) -> Int? {
        guard let days = Calendar.current.dateComponents([.day], from: now, to: expiresAt).day, days <= 3 else { return nil }
        return max(days, 1)
    }

    /// Most important first.
    func issues(failure: String?, now: Date = Date()) -> [DraftIssue] {
        var out: [DraftIssue] = []
        if let failure { out.append(.init(kind: .failed, title: L("Gagal menyimpan."), detail: failure)) }
        if let duplicateNote { out.append(.init(kind: .similar, title: L("Mirip transaksi lain."), detail: duplicateNote)) }
        if let note { out.append(.init(kind: .check, title: L("Perlu dicek."), detail: note)) }
        if let missingNames {
            out.append(.init(kind: .incomplete, title: L("%@ belum diisi.", missingNames), detail: L("Tidak bisa disimpan sebelum lengkap.")))
        }
        if let days = daysLeft(now: now) {
            out.append(.init(kind: .expiring, title: days == 1 ? L("Dihapus 1 hari lagi.") : L("Dihapus %lld hari lagi.", days),
                             detail: L("Draf ini dibuang dalam %lld hari jika tidak diproses.", days)))
        }
        return out
    }

    /// The words it was made from. A sentence the reader could not understand lives in the title, not in `rawText`.
    var words: String { (rawText ?? (isUnreadable ? title : "")).trimmingCharacters(in: .whitespacesAndNewlines) }
}

// MARK: - The card

/// A draft as a small Tambah transaksi: the same type tabs, amount with its pocket, one sentence, categories, wallet, date
/// and title. Under the stitched line is where it came from; the buttons at the bottom ignore it or, once complete, save it.
struct DraftCard: View, Equatable {
    /// What the card shows. Compared as a whole, so a swipe over the stack doesn't draw the cards again.
    struct Model: Equatable {
        var draft: Draft
        var accounts: [Account] = []
        var categories: [Category] = []
        /// The four used most for this type.
        var frequent: [Category] = []
        var issues: [DraftIssue] = []
        var reread = DraftSource.Reread.none
        var isReading = false
        var isSaving = false
        /// One of its field sheets is open.
        var isCovered = false
        /// The title is being typed: only what helps to write it stays.
        var isTyping = false
        var isSmall = false
        /// Goes up when `budgets` or `history` were loaded again.
        var version = 0
    }

    let model: Model
    let budgets: [Budget]?
    let history: [Transaction]
    @Binding var title: String
    var titleFocused: FocusState<UUID?>.Binding
    let onOpen: (DraftFieldSheet.Kind) -> Void
    let onEdit: ((inout Draft) -> Void) -> Void
    let onIssues: () -> Void
    let onSource: () -> Void
    let onRead: () -> Void
    let onIgnore: () -> Void
    let onSave: () -> Void

    @AppStorage("isBalanceVisible") private var isBalanceVisible = true
    /// A category picked in the sheet keeps the fourth place after it is let go.
    @State private var guest: Category?
    @State private var hop = 0

    nonisolated static func == (a: DraftCard, b: DraftCard) -> Bool { a.model == b.model }

    private var draft: Draft { model.draft }
    private var isTyping: Bool { model.isTyping }
    private var isSmall: Bool { model.isSmall }
    private var isTransfer: Bool { draft.kind == .transfer || draft.kind == .cardPayment }
    private var amount: Int { Int(draft.amount ?? 0) }
    private var wallet: Account? { model.accounts.first { $0.id == draft.accountId } }
    private var category: Category? { model.categories.first { $0.id == draft.categoryId } }

    private var outlook: TransactionOutlook {
        TransactionOutlook(type: draft.kind.transactionType, amount: Double(amount), date: draft.date, account: wallet,
                           target: isTransfer ? model.accounts.first { $0.id == draft.counterpartyAccountId } : nil,
                           categoryId: draft.categoryId, budgets: budgets, transactions: history)
    }

    var body: some View {
        DraftCardShell(isTyping: isTyping, isSmall: isSmall,
                       source: DraftSource(draft: draft, reread: model.reread, isTyping: isTyping, onOpen: onSource, onRead: onRead),
                       left: .init(title: L("Abaikan"), action: onIgnore), right: save, isBusy: model.isSaving, isCovered: model.isCovered) {
            VStack(alignment: .leading, spacing: 0) {
                if !isTyping { types.frame(height: isSmall ? 42 : 44).padding(.bottom, isSmall ? 4 : 8) }
                hero
                Button(action: hasMoreToSay ? onIssues : fillNext) {
                    sentence
                        .font(.app(isSmall ? 14 : 15))
                        .foregroundStyle(Color.appTextSecondary)
                        .lineSpacing(2)
                        .lineLimit(2)
                        .monospacedDigit()
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, minHeight: isTyping ? 21 : isSmall ? 40 : 42, alignment: .topLeading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .allowsHitTesting(hasMoreToSay || isOnlyIncomplete)
                .accessibilityRemoveTraits(hasMoreToSay || isOnlyIncomplete ? [] : .isButton)
                .accessibilityHint(isOnlyIncomplete ? L("Isi yang kurang") : "")
                .padding(.top, isSmall ? 2 : 4)
                if !isTyping {
                    Group {
                        if isTransfer {
                            TransferWallets(outlook: outlook, isVisible: isBalanceVisible, showsMoved: false, isReadOnly: false, onSwap: nil,
                                            compactHeight: isSmall ? 72 : 84) { onOpen($0 ? .wallet : .target) }
                        } else {
                            pockets
                        }
                    }
                    .padding(.top, isSmall ? 6 : 12)
                }
                fields.padding(.top, isTyping || isSmall ? 6 : 14)
                if !isTyping, draft.kind == .expense { plans }
            }
            .modifier(ReadingPulse(isOn: model.isReading))
            .allowsHitTesting(!model.isReading)
        }
        .onChange(of: category?.id, initial: true) { _, _ in
            if let category, !model.frequent.contains(where: { $0.id == category.id }) { guest = category }
        }
    }

    // MARK: Type

    @ViewBuilder private var types: some View {
        if draft.kind == .cardPayment {
            Button { onOpen(.type) } label: {
                HStack(spacing: 6) {
                    Text(L("Bayar kartu")).font(.app(16, weight: .semibold)).foregroundStyle(Color.appText)
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.appTextTertiary)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            TransactionTypeTabs(types: [.expense, .income, .transfer], selected: draft.kind.transactionType) { picked in
                onEdit { $0.change(to: picked == .income ? .income : picked == .transfer ? .transfer : .expense) }
            }
            .padding(.leading, -10)
        }
    }

    // MARK: Amount

    private var hero: some View {
        let isIncome = draft.kind == .income, width: CGFloat = isTyping ? 50 : isSmall ? 60 : 72
        return HStack(spacing: 12) {
            Button { onOpen(.amount) } label: {
                FormAmount(amount: amount, sign: isIncome && amount > 0 ? "+" : "", tint: isIncome && amount > 0 ? .appPrimaryText : nil,
                           isTyping: false, fixedSize: Self.amountSize(amount, most: isTyping ? 38 : isSmall ? 46 : 54))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Nominal Rp%@", amount.formatted()))
            Spacer(minLength: 0)
            if !isTransfer {
                Button { onOpen(.category) } label: {
                    Group {
                        if isIncome {
                            IncomePocket(card: wallet?.walletColor ?? .appBorder, isIn: amount > 0, width: width, surface: .appCardBackground)
                        } else {
                            outlook.pocket(for: category, width: width, plainFill: .appSheetField)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(PressScaleStyle())
                .accessibilityLabel(category.map { L("Kategori %@", $0.name) } ?? L("Pilih kategori"))
            }
        }
        .frame(height: isTyping ? 56 : isSmall ? 60 : 72)
    }

    /// 54 up to five digits, then a little smaller for each one more, down to 28 for eleven.
    static func amountSize(_ amount: Int, most: CGFloat) -> CGFloat {
        let digits = min(max(String(amount).count, 5), 11)
        return min(54 - 26 * CGFloat(digits - 5) / 6, most)
    }

    // MARK: Sentence

    /// A lone "belum diisi" is already said in full: a tap fills it in instead.
    private var hasMoreToSay: Bool { !model.isReading && model.issues.contains { $0.kind != .incomplete } }
    private var isOnlyIncomplete: Bool { !model.isReading && !hasMoreToSay && !draft.steps.isEmpty }

    private var sentence: Text {
        let issues = model.issues
        if model.isReading { return Text(L("Membaca dengan AI…")) }
        if model.reread == .failed, issues.allSatisfy({ $0.kind == .incomplete }) { return Text(L("AI gagal membaca. Isi sendiri atau coba lagi.")) }
        guard let first = issues.first else {
            let outlook = outlook
            return outlook.line == .none ? Text(L("Siap disimpan.")) : outlook.text(category: category?.name ?? "", isVisible: isBalanceVisible)
        }
        if issues.count > 1 {
            return .strong(first.title, first.color) + Text(verbatim: " ") + .strong(L("%lld hal lagi", issues.count - 1), .appPrimaryText)
        }
        switch first.kind {
        case .incomplete: return .filling(L("%@ belum diisi.", "%1$@"), [.strong(draft.missingNames ?? "", first.color)])
        case .expiring: return .strong(first.title, first.color)
        default: return .strong(first.title, first.color) + Text(verbatim: " " + first.detail)
        }
    }

    // MARK: Categories

    private var pockets: some View {
        let width: CGFloat = isSmall ? 44 : 50
        let isOutside = category.map { picked in !model.frequent.contains { $0.id == picked.id } } ?? false
        let extra = isOutside ? category : guest
        let row = model.frequent.pocketRow(with: extra?.type == (draft.kind == .income ? .income : .expense) ? extra : nil)
        return CategoryPockets(categories: row, selectedId: draft.categoryId,
                               onPick: { item in onEdit { $0.categoryId = $0.categoryId == item.id ? nil : item.id } },
                               onMore: { onOpen(.category) }, width: width, plainFill: .appSheetField, hop: hop) { item in
            draft.kind == .income ? BudgetPocket(icon: item.icon ?? "tag", left: 1, color: .appPrimary, width: width, duration: 0.35)
                : outlook.pocket(for: item, width: width, plainFill: .appSheetField)
        }
    }

    // MARK: Wallet, date, title

    private var fields: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                if !isTransfer {
                    field(.wallet) {
                        if let wallet {
                            WalletSwatch(account: wallet, width: 20, height: 14).frame(width: 22)
                            Text(wallet.name).foregroundStyle(Color.appText)
                        } else {
                            RoundedRectangle(cornerRadius: 3.5).strokeBorder(Color.appBorder, lineWidth: 1.5).frame(width: 20, height: 14).frame(width: 22)
                            Text(L("Pilih dompet")).foregroundStyle(Color.appTextSecondary)
                        }
                    }
                    Spacer(minLength: 0)
                }
                field(.date) {
                    Image(systemName: "calendar").font(.system(size: 17)).foregroundStyle(Color.appTextSecondary).frame(width: 22)
                    Text(TransactionDates.dayName(draft.date, weekday: false)).foregroundStyle(Color.appText)
                }
                // a long wallet name gives way, never the date
                .fixedSize()
                if isTransfer { Spacer(minLength: 0) }
            }
            HStack(spacing: 10) {
                Image(systemName: "pencil").font(.system(size: 17))
                    .foregroundStyle(isTyping ? Color.appPrimary : .appTextSecondary)
                    .frame(width: 22)
                    .accessibilityHidden(true)
                TextField("", text: $title, prompt: Text(L("Tulis judul")).foregroundStyle(Color.appTextTertiary))
                    .foregroundStyle(Color.appText)
                    .submitLabel(.done)
                    .focused(titleFocused, equals: draft.id)
                    .onSubmit { titleFocused.wrappedValue = nil }
                    .accessibilityLabel(L("Judul"))
                    .frame(maxHeight: .infinity)
            }
            .frame(height: isSmall ? 44 : 46)
        }
        .font(.app(16, weight: .medium))
    }

    private func field(_ kind: DraftFieldSheet.Kind, @ViewBuilder _ label: () -> some View) -> some View {
        Button { onOpen(kind) } label: {
            HStack(spacing: 10) { label() }
                .lineLimit(1)
                .monospacedDigit()
                .frame(height: isSmall ? 44 : 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var plans: some View {
        HStack(spacing: 20) {
            plan("repeat", draft.repeatFrequency.map { $0 == .yearly ? L("Tiap tahun") : L("Tiap bulan") }, L("Ulangi"), .repeats)
            if wallet?.isCreditCard == true {
                plan("chart.pie", draft.installmentMonths.map { L("%lld bulan", $0) }, L("Cicil"), .installment)
            }
        }
    }

    private func plan(_ icon: String, _ value: String?, _ name: String, _ kind: DraftFieldSheet.Kind) -> some View {
        Button { onOpen(kind) } label: {
            HStack(spacing: 7) {
                Image(systemName: icon).font(.system(size: 15))
                Text(value ?? name).font(.app(14, weight: value == nil ? .regular : .semibold)).monospacedDigit().lineLimit(1)
            }
            .foregroundStyle(value == nil ? Color.appTextSecondary : .appPrimaryText)
            .frame(height: isSmall ? 40 : 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityValue(value ?? "")
    }

    // MARK: Buttons

    /// Only a complete draft can be saved.
    private var save: DraftCardAction? {
        guard draft.steps.isEmpty, !model.isReading else { return nil }
        let failed = model.issues.contains { $0.kind == .failed }
        return .init(title: model.isSaving ? L("Menyimpan…") : failed ? L("Coba lagi") : L("Simpan"), action: onSave)
    }

    /// What the sentence does when all it says is that something is missing: opens the first of them.
    private func fillNext() {
        switch draft.steps.first {
        case .amount: onOpen(.amount)
        // a jump can't be heard, and the pockets are away while typing
        case .category: if UIAccessibility.isVoiceOverRunning || isTyping { onOpen(.category) } else { Haptics.snap(); hop += 1 }
        case .account: onOpen(.wallet)
        case .counterparty: onOpen(.target)
        case nil: break
        }
    }
}

extension Draft.Kind {
    var transactionType: Transaction.TransactionType {
        switch self {
        case .expense: .expense
        case .income: .income
        case .transfer: .transfer
        case .cardPayment: .cardPayment
        }
    }
}

/// The card breathes while AI reads its words. Only paler with Reduce Motion.
private struct ReadingPulse: ViewModifier {
    let isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isLow = false

    func body(content: Content) -> some View {
        content
            .opacity(isOn ? (isLow ? 0.2 : 0.55) : 1)
            .animation(isOn && !reduceMotion ? .easeInOut(duration: 0.8).repeatForever(autoreverses: true) : .easeOut(duration: 0.2), value: isLow)
            .animation(.easeOut(duration: 0.2), value: isOn)
            .onChange(of: isOn, initial: true) { _, isOn in isLow = isOn && !reduceMotion }
    }
}

// MARK: - The parts every card shares

struct DraftCardAction {
    let title: String
    let action: () -> Void
}

/// The two capsules under a card. The stitched one is always there and fills the row until there is a green one, which then
/// grows in from the right. What is on show when the card appears is already in its place.
private struct DraftCardButtons: View {
    let left: DraftCardAction
    let right: DraftCardAction?
    let isSmall: Bool
    let isBusy: Bool
    /// A sheet lies over the card: a change waits until it closes, so it can be seen.
    let isCovered: Bool
    @State private var isSplit: Bool
    @State private var isRightVisible: Bool
    /// The words stay on the green one while it goes.
    @State private var rightTitle: String
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(left: DraftCardAction, right: DraftCardAction?, isSmall: Bool, isBusy: Bool, isCovered: Bool) {
        (self.left, self.right, self.isSmall, self.isBusy, self.isCovered) = (left, right, isSmall, isBusy, isCovered)
        _isSplit = State(initialValue: right != nil)
        _isRightVisible = State(initialValue: right != nil)
        _rightTitle = State(initialValue: right?.title ?? "")
    }

    private struct Change: Equatable { let hasRight, isCovered: Bool }

    var body: some View {
        GeometryReader { geo in
            let main = (geo.size.width - 8) * 1.7 / 2.7
            HStack(spacing: 0) {
                Button(action: left.action) {
                    label(left.title, .medium, Color.appQuietAction)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay {
                            Capsule().strokeBorder(Color.appStitch.opacity(colorScheme == .dark ? 0.55 : 1), style: StrokeStyle(lineWidth: 2, dash: [7, 6]))
                        }
                        .contentShape(Capsule())
                }
                .padding(.trailing, isSplit ? 8 : 0)
                Button { right?.action() } label: {
                    label(right?.title ?? rightTitle, .semibold, .white)
                        .frame(width: main)
                        .frame(maxHeight: .infinity)
                        .frame(width: isSplit ? main : 0)
                        .background(Color.appPrimary)
                        .clipShape(Capsule())
                        .contentShape(Capsule())
                }
                .opacity(isRightVisible ? 1 : 0)
                .allowsHitTesting(right != nil)
                .accessibilityHidden(right == nil)
            }
        }
        .buttonStyle(PressScaleStyle())
        .opacity(isBusy ? 0.75 : 1)
        .disabled(isBusy)
        .frame(height: isSmall ? 42 : 50)
        .padding(.horizontal, isSmall ? 12 : 14)
        .padding(.bottom, isSmall ? 10 : 14)
        .onChange(of: right?.title) { _, title in if let title { rightTitle = title } }
        .onChange(of: Change(hasRight: right != nil, isCovered: isCovered)) { old, new in
            guard !new.isCovered, new.hasRight != isSplit else { return }
            let delay = old.isCovered ? 0.17 : 0
            withAnimation(reduceMotion ? nil : .settle(0.38).delay(delay)) { isSplit = new.hasRight }
            withAnimation(reduceMotion ? .easeOut(duration: 0.2).delay(delay) : .settle(0.38).delay(delay)) { isRightVisible = new.hasRight }
        }
    }

    private func label(_ title: String, _ weight: Font.Weight, _ color: Color) -> some View {
        Text(title).font(.app(17, weight: weight)).foregroundStyle(color)
            .lineLimit(1).minimumScaleFactor(0.85)
            .padding(.horizontal, 10)
    }
}

/// What scrolls (only when it doesn't fit), the stitched line with the source, and the buttons.
struct DraftCardShell<Content: View>: View {
    var isTyping = false
    var isSmall = false
    let source: DraftSource
    let left: DraftCardAction
    /// Only while there is something to do with the draft as it is.
    let right: DraftCardAction?
    var isBusy = false
    var isCovered = false
    @ViewBuilder let content: Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 22)
                    .padding(.top, isSmall ? 6 : 12)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            // while typing the words it came from get the rest of the card
            .frame(maxHeight: isTyping && contentHeight > 0 ? contentHeight : .infinity)
            .layoutPriority(1)
            source
                .frame(minHeight: isTyping ? 56 : isSmall ? 56 : 68, maxHeight: isTyping ? .infinity : isSmall ? 56 : 68, alignment: isTyping ? .top : .center)
                .overlay(alignment: .top) {
                    DashedLine().stroke(Color.appStitch.opacity(0.55), style: StrokeStyle(lineWidth: 2, dash: [7, 6])).frame(height: 2)
                }
                .padding(.horizontal, 22)
            if !isTyping {
                DraftCardButtons(left: left, right: right, isSmall: isSmall, isBusy: isBusy, isCovered: isCovered)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 32))
    }
}

/// Where a draft came from: the first line of its words, one tap away from all of them. The height never follows the words.
struct DraftSource: View {
    /// What the right side offers.
    enum Reread { case none, ready, failed, outOfQuota }

    let draft: Draft
    var reread = Reread.none
    var isTyping = false
    /// Off where the card already shows the words large.
    var showsWords = true
    let onOpen: () -> Void
    var onRead: () -> Void = {}

    var body: some View {
        let words = draft.words
        HStack(alignment: isTyping ? .top : .center, spacing: 12) {
            Button(action: onOpen) {
                HStack(alignment: isTyping ? .top : .center, spacing: 12) {
                    picture
                    VStack(alignment: .leading, spacing: 1) {
                        if showsWords, !words.isEmpty {
                            Text(isTyping ? words : words.components(separatedBy: .newlines)[0])
                                .font(.app(15)).foregroundStyle(Color.appText)
                                .lineLimit(isTyping ? nil : 1).multilineTextAlignment(.leading)
                        }
                        Text(line).font(.app(12)).foregroundStyle(Color.appTextSecondary).monospacedDigit().lineLimit(1)
                            .layoutPriority(1)
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44, alignment: isTyping ? .top : .center)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(words.isEmpty && draft.imageId == nil)
            .accessibilityLabel(L("Teks asli"))
            .accessibilityValue(words.isEmpty ? line : words + ", " + line)
            if !isTyping { again }
        }
        .padding(.vertical, isTyping ? 12 : 0)
    }

    @ViewBuilder private var picture: some View {
        if let image = draft.imageId.flatMap({ DraftImageStore.thumbnail($0) }) {
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: 40, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            Image(systemName: draft.imageId == nil ? draft.sourceIcon : "photo").font(.system(size: 18)).foregroundStyle(Color.appTextSecondary)
                .frame(width: 22, height: 22)
        }
    }

    private var line: String {
        let time = DateFormatter.arrivalTime.string(from: draft.createdAt)
        return draft.reader == .ai ? L("%1$@, %2$@, dibaca AI", draft.sourceLabel, time) : draft.sourceLabel + ", " + time
    }

    @ViewBuilder private var again: some View {
        switch reread {
        case .none: EmptyView()
        case .ready: button(L("Baca AI"), icon: "sparkles", .appPrimaryText)
        case .failed: button(L("Coba lagi"), icon: "arrow.counterclockwise", .appError)
        case .outOfQuota: button(L("Jatah habis"), icon: nil, .appTextSecondary)
        }
    }

    private func button(_ title: String, icon: String?, _ color: Color) -> some View {
        Button(action: onRead) {
            HStack(spacing: 6) {
                if let icon { Image(systemName: icon).font(.system(size: 15, weight: .semibold)) }
                Text(title).font(.app(14, weight: icon == nil ? .medium : .semibold)).lineLimit(1)
            }
            .foregroundStyle(color)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}

/// White card with a thin edge. `depth` is how far back it lies in the stack: 0 in front, the colour goes greener up to 2.
struct DraftCardSurface: ViewModifier {
    var depth: Double = 0

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 32)
        content
            .background {
                shape.fill(Color.appCardBackground).shadow(color: .black.opacity(0.07), radius: 30, y: 10)
                shape.fill(Color.appCardBehind).opacity(min(depth, 1))
                shape.fill(Color.appCardFarBehind).opacity(max(min(depth - 1, 1), 0))
            }
            .overlay { shape.strokeBorder(Color.appDivider, lineWidth: 1) }
    }
}
