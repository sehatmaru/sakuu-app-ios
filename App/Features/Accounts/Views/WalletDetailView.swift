import SwiftUI

/// What a wallet's page hands to the list it was opened from.
enum WalletDetailAction { case save, pay, recordPayment, subscriptions, move, updateValue, saveValue, archive, delete }

/// Detail wallet: the card, one sentence and the wallet's rows. For looking at the balance and looking after the wallet;
/// transactions are recorded elsewhere. It is the edit page too: every change shows at once and waits in the draft for Simpan.
struct WalletDetailView: View {
    /// As it is stored; `account` is how it will look once saved.
    let stored: Account
    @Bindable var draft: WalletDraft
    /// Perbarui nilai, while it is being typed.
    let value: ValueEdit?
    /// This wallet's transactions only.
    let transactions: [Transaction]
    let subscriptions: [CardSubscription]
    let statement: CreditStatement?
    let canMove: Bool
    let isBalanceVisible: Bool
    /// 0 while the card is in its stack, 1 when the page is open.
    let pull: CGFloat
    /// The card's place in the list, from the top of the page.
    let origin: CardOrigin
    let onRefresh: () async -> Void
    let onAction: (WalletDetailAction) -> Void

    private enum Sheet: Identifiable {
        case color, limits, debt, valueDate
        var id: Self { self }
    }
    @State private var sheet: Sheet?
    @State private var isTypingBalance = false
    /// The first digit replaces the old balance.
    @State private var isFresh = true
    @FocusState private var nameFocused: Bool
    @FocusState private var noteFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scroll = Scroll()

    /// Kept outside view state so scrolling doesn't re-render the page.
    private final class Scroll { var y: CGFloat = 0 }

    private var account: Account {
        var account = draft.current.applied(to: stored, from: draft.saved)
        if let value { account.currentBalance = Double(value.amount) }
        return account
    }

    private var isTyping: Bool { isTypingBalance || value != nil }

    /// Between the header and the card: the default wallet's label stands in here.
    static let cardTop: CGFloat = 26

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                WalletFace(pull: pull, origin: cardOrigin, account: account, isMain: draft.current.isDefault, statement: statement,
                           isBalanceVisible: isBalanceVisible || isTyping, isTyping: isTyping, onAmount: editAmount)
                    .zIndex(1)
                    .padding(.top, Self.cardTop)
                if let sentence {
                    sentence
                        .font(.app(15)).lineSpacing(3).monospacedDigit()
                        .foregroundStyle(Color.appTextSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 18)
                        .pullRise(pull, index: 0)
                }
                if let chart { chart.padding(.top, 28).pullRise(pull, index: 1) }
                if let value { valueRows(value).padding(.top, 16) } else if !isTyping { rows.padding(.top, 16) }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { [scroll] _, y in scroll.y = y }
        .refreshable { await runRefresh { await onRefresh() } }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.always)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar.pullFade(pull, from: 0.55, to: 1) }
        // behind the keyboard too; the list has left the screen by then
        .background { Color.appBackground.ignoresSafeArea().pullFade(pull, from: 0.7, to: 0.72) }
        .animation(.settle(0.35), value: draft.isDirty)
        .animation(.settle(0.3), value: nameFocused)
        .animation(reduceMotion ? nil : .settle(0.3), value: noteFocused)
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .color:
                WalletColorSheet(type: stored.type, color: $draft.current.color)
            case .limits:
                CardFiguresSheet(title: L("Limit dan tanggal"), figures: [.limit, .statementDay, .dueDay], account: account,
                                 edit: $draft.current, isBalanceVisible: isBalanceVisible)
            case .debt:
                CardFiguresSheet(title: L("Sesuaikan utang"), figures: [.billed, .running], account: account,
                                 edit: $draft.current, isBalanceVisible: isBalanceVisible)
            case .valueDate:
                if let value {
                    PickerSheet(title: L("Tanggal"), actionTitle: nil, onDone: { self.sheet = nil }) {
                        DayPicker(selected: value.date, color: .appPrimary) { value.date = $0; self.sheet = nil }
                    }
                }
            }
        }
    }

    private var cardOrigin: CardOrigin {
        var origin = origin
        origin.y -= Self.cardTop - scroll.y
        return origin
    }

    // MARK: Amount

    private func editAmount() {
        nameFocused = false
        noteFocused = false
        if account.isInvestment { if value == nil { onAction(.updateValue) } }
        else if account.isCreditCard { sheet = .debt }
        else {
            isFresh = true
            withAnimation(reduceMotion ? nil : .settle(0.3)) { isTypingBalance = true }
        }
    }

    private func press(_ key: String) {
        if let value { return withAnimation(.snappy(duration: 0.2)) { value.press(key) } }
        guard let next = NumberPad.apply(key, to: isFresh ? 0 : draft.current.balance) else { return }
        isFresh = false
        withAnimation(.snappy(duration: 0.2)) { draft.current.balance = next }
    }

    // MARK: Sentence

    private func short(_ amount: Double) -> String {
        "Rp" + (isBalanceVisible ? amount.abbreviatedRupiah().replacingOccurrences(of: " ", with: "\u{00A0}") : hiddenAmount)
    }

    private var sentence: Text? {
        if let value { return valueSentence(value) }
        if isTyping { return Text(isFresh ? L("Saldo sekarang. Ketik angka yang benar.") : L("Saldo baru dicatat sebagai penyesuaian.")) }
        if account.isCreditCard { return nil }
        if account.isInvestment { return investmentSentence }
        if account.balance < 0 {
            return Text.strong(L("Saldonya minus."), .appWarning) + Text(verbatim: " " + L("Ketuk angkanya kalau keliru."))
        }
        guard !transactions.isEmpty else { return Text(L("Belum ada transaksi di dompet ini.")) }
        let flow = transactions.monthFlow(of: account.id)
        guard flow.in + flow.out > 0 else { return Text(L("Belum ada transaksi bulan ini.")) }
        return .filling(L("Bulan ini keluar %1$@, masuk %2$@."), (short(flow.out), true), (short(flow.in), true))
    }

    /// What the typed value means, with every figure shown: typing shows the card's own amount too.
    private func valueSentence(_ value: ValueEdit) -> Text {
        let summary = InvestmentSummary(account: stored, transactions: transactions)
        let last = Text(verbatim: value.last.formattedAsCurrency())
        switch value.line(capital: summary.capital) {
        case .last:
            let strong = Text.strong(value.last.formattedAsCurrency())
            guard let updated = summary.lastUpdated else { return .filling(L("Nilai terakhir %@.", "%1$@"), [strong]) }
            return .filling(L("Nilai terakhir %1$@, %2$@."), [strong, Text(verbatim: TransactionDates.daysAgo(updated))])
        case .same: return Text(L("Sama dengan nilai terakhir."))
        case .up(let delta): return .filling(L("%1$@ dari %2$@."), [.strong(L("Naik %@", delta.formattedAsCurrency()), .appPrimaryText), last])
        case .down(let delta): return .filling(L("%1$@ dari %2$@."), [.strong(L("Turun %@", delta.formattedAsCurrency()), .appError), last])
        case .lostAll:
            let capital = "Rp" + summary.capital.abbreviatedRupiah().replacingOccurrences(of: " ", with: "\u{00A0}")
            return .filling(L("%1$@ berarti rugi seluruh modal %2$@."), [.strong("Rp0", .appWarning), Text(verbatim: capital)])
        }
    }

    private var investmentSentence: Text {
        let summary = InvestmentSummary(account: account, transactions: transactions)
        let gain = summary.gain
        guard abs(gain) >= 1 else { return Text(L("Belum ada perubahan dari modal %@.", short(summary.capital))) }
        guard isBalanceVisible else { return Text(gain > 0 ? L("Nilainya di atas modal.") : L("Nilainya di bawah modal.")) }
        let moved = Text.strong(gain > 0 ? L("Untung %@", short(gain)) : L("Rugi %@", short(gain)), gain > 0 ? .appPrimaryText : .appError)
        // nothing put in: there is no percentage to name
        guard let percent = summary.percent else { return moved + Text(verbatim: ".") }
        return .filling(L("%1$@ atau %2$@ dari modal %3$@."), [moved, Text(verbatim: InvestmentSummary.percentText(percent)),
                                                                 Text(verbatim: short(summary.capital))])
    }

    private var chart: WalletCourseChart? {
        guard isBalanceVisible, !isTyping else { return nil }
        if account.isInvestment { return WalletCourseChart(series: InvestmentSeries(account: stored, transactions: transactions, range: .all)) }
        return WalletCourse(account: stored, unsaved: account.balance - stored.balance, transactions: transactions).map { WalletCourseChart(course: $0, account: account) }
    }

    // MARK: Rows

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: rowList) { rows in
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in row.pullRise(pull, index: index + 2) }
            }
        }
    }

    @ViewBuilder private var rowList: some View {
        nameRow
        if account.type == .cash || account.isInvestment {
            row(L("Warna"), WalletColorSheet.name(account.color), action: { sheet = .color }) {
                Circle().fill(account.walletColor).frame(width: 24, height: 24)
            }
        }
        if account.isCreditCard {
            billRow
            row("calendar", L("Limit dan tanggal"), limitsText) { sheet = .limits }
        }
        if account.isInvestment {
            let updated = InvestmentSummary(account: account, transactions: transactions).lastUpdated
            row("arrow.triangle.2.circlepath", L("Perbarui nilai"), updated.map { L("Terakhir %@", TransactionDates.daysAgo($0)) }) { onAction(.updateValue) }
        }
        if account.type != .cash, !account.isInvestment {
            row("repeat", L("Tagihan berulang"), subscriptionsText) { onAction(.subscriptions) }
        }
        if canMove {
            row("arrow.right.square", L("Pindahkan ke Workspace"), nil) { onAction(.move) }
        }
    }

    /// The last bill in one row. It opens the payment or what is missing, and only tells the rest.
    @ViewBuilder private var billRow: some View {
        if let statement {
            let title = L("Tagihan %@", TransactionDates.formatter("LLLL").string(from: statement.dueDate).capitalized(with: AppLanguage.locale))
            let due = TransactionDates.dayMonth.string(from: statement.dueDate)
            switch statement.status {
            case .unpaid: bill(title, L("Belum dibayar, paling lambat %@", due), .appWarning) { onAction(.pay) }
            case .partial: bill(title, L("Kurang %1$@, paling lambat %2$@", short(statement.remaining), due), .appWarning) { onAction(.pay) }
            case .overdue: bill(title, L("Belum dibayar, lewat %lld hari", statement.daysOverdue), .appError) { onAction(.recordPayment) }
            case .paid: bill(title, L("Sudah dibayar"), .appPrimaryText)
            case .none: bill(L("Tagihan berikutnya"), L("Terbit %@", TransactionDates.dayMonth.string(from: statement.nextStatementDate)), .appTextSecondary)
            }
        } else {
            bill(L("Tagihan"), L("Lengkapi limit dan tanggal"), .appWarning) { sheet = .limits }
        }
    }

    private func bill(_ title: String, _ detail: String, _ color: Color, action: (() -> Void)? = nil) -> some View {
        row("doc.text", title, detail, color: color, action: action)
    }

    private var nameRow: some View {
        FieldRow(icon: "tag") {
            TextField(L("Nama dompet"), text: $draft.current.name)
                .focused($nameFocused)
                .onChange(of: draft.current.name) { _, name in if name.count > 28 { draft.current.name = String(name.prefix(28)) } }
        }
    }

    /// Date and note of a new value. The first is today unless picked.
    private func valueRows(_ value: ValueEdit) -> some View {
        @Bindable var value = value
        return VStack(alignment: .leading, spacing: 0) {
            Button { noteFocused = false; sheet = .valueDate } label: {
                FieldRow(icon: "calendar") {
                    Text(Calendar.current.isDateInToday(value.date) ? L("Hari ini") : TransactionDates.dayMonth.string(from: value.date))
                }
            }
            .buttonStyle(RowPressStyle())
            FieldRow(icon: "pencil") { TextField(L("Tulis catatan"), text: $value.note).focused($noteFocused) }
        }
        .disabled(value.isSaving)
    }

    /// "Rp5 jt, cetak tgl 1, tempo tgl 20", with what is still missing left out.
    private var limitsText: String {
        let edit = draft.current
        let parts = [edit.limit > 0 ? short(Double(edit.limit)) : nil, edit.statementDay.map { L("cetak tgl %lld", $0) },
                     edit.dueDay.map { L("tempo tgl %lld", $0) }].compactMap { $0 }
        return parts.isEmpty ? L("Belum diisi") : parts.joined(separator: ", ")
    }

    private var subscriptionsText: String {
        let active = subscriptions.filter(\.isActive)
        guard !active.isEmpty else { return L("Belum ada") }
        return L("%1$lld tagihan, %2$@ sebulan", active.count, short(active.reduce(0) { $0 + $1.monthlyAmount }))
    }

    private func row(_ icon: String, _ title: String, _ detail: String?, color: Color = .appTextSecondary, action: (() -> Void)?) -> some View {
        row(title, detail, color: color, action: action) {
            Image(systemName: icon).font(.system(size: 20)).foregroundStyle(Color.appTextSecondary)
        }
    }

    private func row(_ title: String, _ detail: String?, color: Color = .appTextSecondary, action: (() -> Void)?,
                     @ViewBuilder icon: () -> some View) -> some View {
        let face = HStack(spacing: 14) {
            icon().frame(width: 32)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.app(16, weight: .medium)).foregroundStyle(Color.appText)
                if let detail { Text(detail).font(.app(13)).foregroundStyle(color).monospacedDigit() }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(minHeight: 62)
        .contentShape(Rectangle())
        return Group {
            if let action {
                Button(action: action) { face }.buttonStyle(RowPressStyle())
            } else {
                face.accessibilityElement(children: .combine)
            }
        }
    }

    // MARK: Bottom

    @ViewBuilder private var bottomBar: some View {
        if isTyping {
            // the keyboard takes its place while a note is written
            if !noteFocused {
                AmountPad(color: .appPrimary, isEnabled: true, isSaving: value?.isSaving == true, onPress: press, onSave: finishTyping,
                          title: value == nil ? "Selesai" : "Simpan")
                    .disabled(value?.isSaving == true)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 4)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        } else if !nameFocused {
            Group {
                if draft.isDirty {
                    SmartSheetFooter(primary: L("Simpan"), isBusy: draft.isSaving, isEnabled: !draft.current.trimmedName.isEmpty, secondary: L("Batal"),
                                     onPrimary: { onAction(.save) }) { withAnimation(.settle(0.3)) { draft.discard() } }
                } else {
                    HStack {
                        textButton(L("Arsipkan"), .appTextSecondary) { onAction(.archive) }
                        Spacer()
                        textButton(L("Hapus dompet"), .appError) { onAction(.delete) }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .background(Color.appBackground)
            .transition(.opacity)
        }
    }

    private func finishTyping() {
        if value != nil { return onAction(.saveValue) }
        withAnimation(reduceMotion ? nil : .settle(0.3)) { isTypingBalance = false }
    }

    private func textButton(_ title: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.app(15)).foregroundStyle(color).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// One thing to fill in: its icon in a column of 32, then the text field or the value, 52 high.
struct FieldRow<Content: View>: View {
    let icon: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 20)).foregroundStyle(Color.appTextSecondary).frame(width: 32)
            content
                .font(.app(16, weight: .medium)).foregroundStyle(Color.appText).tint(.appPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .submitLabel(.done)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
        .frame(height: 52)
        .contentShape(Rectangle())
    }
}

/// The star in the toolbar. There is always one default wallet, so it can only be handed to another one.
struct DefaultWalletStar: View {
    @Bindable var draft: WalletDraft

    var body: some View {
        WalletStarButton(isOn: draft.current.isDefault) {
            // a pick that is not saved yet can be taken back
            if draft.saved.isDefault { ToastCenter.shared.show(L("Pilih dompet lain untuk menggantinya")) } else { draft.current.isDefault.toggle() }
        }
        .disabled(draft.isSaving)
    }
}

struct WalletStarButton: View {
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isOn ? "star.fill" : "star").font(.system(size: 20))
                .foregroundStyle(isOn ? Color.appPrimary : .appText)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isOn)
        .accessibilityLabel(L("Dompet default"))
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: - Card

/// The wallet's card on its page: logo and name where `WalletStrip` has them, and the amount. At `pull` 0 it is exactly the
/// strip it stands in for, bitten by the card in front of it.
struct WalletFace: View, @MainActor Animatable {
    static let height: CGFloat = 150

    var pull: CGFloat = 1
    var origin = CardOrigin()
    let account: Account
    let isMain: Bool
    let statement: CreditStatement?
    let isBalanceVisible: Bool
    var isTyping = false
    /// Its height on the page.
    var restHeight = height
    let onAmount: () -> Void

    var animatableData: CGFloat {
        get { pull }
        set { pull = newValue }
    }

    private var caption: String {
        if account.isInvestment { return L("Nilai saat ini") }
        guard account.isCreditCard else { return L("Saldo") }
        guard !account.needsCardDetails, let left = account.availableCredit else { return L("Utang") }
        return L("Utang, sisa limit %@", WalletStrip.money(left, isVisible: isBalanceVisible))
    }

    var body: some View {
        let lift = WalletPull.first.value(at: WalletPull.share(pull, 0, WalletPull.lifted))
        // the card in front starts 1.5 higher, with its outline
        let bite = origin.bite + 1.5
        let outline = CardOutline(edge: -bite + (WalletStrip.radius + bite) * lift)
        ZStack(alignment: .topLeading) {
            // a tag that is only hidden would show under a card that is still a thin strip
            if isMain || pull == 1 {
                DefaultWalletTag()
                    .frame(height: DefaultWalletTag.rise + 4, alignment: .top).clipped()
                    .padding(.leading, 22)
                    .offset(y: isMain ? -DefaultWalletTag.rise : 1)
                    .animation(.timingCurve(0.2, 1.3, 0.4, 1, duration: 0.42), value: isMain)
            }
            WalletStrip(account: account, isMain: isMain, statement: statement, isBalanceVisible: isBalanceVisible, height: restHeight,
                        extras: WalletPull.share(pull, 0.25, 0))
                .frame(height: WalletPull.height(pull, from: origin.height - 1.5, to: restHeight), alignment: .top)
                .overlay(alignment: .bottomLeading) { amount.opacity(WalletPull.share(pull, 0.38, 0.75)) }
                .clipShape(outline)
                .background {
                    // only over the card behind it, not over the one in front
                    outline.stroke(Color.appBackground, lineWidth: 3).mask(Rectangle().padding(.horizontal, -2).padding(.top, -2)).opacity(1 - lift)
                    outline.fill(account.walletColor).overlay { outline.fill(CardSurface.dim) }
                }
                .scaleEffect(origin.scale + (1 - origin.scale) * lift, anchor: .top)
                .opacity(origin.isShown ? 1 : lift)
        }
        .offset(y: WalletPull.y(pull, from: origin.y))
        .frame(height: restHeight, alignment: .top)
    }

    private var amount: some View {
        Button(action: onAmount) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 4) {
                    Text(account.balance < 0 && isBalanceVisible ? "−Rp" : "Rp").font(.app(18)).opacity(0.85).padding(.top, 8)
                    Text(isBalanceVisible ? account.balance.formattedAsDigits() : hiddenAmount)
                        .font(.app(48, weight: .ultraLight)).tracking(-1.9)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .contentTransition(.numericText())
                    if isTyping { AmountCursor(color: account.cardInk, height: 40).padding(.top, 8) }
                }
                .frame(height: 56, alignment: .top)
                Text(caption).font(.app(13)).opacity(0.88).lineLimit(1)
            }
            .monospacedDigit()
            .foregroundStyle(account.cardInk)
            .padding(.horizontal, 15)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
