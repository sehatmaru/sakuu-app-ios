import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @StateObject private var viewModel: DashboardViewModel
    @AppStorage("isBalanceVisible") private var isBalanceVisibleStorage = true

    init(viewModel: DashboardViewModel = DashboardViewModel()) {
        _viewModel = StateObject(wrappedValue: viewModel)
    }
    @State private var isBalanceVisible = true
    @State private var showsSwitcher = false
    @ObservedObject private var workspaceStore = WorkspaceStore.shared
    @State private var showAddSheet = false
    @State private var announcementPaywall: PlusReason?
@StateObject private var tabAvatar = TabAvatarCache()
@ObservedObject private var draftStore = DraftStore.shared
@State private var showsAIConsent = false
@ObservedObject private var plusStore = PlusStore.shared
/// Test builds can show any Beranda card or banner on demand.
@ObservedObject private var homePreview = HomePreview.shared
@State private var showsTrialEnded = false
@State private var trialEndedOffer: PlusReason?
    /// Drives the "Bulan ini" grow-in; reset and set again to replay.
    @State private var isChartShown = false
    /// Day index picked in the "Bulan ini" chart; nil means today.
    @State private var showAllBudgets = false
    @State private var selectedTab: AppTab = .home
    /// Beranda's stack; Dompet is pushed here from the hero's pill.
    @State private var homePath = NavigationPath()
    @State private var showsTransferNotice = false
    @State private var didWelcome = false
    /// "Tambah dompet" on the empty Beranda opens Dompet straight into the add sheet.
    @State private var addsWalletOnOpen = false
    @AppStorage(HomeBalanceSetting.key) private var homeBalanceMode = HomeBalanceMode.cash.rawValue
    @State private var showsSafeInfo = false
    /// What the single attention slot under the hero decides from.
    @AppStorage(GuestCardPolicy.countKey) private var guestDismissCount = 0
    @AppStorage(GuestCardPolicy.untilKey) private var guestHiddenUntil = 0.0
    /// Catat tagihan for an overdue card bill, from the banner or a notification.
    /// Kept as the bill it was opened with, so the sheet survives the reload after paying.
    @State private var recordCard: OverdueCardBill?
    @ObservedObject private var notificationRouter = NotificationRouter.shared
    @Environment(\.scenePhase) private var scenePhase

    enum AppTab: Hashable {
        case home, transactions, budget, profile
        /// The + beside the bar; selecting it opens the form instead of a page.
        case add
    }

    /// Pages pushed on Beranda by value.
    enum HomeRoute: Hashable {
        case wallets
        /// Dompet with this card's detail open.
        case card(String)
        case drafts
    }

    var body: some View {
        tabs
        .onChange(of: showAddSheet) { _, isShown in if isShown { Haptics.add() } }
        .sheet(item: $announcementPaywall) { PlusPaywallView(reason: $0) }
        .tint(.appPrimary)
        .onAppear {
            if !didWelcome {
                didWelcome = true
                Haptics.welcome()
            }
            isBalanceVisible = isBalanceVisibleStorage
            DraftStore.shared.isGuest = authViewModel.currentUser?.isGuest == true
            if let userId = authViewModel.currentUser?.id {
                Task {
                    await SubscriptionBillingService.processDueBills(userId: userId)
                    await viewModel.loadDashboard(userId: userId)
                    // after the screen has its data: this reads every Workspace when the person has shared ones
                    await SubscriptionBillingService.resyncNotifications(userId: userId)
                }
            }
        }
        .onChange(of: isBalanceVisibleStorage) { _, newValue in
            isBalanceVisible = newValue
        }
        .onReceive(NotificationCenter.default.publisher(for: .dataDidChange)) { _ in
            if let userId = authViewModel.currentUser?.id {
                Task {
                    await runRefresh { await viewModel.loadDashboard(userId: userId, forceRefresh: true) }
                }
            }
        }
        .fullScreenCover(item: $recordCard) { bill in
            PayCardBillSheet(card: bill.card, statement: bill.statement, wallets: viewModel.accounts, mode: .record,
                             onPaid: { amount, _, isFull in
                ToastCenter.shared.show(isFull ? L("%@ lunas · pembayaran tercatat", bill.card.name) : L("Pembayaran %@ tercatat", amount.formattedAsCurrency()))
            })
        }
        .onChange(of: notificationRouter.pendingCardId) { _, _ in openPendingRecord() }
        .onChange(of: notificationRouter.opensDrafts) { _, _ in openDraftsIfRequested() }
        .onChange(of: notificationRouter.pendingDestination) { _, _ in openAnnouncementDestination() }
        .onChange(of: notificationRouter.pendingInvestmentId) { _, id in if id != nil { openWalletsPage() } }
        .overlay {
            if selectedTab != .home || homePath.isEmpty, viewModel.hasLoadedOnce, let userId = authViewModel.currentUser?.id {
                // the gate is watched inside, so a page opening or closing does not re-run this whole screen
                SmartButtonGated {
                    SmartTrackerHomeOverlay(userId: userId, isFresh: viewModel.recentTransactions.isEmpty, onOpenQueue: { openDraftsPage() })
                }
            }
        }
        .onAppear { openDraftsIfRequested(); openAnnouncementDestination(); askAIConsentOnce(); announceReferralReward() }
        // the welcome screen after setup sits over Beranda: the AI question waits until it is gone
        .onReceive(PlusStore.shared.$profileApplied) { ready in
            guard ready, authViewModel.currentUser?.isGuest == false else { return }
            Task { if await SupabaseSDK.hasUnseenPlusTransfer() { showsTransferNotice = true } }
        }
        .sheet(isPresented: $showsTransferNotice) { PlusTransferNoticeSheet { showsTransferNotice = false } }
        .onChange(of: showsTransferNotice) { _, shown in if !shown { Task { await SupabaseSDK.markPlusTransferSeen() } } }
        .onReceive(NotificationCenter.default.publisher(for: .openAutoRecord)) { _ in selectedTab = .profile }
        .onReceive(NotificationCenter.default.publisher(for: .openAddWallet)) { _ in
            selectedTab = .home
            addsWalletOnOpen = true
            homePath = NavigationPath([HomeRoute.wallets])
        }
        .onChange(of: authViewModel.welcome == nil) { _, gone in if gone { askAIConsentOnce() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in announceReferralReward() }
        .sheet(isPresented: $showsAIConsent) {
            SmartTrackerConsentSheet(profileId: authViewModel.currentUser.flatMap { UUID(uuidString: $0.id) }) { showsAIConsent = false }
        }
        .onAppear { showsTrialEnded = plusStore.trialEndedSummaryDue }
        .onChange(of: plusStore.entitlement) { _, _ in showsTrialEnded = plusStore.trialEndedSummaryDue }
        .onChange(of: plusStore.profileApplied) { _, _ in showsTrialEnded = plusStore.trialEndedSummaryDue }
        .sheet(isPresented: $showsTrialEnded) {
            TrialEndedSheet(wallets: viewModel.accounts.filter(\.isActive).count, categories: viewModel.categories.count,
                            budgets: viewModel.budgets.count) { trialEndedOffer = .general }
        }
        .plusOffer($trialEndedOffer)
        .onChange(of: viewModel.overdueBills.map(\.id)) { _, _ in openPendingRecord() }
        .fullScreenCover(isPresented: $showAddSheet) {
            if let userId = authViewModel.currentUser?.id {
                AddTransactionView(
                    categories: viewModel.categories,
                    accounts: viewModel.accounts,
                    userId: userId,
                    onSave: {
                        Task {
                            await viewModel.loadDashboard(userId: userId, forceRefresh: true)
                        }
                    }
                )
            }
        }
        .trackScreen("dashboard")
    }

    /// A small notice when a friend's first transaction made this account's AI help grow (Fitur 2 US3). Free real
    /// accounts only: guests take no part and Plus has unlimited help, so no promise is made to them.
    private func announceReferralReward() {
        guard authViewModel.currentUser?.isGuest == false, !PlusStore.shared.isPlus else { return }
        Task {
            guard let summary = try? await SupabaseSDK.fetchReferralSummary() else { return }
            // the bonus no longer resets each month: one running count (its own key, so old monthly counts are not announced)
            let defaults = UserDefaults.standard
            let result = ReferralSummary.rewardDelta(thisMonth: summary.counted, monthKey: "all",
                                                     stored: defaults.string(forKey: "referralRewardSeenTotal"))
            defaults.set(result.stored, forKey: "referralRewardSeenTotal")
            guard result.newFriends > 0 else { return }
            ToastCenter.shared.show(L("Temanmu mencatat transaksi pertama. +%lld jatah AI masuk.", result.newFriends * ReferralSummary.perFriend))
        }
    }

    /// The AI agreement is asked once per person (accounts only; guests cannot turn AI on).
    private func askAIConsentOnce() {
        guard authViewModel.isAuthenticated, authViewModel.welcome == nil, let user = authViewModel.currentUser, !user.isGuest,
              !SmartTrackerConsent.isGranted, !SmartTrackerConsent.hasSeenPrompt(for: user.id) else { return }
        showsAIConsent = true
    }

    /// Tapping the "new drafts" notification: read what was shared, then show Konfirmasi transaksi.
    /// An announcement was tapped: the tab it names opens. Pages this version does not have yet land on Beranda.
    private func openAnnouncementDestination() {
        guard let destination = notificationRouter.pendingDestination else { return }
        notificationRouter.pendingDestination = nil
        let profilePages: Set<String> = ["subscription", "workspace", "categories", "notifications", "invite", "whats_new"]
        switch destination {
        case "transactions": selectedTab = .transactions
        case "budgets": selectedTab = .budget
        case "profile": selectedTab = .profile
        case "wallets": openWalletsPage()
        case "drafts": openDraftsPage()
        case "add_transaction":
            if WorkspaceStore.shared.allowsWriting() { showAddSheet = true } else { selectedTab = .home }
        case "paywall":
            // a guest cannot buy and a Pro account has nothing to buy: both go to the Langganan page instead
            if authViewModel.currentUser?.isGuest == true || PlusStore.shared.isPlus {
                selectedTab = .profile
                notificationRouter.pendingProfilePage = "subscription"
            } else {
                announcementPaywall = .general
            }
        case let page where profilePages.contains(page):
            selectedTab = .profile
            notificationRouter.pendingProfilePage = page
        default: selectedTab = .home
        }
    }

    private func openDraftsIfRequested() {
        guard notificationRouter.opensDrafts else { return }
        notificationRouter.opensDrafts = false
        DraftStore.shared.ingestSharedText()
        openDraftsPage()
    }

    /// A value reminder was tapped: Dompet opens on the Beranda stack and shows Perbarui nilai there.
    private func openWalletsPage() {
        selectedTab = .home
        var path = NavigationPath()
        path.append(HomeRoute.wallets)
        homePath = path
    }

    /// Konfirmasi transaksi is a page on the Beranda stack, not a sheet.
    private func openDraftsPage() {
        selectedTab = .home
        // one assignment, not reset-then-append: two changes to the path in a row can corrupt a stack that is mid-transition
        var path = NavigationPath()
        path.append(HomeRoute.drafts)
        homePath = path
    }

    /// "Sudah, catat" on the notification: open its card once the bills have loaded.
    private func openPendingRecord() {
        guard let id = notificationRouter.pendingCardId,
              let bill = viewModel.overdueBills.first(where: { $0.card.id == id }) else { return }
        notificationRouter.pendingCardId = nil
        recordCard = bill
    }

    // MARK: - Tabs

    /// The system Liquid Glass tab bar: icon-only tabs with + in the middle and the
    /// initials avatar for Profil.
    private var tabs: some View {
        TabView(selection: Binding(
            get: { selectedTab },
            set: { tab in
                if tab == .add { if WorkspaceStore.shared.allowsWriting() { showAddSheet = true } } else { selectedTab = tab }
            }
        )) {
            mainTabs
        }
        .onChange(of: authViewModel.profileLinkRequests) { _, _ in selectedTab = .profile }
    }

    @TabContentBuilder<AppTab>
    private var mainTabs: some TabContent<AppTab> {
        Tab(value: AppTab.home) {
            NavigationStack(path: $homePath) {
                mainContent
                    .navigationDestination(for: HomeRoute.self) { route in
                        switch route {
                        case .wallets:
                            AccountListView(startsAdding: addsWalletOnOpen, path: $homePath)
                        case .card(let id):
                            AccountListView(opensCardId: id, path: $homePath)
                        case .drafts:
                            if let userId = authViewModel.currentUser?.id { DraftQueueView(userId: userId).detailPage() }
                        }
                    }
            }
            .onChange(of: homePath.count) { _, count in if count == 0 { addsWalletOnOpen = false } }
        } label: { tabLabel(L("Beranda"), "house.fill") }
        Tab(value: AppTab.transactions) {
            TransactionListView(isActive: selectedTab == .transactions) { if WorkspaceStore.shared.allowsWriting() { showAddSheet = true } }
        } label: { tabLabel(L("Transaksi"), "list.bullet") }
        Tab(value: AppTab.add) {
            Color.clear
        } label: { tabLabel(L("Tambah transaksi"), "plus") }
        Tab(value: AppTab.budget) {
            BudgetListView()
        } label: { tabLabel(L("Budget"), "chart.pie.fill") }
        Tab(value: AppTab.profile) {
            ProfileView(cash: viewModel.balance, assets: viewModel.assetsTotal)
        } label: {
            Label {
                Text("Profil")
            } icon: {
                Image(uiImage: avatarImage).renderingMode(.original)
            }
            .labelStyle(.iconOnly)
        }
    }

    private func tabLabel(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon).labelStyle(.iconOnly)
    }

    /// The initials avatar drawn as a bitmap, since tab items only take images.
    /// Drawn again only when the initials or the photo change: this runs on every pass over the tabs, and a push
    /// or pop of a page triggers several.
    @MainActor
    private var avatarImage: UIImage {
        tabAvatar.image(initials: authViewModel.currentUser?.initials ?? "U", photo: authViewModel.avatarImage)
    }

    // MARK: - Beranda

    private var mainContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                homeHeader
                WorkspaceStatusBanner()

                if fullErrorMessage != nil {
                    // drawn over the page below, so it sits in the middle of the screen
                    Color.clear.frame(height: 1)
                } else if !viewModel.hasLoadedOnce {
                    homeSkeleton
                } else {
                    summarySection
                    shortcutRow
                    if let bills = homePreview.bills {
                        OverdueBillBanner(bills: bills, isBalanceVisible: isBalanceVisible) { _ in
                            // a made-up bill has no wallet: open the detail of your first real credit card instead
                            if let card = viewModel.accounts.first(where: { $0.isActive && $0.isCreditCard }) {
                                homePath.append(HomeRoute.card(card.id))
                            } else {
                                ToastCenter.shared.show("Contoh tagihan: belum ada kartu kredit untuk dibuka")
                            }
                        }
                        .id(homePreview.kind)
                    } else if !viewModel.billBannerBills.isEmpty {
                        OverdueBillBanner(bills: viewModel.billBannerBills, isBalanceVisible: isBalanceVisible) { bill in
                            homePath.append(HomeRoute.card(bill.card.id))
                        }
                    }
                    if !(hasNoWallets || homePreview.kind == .noWallet) { attentionSlot }
                    if let error = viewModel.errorMessage ?? (homePreview.kind == .errorBanner ? HomePreview.errorMessage : nil) {
                        NoticeLine(icon: "exclamationmark.icloud.fill", tone: .critical, text: error)
                    }
                    if hasNoWallets || homePreview.kind == .noWallet {
                        firstWalletCard
                            .padding(.bottom, 90)
                    } else {
                        SectionDivider().padding(.top, 26)
                        periodSection
                        SectionDivider()
                        budgetSection
                        if !viewModel.upcomingSubscriptions.isEmpty {
                            SectionDivider()
                            billsSection
                        }
                        Color.clear.frame(height: 90)
                    }
                }
            }
            // exactly as wide as the screen: something wider than it (a chart, a long amount) can no longer
            // make Beranda scroll sideways
            .containerRelativeFrame(.horizontal)
            .animation(.easeInOut(duration: 0.3), value: viewModel.hasLoadedOnce)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .background(Color.appBackground)
        .overlay {
            if let message = fullErrorMessage {
                errorStateView(message: message)
                    .padding(24)
            }
        }
        .refreshable { await runRefresh { await refreshEverything() } }
        .toolbar(.hidden, for: .navigationBar)
    }

    /// Pull to refresh on Beranda reads everything again: wallets, transactions, budgets, the period, the plan and the Workspaces.
    /// Dropping the cache and posting `.dataDidChange` makes the other tabs reload on their own.
    private func refreshEverything() async {
        guard let userId = authViewModel.currentUser?.id else { return }
        AppDataCache.shared.clearAll()
        NotificationCenter.default.post(name: .dataDidChange, object: nil)
        async let dashboard: Void = viewModel.loadDashboard(userId: userId, forceRefresh: true)
        async let workspaces: Void = workspaceStore.load()
        async let schedule: Void = SupabaseSDK.refreshPaydaySchedule()
        async let shifts: Void = SupabaseSDK.refreshPaydayShifts()
        async let plan: Void = syncPlan()
        _ = await (dashboard, workspaces, schedule, shifts, plan)
    }

    /// Plus state and the profile, so a change made elsewhere (another device, a purchase) shows up.
    private func syncPlan() async {
        await PlusPurchases.shared.refresh()
        if let session = try? await SupabaseSDK.client.auth.session {
            _ = try? await SupabaseSDK.fetchProfile(authUserId: session.user.id)
        }
    }

    /// The period and what is left of it on the left, the eye on the right.
    /// The load failed before anything showed (or a test build asks for it): the whole page is the error.
    private var fullErrorMessage: String? {
        if homePreview.kind == .errorFull { return HomePreview.errorMessage }
        return viewModel.hasLoadedOnce ? nil : viewModel.errorMessage
    }

    private var homeHeader: some View {
        HStack {
            // as tall as the 34 pt title of Transaksi, so the eye sits at the same height there
            ZStack(alignment: .leading) {
                Text(" ").font(.app(34, weight: .bold)).hidden()
                if workspaceStore.showsSwitcher {
                    // K12: the workspace takes the place of the period; the period stays on the cards below
                    WorkspacePill { showsSwitcher = true }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(PaydayCycle.current.rangeLabel())
                            .font(.app(17, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Color.appText)
                        Text(L("%lld hari lagi", viewModel.daysLeftInPeriod))
                            .font(.app(13))
                            .foregroundStyle(Color.appTextSecondary)
                    }
                }
            }
            Spacer()
            Button {
                withAnimation(.smooth) { isBalanceVisible.toggle() }
                isBalanceVisibleStorage = isBalanceVisible
            } label: {
                // eye.slash is taller than eye; a fixed frame keeps the header (and everything below) still.
                Image(systemName: isBalanceVisible ? "eye" : "eye.slash")
                    .font(.system(size: 20))
                    .foregroundStyle(Color.appText)
                    .frame(width: 28, height: 25)
            }
            .accessibilityLabel(isBalanceVisible ? L("Sembunyikan saldo") : L("Tampilkan saldo"))
        }
        .padding(.horizontal, 24)
        .padding(.top, 10)
        .sheet(isPresented: $showsSwitcher) {
            // the sheet has to be gone before the create flow can open over the app
            WorkspaceSwitcherSheet(
                onCreate: { Task { try? await Task.sleep(for: .milliseconds(400)); workspaceStore.requestCreate() } },
                onJoin: { Task { try? await Task.sleep(for: .milliseconds(400)); workspaceStore.requestJoin() } })
        }
    }

    /// Same order and sizes as the loaded Beranda: labels stay real text, only the numbers and bars shimmer.
    private var homeSkeleton: some View {
        VStack(alignment: .leading, spacing: 0) {
            // saldo, bisa dipakai per hari, hari ke-N
            VStack(alignment: .leading, spacing: 0) {
                Text("Total saldo")
                    .font(.app(15))
                    .foregroundStyle(Color.appTextSecondary)
                SkeletonBlock(width: 240, height: 52, radius: 10)
                    .padding(.top, 2)
                SkeletonBlock(width: 200, height: 22, radius: 8)
                    .padding(.top, 38)
                VStack(alignment: .leading, spacing: 8) {
                    SkeletonBlock(height: 8, radius: 4)
                    SkeletonBlock(width: 110, height: 13)
                }
                .padding(.top, 17)
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 16)

            // Kesehatan and Dompet
            HStack(spacing: 10) {
                SkeletonBlock(height: 48, radius: 24)
                SkeletonBlock(height: 48, radius: 24)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 4)

            SectionDivider().padding(.top, 26)

            // Periode ini
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: L("Periode ini"))
                SkeletonBlock(height: 6, radius: 3)
                    .padding(.top, 14)
                HStack {
                    HStack(spacing: 4) {
                        Text(Lx("Masuk", en: "In")).foregroundStyle(Color.appTextSecondary)
                        SkeletonBlock(width: 44, height: 14)
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Text(Lx("Keluar", en: "Out")).foregroundStyle(Color.appTextSecondary)
                        SkeletonBlock(width: 44, height: 14)
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Text("Net").foregroundStyle(Color.appTextSecondary)
                        SkeletonBlock(width: 44, height: 14)
                    }
                }
                .font(.app(15))
                .padding(.top, 12)
                VStack(alignment: .leading, spacing: 6) {
                    SkeletonBlock(width: 150, height: 30, radius: 8)
                    Text(L("rata-rata / hari")).font(.app(13)).foregroundStyle(Color.appTextSecondary)
                }
                .padding(.top, 22)
                SkeletonBlock(height: 260, radius: 14)
                    .padding(.top, 18)
            }
            .padding(24)
            .padding(.vertical, 4)

            SectionDivider()

            // Budget: three rows
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: L("Budget"))
                VStack(spacing: 22) {
                    ForEach(0..<3, id: \.self) { _ in
                        HStack(spacing: 14) {
                            SkeletonBlock(width: 24, height: 24, radius: 12)
                            VStack(alignment: .leading, spacing: 9) {
                                HStack {
                                    SkeletonBlock(width: 110, height: 16)
                                    Spacer()
                                    SkeletonBlock(width: 80, height: 15)
                                }
                                SkeletonBlock(height: 8, radius: 4)
                            }
                        }
                    }
                }
                .padding(.top, 18)
            }
            .padding(24)
        }
        .accessibilityLabel("Memuat")
    }

    /// 13b: a new user with no wallets gets one card pointing at the first wallet.
    private var firstWalletCard: some View {
        NoticeCard(icon: "wallet.bifold.fill", title: L("Tambah dompet pertamamu"),
                   message: L("Masukkan saldo rekening bank, e-wallet, atau uang tunai supaya total saldo bisa dihitung.")) {
            NoticeButton(title: L("Tambah dompet")) {
                addsWalletOnOpen = true
                homePath.append(HomeRoute.wallets)
            }
        }
    }

    private func errorStateView(message: String) -> some View {
        ErrorStateView(message: message) {
            if let userId = authViewModel.currentUser?.id {
                Task {
                    await viewModel.loadDashboard(userId: userId, forceRefresh: true)
                }
            }
        }
    }

    // MARK: Summary

    /// Big total: kas by default, kas + aset when Profil says so. Under it what can be spent per day and how far the
    /// period has come.
    private var summarySection: some View {
        let showsWealth = viewModel.hasInvestments && homeBalanceMode == HomeBalanceMode.all.rawValue
        return VStack(alignment: .leading, spacing: 0) {
            Text("Total saldo")
                .font(.app(15))
                .foregroundStyle(Color.appTextSecondary)
            HeroAmount(value: showsWealth ? viewModel.wealth : viewModel.balance, size: .hero,
                       color: hasNoWallets ? .appTextTertiary : .appText,
                       prefixColor: hasNoWallets ? .appTextTertiary : .appTextSecondary,
                       isVisible: isBalanceVisible, weight: .ultraLight)
                .padding(.top, 2)
            if !hasNoWallets {
                safeToSpendRow.padding(.top, 18)
                periodProgress.padding(.top, 14)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, hasNoWallets ? 24 : 16)
    }

    /// "Hari ke-12 dari 31", day by day.
    private var periodProgress: some View {
        let days = PaydayCycle.current.days()
        let day = min(max(days.total - days.left, 1), days.total)
        return VStack(alignment: .leading, spacing: 8) {
            SegmentBar(value: Double(day) / Double(days.total), count: days.total, height: 8, spacing: 2, replays: false)
            Text(L("Hari ke-%lld dari %lld", day, days.total))
                .font(.app(13))
                .foregroundStyle(Color.appTextSecondary)
        }
    }

    /// Kesehatan and Dompet, each half the width (design 2a).
    private var shortcutRow: some View {
        HStack(spacing: 10) {
            healthPill(viewModel.health)
            walletsButton(compact: false)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 4)
    }

    /// The pill that opens Kesehatan finansial; without a score yet it is an empty ring and the page says when one comes.
    private func healthPill(_ health: FinancialHealth) -> some View {
        NavigationLink { HealthDetailView(health: health).detailPage() } label: {
            HealthPill(score: health.isAvailable ? health.score : nil)
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel(L("Kesehatan finansial"))
        .accessibilityValue(health.isAvailable ? "\(health.score)" : "")
    }

    // MARK: Attention

    private enum Attention { case guest }

    /// The card under the hero: saving a guest account.
    /// The card bill alert above the hero is its own thing and does not count.
    private var attention: Attention? {
        if authViewModel.welcome == nil, GuestCardPolicy.shows(
            isGuest: authViewModel.currentUser?.isGuest == true,
            transactionCount: viewModel.currentMonthTransactionCount,
            signedUpAt: SupabaseSDK.client.auth.currentUser?.createdAt,
            dismissCount: guestDismissCount,
            hiddenUntil: guestHiddenUntil > 0 ? Date(timeIntervalSince1970: guestHiddenUntil) : nil) { return .guest }
        return nil
    }

    @ViewBuilder private var attentionSlot: some View {
        if let kind = homePreview.kind, [.guest, .guestClosed].contains(kind) {
            GuestSaveCard(transactionCount: 0, preview: kind)
        } else {
            realAttention
        }
    }

    @ViewBuilder private var realAttention: some View {
        switch attention {
        case .guest: GuestSaveCard(transactionCount: viewModel.currentMonthTransactionCount)
        case nil: EmptyView()
        }
    }

    // MARK: Safe to spend

    /// Rp amount honouring the eye toggle; negative gets a minus sign.
    private func maskedAmount(_ amount: Double, negative: Bool = false) -> String {
        guard isBalanceVisible else { return hiddenAmount }
        return (negative ? "−" : "") + "Rp" + amount.formattedAsDigits()
    }

    /// "Bisa dipakai Rp45.000/hari": the total spread over the days left in the period; tap for the breakdown.
    private var safeToSpendRow: some View {
        let safe = viewModel.safeToSpend
        func line(visible: Bool) -> Text {
            // nothing left to spend reads Rp0; the sheet says how short the balance is
            let isNegative = viewModel.safePerDay == nil
            let value: String
            if let perDay = viewModel.safePerDay {
                value = visible ? "Rp" + perDay.formattedAsDigits() + "/" + L("hari") : hiddenAmount
            } else {
                value = visible ? "Rp0" : hiddenAmount
            }
            return Text(L("Bisa dipakai") + " ").foregroundStyle(Color.appTextSecondary)
                + Text(value).fontWeight(.semibold).foregroundStyle(isNegative ? Color.appError : Color.appText)
        }
        // The visible text is laid out (hidden) in both states so the row keeps its height when masked.
        let sizedLine = ZStack(alignment: .topLeading) {
            line(visible: true).hidden()
            line(visible: isBalanceVisible)
        }
        return Button { showsSafeInfo = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.shield")
                    .font(.system(size: 22))
                    .foregroundStyle(Color.appPrimary)
                sizedLine
                    .font(.app(16))
                    .monospacedDigit()
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.appTextTertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Lihat rincian")
        .sheet(isPresented: $showsSafeInfo) { safeToSpendSheet.presentationDetents([.medium]) }
    }

    /// "Bisa dipakai": the per-day amount big, then what it is made of.
    private var safeToSpendSheet: some View {
        let safe = viewModel.safeToSpend
        let perDay = viewModel.safePerDay
        // never negative on screen: the shortfall is written out under the amount instead
        let big = perDay ?? 0
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Bisa dipakai")
                    .font(.app(20, weight: .semibold))
                    .foregroundStyle(Color.appText)
                Spacer()
                Button { showsSafeInfo = false } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Color.appTextSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(L("Tutup"))
            }
            .padding(.top, 12)

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(isBalanceVisible ? "Rp" + big.formattedAsDigits() : "Rp" + hiddenAmount)
                    .font(.app(44, weight: .light))
                    .tracking(-1.6)
                    .foregroundStyle(perDay == nil ? Color.appError : Color.appText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                if perDay != nil {
                    Text("/" + L("hari"))
                        .font(.app(17))
                        .foregroundStyle(Color.appTextSecondary)
                }
            }
            .monospacedDigit()
            .padding(.top, 2)

            if perDay != nil {
                Text(L("untuk %lld hari sampai %@", viewModel.daysLeftInPeriod, PaydayCycle.current.lastDayLabel()))
                    .font(.app(13))
                    .foregroundStyle(Color.appTextSecondary)
                    .padding(.top, 4)
            }

            if perDay == nil && safe < 0 && isBalanceVisible {
                Text(L("Kurang %@ untuk menutup tagihan di bawah.", "Rp" + abs(safe).formattedAsDigits()))
                    .font(.app(13))
                    .foregroundStyle(Color.appTextSecondary)
                    .padding(.top, 4)
            }

            VStack(alignment: .leading, spacing: 0) {
                safeRow(viewModel.hasInvestments ? L("Saldo kas") : L("Total saldo"), maskedAmount(viewModel.balance))
                safeRow(L("Tagihan kartu kredit"), maskedAmount(viewModel.cardDueTotal, negative: true))
                safeRow(L("Langganan bulan ini"), maskedAmount(viewModel.upcomingBillsTotal, negative: true))
            }
            .padding(.top, 22)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
        .filterSheet { PrimaryButton(title: L("Mengerti")) { showsSafeInfo = false } }
    }

    private func safeRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.app(15))
                .foregroundStyle(Color.appTextSecondary)
            Spacer()
            Text(value)
                .font(.app(16))
                .foregroundStyle(Color.appText)
                .monospacedDigit()
        }
        .padding(.vertical, 14)
        .rowSeparator()
    }

    private var hasNoWallets: Bool { !viewModel.accounts.contains(where: \.isActive) }

    /// Animated pocket mark with "Dompet · N akun"; opens the Dompet page.
    private func walletsButton(compact: Bool) -> some View {
        Button {
            homePath.append(HomeRoute.wallets)
        } label: {
            HStack(spacing: compact ? 6 : 8) {
                WalletsMark()
                    .scaleEffect(compact ? 0.88 : 1)
                    .frame(width: compact ? 30 : 34, height: compact ? 30 : 34)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Dompet")
                        .font(.app(14, weight: .semibold))
                        .foregroundStyle(Color.appText)
                    Text("\(viewModel.accounts.filter(\.isActive).count) akun")
                        .font(.app(11))
                        .foregroundStyle(Color.appTextSecondary)
                }
                Spacer(minLength: 0)
                if !compact {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Color(light: 0x8E8E93, dark: 0x8E8E93))
                }
            }
            .padding(.leading, compact ? 6 : 8)
            .padding(.trailing, compact ? 10 : 14)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(Color.appFill, in: Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel("Buka Dompet")
    }

    /// "Masuk 12 jt"; Net is green when positive and red when negative.
    private func flowStat(_ label: String, _ amount: Double, signed: Bool = false) -> some View {
        let sign = signed ? (amount > 0 ? "+" : amount < 0 ? "−" : "") : ""
        let color: Color = signed ? (amount > 0 ? .appPrimary : amount < 0 ? .appError : .appText) : .appText
        let text = Text(label + " ").foregroundStyle(Color.appTextSecondary)
            + Text(hasNoWallets ? "–" : isBalanceVisible ? sign + amount.abbreviatedRupiah() : hiddenAmount)
                .fontWeight(.medium)
                .foregroundStyle(hasNoWallets ? Color.appTextTertiary : color)
        // A hidden digit keeps the line height the same whether the value or the mask shows.
        return ZStack(alignment: .leading) {
            Text("0").hidden()
            text
        }
        .font(.app(15))
        .monospacedDigit()
        .lineLimit(1)
    }

    // MARK: Period

    /// "Periode ini": money in and out, the average per day and the spending calendar.
    private var periodSection: some View {
        let days = viewModel.dailyExpenses
        let average = days.isEmpty ? 0 : days.reduce(0, +) / Double(days.count)
        let period = PaydayCycle.current.period(containing: Date())
        let totalDays = max(Calendar.current.dateComponents([.day], from: period.start, to: period.end).day ?? days.count, days.count)
        let spendingCalendar = PeriodStatistics.spendingCalendar(daily: days, totalDays: totalDays, startOfPeriod: period.start, previousTail: viewModel.leadingExpenses)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(title: L("Periode %@", PaydayCycle.current.label()))
                NavigationLink("Statistik") { StatistikView(onOpenBudget: { selectedTab = .budget }).detailPage() }
                    .font(.app(15))
                    .foregroundStyle(Color.appPrimary)
            }

            FlowSplitBar(income: viewModel.totalIncome, expense: viewModel.totalExpense)
                .padding(.top, 14)

            HStack {
                flowStat(Lx("Masuk", en: "In"), viewModel.totalIncome)
                Spacer()
                flowStat(Lx("Keluar", en: "Out"), viewModel.totalExpense)
                Spacer()
                flowStat("Net", viewModel.netCashflow, signed: true)
            }
            .padding(.top, 12)

            countStat(average, label: L("rata-rata / hari")) { value in
                isBalanceVisible ? value.rounded(.toNearestOrEven).formattedAsCurrency() : "Rp" + hiddenAmount
            }
            .padding(.top, 22)

            SpendingCalendarGrid(calendar: spendingCalendar, money: StatistikMoney(isVisible: isBalanceVisible))
                .padding(.top, 18)
        }
        .padding(24)
        .padding(.vertical, 4)
        .onAppear(perform: replayChart)
    }

    private func countStat(_ value: Double, label: String, format: @escaping (Double) -> String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            CountingText(value: isChartShown ? value : 0, format: format)
                .font(.app(28, weight: .light))
                .tracking(-0.8)
                .monospacedDigit()
                .foregroundStyle(Color.appText)
                .animation(.timingCurve(0.33, 1, 0.68, 1, duration: 1.1), value: isChartShown)
            Text(label)
                .font(.app(13))
                .foregroundStyle(Color.appTextSecondary)
        }
    }

    /// Plays the first time Beranda shows the chart; coming back from another tab or page keeps it as is.
    private func replayChart() {
        guard !isChartShown else { return }
        var reset = SwiftUI.Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) {
            isChartShown = false
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { isChartShown = true }
    }

    // MARK: Budget

    /// Three budgets with the largest spend; "Lihat semua" expands inline.
    private var budgetSection: some View {
        let sorted = viewModel.budgets.sorted { $0.spent > $1.spent }
        let shown = showAllBudgets ? sorted : Array(sorted.prefix(3))
        return VStack(alignment: .leading, spacing: 0) {
            SectionHeader(
                title: L("Budget"),
                trailing: sorted.isEmpty ? nil : L("Sisa %@", isBalanceVisible ? max(0, viewModel.totalRemaining).formattedAsCurrency() : "Rp" + hiddenAmount)
            )

            if sorted.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Buat budget pertama")
                            .font(.app(17, weight: .semibold))
                            .foregroundStyle(Color.appText)
                        Text("Batasi pengeluaran per kategori. Kamu akan tahu sisanya di tiap periode.")
                            .font(.app(15))
                            .foregroundStyle(Color.appTextSecondary)
                            .lineSpacing(2)
                    }
                    EmptyStateButton(title: L("Buat budget")) { selectedTab = .budget }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.appFill, in: RoundedRectangle(cornerRadius: 20))
                .padding(.top, 14)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { i, budget in budgetRow(budget, index: i) }
                }
                .padding(.top, 6)
            }

            if sorted.count > 3 {
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) { showAllBudgets.toggle() }
                } label: {
                    HStack(spacing: 6) {
                        Text(showAllBudgets ? L("Tampilkan lebih sedikit") : L("Lihat semua (%lld)", sorted.count))
                        Image(systemName: showAllBudgets ? "chevron.up" : "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .font(.app(15, weight: .medium))
                    .foregroundStyle(Color.appText)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Color.appFill, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 16)
            }
        }
        .padding(24)
        .padding(.vertical, 4)
    }

    private func budgetRow(_ budget: Budget, index: Int) -> some View {
        let category = viewModel.categories.first { $0.id == budget.categoryId }
        let ratio = budget.progress
        return HStack(spacing: 14) {
            Image(systemName: category?.icon ?? "tag")
                .font(.system(size: 19))
                .foregroundStyle(Color.appTextSecondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(category?.name ?? budget.name)
                        .font(.app(16, weight: .medium))
                        .foregroundStyle(Color.appText)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Group {
                        if isBalanceVisible {
                            Text("Rp" + budget.spent.abbreviatedRupiah())
                                .foregroundStyle(Color.appText)
                                + Text(" / " + budget.amount.abbreviatedRupiah())
                                .foregroundStyle(Color.appTextTertiary)
                        } else {
                            Text("Rp" + hiddenAmount).foregroundStyle(Color.appText)
                        }
                    }
                    .font(.app(15))
                    .monospacedDigit()
                    .lineLimit(1)
                }
                SegmentBar(value: ratio, color: ratio >= 1 ? .appError : ratio >= 0.8 ? .appWarning : .appPrimary,
                           delay: 0.3 + Double(index) * 0.08, replays: false)
            }
        }
        .padding(.vertical, 12)
    }

    // MARK: Upcoming bills

    /// The next three subscriptions to be charged, soonest first.
    private var billsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: L("Tagihan mendatang"))
            VStack(spacing: 0) {
                ForEach(viewModel.upcomingSubscriptions.prefix(3)) { billRow($0) }
            }
            .padding(.top, 6)
        }
        .padding(24)
        .padding(.vertical, 4)
    }

    private func billRow(_ sub: CardSubscription) -> some View {
        let icon = viewModel.categories.first { $0.id == sub.categoryId }?.icon ?? "calendar"
        return HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 19))
                .foregroundStyle(Color.appTextSecondary)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(sub.name)
                    .font(.app(16, weight: .medium))
                    .foregroundStyle(Color.appText)
                    .lineLimit(1)
                Text(billDue(sub))
                    .font(.app(13))
                    .foregroundStyle(Color.appTextSecondary)
            }
            Spacer(minLength: 8)
            Text(isBalanceVisible ? "Rp" + sub.amount.formattedAsDigits() : "Rp" + hiddenAmount)
                .font(.app(15))
                .monospacedDigit()
                .foregroundStyle(Color.appText)
        }
        .padding(.vertical, 12)
    }

    /// "Jatuh tempo 3 Nov · 4 hari", or "Jatuh tempo hari ini".
    private func billDue(_ sub: CardSubscription) -> String {
        guard let date = sub.nextBillingDateAsDate else { return "-" }
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: date).day ?? 0
        if days <= 0 { return L("Jatuh tempo hari ini") }
        return L("Jatuh tempo %@ · %lld hari", PaydayCycle.dayMonth.string(from: date), days)
    }

    // MARK: Formatting

    /// "Hari ini", "Kemarin", or "Kamis, 24 Sep".
    static func dayHeader(for date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return L("Hari ini") }
        if calendar.isDateInYesterday(date) { return L("Kemarin") }
        return shortDayFormatter.string(from: date)
    }

    private static var shortDayFormatter: DateFormatter { TransactionDates.formatter("EEEE, d MMM") }
}

/// The Dompet pill's mark: the pocket pops in, then the cards rise and fan.
/// Every 5 s the cards drop back in and rise again.
private struct WalletsMark: View {
    @State private var showsPocket = false
    @State private var isOpen = false
    @State private var isFanned = false

    var body: some View {
        PocketLogo(isOpen: isOpen, isFanned: isFanned, stagger: 0.12, duration: 0.9,
                   pocketColor: .appBrand, isPlain: true)
            .frame(width: 29, height: 29)
            .opacity(showsPocket ? 1 : 0)
            .animation(.easeInOut(duration: 0.3), value: showsPocket)
            .scaleEffect(showsPocket ? 1 : 0.6, anchor: .bottom)
            .animation(.timingCurve(0.3, 1.4, 0.5, 1, duration: 0.7), value: showsPocket)
            .frame(width: 34, height: 34)
            .accessibilityHidden(true)
            .task { await play() }
    }

    private func play() async {
        var reset = SwiftUI.Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) {
            showsPocket = false
            isOpen = false
            isFanned = false
        }
        let start = ContinuousClock.now
        for (t, step) in [(0.15, 1), (0.65, 2), (1.25, 3)] {
            try? await Task.sleep(until: start + .seconds(t), clock: .continuous)
            guard !Task.isCancelled else { return }
            switch step {
            case 1: showsPocket = true
            case 2: isOpen = true
            default: isFanned = true
            }
        }
        // Loops until the view goes away.
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            isOpen = false
            isFanned = false
            try? await Task.sleep(for: .seconds(1))
            isOpen = true
            try? await Task.sleep(for: .seconds(0.6))
            isFanned = true
        }
    }
}

/// Kesehatan in the shortcut row: the score ring with its intro (arc fills, number, verdict) inside a pill as wide as Dompet.
private struct HealthPill: View {
    let score: Int?

    private var value: Int { score ?? 0 }
    private var color: Color { value >= 80 ? .appPrimary : value >= 60 ? .appWarning : .appError }

    var body: some View {
        HStack(spacing: 8) {
            HealthRing(score: score, plain: true)
                .scaleEffect(42.0 / 48.0)
                .frame(width: 42, height: 42)
            VStack(alignment: .leading, spacing: 1) {
                Text("Kesehatan")
                    .font(.app(14, weight: .semibold))
                    .foregroundStyle(Color.appText)
                Text(subtitle)
                    .font(.app(11, weight: .medium))
                    .foregroundStyle(score == nil ? Color.appTextSecondary : color)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color(light: 0x8E8E93, dark: 0x8E8E93))
        }
        .padding(.leading, 3)
        .padding(.trailing, 14)
        .frame(maxWidth: .infinity)
        .frame(height: 48)
        .background(Color.appFill, in: Capsule())
    }

    private var subtitle: String {
        guard score != nil else { return L("Belum ada skor") }
        // the verdict from the score, shown even while the score is provisional
        return switch value {
        case 80...: L("Sehat")
        case 60..<80: L("Cukup sehat")
        case 40..<60: L("Perlu perhatian")
        default: L("Perlu perbaikan")
        }
    }
}

/// Kesehatan finansial in the shortcut row, timed like the design (5a/5b): the arc fills to the score, the number
/// shows, the arc clears, then a disc with the verdict pops in (a check drawn when healthy, an
/// exclamation otherwise), and it settles back to the arc and the score. It plays once per launch; later it is
/// only the settled ring.
private struct HealthRing: View {
    let score: Int?
    /// Without its own disc, for the Kesehatan pill.
    var plain = false

    @MainActor private enum Intro { static var played = false }
    @State private var start: Date?
    @State private var done = Intro.played

    /// 80 and up is healthy (green check); below that an exclamation, amber from 60 and red under it.
    private var value: Int { score ?? 0 }
    private var isHealthy: Bool { value >= 80 }
    private var color: Color { isHealthy ? .appPrimary : value >= 60 ? .appWarning : .appError }
    private let showsVerdict = true

    var body: some View {
        if score == nil {
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: 5)
                .frame(width: 32, height: 32)
                .overlay { Text("–").font(.app(14, weight: .bold)).foregroundStyle(Color.appTextTertiary) }
                .frame(width: 48, height: 48)
                .background(plain ? Color.clear : Color.appFill, in: Circle())
        } else {
            animated
        }
    }

    private var animated: some View {
        TimelineView(.animation(paused: done)) { context in
            let t = done ? 99 : start.map { context.date.timeIntervalSince($0) } ?? 0
            ring(t)
        }
        .frame(width: 48, height: 48)
        .background(plain ? Color.clear : Color.appFill, in: Circle())
        .task {
            guard !done else { return }
            Intro.played = true
            start = Date()
            try? await Task.sleep(for: .seconds(5.6))
            done = true
        }
    }

    /// Piecewise values over time, eased between keys like the CSS keyframes.
    private func at(_ t: Double, _ keys: [(Double, Double)], out: Bool = false) -> Double {
        guard let first = keys.first, let last = keys.last else { return 0 }
        if t <= first.0 { return first.1 }
        if t >= last.0 { return last.1 }
        for i in 1..<keys.count where t <= keys[i].0 {
            let (t0, v0) = keys[i - 1], (t1, v1) = keys[i]
            let x = (t - t0) / (t1 - t0)
            let eased = out ? 1 - pow(1 - x, 3) : x * x * (3 - 2 * x)
            return v0 + (v1 - v0) * eased
        }
        return last.1
    }

    private func ring(_ t: Double) -> some View {
        let numberOn = at(t, [(0.4, 0), (0.9, 1), (2.1, 1), (2.5, 0), (4.8, 0), (5.2, 1)])
        let numberScale = at(t, [(0.4, 0.85), (0.9, 1), (2.1, 1), (2.5, 0.8), (4.8, 0.8), (5.2, 1)])
        return ZStack {
            arc(t)
            Text("\(value)")
                .font(.app(value >= 100 ? 11 : 14, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Color.appText)
                .opacity(numberOn)
                .scaleEffect(numberScale)
            if showsVerdict { verdict(t) }
        }
    }

    /// The score as a round-capped arc on a light track, filling up from the top.
    private func arc(_ t: Double) -> some View {
        let p = Double(min(max(value, 0), 100)) / 100
        let fill = at(t, [(0.1, 0), (1.6, p), (2.4, p), (2.8, 0), (4.6, 0), (5.4, p)], out: true)
        let track = at(t, [(2.4, 1), (2.8, 0), (4.6, 0), (5.0, 1)])
        return ZStack {
            Circle().stroke(color.opacity(0.15), lineWidth: 5).opacity(track)
            Circle().trim(from: 0, to: fill)
                .stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .opacity(fill > 0.004 ? 1 : 0)
        }
        .rotationEffect(.degrees(-90))
        .frame(width: 32, height: 32)
    }

    private func verdict(_ t: Double) -> some View {
        let discOpacity = at(t, [(2.4, 0), (2.9, 1), (4.6, 1), (4.9, 0)], out: true)
        let discScale = at(t, [(2.4, 0.4), (2.9, 1.1), (3.25, 1), (4.9, 1)], out: true)
        let glyphOpacity = at(t, [(2.5, 0), (3.0, 1), (4.6, 1), (4.9, 0)], out: true)
        let glyphScale = at(t, [(2.5, 0.5), (3.0, 1.15), (3.35, 1), (4.9, 1)], out: true)
        let drawn = at(t, [(2.6, 0), (3.3, 1)], out: true)
        return ZStack {
            Circle().fill(color).frame(width: 38, height: 38)
                .scaleEffect(discScale)
                .opacity(discOpacity)
            Group {
                if isHealthy {
                    VerdictCheck().trim(from: 0, to: drawn)
                        .stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                } else {
                    VerdictMark().stroke(.white, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    Circle().fill(.white).frame(width: 4.8, height: 4.8).offset(y: 9)
                }
            }
            .frame(width: 40, height: 40)
            .scaleEffect(glyphScale)
            .opacity(glyphOpacity)
        }
    }
}

private struct VerdictCheck: Shape {
    func path(in rect: CGRect) -> Path {
        let k = rect.width / 40
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 13 * k, y: rect.minY + 21 * k))
        path.addLine(to: CGPoint(x: rect.minX + 18 * k, y: rect.minY + 26 * k))
        path.addLine(to: CGPoint(x: rect.minX + 27 * k, y: rect.minY + 15 * k))
        return path
    }
}

private struct VerdictMark: Shape {
    func path(in rect: CGRect) -> Path {
        let k = rect.width / 40
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + 20 * k, y: rect.minY + 11 * k))
        path.addLine(to: CGPoint(x: rect.minX + 20 * k, y: rect.minY + 23 * k))
        return path
    }
}

/// The Profil tab's avatar bitmap, kept until the initials or the photo change.
@MainActor
final class TabAvatarCache: ObservableObject {
    private var key = ""
    private var photo: UIImage?
    private var cached: UIImage?

    func image(initials: String, photo: UIImage?) -> UIImage {
        if let cached, key == initials, self.photo === photo { return cached }
        let renderer = ImageRenderer(content: InitialsAvatar(initials: initials, size: 28, fontSize: 11, image: photo))
        renderer.scale = UITraitCollection.current.displayScale
        let image = renderer.uiImage?.withRenderingMode(.alwaysOriginal) ?? UIImage()
        key = initials
        self.photo = photo
        cached = image
        return image
    }
}
