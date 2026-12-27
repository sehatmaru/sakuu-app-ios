import SwiftUI
import PhotosUI

/// Profil tab: account, appearance and notification settings, and sign-out.
struct ProfileView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @ObservedObject private var appLock = AppLock.shared
    @StateObject private var viewModel: ProfileViewModel
    @ObservedObject private var plus = PlusStore.shared

    /// Today's cash and assets, for the previews in the "Total saldo di Beranda" sheet.
    var cash: Double = 0
    var assets: Double = 0

    init(viewModel: ProfileViewModel = ProfileViewModel(), cash: Double = 0, assets: Double = 0) {
        self.cash = cash
        self.assets = assets
        _viewModel = StateObject(wrappedValue: viewModel)
    }

    @State private var showLogoutAlert = false
    @State private var analyticsOn = Analytics.isEnabled
    /// The ✦ button would sit on top of the pop-up's Batal button, so it steps aside while the pop-up is open.
    @State private var smartButtonHold = SmartButtonHold()
    @State private var showsPayday = false
@ObservedObject private var workspaceStore = WorkspaceStore.shared
    @State private var isCancellingPayday = false
    @State private var cancelPaydayFailed = false
    @State private var isPaydayFlashing = false
    /// Mirrors PaydaySetting.day (0 = not set) so the row updates when the payday changes.
    @AppStorage("paydayDay") private var paydayDay = 0
    /// Mirrors PaydaySetting.schedule so the pending-change banner follows it.
    @AppStorage("paydaySchedule") private var paydaySchedule = Data()

    @State private var showsHomeBalance = false
    @State private var showsTheme = false
    @State private var showsLanguage = false
    @State private var showsUsageData = false
    @State private var showsExport = false
    @State private var homeBalanceFailed = false
    @AppStorage(HomeBalanceSetting.key) private var homeBalanceMode = HomeBalanceMode.cash.rawValue

    @AppStorage("appLanguage") private var appLanguage = "id"
    @AppStorage("appTheme") private var appTheme: ThemeOption = .system
    @AppStorage("memberSince") private var memberSince: Double = Date().timeIntervalSince1970

    enum ThemeOption: String, CaseIterable {
        case light = "Terang"
        case dark = "Gelap"
        case system = "Sistem"
    }

    /// The free plan row opens the offer as a page.
    @State private var plusOffer: PlusReason?

    private var appVersion: String {
        "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0") (\(AppUpdateStore.currentBuild))"
    }

    private var memberSinceDate: String {
        let date = Date(timeIntervalSince1970: memberSince)
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        formatter.locale = AppLanguage.locale
        return formatter.string(from: date)
    }

    private var languageLabel: String {
        appLanguage == "id" ? "Indonesia" : "English"
    }

    /// Bumped by "Tautkan akun" on the notice: a new stack puts Profil back at its top, where the Apple and Google buttons are.
    @State private var stackReset = 0
    @State private var intro: ProfileIntro.Phase = ProfileIntro.hasPlayed ? .done : .waiting
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// How many menu rows fit on the screen below the header (and the taller guest card), counted at 50 points each.
    private var introRows: Int {
        let height = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.screen.bounds.height ?? 874
        return Int((height - (authViewModel.currentUser?.isGuest == true ? 460 : 210)) / 50) + 1
    }
    @State private var showsAutoRecord = false
    @State private var autoRecipe: AutoRecipe?
    @State private var announcedPage: AnnouncedPage?
    @ObservedObject private var notificationRouter = NotificationRouter.shared

    /// The Profil pages an announcement can open (Push Manager destinations).
    private enum AnnouncedPage: String, Identifiable {
        case subscription, workspace, categories, notifications, invite, whats_new
        var id: String { rawValue }
    }

    /// An announcement asked for one of these pages: Profil goes back to its top first, then pushes it.
    private func openAnnouncedPage() {
        guard let name = notificationRouter.pendingProfilePage else { return }
        notificationRouter.pendingProfilePage = nil
        guard let page = AnnouncedPage(rawValue: name) else { return }
        stackReset += 1
        Task { try? await Task.sleep(for: .milliseconds(400)); announcedPage = page }
    }

    /// Catat otomatis, or one of its pages, right on top of Profil.
    private func openAutoRecord() {
        guard let page = notificationRouter.pendingAutoRecord else { return }
        notificationRouter.pendingAutoRecord = nil
        showsExport = false
        stackReset += 1
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            if case .recipe(let recipe) = page { autoRecipe = recipe } else { showsAutoRecord = true }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    // Design "Profil Revamp": the hero, then the plan row (or the guest card), then settings.
                    profileHeader
                    if authViewModel.currentUser?.isGuest == true { guestCard.introCard(0) }
                    VStack(alignment: .leading, spacing: 0) {
                        if authViewModel.currentUser?.isGuest != true { subscriptionRow }
                        dataSection
                        featureSection
                        appearanceSection
                        aboutSection
                        accountSection
                        Text(authViewModel.currentUser?.isGuest == true
                             ? "Sakuu \(appVersion)"
                             : L("Bergabung sejak %@", memberSinceDate) + " · Sakuu \(appVersion)")
                            .font(.app(13))
                            .foregroundStyle(Color.appTextTertiary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 18)
                            .padding(.bottom, 16)
                            .introFade(14)
                    }
                    .padding(.horizontal, 24)
                }
                .environment(\.profileIntro, intro)
                .environment(\.profileIntroRows, introRows)
                // Reduce Motion: the whole page fades in, nothing moves
                .opacity(reduceMotion && intro == .waiting ? 0 : 1)
                .animation(intro == .playing ? .linear(duration: 0.2) : nil, value: intro)
            }
            .scrollsToTopOnTabTap()
            .background(Color.appBackground)
            .fadesUnderBars()
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showsPayday) {
                PaydaySheet(context: .settings) { day in
                    guard day != nil else { return }
                    ToastCenter.shared.show(workspaceStore.showsSwitcher ? WorkspaceStore.paydaySaved(shared: !workspaceStore.activeIsPersonal) : L("Tanggal gajian disimpan"))
                    withAnimation(.easeOut(duration: 0.2)) { isPaydayFlashing = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
                        withAnimation(.easeOut(duration: 0.6)) { isPaydayFlashing = false }
                    }
                }
            }
            .sheet(isPresented: $showsHomeBalance) {
                BalanceSheet(selection: homeBalanceMode, cash: cash, assets: assets) { mode in
                    saveHomeBalance(mode)
                }
            }
            .sheet(isPresented: $showsTheme) {
                ThemeSheet(selection: appTheme.rawValue) { raw in
                    if let option = ThemeOption(rawValue: raw) {
                        appTheme = option
                        Analytics.track(.settingChanged, ["setting": "theme", "value": option == .light ? "light" : option == .dark ? "dark" : "system"])
                    }
                }
            }
            .sheet(isPresented: $showsUsageData) {
                UsageDataSheet(isOn: analyticsOn) { on in
                    analyticsOn = on
                    if on { Analytics.turnOn() } else { Analytics.turnOff() }
                }
            }
            .sheet(isPresented: $showsLanguage) {
                LanguageSheet(selection: appLanguage) { code in
                    guard code != appLanguage else { return }
                    // Cached dashboard state holds pre-rendered text (health tips, month labels).
                    AppDataCache.shared.clearAll()
                    appLanguage = code
                    Analytics.track(.settingChanged, ["setting": "language", "value": code == "en" ? "en" : "id"])
                }
            }
            .sheet(isPresented: $showsExport) {
                ExportSheet()
            }
            .alert("Gagal menyimpan", isPresented: $homeBalanceFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Gagal menyimpan. Coba lagi.")
            }
            .fullScreenCover(item: $plusOffer) { PlusPaywallView(reason: $0) }
            .onAppear {
                viewModel.loadProfile(from: authViewModel.currentUser)
                if intro == .waiting {
                    // on the way to another page: nobody is here to see it
                    let passesThrough = notificationRouter.pendingProfilePage != nil || notificationRouter.pendingAutoRecord != nil
                    intro = passesThrough ? .done : .playing
                    ProfileIntro.hasPlayed = true
                }
                openAnnouncedPage()
                openAutoRecord()
            }
            .onDisappear { intro = .done }
            .onChange(of: authViewModel.profileLinkRequests) { _, _ in stackReset += 1 }
            .navigationDestination(isPresented: $showsAutoRecord) { AutoRecordView().detailPage() }
            .navigationDestination(item: $autoRecipe) { AutoRecipeDetailView(recipe: $0).detailPage() }
            .navigationDestination(item: $announcedPage) { page in
                switch page {
                case .subscription: PlusStatusView().detailPage()
                case .workspace: WorkspaceListView().detailPage()
                case .categories: CategoriesView()
                case .notifications: NotificationSettingsView().detailPage()
                case .invite: ReferralView().detailPage()
                case .whats_new: ReleaseHistoryView().detailPage()
                }
            }
            .onChange(of: notificationRouter.pendingProfilePage) { _, _ in openAnnouncedPage() }
            .onChange(of: notificationRouter.pendingAutoRecord) { _, _ in openAutoRecord() }
            .onChange(of: showLogoutAlert) { _, isOpen in
                if isOpen { smartButtonHold.hold() } else { smartButtonHold.release() }
            }
            // the same pop-up as "Matikan Smart Tracker?" (BUG-36)
            .confirmDialog(isPresented: $showLogoutAlert, icon: "rectangle.portrait.and.arrow.right", destructive: true,
                           title: authViewModel.currentUser?.isGuest == true ? L("Keluar dari akun tamu?") : L("Keluar dari Sakuu?"),
                           message: authViewModel.currentUser?.isGuest == true
                               ? L("Data tamumu tidak bisa dibuka lagi setelah keluar. Tautkan akunmu dulu untuk menyimpannya.")
                               : L("Kamu akan keluar. Datamu tetap tersimpan."),
                           confirmTitle: L("Keluar")) { showLogoutAlert = false; authViewModel.logout() }
        }
        .id(stackReset)
        .trackScreen("profile")
    }

    // MARK: - Header and status cards (design "Profil Revamp" 1a)

    /// The hero (design "Profil Revamp"): a big name, the email and "Ubah profil" on the left, the photo on the right.
    /// Guests have no profile to edit.
    private var profileHeader: some View {
        let isGuest = authViewModel.currentUser?.isGuest == true
        return HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                Text(authViewModel.currentUser?.fullName ?? "User")
                    .font(.app(34, weight: .bold))
                    .tracking(0.2)
                    .foregroundStyle(Color.appText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .introLine(43, delay: 0.04, duration: 0.52)
                Text(isGuest ? L("Belum tertaut ke akun") : authViewModel.currentUser?.email ?? "")
                    .font(.app(15))
                    .foregroundStyle(Color.appTextSecondary)
                    .lineLimit(1)
                    .introLine(22, delay: 0.12, duration: 0.48)
                    .padding(.top, 4)
                if !isGuest {
                    NavigationLink { ProfileEditView(viewModel: viewModel, authViewModel: authViewModel).detailPage() } label: {
                        Text(L("Ubah profil")).font(.app(17, weight: .semibold)).foregroundStyle(Color.appPrimary)
                            .introEdit()
                            .frame(minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .padding(.top, 6)
                }
            }
            Spacer(minLength: 8)
            ProfileIntroAvatar(initials: authViewModel.currentUser?.initials ?? "U",
                               image: authViewModel.avatarImage, isLoading: authViewModel.isLoadingAvatar,
                               isExpected: authViewModel.currentUser?.avatarURL != nil && !authViewModel.hasTriedAvatar)
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    /// One row for the plan: "Sakuu Pro" (green) or "Sakuu Gratis" (grey). Pro opens the plan page, free opens the offer.
    private var subscriptionRow: some View {
        let isPro = plus.isPlus
        let label = HStack(spacing: 14) {
            Image("SakuMark").resizable().scaledToFill().frame(width: 24, height: 24)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .frame(width: 24)
                .introIcon(0)
            Text(L("Langganan")).font(.app(16)).foregroundStyle(Color.appText).introTitle(0)
            Spacer(minLength: 8)
            Text(isPro ? L("Sakuu Pro") : L("Sakuu Gratis"))
                .font(.app(14, weight: .semibold))
                .foregroundStyle(isPro ? Color.appBackground : Color.appText)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(isPro ? Color.appPrimary : Color.appFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .introPill(0)
            chevron.introValue(0)
        }
        .frame(minHeight: 48)
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        return Group {
            if isPro {
                NavigationLink(destination: PlusStatusView().detailPage()) { label }
            } else {
                Button { plusOffer = .general } label: { label }
            }
        }
        .buttonStyle(RowPressStyle())
    }

    /// Guests cannot buy Plus yet: the honest ask is saving their data by signing in (design "Tautkan akun" 1a).
    private var guestCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.shield").font(.system(size: 22)).foregroundStyle(Color.appPrimary)
                Text(L("Tautkan akunmu")).font(.app(20, weight: .semibold))
            }
            Text(L("Masuk agar catatanmu bisa diakses lagi saat ganti iPhone atau instal ulang Sakuu."))
                .font(.app(15)).foregroundStyle(Color.appTextSecondary).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            Text(L("Data tamu dihapus jika kamu tidak membuka Sakuu selama 90 hari."))
                .font(.app(13)).foregroundStyle(Color.appTextSecondary).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            GuestUpgradeButtons().padding(.top, 18)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.appFill, in: RoundedRectangle(cornerRadius: 20))
        .padding(.horizontal, 24)
        .padding(.bottom, 6)
    }

    private var longUntil: String { untilText("d MMM yyyy") }
    private var shortUntil: String { untilText("d MMM") }

    /// The end date of the paid or trial period; the internal test switch has none.
    private func untilText(_ format: String) -> String {
        guard let date = plus.entitlement.until else { return "-" }
        let formatter = DateFormatter()
        formatter.dateFormat = format
        formatter.locale = AppLanguage.locale
        return formatter.string(from: date)
    }

    // MARK: - Sections

    /// Design "Profil Revamp": one Data section (no caption "Keuangan"); values sit on the right
    /// and subtitles that only repeated the value are gone.
    private var dataSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionCaption(1, workspaceStore.showsSwitcher ? L("Workspace") : L("Data"))

            if workspaceStore.showsSwitcher {
                NavigationLink(destination: WorkspaceListView().detailPage()) {
                    row(2, icon: "building.2", title: L("Workspace"), workspace: workspaceStore.active) {
                        chevron
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowPressStyle())
            }

            NavigationLink(destination: CategoriesView()) {
                row(3, icon: "square.grid.2x2", title: L("Kategori")) {
                    chevron
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())

            Button { if canEditPayday { showsPayday = true } } label: {
                row(4, icon: "calendar", title: workspaceStore.showsSwitcher ? workspaceStore.paydayTitle : L("Tanggal gajian")) {
                    Text(paydayDay == 0 ? L("Belum diatur") : "\(paydayDay)")
                        .font(.app(15))
                        .foregroundStyle(Color.appTextSecondary)
                        .contentTransition(.numericText())
                    if canEditPayday { chevron }
                }
                .background(isPaydayFlashing ? Color(light: 0xE8F5EE, dark: 0x1E3A2C) : .clear)
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())
            .animation(.settle(0.4), value: paydayDay)

            if let pending = pendingPayday {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(L("Gajian pindah ke tanggal %lld mulai %@.", pending.day, PaydayCycle.dayMonth.string(from: pending.from)))
                            .font(.app(13))
                            .foregroundStyle(Color.appTextSecondary)
                        if isCancellingPayday {
                            HStack(spacing: 4) {
                                ProgressView().controlSize(.mini)
                                Text(L("Membatalkan")).font(.app(13, weight: .semibold))
                            }
                            .foregroundStyle(Color.appTextTertiary)
                        } else {
                            Button(L("Batalkan")) { cancelPendingPayday() }
                                .font(.app(13, weight: .semibold))
                                .foregroundStyle(Color.appPrimary)
                        }
                        Spacer(minLength: 0)
                    }
                    if cancelPaydayFailed {
                        Text(L("Tidak bisa membatalkan. Coba lagi."))
                            .font(.app(13)).foregroundStyle(Color.appError)
                    }
                }
                .padding(.top, 10)
                .introFade(4)
                .transition(.opacity)
            }
        }
        .animation(.settle(0.3), value: pendingPayday != nil)
    }

    /// K33: only the Owner changes the payday; members see it.
    private var canEditPayday: Bool { !workspaceStore.showsSwitcher || workspaceStore.canEditActive }

    private var pendingPayday: PaydayEntry? {
        _ = paydaySchedule
        return PaydayCycle.current.pending
    }

    private func cancelPendingPayday() {
        isCancellingPayday = true
        cancelPaydayFailed = false
        Task {
            do { try await SupabaseSDK.cancelPendingPayday() } catch { cancelPaydayFailed = true }
            isCancellingPayday = false
            NotificationCenter.default.post(name: .dataDidChange, object: nil)
        }
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color.appTextTertiary)
    }

    private var featureSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionCaption(5, L("Fitur"))

            NavigationLink(destination: SmartTrackerSettingsView().detailPage()) {
                row(6, icon: "sparkles", title: L("Smart tracker")) {
                    chevron
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())


            Button { showsHomeBalance = true } label: {
                row(7, icon: "house", title: L("Total saldo")) {
                    Text(homeBalanceMode == HomeBalanceMode.all.rawValue ? L("Kas + aset") : L("Kas saja"))
                        .font(.app(15))
                        .foregroundStyle(Color.appTextSecondary)
                    chevron
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())

            Button { showsExport = true } label: {
                row(8, icon: "square.and.arrow.up", title: L("Ekspor data")) {
                    chevron
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())

        }
    }

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionCaption(14, L("Tentang Sakuu"))

            NavigationLink(destination: ReleaseHistoryView().detailPage()) {
                row(14, icon: "party.popper", title: L("Yang baru")) { chevron }
                    .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())

            ForEach([("lock.shield", L("Kebijakan Privasi"), LegalLinks.privacy), ("doc.text", L("Syarat dan Ketentuan"), LegalLinks.terms)], id: \.1) { icon, title, url in
                Link(destination: url) {
                    row(14, icon: icon, title: title) {
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Color.appTextTertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(RowPressStyle())
            }

            Button { showsUsageData = true } label: {
                row(14, icon: "chart.bar", title: L("Bantu perbaiki Sakuu")) {
                    Text(analyticsOn ? L("Nyala") : L("Mati"))
                        .font(.app(15))
                        .foregroundStyle(Color.appTextSecondary)
                    chevron
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())
        }
    }

    private var accountSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionCaption(14, L("Akun"))

            // guests take no part in referrals: no menu, no code (K6)
            if authViewModel.currentUser?.isGuest == false {
                NavigationLink(destination: ReferralView().detailPage()) {
                    row(14, icon: "person.2", title: L("Ajak teman"),
                        subtitle: plus.isPlus ? L("Bagikan kodemu ke teman") : L("Dapat +10 bantuan AI per teman")) { chevron }
                        .contentShape(Rectangle())
                }
                .buttonStyle(RowPressStyle())
                
            }

            #if DEBUG
            do {
                NavigationLink(destination: TestMenuView().detailPage()) {
                    row(14, icon: "hammer", title: "Menu uji") { chevron }
                        .contentShape(Rectangle())
                }
                .buttonStyle(RowPressStyle())
            }
            #endif

            logoutButton.introFade(14)
        }
    }

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionCaption(9, L("Pengaturan"))

            Button { showsTheme = true } label: {
                row(10, icon: "moon", title: L("Tema")) {
                    Text(LocalizedStringKey(appTheme.rawValue))
                        .font(.app(15))
                        .foregroundStyle(Color.appTextSecondary)
                    chevron
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())

            Button { showsLanguage = true } label: {
                row(11, icon: "globe", title: L("Bahasa")) {
                    Text(languageLabel)
                        .font(.app(15))
                        .foregroundStyle(Color.appTextSecondary)
                    chevron
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())

            NavigationLink(destination: NotificationSettingsView().detailPage()) {
                row(12, icon: "bell", title: L("Notifikasi")) { chevron }
                    .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())

            NavigationLink(destination: AppLockSettingsView().detailPage()) {
                row(13, icon: AppLock.method.icon, title: L("Kunci aplikasi")) {
                    Text(appLock.isOn ? L("Nyala") : L("Mati"))
                        .font(.app(15))
                        .foregroundStyle(Color.appTextSecondary)
                    chevron
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())
        }
    }

    /// Optimistic: the mirror flips at once so Beranda follows; the profile row is rolled back if the save fails.
    private func saveHomeBalance(_ mode: HomeBalanceMode) {
        guard mode.rawValue != homeBalanceMode else { return }
        let previous = homeBalanceMode
        homeBalanceMode = mode.rawValue
        // guests have no profile row; the device mirror is all there is
        guard let id = authViewModel.currentUser.flatMap({ UUID(uuidString: $0.id) }) else { return }
        Task {
            do {
                try await SupabaseSDK.updateHomeBalanceMode(profileId: id, mode: mode)
            } catch {
                homeBalanceMode = previous
                homeBalanceFailed = true
            }
        }
    }

    private func sectionCaption(_ index: Int, _ title: String) -> some View {
        Text(title)
            .font(.app(13))
            .tracking(0.2)
            .foregroundStyle(Color.appTextSecondary)
            .introFade(index)
            .padding(.top, 24)
            .padding(.bottom, 4)
    }

    private func row<Trailing: View>(_ index: Int, icon: String, title: String, subtitle: String? = nil, isDestructive: Bool = false, workspace: Workspace? = nil, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 14) {
            if let workspace {
                WorkspaceBadge(workspace, size: 24).frame(width: 24).introIcon(index)
            } else {
                Image(systemName: icon)
                    .font(.system(size: 19))
                    .foregroundStyle(isDestructive ? Color.appError : Color.appTextSecondary)
                    .frame(width: 24)
                    .introIcon(index)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.app(16))
                    .foregroundStyle(isDestructive ? Color.appError : Color.appText)
                if let subtitle {
                    Text(subtitle)
                        .font(.app(13))
                        .foregroundStyle(Color.appTextSecondary)
                }
            }
            .introTitle(index)
            Spacer(minLength: 8)
            HStack(spacing: 14) { trailing() }.introValue(index)
        }
        .frame(minHeight: 48)
        .padding(.vertical, 2)
    }

    // MARK: - Logout

    /// The design system's destructive pill.
    private var logoutButton: some View {
        Button {
            showLogoutAlert = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "rectangle.portrait.and.arrow.right").font(.system(size: 17))
                Text("Keluar").font(.app(16, weight: .medium))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Color(hex: "D93636"), in: Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .padding(.top, 28)
    }
}

// MARK: - Profile Edit

struct ProfileEditView: View {
    @ObservedObject var viewModel: ProfileViewModel
    @ObservedObject var authViewModel: AuthViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var pickerItem: PhotosPickerItem?
    @State private var deletesAccount = false
    @State private var isSavingPhoto = false
    @State private var showsName = false
    @State private var showsPicker = false
    @AppStorage("memberSince") private var memberSince: Double = Date().timeIntervalSince1970

    private var isGuest: Bool { authViewModel.currentUser?.isGuest == true }
    private var trimmed: String { viewModel.displayName.trimmingCharacters(in: .whitespaces) }
    /// "Simpan" lights up only when the name actually changed and is not empty (design).
    private var changed: Bool { !trimmed.isEmpty && trimmed != (authViewModel.currentUser?.displayName ?? "") }
    private var shownName: String { trimmed.isEmpty ? L("Nama") : trimmed }
    private var photo: UIImage? { authViewModel.avatarImage }
    private var initials: String {
        let parts = trimmed.split(separator: " ").prefix(2)
        return parts.isEmpty ? "U" : parts.map { String($0.prefix(1)).uppercased() }.joined()
    }
    private var memberSinceLabel: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        formatter.locale = AppLanguage.locale
        return formatter.string(from: Date(timeIntervalSince1970: memberSince))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    photoRow
                    Button { showsName = true } label: {
                        row(L("Nama")) {
                            Text(shownName).font(.app(16)).foregroundStyle(Color.appTextSecondary).lineLimit(1)
                            chevron
                        }
                    }
                    .buttonStyle(RowPressStyle())
                    row(L("Email")) {
                        Text(isGuest ? L("Mode tamu") : authViewModel.currentUser?.email ?? "")
                            .font(.app(16)).foregroundStyle(Color.appTextSecondary).lineLimit(1)
                    }
                    row(L("Bergabung sejak")) {
                        Text(memberSinceLabel).font(.app(16)).foregroundStyle(Color.appTextSecondary)
                    }
                    if !isGuest { deleteRow }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 48)
            }
        }
        .fillsBehindKeyboard()
        .navigationTitle(L("Ubah profil"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { viewModel.loadProfile(from: authViewModel.currentUser) }
        .sheet(isPresented: $showsName) {
            ProfileNameSheet(original: authViewModel.currentUser?.displayName ?? trimmed, initial: viewModel.displayName) { value in
                viewModel.displayName = value
                return await save()
            }
            .presentationDetents([.medium])
        }
        .navigationDestination(isPresented: $deletesAccount) {
            DeleteAccountView(authViewModel: authViewModel).detailPage()
        }
    }

    // MARK: Pieces

    private var chevron: some View {
        Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.appTextTertiary)
    }

    private func row<Trailing: View>(_ title: String, titleColor: Color = .appText, minHeight: CGFloat = 48, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 12) {
            Text(title).font(.app(16)).foregroundStyle(titleColor)
            Spacer(minLength: 12)
            trailing()
        }
        .frame(minHeight: minHeight)
        .contentShape(Rectangle())
    }

    /// Tapping the row picks a photo and saves it at once; a long press offers "Hapus foto".
    private var photoRow: some View {
        Button { showsPicker = true } label: {
            row(L("Foto profil"), minHeight: 56) {
                InitialsAvatar(initials: initials, size: 44, fontSize: 16, image: photo, isLoading: authViewModel.isLoadingAvatar)
                    .overlay { if isSavingPhoto { Circle().fill(.black.opacity(0.35)); ProgressView().tint(.white) } }
                chevron
            }
        }
        .buttonStyle(RowPressStyle())
        .photosPicker(isPresented: $showsPicker, selection: $pickerItem, matching: .images)
        .accessibilityLabel(L("Ganti foto"))
        .contextMenu {
            if photo != nil { Button(L("Hapus foto"), role: .destructive) { savePhoto(nil) } }
        }
        .onChange(of: pickerItem) { _, item in
            Task {
                guard let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
                savePhoto(image)
                pickerItem = nil
            }
        }
    }

    /// Straight into the delete flow: it explains the 30 days, asks why and confirms by typing.
    private var deleteRow: some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(Color.appDivider).frame(height: 1).padding(.bottom, 4)
            Button { deletesAccount = true } label: {
                row(L("Hapus akun"), titleColor: Color.appError) {
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.appError)
                }
            }
            .buttonStyle(RowPressStyle())
            Text(L("Kamu punya 30 hari untuk membatalkan penghapusan akun."))
                .font(.app(14)).foregroundStyle(Color.appTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 0)
        }
        .padding(.top, 20)
    }

    /// Saves the photo (nil removes it) on its own, leaving a half-typed name alone.
    private func savePhoto(_ image: UIImage?) {
        guard !isSavingPhoto, let name = authViewModel.currentUser?.displayName else { return }
        isSavingPhoto = true
        Task {
            defer { isSavingPhoto = false }
            if let updated = await viewModel.saveProfile(user: authViewModel.currentUser, photo: image, removePhoto: image == nil, name: name) {
                authViewModel.currentUser = updated
                authViewModel.avatarImage = image
                ToastCenter.shared.show(image == nil ? L("Foto dihapus") : L("Foto profil diperbarui"))
            } else {
                ToastCenter.shared.show(viewModel.errorMessage ?? L("Foto belum tersimpan. Coba lagi."), icon: .error)
            }
        }
    }

    /// Saves the name; true when it went through (the sheet closes then).
    private func save() async -> Bool {
        guard changed, !viewModel.isLoading else { return false }
        if let updated = await viewModel.saveProfile(user: authViewModel.currentUser, photo: nil) {
            authViewModel.currentUser = updated
            ToastCenter.shared.show(L("Profil berhasil disimpan"))
            return true
        } else if let error = viewModel.errorMessage {
            ToastCenter.shared.show(error, icon: .error)
        }
        return false
    }
}

/// Edits the name: a field with a counter, Batal and Simpan.
private struct ProfileNameSheet: View {
    @Environment(\.dismiss) private var dismiss
    let original: String
    let onSave: (String) async -> Bool
    @State private var name: String
    @State private var isSaving = false
    @FocusState private var focused: Bool

    init(original: String, initial: String, onSave: @escaping (String) async -> Bool) {
        self.original = original
        self.onSave = onSave
        _name = State(initialValue: initial)
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("Nama")).font(.app(22, weight: .bold)).tracking(-0.3)
                .padding(.horizontal, 24).padding(.top, 20)
            HStack(spacing: 8) {
                TextField("", text: $name, prompt: Text(L("Nama")).foregroundStyle(Color.appTextTertiary))
                    .font(.app(17)).tint(.appPrimary)
                    .textContentType(.name).submitLabel(.done)
                    .focused($focused)
                Text("\(name.count)/30").font(.app(13)).foregroundStyle(Color.appTextTertiary).monospacedDigit()
            }
            .padding(.horizontal, 16).frame(height: 56)
            .background(Color.appFill, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 8)
            .onChange(of: name) { _, value in if value.count > 30 { name = String(value.prefix(30)) } }
        }
        .disabled(isSaving)
        .filterSheet {
            SmartSheetFooter(primary: L("Simpan"), isBusy: isSaving, isEnabled: !trimmed.isEmpty && trimmed != original, secondary: L("Batal"),
                             onPrimary: {
                                 isSaving = true
                                 Task {
                                     if await onSave(trimmed) { dismiss() }
                                     isSaving = false
                                 }
                             }, onSecondary: { dismiss() })
        }
    }
}
