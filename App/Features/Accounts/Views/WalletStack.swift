import SwiftUI

/// Where one card sits in its stack, measured from the top of the stack.
struct StackPlace: Equatable {
    /// How much of a card shows above the next one.
    static let strip: CGFloat = 54
    /// The same while the pocket is closed.
    static let peek: CGFloat = 8
    static let pocketHeight: CGFloat = 62

    let y: CGFloat
    let scale: CGFloat
    let isShown: Bool

    /// Closed, the last three cards peek out of the pocket; the default wallet, always first, takes the back spot.
    init(index: Int, count: Int, leadsWithMain: Bool, isOpen: Bool) {
        guard !isOpen else {
            (y, scale, isShown) = (CGFloat(index) * Self.strip, 1, true)
            return
        }
        let shown = min(count, 3)
        var depth = count - 1 - index
        if leadsWithMain, count > 3 {
            if index == 0 { depth = 2 } else if depth == 2 { depth = 3 }
        }
        let step = CGFloat(min(depth, 2))
        y = max(CGFloat(shown - 1) - step, 0) * Self.peek
        scale = 1 - step * 0.045
        isShown = depth < shown
    }

    /// The pocket starts right after the last strip.
    static func pocketTop(count: Int, isOpen: Bool) -> CGFloat {
        isOpen ? CGFloat(count) * strip : CGFloat(min(count, 3)) * peek
    }
}

/// The wallets of one type as cards standing in a green pocket. The pocket is the title and the total; tapping it
/// pushes the cards in or lets them out.
struct WalletStack: View {
    let type: Account.AccountType
    /// The default wallet first.
    let accounts: [Account]
    let mainID: String?
    var isOpen = true
    let isBalanceVisible: Bool
    /// Drawn by the page while they move, so their places here stay empty.
    var lifted: Set<String> = []
    var statement: (Account) -> CreditStatement? = { _ in nil }
    var onToggle: () -> Void = {}
    var onOpen: (Account) -> Void = { _ in }
    /// On Diarsipkan: every card has its own button instead of opening, and the pocket stays open.
    var restore: ((Account) -> WalletStrip.Restore)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var leadsWithMain: Bool { accounts.first?.id == mainID }
    private var pocketTop: CGFloat { StackPlace.pocketTop(count: accounts.count, isOpen: isOpen) }

    private func place(_ index: Int) -> StackPlace {
        StackPlace(index: index, count: accounts.count, leadsWithMain: leadsWithMain, isOpen: isOpen)
    }

    var body: some View {
        ZStack(alignment: .top) {
            // with Reduce Motion the two states fade into each other instead of moving
            if reduceMotion { layers.id(isOpen).transition(.opacity) } else { layers }
        }
        .frame(height: pocketTop + StackPlace.pocketHeight, alignment: .top)
        .accessibilityElement(children: .contain)
    }

    private var layers: some View {
        ZStack(alignment: .top) {
            if leadsWithMain, let mainID, !lifted.contains(mainID) {
                DefaultWalletTag()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 22)
                    .offset(y: place(0).y - DefaultWalletTag.rise)
            }
            ForEach(Array(accounts.enumerated()), id: \.element.id) { index, account in
                let place = place(index)
                Group {
                    if let restore {
                        // round below once the card in front of it is out
                        WalletStrip(account: account, isMain: false, statement: nil, isBalanceVisible: isBalanceVisible, restore: restore(account),
                                    bottomRadius: index + 1 < accounts.count && lifted.contains(accounts[index + 1].id) ? WalletStrip.radius : 0)
                    } else {
                        Button { onOpen(account) } label: {
                            WalletStrip(account: account, isMain: account.id == mainID, statement: statement(account),
                                        isBalanceVisible: isBalanceVisible, height: isOpen ? WalletStrip.fullHeight : 36)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(L("Buka dompet"))
                    }
                }
                .scaleEffect(place.scale, anchor: .top)
                .offset(y: place.y)
                .opacity(place.isShown && !lifted.contains(account.id) ? 1 : 0)
                .zIndex(Double(index + 1))
                .allowsHitTesting(isOpen)
                .accessibilityHidden(!isOpen)
            }
            WalletPocket(symbol: type.cardSymbol, title: type.title, count: accounts.count,
                         amount: WalletStrip.money(accounts.reduce(0) { $0 + $1.balance }, isVisible: isBalanceVisible),
                         note: type == .credit ? L("Utang") : nil, isOpen: isOpen, action: restore == nil ? onToggle : nil)
                .offset(y: pocketTop)
                .zIndex(Double(accounts.count + 1))
                // read before its cards
                .accessibilitySortPriority(1)
        }
    }
}

/// One wallet as the visible edge of its card: logo, name and amount. The next card covers the rest.
struct WalletStrip: View {
    static let fullHeight: CGFloat = 82
    nonisolated static let radius: CGFloat = 20

    let account: Account
    let isMain: Bool
    let statement: CreditStatement?
    let isBalanceVisible: Bool
    var height = fullHeight
    /// The note and the amounts beside the name, gone on the wallet's own page.
    var extras: CGFloat = 1

    /// Diarsipkan: the amount goes under the name and Pulihkan takes its place.
    struct Restore {
        let isBusy: Bool
        let action: () -> Void
    }
    var restore: Restore?
    /// Square while another card or the pocket covers it.
    var bottomRadius: CGFloat = 0

    /// What needs saying about the wallet, the first that applies; most say nothing.
    static func note(for account: Account, isMain: Bool, statement: CreditStatement?) -> String? {
        if isMain { return L("Dompet default") }
        if account.needsCardDetails { return L("Lengkapi") }
        if account.isCreditCard {
            guard let statement else { return nil }
            if statement.status == .overdue { return L("Lewat jatuh tempo") }
            return L("Jatuh tempo %@", TransactionDates.dayMonth.string(from: statement.remaining >= 1 ? statement.dueDate : statement.nextDueDate))
        }
        return account.balance < 0 ? L("Saldo minus") : nil
    }

    static func money(_ amount: Double, isVisible: Bool) -> String {
        (amount < 0 && isVisible ? "−Rp" : "Rp") + (isVisible ? amount.formattedAsDigits() : hiddenAmount)
    }

    private var limitLeft: String? {
        guard !account.needsCardDetails, let left = account.availableCredit else { return nil }
        return L("Sisa limit %@", isBalanceVisible ? (left < 0 ? "−Rp" : "Rp") + left.abbreviatedRupiah() : "Rp" + hiddenAmount)
    }

    var body: some View {
        let shape = UnevenRoundedRectangle(topLeadingRadius: Self.radius, bottomLeadingRadius: bottomRadius,
                                           bottomTrailingRadius: bottomRadius, topTrailingRadius: Self.radius)
        HStack(spacing: 12) {
            CardLogoBox(logo: account.brandLogo, symbol: account.typeSymbol, color: account.walletColor,
                        size: CGSize(width: 42, height: 26), radius: 7)
            VStack(alignment: .leading, spacing: 0) {
                let note = restore == nil ? Self.note(for: account, isMain: isMain, statement: statement) : archivedAmount
                // down to the middle as the note goes, half of its line
                Text(account.name).font(.app(16, weight: .semibold)).tracking(-0.2).offset(y: note == nil ? 0 : 7.5 * (1 - extras))
                if let note {
                    Text(note).font(.app(12)).monospacedDigit().foregroundStyle(account.cardInk.opacity(0.85)).opacity(extras)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let restore {
                restoreButton(restore)
            } else if extras > 0 {
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Self.money(account.balance, isVisible: isBalanceVisible)).font(.app(15, weight: .semibold))
                    if let limitLeft { Text(limitLeft).font(.app(12)).foregroundStyle(account.cardInk.opacity(0.85)) }
                }
                .monospacedDigit()
                .fixedSize()
                .layoutPriority(1)
                .opacity(extras)
            }
        }
        .foregroundStyle(account.cardInk)
        .padding(.horizontal, 15)
        .frame(height: StackPlace.strip)
        .frame(height: height, alignment: .top)
        .background(CardSurface.dim)
        .background(alignment: .top) { CardSurface.sweep.frame(height: max(height, WalletFace.height)) }
        .background(account.walletColor)
        .clipShape(shape)
        .background { UnevenRoundedRectangle(topLeadingRadius: Self.radius + 1.5, topTrailingRadius: Self.radius + 1.5).fill(Color.appBackground).padding(-1.5) }
        .contentShape(shape)
        .accessibilityElement(children: restore == nil ? .combine : .contain)
    }

    private var archivedAmount: String {
        let amount = Self.money(account.balance, isVisible: isBalanceVisible)
        return account.isCreditCard ? L("Utang %@", amount) : amount
    }

    private func restoreButton(_ restore: Restore) -> some View {
        Button(action: restore.action) {
            Text("Pulihkan").font(.app(14, weight: .semibold))
                .opacity(restore.isBusy ? 0 : 1)
                .overlay { if restore.isBusy { ProgressView().controlSize(.small).tint(account.cardInk) } }
                .padding(.horizontal, 13)
                .frame(height: 32)
                .background(account.walletColor.isLight ? Color.black.opacity(0.1) : .white.opacity(0.2), in: Capsule())
                .frame(height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .fixedSize()
        .padding(.trailing, -3)
        .disabled(restore.isBusy)
        .accessibilityLabel(L("Pulihkan %@", account.name))
    }
}

/// The pocket the cards stand in: type, number of wallets and their total.
struct WalletPocket: View {
    let symbol: String
    let title: String
    let count: Int
    var amount: String?
    var note: String?
    var isOpen = true
    /// Opens and closes it; without one it only holds the cards.
    var action: (() -> Void)?

    private func shape(_ grow: CGFloat = 0) -> UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 14 + grow, bottomLeadingRadius: 30 + grow,
                               bottomTrailingRadius: 30 + grow, topTrailingRadius: 14 + grow)
    }

    var body: some View {
        if let action {
            Button(action: action) { face }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
                .accessibilityHint(isOpen ? L("Tutup tumpukan") : L("Buka tumpukan"))
        } else {
            face.accessibilityElement().accessibilityLabel(label)
        }
    }

    private var label: String { L("%1$@, %2$lld dompet, %3$@", title, count, amount ?? "") }

    private var face: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(Color.appPocketIcon).frame(width: 42)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(title).font(.app(16, weight: .semibold)).tracking(-0.2)
                    Group {
                        Text(verbatim: "\(count)").font(.app(13)).monospacedDigit()
                        if action != nil {
                            Image(systemName: "chevron.up").font(.system(size: 10, weight: .bold))
                                .rotationEffect(.degrees(isOpen ? 0 : 180))
                        }
                    }
                    .opacity(0.8)
                }
                if let note { Text(note).font(.app(12)).opacity(0.85) }
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            if let amount { Text(amount).font(.app(15, weight: .semibold)).monospacedDigit().fixedSize() }
        }
        .foregroundStyle(Color.appPocketText)
        .padding(.horizontal, 15)
        // centred in what the stitching leaves
        .padding(.top, 8)
        .frame(height: StackPlace.pocketHeight)
        .background(Color.appPocket, in: shape())
        .overlay(alignment: .top) {
            DashedLine().stroke(Color.appPocketStitch, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [5, 4]))
                .frame(height: 2).padding(.horizontal, 16).padding(.top, 8)
        }
        .background { shape(1.5).fill(Color.appBackground).padding(-1.5) }
        .contentShape(shape())
    }
}

/// The cloth label of the default wallet, tucked behind its card.
struct DefaultWalletTag: View {
    /// How far it stands out above the card.
    static let rise: CGFloat = 17

    var body: some View {
        Image(systemName: "star.fill")
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.appPocketIcon)
            .frame(width: 30, height: Self.rise)
            .frame(height: 26, alignment: .top)
            .background(Color.appPocket, in: UnevenRoundedRectangle(topLeadingRadius: 7, topTrailingRadius: 7))
            .accessibilityHidden(true)
    }
}
