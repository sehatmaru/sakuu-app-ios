import SwiftUI

/// The screen after setup is saved. It goes on from the saving screen's last frame: the pocket rises out of a circle of
/// colour and the daily limit counts up. Green for everyone, black and yellow when Sakuu Pro just started.
struct SetupWelcomeView: View {
    let welcome: SetupWelcome
    var onSettled: () -> Void = {}
    let onOpen: (WelcomeNext?) -> Void
    @ObservedObject private var plus = PlusStore.shared
    @State private var counted = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let isPro = welcome.joinedPlus
        let money = welcome.money()
        let recipe = isPro ? AutoRecipe.suggested : nil
        let steps = welcome.steps(money, autoRecord: recipe?.turnOnTitle)
        let look: CelebrationLook = isPro ? .pro : .free
        PocketCelebration(look: look, showsBankNotifications: recipe == .notification, onSettled: onSettled) { isShown, stage in
            VStack(alignment: .leading, spacing: 0) {
                if isPro { ProLine(isShown: isShown, delay: 0.8).padding(.bottom, 4) }
                CelebrationTitle(text: welcome.firstName.map { L("Siap, %@.", $0) } ?? L("Siap."), size: stage.isShort ? 32 : 38)
                    .rise(isShown, delay: 0.9, move: 0.6)
                switch money {
                case .limit(let perDay, let label, let note):
                    limit(perDay, label: label, note: note, isShown: isShown, stage: stage, color: look.accent)
                case .noBalance:
                    sentence(L("Isi saldo dompetmu, lalu Sakuu menghitung batas amanmu setiap hari."), isShown)
                case .noWallet:
                    sentence(L("Tinggal tambah dompet, lalu Sakuu menghitung batas amanmu setiap hari."), isShown)
                }
                if let line = isPro ? ProCelebration.billing(plus.entitlement, willRenew: PlusPurchases.shared.willRenew)
                    : welcome.isPlusPending ? L("Pembelian Pro menunggu persetujuan. Pro aktif sendiri setelah disetujui.") : nil {
                    Text(line).font(.app(15)).foregroundStyle(look.quiet).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, stage.isShort ? 7 : 12)
                        .rise(isShown, delay: 1.45, move: 0.6)
                }
            }
        } buttons: {
            CelebrationButtons(accent: look.accent, ink: look.ink, primary: steps.primary.title, secondary: steps.secondary.title,
                               onPrimary: { onOpen(steps.primary.next) }, onSecondary: { onOpen(steps.secondary.next) })
        }
    }

    private func sentence(_ text: String, _ isShown: Bool) -> some View {
        Text(text).font(.app(20)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            .padding(.top, 10)
            .rise(isShown, delay: 1.05, move: 0.6)
    }

    private func limit(_ amount: Double, label: String, note: String, isShown: Bool, stage: PocketStage, color: Color) -> some View {
        let digits = amount.formattedAsDigits()
        // the size of the final figure, so it does not shrink while counting
        let ems = digits.reduce(0.0) { $0 + ($1.isNumber ? 0.57 : 0.25) }
        let size = min(stage.isShort ? 50 : 66, (stage.size.width - 48 - 34) / max(ems, 1))
        return VStack(alignment: .leading, spacing: 0) {
            Text(label).font(.app(17)).padding(.top, stage.isShort ? 8 : 14)
                .rise(isShown, delay: 1.05, move: 0.6)
            HStack(alignment: .top, spacing: 4) {
                Text(verbatim: "Rp").font(.app(stage.isShort ? 19 : 24)).padding(.top, size * 0.12)
                CountingText(value: reduceMotion ? amount : counted) { $0.formattedAsDigits() }
                    .font(.app(size, weight: .thin)).tracking(-size * 0.05).monospacedDigit().lineLimit(1).fixedSize()
            }
            .foregroundStyle(color)
            .padding(.top, 2)
            .rise(isShown, delay: 1.15, move: 0.6)
            Text(note).font(.app(17)).padding(.top, 4)
                .rise(isShown, delay: 1.25, move: 0.6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([label, amount.formattedAsCurrency(), note].joined(separator: ", "))
        .task {
            try? await Task.sleep(for: .seconds(1.05))
            withAnimation(.timingCurve(0.33, 1, 0.68, 1, duration: 0.8)) { counted = amount }
        }
    }
}
