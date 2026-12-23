import SwiftUI

/// What a wallet's page hands to the list it was opened from.
enum WalletDetailAction { case edit, subscriptions, move, updateValue, archive, delete }

/// Detail wallet: the card, one sentence and the wallet's rows. For looking at the balance and looking after the wallet;
/// transactions are recorded elsewhere.
struct WalletDetailView: View {
    let account: Account
    /// This wallet's transactions only.
    let transactions: [Transaction]
    let subscriptions: [CardSubscription]
    let categories: [Category]
    let accounts: [Account]
    let statement: CreditStatement?
    let isMain: Bool
    let canMove: Bool
    let isBalanceVisible: Bool
    let onRefresh: () async -> Void
    let onAction: (WalletDetailAction) -> Void

    private enum Sheet: Identifiable {
        case history
        var id: Self { self }
    }
    @State private var sheet: Sheet?

    /// Between the header and the card: the default wallet's label stands in here.
    static let cardTop: CGFloat = 26

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                WalletFace(account: account, isMain: isMain, isBalanceVisible: isBalanceVisible) { onAction(.edit) }
                    .padding(.top, Self.cardTop)
                if let sentence {
                    sentence
                        .font(.app(15)).lineSpacing(3).monospacedDigit()
                        .foregroundStyle(Color.appTextSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 18)
                }
                rows.padding(.top, 16)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .refreshable { await runRefresh { await onRefresh() } }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.always)
        .safeAreaInset(edge: .bottom, spacing: 0) { bottomBar }
        .sheet(item: $sheet) { _ in
            WalletHistorySheet(account: account, statement: statement, transactions: transactions, categories: categories,
                               accounts: accounts, isBalanceVisible: isBalanceVisible)
        }
    }

    // MARK: Sentence

    private func short(_ amount: Double) -> String {
        "Rp" + (isBalanceVisible ? amount.abbreviatedRupiah().replacingOccurrences(of: " ", with: "\u{00A0}") : hiddenAmount)
    }

    private var sentence: Text? {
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

    // MARK: Rows

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            nameRow
            if account.isInvestment {
                let updated = InvestmentSummary(account: account, transactions: transactions).lastUpdated
                row("arrow.triangle.2.circlepath", L("Perbarui nilai"), updated.map { L("Terakhir %@", InvestmentUI.daysAgo($0)) }) { onAction(.updateValue) }
            }
            if let last = transactions.first {
                row("clock.arrow.circlepath", L("Riwayat"), L("Terakhir %@", TransactionDates.dayShort(last.date))) { sheet = .history }
            }
            if account.type != .cash, !account.isInvestment {
                row("repeat", L("Tagihan berulang"), subscriptionsText) { onAction(.subscriptions) }
            }
            if canMove {
                row("arrow.right.square", L("Pindahkan ke Workspace"), nil) { onAction(.move) }
            }
        }
    }

    private var nameRow: some View {
        HStack(spacing: 14) {
            Image(systemName: "tag").font(.system(size: 20)).foregroundStyle(Color.appTextSecondary).frame(width: 32)
            Text(account.name).font(.app(16, weight: .medium)).foregroundStyle(Color.appText).lineLimit(1)
        }
        .frame(minHeight: 52)
    }

    private var subscriptionsText: String {
        let active = subscriptions.filter(\.isActive)
        guard !active.isEmpty else { return L("Belum ada") }
        return L("%1$lld tagihan, %2$@ sebulan", active.count, short(active.reduce(0) { $0 + $1.monthlyAmount }))
    }

    private func row(_ icon: String, _ title: String, _ detail: String?, color: Color = .appTextSecondary, action: @escaping () -> Void) -> some View {
        row(title, detail, color: color, action: action) {
            Image(systemName: icon).font(.system(size: 20)).foregroundStyle(Color.appTextSecondary)
        }
    }

    private func row(_ title: String, _ detail: String?, color: Color = .appTextSecondary, action: @escaping () -> Void,
                     @ViewBuilder icon: () -> some View) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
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
        }
        .buttonStyle(RowPressStyle())
    }

    // MARK: Bottom

    private var bottomBar: some View {
        HStack {
            textButton(L("Arsipkan"), .appTextSecondary) { onAction(.archive) }
            Spacer()
            textButton(L("Hapus dompet"), .appError) { onAction(.delete) }
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(Color.appBackground)
    }

    private func textButton(_ title: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.app(15)).foregroundStyle(color).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Card

/// The wallet's card on its page: logo and name where `WalletStrip` has them, and the amount.
struct WalletFace: View {
    static let height: CGFloat = 150

    let account: Account
    let isMain: Bool
    let isBalanceVisible: Bool
    let onAmount: () -> Void

    private var caption: String {
        if account.isInvestment { return L("Nilai saat ini") }
        guard account.isCreditCard else { return L("Saldo") }
        guard !account.needsCardDetails, let left = account.availableCredit else { return L("Utang") }
        return L("Utang, sisa limit %@", WalletStrip.money(left, isVisible: isBalanceVisible))
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            DefaultWalletTag()
                .padding(.leading, 22)
                .offset(y: isMain ? -DefaultWalletTag.rise : 1)
                .animation(.timingCurve(0.2, 1.3, 0.4, 1, duration: 0.42), value: isMain)
            WalletStrip(account: account, isMain: isMain, statement: nil, isBalanceVisible: isBalanceVisible, height: Self.height, isNameOnly: true)
                .clipShape(RoundedRectangle(cornerRadius: WalletStrip.radius))
                .overlay(alignment: .bottomLeading) { amount }
        }
        .frame(height: Self.height)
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
