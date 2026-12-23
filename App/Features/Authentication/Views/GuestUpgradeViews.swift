import SwiftUI

/// When Beranda asks a guest to save their account (Enhancement 3, US3): after 5 transactions or 3 days, whichever
/// comes first; closing it pauses it for 3 days and the third close ends it for good (Profil stays the way in).
enum GuestCardPolicy {
    static let minTransactions = 5
    static let minDays = 3
    static let pauseDays = 3
    static let maxDismissals = 3
    static let countKey = "guestCardDismissCount"
    static let untilKey = "guestCardHiddenUntil"

    static func shows(isGuest: Bool, transactionCount: Int, signedUpAt: Date?, dismissCount: Int, hiddenUntil: Date?,
                      now: Date = Date()) -> Bool {
        guard isGuest, dismissCount < maxDismissals else { return false }
        if let hiddenUntil, now < hiddenUntil { return false }
        if transactionCount >= minTransactions { return true }
        guard let signedUpAt else { return false }
        return now.timeIntervalSince(signedUpAt) >= Double(minDays) * 86_400
    }

    /// The counters belong to this device's guest, so they start over for another account.
    static func resetCounters() {
        UserDefaults.standard.removeObject(forKey: countKey)
        UserDefaults.standard.removeObject(forKey: untilKey)
    }
}

/// The sign-in screen's two buttons: Apple (dark) and Google (outlined).
struct GuestUpgradeButtons: View {
    @EnvironmentObject private var authViewModel: AuthViewModel
    /// Two small pills side by side, for the card on Beranda.
    var isCompact = false

    var body: some View {
        if isCompact { compact } else { full }
    }

    private var compact: some View {
        HStack(spacing: 8) {
            NoticeButton(title: "Apple", icon: "apple.logo", style: .ink) { authViewModel.startGuestLink(provider: .apple) }
                .disabled(authViewModel.isLinking)
            Button { authViewModel.startGuestLink() } label: {
                HStack(spacing: 6) {
                    if authViewModel.isLinking {
                        ProgressView().tint(Color.appText)
                    } else {
                        Image("GoogleLogo").resizable().scaledToFit().frame(width: 16, height: 16)
                        Text(verbatim: "Google")
                    }
                }
                .font(.app(15, weight: .semibold))
                .foregroundStyle(Color.appText)
                .padding(.horizontal, 20)
                .frame(height: 44)
                .background(Color.appBackground, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.appBorder, lineWidth: 1))
            }
            .buttonStyle(PressScaleStyle())
            .disabled(authViewModel.isLinking)
        }
    }

    private var full: some View {
        VStack(spacing: 10) {
            Button { authViewModel.startGuestLink(provider: .apple) } label: {
                HStack(spacing: 10) {
                    Image(systemName: "apple.logo").font(.system(size: 20))
                    Text("Masuk dengan Apple")
                }
                .font(.app(17, weight: .semibold))
                .foregroundStyle(Color.appBackground)
                .frame(maxWidth: .infinity).frame(height: 52)
                .background(Color.appText, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(authViewModel.isLinking)

            Button { authViewModel.startGuestLink() } label: {
                HStack(spacing: 10) {
                    if authViewModel.isLinking {
                        ProgressView().tint(Color.appText)
                    } else {
                        Image("GoogleLogo").resizable().scaledToFit().frame(width: 19, height: 19)
                        Text("Masuk dengan Google")
                    }
                }
                .font(.app(17, weight: .semibold))
                .foregroundStyle(Color.appText)
                .frame(maxWidth: .infinity).frame(height: 52)
                .overlay(Capsule().stroke(Color.appBorder, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(authViewModel.isLinking)

            Text("Sudah punya akun Sakuu? Gunakan metode masuk yang kamu pakai sebelumnya.")
                .font(.app(12)).foregroundStyle(Color.appTextSecondary)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
    }
}

/// The card on Beranda that reminds a guest to keep their data, without chasing them. Closing it leaves a line that
/// says where to find it again.
struct GuestSaveCard: View {
    @EnvironmentObject private var authViewModel: AuthViewModel
    @AppStorage(GuestCardPolicy.countKey) private var dismissCount = 0
    @AppStorage(GuestCardPolicy.untilKey) private var hiddenUntil = 0.0
    let transactionCount: Int
    /// Test builds force the card or the note after closing it (HomePreview).
    var preview: HomePreview.Kind?
    /// Closed just now: the card is replaced by a note until Beranda is left.
    @State private var justClosed = false

    private var isVisible: Bool {
        if let preview { return preview == .guest }
        return authViewModel.welcome == nil && GuestCardPolicy.shows(
            isGuest: authViewModel.currentUser?.isGuest == true,
            transactionCount: transactionCount,
            signedUpAt: SupabaseSDK.client.auth.currentUser?.createdAt,
            dismissCount: dismissCount,
            hiddenUntil: hiddenUntil > 0 ? Date(timeIntervalSince1970: hiddenUntil) : nil)
    }

    var body: some View {
        Group {
            if isVisible {
                card.transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
            } else if preview == .guestClosed || (justClosed && authViewModel.currentUser?.isGuest == true) {
                closedNote.transition(.opacity)
            }
        }
        .animation(.settle(0.4), value: isVisible)
        .animation(.settle(0.4), value: justClosed)
    }

    private var closedNote: some View {
        (Text("Kartu ditutup. Kamu bisa masuk kapan saja dari Profil. ")
            + Text("Tampilkan lagi").foregroundStyle(Color.appPrimary))
            .font(.app(13)).foregroundStyle(Color.appTextSecondary)
            .padding(.horizontal, 24).padding(.top, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                dismissCount = max(0, dismissCount - 1)
                hiddenUntil = 0
                justClosed = false
            }
            .accessibilityAddTraits(.isButton)
    }

    private var card: some View {
        NoticeCard(icon: "checkmark.shield.fill", title: L("Tautkan akunmu"),
                   message: L("Masuk agar catatanmu bisa diakses lagi saat ganti iPhone atau instal ulang Sakuu."),
                   onClose: {
            dismissCount += 1
            hiddenUntil = Date().addingTimeInterval(Double(GuestCardPolicy.pauseDays) * 86_400).timeIntervalSince1970
            justClosed = true
        }) {
            GuestUpgradeButtons(isCompact: true)
        }
    }
}

// MARK: - The sheet

/// One sheet for the whole question (design "Tautkan akun" 2a-2d): the account already exists, a second warning,
/// the wait, and a failure that leaves the guest account as it was.
struct GuestLinkSheet: View {
    @EnvironmentObject private var authViewModel: AuthViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch authViewModel.guestLinkStep {
            case .beforeLogin: beforeLogin
            case .emailUnverified: emailUnverified
            case .askSwitch: ask
            case .confirmSwitch: confirm
            case .working(let text): working(text)
            case .failed(let message): failed(message)
            case .none: Color.clear.frame(height: 1)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.settle(0.35), value: authViewModel.guestLinkStep)
        .filterSheet { footer }
    }

    /// The buttons of the step, in the one footer every sheet uses.
    @ViewBuilder private var footer: some View {
        switch authViewModel.guestLinkStep {
        case .beforeLogin:
            SmartSheetFooter(primary: L("Tautkan akun"), secondary: L("Batal"),
                             onPrimary: { authViewModel.confirmGuestLink() }, onSecondary: { authViewModel.cancelSwitch() })
        case .emailUnverified, .failed:
            SmartSheetFooter(primary: L("Coba lagi"), secondary: L("Tutup"),
                             onPrimary: { authViewModel.retryLink() }, onSecondary: { authViewModel.cancelSwitch() })
        case .askSwitch:
            SmartSheetFooter(primary: L("Beralih ke akun itu"), secondary: L("Batal"),
                             onPrimary: { authViewModel.askSwitchConfirmation() }, onSecondary: { authViewModel.cancelSwitch() })
        case .confirmSwitch:
            SmartSheetFooter(primary: L("Beralih"), destructive: true, secondary: L("Batal"),
                             onPrimary: { authViewModel.switchToExistingAccount() }, onSecondary: { authViewModel.cancelSwitch() })
        case .working:
            SmartSheetFooter(primary: L("Sebentar ya"), isBusy: true)
        case .none:
            EmptyView()
        }
    }

    /// Title 22 bold and the line under it, as on every sheet.
    private func heading(_ title: String, _ text: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.app(22, weight: .bold)).tracking(-0.3).foregroundStyle(Color.appText)
                .fixedSize(horizontal: false, vertical: true)
            if let text {
                Text(text).font(.app(17)).foregroundStyle(Color.appTextSecondary).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func chip(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(Color.appTextSecondary)
            Text(text).font(.app(14, weight: .medium))
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Color.appSheetField, in: Capsule())
    }

    private func chips(_ summary: (wallets: Int, transactions: Int)) -> some View {
        HStack(spacing: 8) {
            chip("wallet.bifold", Lx("\(summary.wallets) dompet", en: "\(summary.wallets) wallet\(summary.wallets == 1 ? "" : "s")"))
            chip("receipt", Lx("\(summary.transactions) transaksi", en: "\(summary.transactions) transaction\(summary.transactions == 1 ? "" : "s")"))
        }
    }

    /// "Data tamu yang akan ditinggalkan": what the guest gives up, so the choice is an informed one.
    private var leaving: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Data tamu yang akan ditinggalkan").font(.app(13)).foregroundStyle(Color.appTextSecondary)
            if let summary = authViewModel.switchSummary {
                chips(summary)
                if summary.wallets == 0 && summary.transactions == 0 {
                    Text("Belum ada data di akun tamu ini.").font(.app(13)).foregroundStyle(Color.appTextSecondary)
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle").font(.system(size: 16))
                    Text("Ringkasan data tamu belum tersedia")
                }
                .font(.app(14)).foregroundStyle(Color.appTextSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 14)
        .background(Color.appSheetField, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// Why the guest is here: one title for every feature that needs an account, nil for the plain "save your data" entry.
    private var reasonTitle: String? {
        authViewModel.guestLinkReason == .general ? nil : L("Masuk untuk memakai fitur ini")
    }

    /// Before the Apple or Google screen opens. Short on purpose: the question about an existing account comes later.
    private var beforeLogin: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading(reasonTitle ?? L("Simpan datamu ke akun ini?"),
                    reasonTitle == nil ? L("Tautkan Apple atau Google agar catatanmu tetap ada.")
                                       : L("Tautkan Apple atau Google. Catatan tamumu ikut tersimpan."))
            Text(L("Data tamu dihapus jika Sakuu tidak dibuka selama 90 hari."))
                .font(.app(14)).foregroundStyle(Color.appTextTertiary).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        }
    }

    private var emailUnverified: some View {
        heading(L("Email belum terverifikasi"),
                authViewModel.linkProvider == .apple
                    ? L("Verifikasi email akun Apple ini dulu, lalu coba lagi. Datamu masih aman.")
                    : L("Verifikasi email akun Google ini dulu, lalu coba lagi. Datamu masih aman."))
    }

    private var ask: some View {
        VStack(alignment: .leading, spacing: 18) {
            heading(authViewModel.linkProvider == .apple
                    ? L("Akun Apple ini sudah terdaftar. Mau beralih ke akun itu?")
                    : L("Akun Google ini sudah terdaftar. Mau beralih ke akun itu?"))
            VStack(spacing: 0) {
                leaving
                Image(systemName: "arrow.down").font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color.appTextSecondary).padding(.vertical, 4)
                if let email = authViewModel.switchTargetEmail {
                    HStack(spacing: 12) {
                        if authViewModel.linkProvider == .apple {
                            Image(systemName: "apple.logo").font(.system(size: 20)).frame(width: 20, height: 20)
                        } else {
                            Image("GoogleLogo").resizable().scaledToFit().frame(width: 20, height: 20)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Akun tujuan · kamu akan masuk ke").font(.app(13)).foregroundStyle(Color.appTextSecondary)
                            Text(email).font(.app(16, weight: .semibold))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 14)
                    .background(Color.appSheetField, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
    }

    private var confirm: some View {
        VStack(alignment: .leading, spacing: 16) {
            heading(L("Sebelum beralih"), L("Data tamu ini tidak ikut pindah dan dihapus setelah 30 hari. Tidak bisa dipulihkan."))
            if let summary = authViewModel.switchSummary { chips(summary) }
        }
    }

    private func working(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            heading(text, L("Sebentar ya, jangan tutup Sakuu."))
            ProgressView().controlSize(.large).tint(Color.appPrimary)
        }
    }

    private func failed(_ message: String) -> some View {
        heading(L("Belum berhasil menautkan"), message)
    }
}

/// Shows the sheet while there is something to ask or tell, and the toast once a guest has saved their account.
struct GuestLinkPresentation: ViewModifier {
    @EnvironmentObject private var authViewModel: AuthViewModel

    private var isWorking: Bool {
        if case .working = authViewModel.guestLinkStep { return true }
        return false
    }

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: Binding(
                get: { authViewModel.guestLinkStep != .none },
                set: { if !$0 { authViewModel.cancelSwitch() } }
            )) {
                GuestLinkSheet()
                    .environmentObject(authViewModel)
                    // solid background as in the design, not the system's translucent sheet
                    .background(Color.appBackground)
                    .interactiveDismissDisabled(isWorking)
            }
            .onChange(of: authViewModel.linkSucceeded) { _, done in
                guard done else { return }
                ToastCenter.shared.show(L("Akun tertaut"))
                authViewModel.linkSucceeded = false
            }
    }
}

extension View {
    func guestLinkDialogs() -> some View { modifier(GuestLinkPresentation()) }
}
