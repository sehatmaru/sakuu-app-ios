import SwiftUI

/// How far the pocket is pulled out, and what follows from it.
enum PocketPull {
    static let openAt: CGFloat = 84
    private static let limit: CGFloat = 150

    /// Follows the finger one to one up to the opening point, then drags behind it.
    static func distance(for translation: CGFloat) -> CGFloat {
        let pulled = max(0, -translation)
        return min(pulled > openAt ? openAt + (pulled - openAt) * 0.45 : pulled, limit)
    }

    static func opens(at distance: CGFloat) -> Bool { distance >= openAt }
    /// Whole until 18, gone at 48.
    static func balanceOpacity(at distance: CGFloat) -> CGFloat { 1 - min(max((distance - 18) / 30, 0), 1) }
    static func balanceShift(at distance: CGFloat) -> CGFloat { -(min(distance, 18) + max(0, distance - 18) * 0.3) }
    /// Starts once the balance is gone.
    static func tipOpacity(at distance: CGFloat) -> CGFloat { min(max((distance - 48) / 18, 0), 1) }
}

/// The big total with a pocket of cards peeking in from the right edge: tap either, or pull the pocket left, to open Dompet.
struct HomeHero: View {
    let value: Double
    /// Wallets inside the total; 0 leaves only the total, with no pocket and nothing to open.
    let walletCount: Int
    let isBalanceVisible: Bool
    let onOpen: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("hasPulledPocket") private var hasPulled = false
    /// The hint plays once per launch.
    @MainActor private static var didHint = false

    @State private var pull: CGFloat = 0
    @State private var fan: CGFloat = 0
    @State private var isPulling = false

    private var hasPocket: Bool { walletCount > 0 }
    private var label: String { hasPocket ? L("Total saldo di %lld dompet", walletCount) : L("Total saldo") }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.app(15))
                .foregroundStyle(Color.appTextSecondary)
            HeroAmount(value: value, size: .hero,
                       color: hasPocket ? .appText : .appTextTertiary,
                       prefixColor: hasPocket ? .appTextSecondary : .appTextTertiary,
                       isVisible: isBalanceVisible, weight: .ultraLight)
                .opacity(PocketPull.balanceOpacity(at: pull))
                .offset(x: PocketPull.balanceShift(at: pull))
                .padding(.trailing, hasPocket ? WalletsPocket.peek + 12 : 24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .trailing) { if hasPocket { tip } }
                .overlay(alignment: .trailing) { if hasPocket { pocket } }
        }
        .padding(.leading, 24)
        .contentShape(Rectangle())
        .onTapGesture { onOpen() }
        // without a wallet the card below is the way in
        .allowsHitTesting(hasPocket)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hasPocket ? L("Buka Dompet, %lld dompet", walletCount) : L("Total saldo"))
        .accessibilityValue(isBalanceVisible ? (value < 0 ? "−Rp" : "Rp") + value.formattedAsDigits() : "")
        .accessibilityAddTraits(hasPocket ? .isButton : [])
        .accessibilityAction { if hasPocket { onOpen() } }
        .task { await hint() }
    }

    private var pocket: some View {
        WalletsPocket(fan: fan)
            .offset(x: -pull)
            .frame(width: 44, height: 60, alignment: .trailing)
            .contentShape(Rectangle())
            .gesture(SidewaysPan(leftOnly: true, onMove: { _, translation in move(translation) }, onEnd: release))
    }

    private var tip: some View {
        Text(PocketPull.opens(at: pull) ? L("Lepas untuk buka") : L("Tarik untuk buka Dompet"))
            .font(.app(15, weight: .semibold))
            .foregroundStyle(Color.appPrimaryText)
            .fixedSize()
            .opacity(isPulling ? PocketPull.tipOpacity(at: pull) : 0)
            // gone before the balance fades back in underneath it
            .animation(isPulling ? nil : .easeOut(duration: 0.08), value: isPulling)
            .padding(.trailing, WalletsPocket.peek + 20)
            .offset(x: -pull - WalletsPocket.spread * fan)
    }

    private func move(_ translation: CGFloat) {
        let next = PocketPull.distance(for: translation)
        if PocketPull.opens(at: next), !PocketPull.opens(at: pull) { Haptics.snap() }
        isPulling = true
        pull = next
        fan = min(next / PocketPull.openAt, 1)
    }

    private func release(finished: Bool) {
        guard finished, PocketPull.opens(at: pull) else { return settle() }
        hasPulled = true
        onOpen()
        // stays pulled out while the page slides over it
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            isPulling = false
            pull = 0
            fan = 0
        }
    }

    private func settle() {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.35)) {
            isPulling = false
            pull = 0
            fan = 0
        }
    }

    /// Peeks out 18 pt, then 9, in 1.7 seconds, until the first pull that opened Dompet.
    private func hint() async {
        guard hasPocket, !hasPulled, !reduceMotion, !Self.didHint else { return }
        do {
            // not behind the lock screen, where nobody would see it
            while AppLock.shared.isLocked { try await Task.sleep(for: .milliseconds(300)) }
            try await Task.sleep(for: .milliseconds(900))
            Self.didHint = true
            for (distance, seconds, rest) in [(18.0, 0.27, 0.31), (0, 0.27, 0), (9, 0.17, 0), (0, 0.24, 0.44)] {
                guard !isPulling else { return }
                withAnimation(.easeInOut(duration: seconds)) {
                    pull = distance
                    fan = distance / 18 * 0.35
                }
                try await Task.sleep(for: .seconds(seconds + rest))
            }
        } catch {
            if !isPulling { pull = 0; fan = 0 }
        }
    }
}

/// A green pocket seen from the side, mouth to the left, with three cards coming out of it. Only its first `peek`
/// points show; the rest lies past the edge of the screen.
struct WalletsPocket: View {
    /// 0 = cards tucked in, 1 = pulled out and tilted.
    var fan: CGFloat = 0

    static let peek: CGFloat = 36
    /// How far the front of the cards moves out at full fan.
    static let spread: CGFloat = 16

    // left edge, top, height, pull-out, tilt; the page-coloured rim keeps the cards apart
    private let cards: [(color: String, x: CGFloat, y: CGFloat, height: CGFloat, out: CGFloat, angle: Double)] = [
        ("D9A93A", 0.8, 7, 38, 16, -7),
        ("472B91", 6.8, 9, 37, 10, -3),
        ("1A1F71", 12.8, 8, 38, 4, 0),
    ]

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(cards.indices, id: \.self) { i in
                let card = cards[i]
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color(hex: card.color))
                    .overlay(alignment: .topLeading) {
                        if i == cards.count - 1 {
                            RoundedRectangle(cornerRadius: 1.5).fill(Color(hex: "F3D48A"))
                                .frame(width: 6, height: 8)
                                .padding(.leading, 5).padding(.top, 6)
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.appBackground, lineWidth: 1.6))
                    .frame(width: 44, height: card.height)
                    .rotationEffect(.degrees(card.angle * fan))
                    .offset(x: card.x - card.out * fan, y: card.y)
            }
            UnevenRoundedRectangle(topLeadingRadius: 7, bottomLeadingRadius: 7, bottomTrailingRadius: 27, topTrailingRadius: 27)
                .fill(Color.appBrand)
                .overlay(alignment: .leading) {
                    Path { p in
                        p.move(to: CGPoint(x: 7, y: 7))
                        p.addLine(to: CGPoint(x: 7, y: 47))
                    }
                    .stroke(Color(hex: "9CCBB6"), style: StrokeStyle(lineWidth: 1.9, lineCap: .round, dash: [4.5, 3.5]))
                }
                .frame(width: 63, height: 54)
                .offset(x: 22.8)
        }
        .frame(width: Self.peek, height: 54, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}
