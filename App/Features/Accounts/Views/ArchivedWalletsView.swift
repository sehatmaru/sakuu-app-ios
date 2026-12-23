import SwiftUI

/// Diarsipkan: archived wallets standing in their pockets like on the wallet list, each with "Pulihkan".
struct ArchivedWalletsView: View {
    let accounts: [Account]
    let onRestore: (Account) async -> Bool
    @AppStorage("isBalanceVisible") private var isBalanceVisible = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var restoring: Set<String> = []
    /// What the page shows: a restored wallet keeps its place until its card is out.
    @State private var shown: [Account]
    /// Restored, their places empty while the stack still has to close up.
    @State private var lifted: Set<String> = []
    @State private var flights: [Flight] = []
    @State private var stackTops = StackTops()

    init(accounts: [Account], onRestore: @escaping (Account) async -> Bool) {
        self.accounts = accounts
        self.onRestore = onRestore
        _shown = State(initialValue: accounts)
    }

    /// A card on its way back to the list.
    private struct Flight: Identifiable {
        let account: Account
        /// Its place on the page as it left.
        let y: CGFloat
        /// The corner of what stood in front of it.
        let bite: CGFloat
        var id: String { account.id }
    }

    /// Kept outside view state so scrolling doesn't re-render the page.
    private final class StackTops {
        var values: [Account.AccountType: CGFloat] = [:]
    }

    private static let space = "arsip"
    /// Same types and order as the wallet list.
    private static let types: [Account.AccountType] = [.bank, .ewallet, .cash, .credit, .investment]

    var body: some View {
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                header
                ScrollView {
                    // drawn over each other, so the empty pocket does not push the last one down as it fades
                    ZStack(alignment: .top) {
                        if shown.isEmpty, flights.isEmpty { emptyState.transition(.opacity) }
                        VStack(spacing: 18) {
                            ForEach(Self.types, id: \.self) { type in
                                let wallets = shown.filter { $0.type == type }
                                if !wallets.isEmpty { stack(type, wallets).transition(.opacity.animation(.easeOut(duration: 0.2))) }
                            }
                        }
                        .padding(.horizontal, 24)
                    }
                    // keeps its width when the last stack goes, so that one only fades
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
                    .padding(.bottom, 40)
                }
                .scrollIndicators(.hidden)
            }
            // over the title, and out of the scroll view's edges
            ForEach(flights) { flight in
                RestoredCard(account: flight.account, isBalanceVisible: isBalanceVisible, y: flight.y, bite: flight.bite) { land(flight) }
            }
            .padding(.horizontal, 24)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .coordinateSpace(.named(Self.space))
        .onChange(of: accounts) { _, new in
            // restored ones stay until their card has left
            shown = shown.compactMap { old in new.first { $0.id == old.id } ?? (restoring.contains(old.id) ? old : nil) }
                + new.filter { account in !shown.contains { $0.id == account.id } }
        }
        .background(Color.appBackground)
        // the page draws its own title: a restored card flies over it
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden()
        .background { KeepSwipeBack(isOn: true) }
    }

    private var header: some View {
        Text("Diarsipkan").font(.app(17, weight: .semibold)).foregroundStyle(Color.appText)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity).frame(height: 44)
            .overlay(alignment: .leading) {
                Button { dismiss() } label: {
                    Image(systemName: "chevron.left").font(.system(size: 20)).foregroundStyle(Color.appText)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L("Kembali"))
                .padding(.leading, 16)
            }
    }

    private func stack(_ type: Account.AccountType, _ wallets: [Account]) -> some View {
        WalletStack(type: type, accounts: wallets, mainID: nil, isBalanceVisible: isBalanceVisible, lifted: lifted, restore: { account in
            .init(isBusy: restoring.contains(account.id)) { restore(account) }
        })
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.space)).minY } action: { [stackTops] top in
            stackTops.values[type] = top
        }
    }

    private func restore(_ account: Account) {
        restoring.insert(account.id)
        Task {
            guard await onRestore(account) else {
                restoring.remove(account.id)
                ToastCenter.shared.show(L("Gagal memulihkan dompet"), icon: .error)
                return
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            let wallets = shown.filter { $0.type == account.type }
            let index = wallets.firstIndex { $0.id == account.id } ?? 0
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : nil) { _ = lifted.insert(account.id) }
            if !reduceMotion {
                flights.append(Flight(account: account, y: (stackTops.values[account.type] ?? 0) + CGFloat(index) * StackPlace.strip,
                                      bite: index == wallets.count - 1 ? 14 : WalletStrip.radius))
            }
            try? await Task.sleep(for: .seconds(0.2))
            withAnimation(reduceMotion ? nil : .timingCurve(0.2, 0.95, 0.25, 1, duration: 0.5)) { shown.removeAll { $0.id == account.id } }
            lifted.remove(account.id)
            restoring.remove(account.id)
            if reduceMotion { toast(account) }
        }
    }

    private func land(_ flight: Flight) {
        withAnimation(.easeOut(duration: 0.3)) { flights.removeAll { $0.id == flight.id } }
        toast(flight.account)
    }

    private func toast(_ account: Account) {
        ToastCenter.shared.show(L("%@ dipulihkan", account.name), icon: .success)
    }

    /// The pocket waiting for its first card.
    private var emptyState: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                ForEach(0..<3) { index in
                    let shape = RoundedRectangle(cornerRadius: WalletStrip.radius)
                    shape.fill(Color.appBackground)
                        .overlay { shape.strokeBorder(Color.appTextTertiary, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])) }
                        .frame(height: CGFloat(3 - index) * 56 + 24)
                        .scaleEffect(1 - CGFloat(2 - index) * 0.05, anchor: .top)
                        .offset(y: CGFloat(index) * 56)
                }
                WalletPocket(symbol: "archivebox", title: L("Arsip"), count: 0).offset(y: 168)
            }
            .frame(height: 168 + StackPlace.pocketHeight, alignment: .top)
            .accessibilityHidden(true)
            Text("Belum ada yang diarsipkan").font(.app(20, weight: .semibold)).tracking(-0.2).foregroundStyle(Color.appText)
                .padding(.top, 34)
            Text("Dompet yang diarsipkan disimpan di sini, lengkap dengan riwayatnya.")
                .font(.app(15)).foregroundStyle(Color.appTextSecondary).lineSpacing(3).multilineTextAlignment(.center)
                .padding(.top, 8)
                .padding(.horizontal, 16)
        }
        .padding(.horizontal, 24)
    }
}

/// A restored card: up out of its stack, then on over the title and off the screen.
private struct RestoredCard: View {
    let account: Account
    let isBalanceVisible: Bool
    let y: CGFloat
    let bite: CGFloat
    let onGone: () -> Void
    @State private var time: CGFloat = 0

    var body: some View {
        RestoredCardFrame(time: time, account: account, isBalanceVisible: isBalanceVisible, y: y, bite: bite)
            .onAppear { withAnimation(.linear(duration: RestoreFlight.duration)) { time = 1 } completion: { onGone() } }
    }
}

/// Its places on one clock from 0 to 1.
enum RestoreFlight {
    static let duration = 0.7
    static let rise: CGFloat = 56
    /// 0.28 of the 0.7 seconds.
    private static let out: CGFloat = 0.4
    private static let leave = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.6, y: 0), endControlPoint: UnitPoint(x: 0.9, y: 0.4))
    // ponytail: a card's height and the tallest status bar, with room to spare
    private static let end: CGFloat = -180

    static func y(_ time: CGFloat, from start: CGFloat) -> CGFloat {
        let top = start - rise
        return time < out ? start - rise * WalletPull.first.value(at: WalletPull.share(time, 0, out))
            : top + (min(end, top) - top) * leave.value(at: WalletPull.share(time, out, 1))
    }

    /// How much of the part that stood behind the next card is out, 0 to 1.
    static func opening(_ time: CGFloat) -> CGFloat {
        let hidden = WalletStrip.fullHeight - StackPlace.strip
        return time < out ? min(rise * WalletPull.first.value(at: WalletPull.share(time, 0, out)) / hidden, 1) : 1
    }
}

private struct RestoredCardFrame: View, @MainActor Animatable {
    var time: CGFloat
    let account: Account
    let isBalanceVisible: Bool
    let y: CGFloat
    let bite: CGFloat

    var animatableData: CGFloat {
        get { time }
        set { time = newValue }
    }

    var body: some View {
        let opening = RestoreFlight.opening(time)
        // what is in front starts 1.5 higher, with its outline
        let bite = bite + 1.5
        let outline = CardOutline(edge: -bite + (WalletStrip.radius + bite) * opening)
        WalletStrip(account: account, isMain: false, statement: nil, isBalanceVisible: isBalanceVisible, restore: .init(isBusy: false) {})
            .frame(height: StackPlace.strip - 1.5 + (WalletStrip.fullHeight - StackPlace.strip + 1.5) * opening, alignment: .top)
            .clipShape(outline)
            .background {
                // only over what is behind it, not over what is still in front
                outline.stroke(Color.appBackground, lineWidth: 3).mask(Rectangle().padding(.horizontal, -2).padding(.top, -2).padding(.bottom, -2 * opening))
                outline.fill(account.walletColor).overlay { outline.fill(CardSurface.dim) }
            }
            .offset(y: RestoreFlight.y(time, from: y))
    }
}
