import SwiftUI

/// While setup is saved: the picked wallets drop into the pocket one by one. The welcome screen goes on from its last frame;
/// a failure pulls the last card out again and offers another try.
struct SetupSavingView: View {
    let wallets: [SetupBank]
    let isFailed: Bool
    /// Pro was bought in the last step: a failed save must not make anyone buy it twice.
    let hasPro: Bool
    let onRetry: () -> Void
    let onBack: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var isFalling = false
    @State private var isSlow = false
    @State private var bumps = 0

    private static let first = 0.25, step = 0.33, fall = 0.72
    /// How long the drop takes, also with few wallets or none.
    static func length(wallets: Int) -> Double { first + Double(max(wallets, 3)) * step + 0.65 }

    private var title: String {
        isFailed ? L("Belum tersimpan") : isSlow ? L("Masih menyimpan") : wallets.isEmpty ? L("Menyiapkan sakumu") : L("Memasukkan dompetmu ke saku")
    }
    private var detail: String {
        guard isFailed else { return isSlow ? L("Koneksimu agak lambat. Jangan tutup Sakuu dulu.") : L("Sebentar ya.") }
        return hasPro ? L("Sakuu Pro-mu sudah aktif, tidak perlu beli lagi. Periksa koneksimu, lalu coba lagi.")
            : L("Periksa koneksimu. Jawabanmu masih ada di iPhone ini.")
    }

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            let stage = PocketStage(size: CGSize(width: geo.size.width, height: geo.size.height + safe.top + safe.bottom))
            ZStack(alignment: .top) {
                cards(stage).offset(y: stage.waitingTop)
                StagePocket(stage: stage, color: scheme == .dark ? .white : .appBrand, front: .appCardBlue, bumps: bumps)
                    .offset(y: stage.waitingTop)
                VStack(spacing: 8) {
                    Text(title).font(.app(26, weight: .bold)).tracking(-0.4).foregroundStyle(Color.appText)
                        .accessibilityAddTraits(.isHeader)
                    Text(detail).font(.app(16)).lineSpacing(2).foregroundStyle(Color.appTextSecondary)
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .id(title)
                .transition(.opacity)
                .padding(.horizontal, 24).padding(.top, stage.savingText)
                if isFailed {
                    VStack(spacing: 4) {
                        PrimaryButton(title: L("Coba lagi"), action: onRetry)
                        Button(action: onBack) {
                            Text("Kembali ke setup").font(.app(16, weight: .medium)).foregroundStyle(Color.appText)
                                .frame(maxWidth: .infinity).frame(height: 46).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 24).padding(.bottom, stage.bottom)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .transition(.opacity)
                }
            }
            .frame(width: stage.size.width, height: stage.size.height, alignment: .top)
            .offset(y: -safe.top)
            .animation(.easeOut(duration: 0.3), value: title)
            .animation(reduceMotion ? nil : .timingCurve(0.3, 1.4, 0.5, 1, duration: 0.5), value: isFailed)
        }
        .background(Color.appBackground.ignoresSafeArea())
        .task { await run() }
        .onChange(of: title, initial: true) { _, _ in AccessibilityNotification.Announcement(title + ". " + detail).post() }
    }

    private func run() async {
        isFalling = true
        let start = Date.now
        func wait(until seconds: Double) async { try? await Task.sleep(for: .seconds(max(0, seconds + start.timeIntervalSinceNow))) }
        if !reduceMotion {
            for landing in wallets.isEmpty ? [0.4, 1] : wallets.indices.map({ Self.first + Double($0) * Self.step + 0.6 }) {
                await wait(until: landing)
                bumps += 1
            }
        }
        await wait(until: 6)
        guard !Task.isCancelled, !isFailed else { return }
        isSlow = true
        for beat in 0..<3 where !reduceMotion {
            await wait(until: 6.4 + Double(beat) * 1.4)
            bumps += 1
        }
    }

    // MARK: Cards

    /// Drawn in the pocket's own box and cut off at its edge.
    private func cards(_ stage: PocketStage) -> some View {
        ZStack(alignment: .top) {
            ForEach(Array(wallets.enumerated()), id: \.element.id) { index, bank in
                let side: CGFloat = index % 2 == 0 ? -1 : 1
                if isFailed, index == wallets.count - 1 {
                    face(bank).rotationEffect(.degrees(-side * 4)).offset(y: -26).transition(.offset(y: 170))
                } else if !reduceMotion {
                    face(bank).modifier(Drop(isOn: isFalling, delay: Self.first + Double(index) * Self.step, side: side))
                }
            }
        }
        .frame(width: PocketStage.pocket.width, height: PocketStage.pocket.height, alignment: .top)
        .mask(alignment: .top) { Rectangle().frame(width: 420, height: 628).offset(y: PocketStage.edge - 628) }
        .scaleEffect(stage.scale, anchor: .top)
        .frame(height: PocketStage.pocket.height * stage.scale, alignment: .top)
        .accessibilityHidden(true)
    }

    private func face(_ bank: SetupBank) -> some View {
        RoundedRectangle(cornerRadius: 15).fill(bank.color)
            .overlay { CardSurface.sweep }
            .overlay { CardSurface.dim }
            .overlay(alignment: .topLeading) {
                CardLogoBox(logo: bank.id, symbol: bank.type.cardSymbol, color: bank.color, size: CGSize(width: 46, height: 28), radius: 7).padding(12)
            }
            .clipShape(RoundedRectangle(cornerRadius: 15))
            .frame(width: 190, height: 112)
    }

    /// In from above at a slant, straight over the pocket, then down into it.
    private struct Drop: ViewModifier {
        let isOn: Bool
        let delay: Double
        let side: CGFloat

        private struct Place { var x: CGFloat; var y: CGFloat = -322; var turn: Double; var opacity = 0.0 }

        func body(content: Content) -> some View {
            let over = SetupSavingView.fall * 0.62, into = SetupSavingView.fall * 0.38
            content.keyframeAnimator(initialValue: Place(x: side * 40, turn: side * 14), trigger: isOn) { view, place in
                view.rotationEffect(.degrees(place.turn)).offset(x: place.x, y: place.y).opacity(place.opacity)
            } keyframes: { _ in
                KeyframeTrack(\.opacity) { LinearKeyframe(0, duration: delay); LinearKeyframe(1, duration: 0.09) }
                KeyframeTrack(\.x) { LinearKeyframe(side * 40, duration: delay); LinearKeyframe(0, duration: over, timingCurve: .easeOut) }
                KeyframeTrack(\.turn) {
                    LinearKeyframe(side * 14, duration: delay)
                    LinearKeyframe(-side * 3, duration: over, timingCurve: .easeOut)
                    LinearKeyframe(0, duration: into)
                }
                KeyframeTrack(\.y) {
                    LinearKeyframe(-322, duration: delay)
                    LinearKeyframe(-38, duration: over, timingCurve: .easeOut)
                    LinearKeyframe(134, duration: into, timingCurve: .easeIn)
                }
            }
        }
    }
}
