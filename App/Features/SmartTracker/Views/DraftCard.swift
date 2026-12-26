import SwiftUI

// MARK: - What a draft still needs

/// One thing to know about a draft. The card says the first one, the sheet lists them all.
struct DraftIssue: Identifiable, Equatable {
    enum Kind { case failed, similar, check, expiring }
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
        case .expiring: "clock"
        }
    }
}

extension Draft {
    /// What is missing in the order the card shows it, top to bottom.
    var steps: [Missing] { [.amount, .category, .account, .counterparty].filter(missing.contains) }

    /// Whole days until it is thrown away, only in the last three.
    func daysLeft(now: Date = Date()) -> Int? {
        guard let days = Calendar.current.dateComponents([.day], from: now, to: expiresAt).day, days <= 3 else { return nil }
        return max(days, 1)
    }

    /// Most important first. What is missing is not one of them: its row on the card already says it.
    func issues(failure: String?, now: Date = Date()) -> [DraftIssue] {
        var out: [DraftIssue] = []
        if let failure { out.append(.init(kind: .failed, title: L("Gagal menyimpan."), detail: failure)) }
        if let duplicateNote { out.append(.init(kind: .similar, title: L("Mirip transaksi lain."), detail: duplicateNote)) }
        if let note { out.append(.init(kind: .check, title: L("Perlu dicek."), detail: note)) }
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

/// A draft as a list to check: the amount, one line when something is wrong, then a row for each field. Under the stitched
/// line is where it came from. What is missing asks for itself in orange. The buttons lie under the stack (`DraftActions`).
struct DraftCard: View, Equatable {
    /// What the card shows. Compared as a whole, so a swipe over the stack doesn't draw the cards again.
    struct Model: Equatable {
        /// With the main wallet filled in (`Draft.resolved`).
        var draft: Draft
        /// The wallet is that main one, not a pick.
        var isDefaultWallet = false
        var accounts: [Account] = []
        var categories: [Category] = []
        var issues: [DraftIssue] = []
        var reread = DraftSource.Reread.none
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
    let onIssues: () -> Void
    let onSource: () -> Void
    let onRead: () -> Void

    @AppStorage("isBalanceVisible") private var isBalanceVisible = true

    nonisolated static func == (a: DraftCard, b: DraftCard) -> Bool { a.model == b.model }

    private var draft: Draft { model.draft }
    private var isTyping: Bool { model.isTyping }
    private var isSmall: Bool { model.isSmall }
    private var isReading: Bool { model.reread == .reading }
    private var isTransfer: Bool { draft.kind == .transfer || draft.kind == .cardPayment }
    private var wallet: Account? { model.accounts.first { $0.id == draft.accountId } }
    private var target: Account? { model.accounts.first { $0.id == draft.counterpartyAccountId } }

    var body: some View {
        DraftCardShell(isTyping: isTyping, isSmall: isSmall,
                       source: DraftSource(draft: draft, reread: model.reread, isTyping: isTyping, onOpen: onSource, onRead: onRead)) {
            VStack(alignment: .leading, spacing: 0) {
                amount
                if !isTyping, let first = model.issues.first { issue(first) }
                titleRow.padding(.top, isTyping || isSmall ? 2 : model.issues.isEmpty ? 8 : 2)
                if !isTyping {
                    field(.type, L("Jenis transaksi"), draft.kind.title) { DraftKindIcon(kind: draft.kind) }
                    if isTransfer {
                        walletRow(.wallet, wallet, label: L("Dari dompet"), empty: L("Dari dompet mana?"), isMissing: draft.steps.contains(.account)) { L("Dari %@", $0) }
                        walletRow(.target, target, label: L("Ke dompet"), empty: L("Ke dompet mana?"), isMissing: true) { Lx("Ke %@", en: "To %@").replacingOccurrences(of: "%@", with: $0) }
                    } else {
                        categoryRow
                        walletRow(.wallet, wallet, label: L("Dompet"), empty: L("Pilih dompet"), isMissing: true) { $0 }
                    }
                    planRow
                    field(.date, L("Tanggal"), TransactionDates.dayName(draft.date, weekday: false)) { symbol("calendar") }
                }
            }
            .modifier(ReadingPulse(isOn: isReading))
            .allowsHitTesting(!isReading)
        }
    }

    // MARK: Amount

    private var amount: some View {
        let amount = Int(draft.amount ?? 0), isIncome = draft.kind == .income && amount > 0
        return Button { onOpen(.amount) } label: {
            FormAmount(amount: amount, sign: isIncome ? "+" : "", tint: isIncome ? .appPrimaryText : nil,
                       isTyping: false, fixedSize: Self.amountSize(amount, most: isTyping ? 44 : isSmall ? 48 : 58))
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: isTyping || isSmall ? 56 : 70)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Nominal Rp%@", amount.formatted()))
    }

    /// 58 up to five digits, then a little smaller for each one more, down to 28 for eleven.
    static func amountSize(_ amount: Int, most: CGFloat) -> CGFloat {
        let digits = min(max(String(amount).count, 5), 11)
        return min(58 - 30 * CGFloat(digits - 5) / 6, most)
    }

    /// The first issue in one line; a tap tells the rest.
    private func issue(_ first: DraftIssue) -> some View {
        let more = model.issues.count - 1
        let rest: Text = more > 0 ? .strong(L("%lld hal lagi", more), .appPrimaryText)
            : first.kind == .expiring ? Text(verbatim: "") : Text(verbatim: first.detail)
        return Button(action: onIssues) {
            (Text.strong(first.title, first.color) + Text(verbatim: " ") + rest)
                .font(.app(14)).foregroundStyle(Color.appTextSecondary).monospacedDigit()
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
                // easier to hit without taking more room
                .contentShape(Rectangle().inset(by: -10))
        }
        .buttonStyle(.plain)
    }

    // MARK: Rows

    private var titleRow: some View {
        HStack(spacing: 16) {
            symbol("pencil", isTyping ? .appPrimary : .appTextSecondary)
            TextField("", text: $title, prompt: Text(L("Tulis judul")).foregroundStyle(Color.appTextTertiary))
                .foregroundStyle(Color.appText)
                .submitLabel(.done)
                .focused(titleFocused, equals: draft.id)
                .onSubmit { titleFocused.wrappedValue = nil }
                .accessibilityLabel(L("Judul"))
                .frame(maxHeight: .infinity)
        }
        .font(.app(17, weight: .medium))
        .frame(height: rowHeight)
    }

    private var categoryRow: some View {
        let category = model.categories.first { $0.id == draft.categoryId }
        return field(.category, L("Kategori"), category?.name ?? L("Pilih kategori"), isMissing: category == nil,
                     note: overBudget.map { (isBalanceVisible ? L("Lewat %@", Self.short($0)) : L("Lewat budget"), true) }) {
            if let category { symbol(category.icon ?? "tag") } else { symbol("circle.dashed", .appWarning) }
        }
    }

    private func walletRow(_ kind: DraftFieldSheet.Kind, _ wallet: Account?, label: String, empty: String, isMissing: Bool,
                           _ words: (String) -> String) -> some View {
        field(kind, label, wallet.map { words($0.name) } ?? empty, isMissing: wallet == nil && isMissing,
              note: kind == .wallet && model.isDefaultWallet ? (L("Default"), false) : nil) {
            if let wallet {
                WalletSwatch(account: wallet, width: 24, height: 16)
            } else {
                RoundedRectangle(cornerRadius: 4)
                    .strokeBorder(isMissing ? Color.appWarning : .appBorder, style: StrokeStyle(lineWidth: 1.6, dash: [3.5, 2.5]))
                    .frame(width: 24, height: 16)
            }
        }
    }

    /// Only for a draft that already has one: saving it also makes the bill or the installment, so it has to be seen.
    @ViewBuilder private var planRow: some View {
        if draft.kind == .expense {
            if let frequency = draft.repeatFrequency {
                field(.repeats, L("Ulangi"), frequency == .yearly ? L("Tiap tahun") : L("Tiap bulan")) { symbol("repeat") }
            } else if let months = draft.installmentMonths {
                field(.installment, L("Cicil"), L("Cicil %lld bulan", months)) { symbol("chart.pie") }
            }
        }
    }

    private func field(_ kind: DraftFieldSheet.Kind, _ label: String, _ value: String, isMissing: Bool = false,
                       note: (text: String, isBad: Bool)? = nil, @ViewBuilder icon: () -> some View) -> some View {
        Button { onOpen(kind) } label: {
            HStack(spacing: 16) {
                icon().frame(width: 24)
                Text(value).font(.app(17, weight: .medium)).foregroundStyle(isMissing ? Color.appWarning : .appText)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let note {
                    Text(note.text).font(.app(14, weight: note.isBad ? .semibold : .regular))
                        .foregroundStyle(note.isBad ? Color.appError : .appTextSecondary)
                        // a long name gives way, never the note
                        .fixedSize()
                }
            }
            .monospacedDigit()
            .frame(height: rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue([value, note?.text].compactMap { $0 }.joined(separator: ", "))
    }

    private var rowHeight: CGFloat { isSmall ? 42 : 46 }

    private func symbol(_ name: String, _ color: Color = .appTextSecondary) -> some View {
        Image(systemName: name).font(.system(size: 19)).foregroundStyle(color).frame(width: 24).accessibilityHidden(true)
    }

    // MARK: Budget

    /// How far this expense takes its category over the budget; nil when it still fits or nothing is known.
    private var overBudget: Double? {
        TransactionOutlook(type: draft.kind.transactionType, amount: draft.amount ?? 0, date: draft.date, categoryId: draft.categoryId,
                           budgets: budgets, transactions: history).overBudget
    }

    private static func short(_ value: Double) -> String {
        "Rp" + (value >= 1_000_000 ? value.abbreviatedRupiah() : value.formattedAsDigits()).replacingOccurrences(of: " ", with: "\u{00A0}")
    }
}

extension Draft.Missing {
    /// The sheet that fills it in.
    var field: DraftFieldSheet.Kind {
        switch self {
        case .amount: .amount
        case .category: .category
        case .account: .wallet
        case .counterparty: .target
        }
    }
}

extension Draft.Kind {
    var title: String {
        switch self {
        case .expense: L("Pengeluaran")
        case .income: L("Pemasukan")
        case .transfer: L("Transfer")
        case .cardPayment: L("Bayar kartu")
        }
    }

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

/// The two round buttons under the stack; they belong to the card in front. While something is missing the right one is grey
/// but still answers, by asking for it. It turns green and bounces once when that card becomes complete.
struct DraftActions: View {
    /// The card in front.
    let id: UUID?
    let left: DraftCardAction
    let right: DraftCardAction
    var isReady = true
    var isBusy = false
    var isSmall = false
    /// A sheet lies over the page: the bounce waits until it closes, so it can be seen.
    var isCovered = false

    private struct Look: Equatable { let id: UUID?, isReady, isCovered: Bool }
    /// What was last seen without a sheet over it.
    @State private var seen: Look?
    @State private var bounce = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .top, spacing: isSmall ? 38 : 40) {
            button(left) {
                Circle().strokeBorder(Color.appBorder, lineWidth: 2)
                Image(systemName: "xmark").font(.system(size: 22, weight: .medium)).foregroundStyle(Color.appQuietAction)
            }
            button(right) {
                Circle().fill(isReady ? Color.appPrimary : .appDivider)
                Image(systemName: "checkmark").font(.system(size: 24, weight: .semibold)).foregroundStyle(isReady ? Color.white : .appTextTertiary)
            }
            .keyframeAnimator(initialValue: CGFloat(1), trigger: bounce) { $0.scaleEffect($1) } keyframes: { _ in
                CubicKeyframe(1.14, duration: 0.23)
                CubicKeyframe(1, duration: 0.19)
            }
            .accessibilityHint(isReady ? "" : L("Isi yang kurang"))
        }
        .opacity(isBusy ? 0.6 : 1)
        .disabled(isBusy)
        .animation(.easeOut(duration: 0.3), value: isReady)
        .onChange(of: Look(id: id, isReady: isReady, isCovered: isCovered), initial: true) { _, new in
            guard !new.isCovered else { return }
            if let seen, seen.id == new.id, new.isReady, !seen.isReady, !reduceMotion { bounce += 1 }
            seen = new
        }
    }

    /// 82 wide, so the words are part of the target and a longer one still fits; the circles stay 56 apart.
    private func button(_ item: DraftCardAction, @ViewBuilder _ circle: () -> some View) -> some View {
        Button(action: item.action) {
            VStack(spacing: isSmall ? 5 : 8) {
                ZStack { circle() }.frame(width: isSmall ? 56 : 66, height: isSmall ? 56 : 66)
                    // the checkmark would be read as "selected"
                    .accessibilityHidden(true)
                Text(item.title).font(.app(14)).foregroundStyle(Color.appTextSecondary).lineLimit(1).fixedSize()
            }
            .frame(width: isSmall ? 74 : 82)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
    }
}

/// What scrolls (only when it doesn't fit), and the stitched line with the source.
struct DraftCardShell<Content: View>: View {
    var isTyping = false
    var isSmall = false
    let source: DraftSource
    @ViewBuilder let content: Content
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 26)
                    .padding(.top, isSmall ? 14 : 18)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            // while typing the words it came from get the rest of the card
            .frame(maxHeight: isTyping && contentHeight > 0 ? contentHeight : .infinity)
            .layoutPriority(1)
            source
                .frame(minHeight: isTyping || isSmall ? 56 : 66, maxHeight: isTyping ? .infinity : isSmall ? 56 : 66, alignment: isTyping ? .top : .center)
                .overlay(alignment: .top) {
                    DashedLine().stroke(Color.appStitch.opacity(0.55), style: StrokeStyle(lineWidth: 2, dash: [7, 6])).frame(height: 2)
                }
                .padding(.horizontal, 26)
        }
        .clipShape(RoundedRectangle(cornerRadius: 32))
    }
}

/// Where a draft came from: the first line of its words, one tap away from all of them. The height never follows the words.
struct DraftSource: View {
    /// What the right side offers.
    enum Reread { case none, ready, reading, read, failed, outOfQuota }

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
                                .font(.app(14)).foregroundStyle(Color.appText)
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

    private var line: String { draft.sourceLabel + ", " + DateFormatter.arrivalTime.string(from: draft.createdAt) }

    @ViewBuilder private var again: some View {
        switch reread {
        case .none: EmptyView()
        case .reading: status(L("Membaca…"))
        case .read: status(L("Dibaca AI"))
        case .ready: button(L("Baca AI"), icon: "sparkles", .appPrimaryText)
        case .failed: button(L("Coba lagi"), icon: "arrow.counterclockwise", .appError)
        case .outOfQuota: button(L("Jatah habis"), icon: nil, .appTextSecondary)
        }
    }

    private func status(_ title: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles").font(.system(size: 15))
            Text(title).font(.app(14, weight: .medium)).lineLimit(1)
        }
        .foregroundStyle(Color.appTextSecondary)
        .fixedSize()
        .accessibilityElement(children: .combine)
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
