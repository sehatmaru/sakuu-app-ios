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
    @State private var showAllBudgets = false
    @State private var showAllBills = false
    @State private var selectedTab: AppTab = .home
    /// Beranda's stack; Dompet is pushed here from the hero's pill.
    @State private var homePath = NavigationPath()
    @State private var showsTransferNotice = false
    @State private var didWelcome = false
    /// "Tambah dompet" on the empty Beranda opens Dompet straight into the add sheet.
    @State private var addsWalletOnOpen = false
    @AppStorage(HomeBalanceSetting.key) private var homeBalanceMode = HomeBalanceMode.cash.rawValue
    @State private var showsSafeInfo = false
    /// Set by the health row in the Batas aman sheet: the page is pushed once the sheet has gone.
    @State private var opensHealth = false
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
        case health
        /// The detail of one expense of the running period.
        case transaction(String)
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
                        case .transaction(let id):
                            if let transaction = viewModel.expensesByDay.joined().first(where: { $0.id == id }) {
                                TransactionDetailView(transaction: transaction, categories: viewModel.categories, accounts: viewModel.accounts).detailPage()
                            }
                        case .health:
                            HealthDetailView(health: viewModel.health).detailPage()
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
        ScrollViewReader { proxy in homeScroll(proxy) }
    }

    private func homeScroll(_ proxy: ScrollViewProxy) -> some View {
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
                        periodSection(proxy)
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
        .fadesUnderBars()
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
            if !hasNoWallets { walletsPill.padding(.leading, 6) }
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

    private var showsWealth: Bool { viewModel.hasInvestments && homeBalanceMode == HomeBalanceMode.all.rawValue }

    /// The wallets inside the big total: cards never are, investments only when the total shows them.
    private var countedWallets: [Account] {
        viewModel.accounts.filter { $0.isActive && !$0.isCreditCard && (showsWealth || !$0.isInvestment) }
    }

    /// Up to three wallets as small overlapping cards and how many there are, the default one in front; opens Dompet.
    private var walletsPill: some View {
        // someone with only credit cards still needs the way in
        let wallets = countedWallets.isEmpty ? viewModel.accounts.filter(\.isActive) : countedWallets
        let shown = Array((wallets.filter(\.isDefault) + wallets.filter { !$0.isDefault }).prefix(3))
        return Button { homePath.append(HomeRoute.wallets) } label: {
            HStack(spacing: 7) {
                HStack(spacing: -13) {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, wallet in
                        WalletSwatch(account: wallet, width: 24, height: 17)
                            .padding(1.5)
                            .background(Color.appFill, in: RoundedRectangle(cornerRadius: 5.5))
                            .zIndex(Double(shown.count - index))
                    }
                }
                Text("\(wallets.count)")
                    .font(.app(15, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(Color.appText)
            }
            .padding(.leading, 9)
            .padding(.trailing, 12)
            .frame(height: 36)
            .background(Color.appFill, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .fixedSize()
        .accessibilityLabel(L("%lld dompet", wallets.count))
        .accessibilityHint(L("Buka Dompet"))
    }

    /// Same order and sizes as the loaded Beranda: labels stay real text, only the numbers and bars shimmer.
    private var homeSkeleton: some View {
        VStack(alignment: .leading, spacing: 0) {
            // saldo, blok kantong
            VStack(alignment: .leading, spacing: 0) {
                Text("Total saldo")
                    .font(.app(15))
                    .foregroundStyle(Color.appTextSecondary)
                SkeletonBlock(width: 240, height: 52, radius: 10)
                    .padding(.top, 2)
                HStack(alignment: .top, spacing: 12) {
                    SkeletonBlock(width: 36, height: 36, radius: 12)
                    VStack(alignment: .leading, spacing: 8) {
                        SkeletonBlock(width: 230, height: 16)
                        SkeletonBlock(width: 170, height: 13)
                        SkeletonBlock(width: 190, height: 13)
                    }
                }
                .padding(.top, 38)
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 4)

            SectionDivider().padding(.top, 26)

            // Periode ini
            VStack(alignment: .leading, spacing: 0) {
                SectionHeader(title: PaydayCycle.current.label())
                SkeletonBlock(height: 6, radius: 3)
                    .padding(.top, 14)
                HStack {
                    HStack(spacing: 4) {
                        Text(Lx("Keluar", en: "Out")).foregroundStyle(Color.appTextSecondary)
                        SkeletonBlock(width: 44, height: 14)
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Text(Lx("Masuk", en: "In")).foregroundStyle(Color.appTextSecondary)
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
                SkeletonBlock(width: 170, height: 20)
                    .padding(.top, 30)
                SkeletonBlock(height: 108, radius: 10)
                    .padding(.top, 24)
                ForEach(0..<2, id: \.self) { _ in
                    HStack(spacing: 14) {
                        SkeletonBlock(width: 24, height: 24, radius: 12)
                        SkeletonBlock(width: 120, height: 16)
                        Spacer()
                        SkeletonBlock(width: 70, height: 15)
                    }
                    .padding(.top, 22)
                }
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

    /// Big total: kas by default, kas + aset when Profil says so; tapping it opens Dompet, like the pill in the header.
    /// Under it the pocket block.
    private var summarySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { homePath.append(HomeRoute.wallets) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Total saldo"))
                        .font(.app(15))
                        .foregroundStyle(Color.appTextSecondary)
                    HeroAmount(value: showsWealth ? viewModel.wealth : viewModel.balance, size: .hero,
                               color: hasNoWallets ? .appTextTertiary : .appText,
                               prefixColor: hasNoWallets ? .appTextTertiary : .appTextSecondary,
                               isVisible: isBalanceVisible, weight: .ultraLight)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // without a wallet the card below is the way in
            .allowsHitTesting(!hasNoWallets)
            .accessibilityHint(L("Buka Dompet"))
            if !hasNoWallets { outlookBlock.padding(.top, 18) }
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, hasNoWallets ? 24 : 4)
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
        return (negative && amount > 0 ? "−" : "") + "Rp" + amount.formattedAsDigits()
    }

    /// "Cukup sampai 24 Des, 3 hari lagi" with what is usually spent and what is safe per day; tap for the breakdown.
    /// The title's colour says whether the money lasts, the face follows the health score.
    private var outlookBlock: some View {
        let outlook = viewModel.outlook
        return Button { showsSafeInfo = true } label: {
            HStack(alignment: .top, spacing: 12) {
                PocketFace(level: viewModel.health.isAvailable ? viewModel.health.level : nil)
                VStack(alignment: .leading, spacing: 3) {
                    Text(outlookTitle(outlook))
                        .font(.app(16, weight: .semibold))
                        .foregroundStyle(outlook.isEnough ? Color.appPrimary : Color.appWarning)
                    Group {
                        if outlook.usualPerDay > 0 { outlookLine("Rata-ratamu %@.", outlook.usualPerDay, perDay: true) }
                        if outlook.shortfall > 0 {
                            outlookLine("Kurang %@ untuk tagihan.", outlook.shortfall)
                        } else {
                            outlookLine("Batas amannya %@.", outlook.perDay ?? 0, perDay: true)
                        }
                    }
                    .font(.app(14))
                    .foregroundStyle(Color.appTextSecondary)
                    .monospacedDigit()
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.appTextTertiary)
                    .padding(.top, 4)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityHint(L("Lihat rincian"))
        .sheet(isPresented: $showsSafeInfo, onDismiss: {
            guard opensHealth else { return }
            opensHealth = false
            homePath.append(HomeRoute.health)
        }) { safeToSpendSheet }
    }

    private func outlookTitle(_ outlook: SafeOutlook) -> String {
        let last = PaydayCycle.current.lastDayLabel(), days = viewModel.daysLeftInPeriod
        if !outlook.isEnough { return L("Belum cukup sampai %@", last) }
        return days > 1 ? L("Cukup sampai %@, %lld hari lagi", last, days) : L("Cukup sampai %@, hari terakhir", last)
    }

    /// One sentence with its amount in bold; masked with the eye, on the same line height.
    private func outlookLine(_ key: String, _ amount: Double, perDay: Bool = false) -> Text {
        let value = isBalanceVisible ? "Rp" + amount.abbreviatedRupiah() + (perDay ? "/" + L("hari") : "") : "Rp" + hiddenAmount
        var line = AttributedString(L(key, value))
        if let range = line.range(of: value) {
            line[range].font = .app(14, weight: .semibold)
            line[range].foregroundColor = .appText
        }
        return Text(line)
    }

    /// "Batas aman": the per-day amount big, what it is made of, then the way to Kesehatan finansial.
    private var safeToSpendSheet: some View {
        let outlook = viewModel.outlook
        let perDay = outlook.perDay
        // never negative on screen: the shortfall is written out under the amount instead
        let big = perDay ?? 0
        return VStack(alignment: .leading, spacing: 0) {
            Text(L("Batas aman"))
                .font(.app(15))
                .foregroundStyle(Color.appTextSecondary)
                .padding(.top, 28)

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

            if outlook.shortfall > 0 && isBalanceVisible {
                Text(L("Kurang %@ untuk menutup tagihan di bawah.", "Rp" + outlook.shortfall.formattedAsDigits()))
                    .font(.app(13))
                    .foregroundStyle(Color.appTextSecondary)
                    .padding(.top, 4)
            }

            VStack(alignment: .leading, spacing: 0) {
                safeRow(viewModel.hasInvestments ? L("Saldo kas") : L("Total saldo"), maskedAmount(viewModel.balance))
                safeRow(L("Tagihan kartu kredit"), maskedAmount(viewModel.cardDueTotal, negative: true))
                safeRow(L("Langganan dari saldo"), maskedAmount(viewModel.upcomingBillsTotal, negative: true))
            }
            .padding(.top, 22)

            healthRow.padding(.top, 16)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 24)
        .filterSheet { PrimaryButton(title: L("Mengerti")) { showsSafeInfo = false } }
    }

    /// The only place on Beranda that shows the score itself.
    private var healthRow: some View {
        let health = viewModel.health
        return Button {
            opensHealth = true
            showsSafeInfo = false
        } label: {
            HStack(spacing: 12) {
                PocketFace(level: health.isAvailable ? health.level : nil, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Kesehatan finansial"))
                        .font(.app(16, weight: .medium))
                        .foregroundStyle(Color.appText)
                    Text(health.isAvailable ? L("%lld dari 100, %@", health.score, health.label) : L("Belum ada skor"))
                        .font(.app(14))
                        .foregroundStyle(health.isAvailable ? health.level.color : Color.appTextSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color.appTextTertiary)
            }
            .padding(14)
            .background(Color.appSheetField, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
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

    /// The period by its dates: what of the income is spent, money out and in, and one day at a time.
    private func periodSection(_ proxy: ScrollViewProxy) -> some View {
        let days = viewModel.dailyExpenses
        let period = PaydayCycle.current.period(containing: Date())
        let totalDays = max(Calendar.current.dateComponents([.day], from: period.start, to: period.end).day ?? days.count, days.count)
        let spendingCalendar = PeriodStatistics.spendingCalendar(daily: days, totalDays: totalDays, startOfPeriod: period.start, previousTail: viewModel.leadingExpenses)
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(title: PaydayCycle.current.label())
                NavigationLink("Statistik") { StatistikView(onOpenBudget: { selectedTab = .budget }).detailPage() }
                    .font(.app(15))
                    .foregroundStyle(Color.appPrimary)
            }

            SpentOfIncomeBar(income: viewModel.totalIncome, expense: viewModel.totalExpense)
                .padding(.top, 14)

            HStack {
                flowStat(Lx("Keluar", en: "Out"), viewModel.totalExpense)
                Spacer()
                flowStat(Lx("Masuk", en: "In"), viewModel.totalIncome)
                Spacer()
                flowStat("Net", viewModel.netCashflow, signed: true)
            }
            .padding(.top, 12)

            HomeDaySection(start: period.start, totalDays: totalDays, days: viewModel.expensesByDay, spending: spendingCalendar,
                           average: viewModel.health.usualPerDay, categories: viewModel.categories, accounts: viewModel.accounts,
                           isVisible: isBalanceVisible,
                           onOpen: { homePath.append(HomeRoute.transaction($0.id)) },
                           onReveal: { id in withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(id, anchor: UnitPoint(x: 0.5, y: 0.78)) } })
                .padding(.top, 18)
        }
        .padding(24)
        .padding(.vertical, 4)
    }

    // MARK: Budget

    /// Three budgets, the ones over their limit first; "Lihat semua" expands inline.
    private var budgetSection: some View {
        let sorted = Budget.mostUrgentFirst(viewModel.budgets)
        let shown = showAllBudgets ? sorted : Array(sorted.prefix(3))
        let over = sorted.filter { $0.spent > $0.amount }.count
        return VStack(alignment: .leading, spacing: 0) {
            SectionHeader(
                title: L("Budget"),
                // what is left over all budgets would hide that some have run out
                trailing: sorted.isEmpty ? nil : over > 0 ? L("%lld lewat batas", over)
                    : L("Sisa %@", isBalanceVisible ? max(0, viewModel.totalRemaining).formattedAsCurrency() : "Rp" + hiddenAmount),
                trailingColor: over > 0 ? .appError : .appTextSecondary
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
                ExpandButton(title: showAllBudgets ? L("Tampilkan lebih sedikit") : L("Lihat semua (%lld)", sorted.count), isOpen: showAllBudgets) {
                    withAnimation(.easeInOut(duration: 0.25)) { showAllBudgets.toggle() }
                }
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
                    Text(L(budget.spent > budget.amount ? "Lewat %@" : "Sisa %@",
                           isBalanceVisible ? abs(budget.remaining).abbreviatedRupiah() : "Rp" + hiddenAmount))
                        .font(.app(15))
                        .monospacedDigit()
                        .foregroundStyle(ratio >= 1 ? Color.appError : ratio >= 0.8 ? Color.appWarning : Color.appTextSecondary)
                        .lineLimit(1)
                }
                SegmentBar(value: ratio, color: ratio >= 1 ? .appError : ratio >= 0.8 ? .appWarning : .appPrimary,
                           delay: 0.3 + Double(index) * 0.08, replays: false)
                Text(L("%@ dari %@", "Rp" + (isBalanceVisible ? budget.spent.abbreviatedRupiah() : hiddenAmount),
                       isBalanceVisible ? budget.amount.abbreviatedRupiah() : hiddenAmount))
                    .font(.app(13))
                    .monospacedDigit()
                    .foregroundStyle(Color.appTextSecondary)
            }
        }
        .padding(.vertical, 12)
    }

    // MARK: Upcoming bills

    /// Recurring bills, soonest first: the ones that come before the period ends, then the rest. Three rows; "Lihat semua" opens the others.
    private var billsSection: some View {
        let bills = UpcomingBills(viewModel.upcomingSubscriptions, periodEnd: PaydayCycle.current.period(containing: Date()).end)
        let shown = bills.shown(limit: showAllBills ? nil : 3)
        let last = PaydayCycle.current.lastDayLabel()
        return VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: L("Tagihan mendatang"))
            if !shown.untilPeriodEnd.isEmpty {
                // one bill already says its own amount
                billGroup(String(format: Lx("Sampai %@", en: "Until %@"), last),
                          total: bills.untilPeriodEnd.count > 1 ? bills.totalUntilPeriodEnd : nil, shown.untilPeriodEnd)
            }
            if !shown.later.isEmpty { billGroup(L("Setelah %@", last), total: nil, shown.later) }
            if bills.count > 3 {
                ExpandButton(title: showAllBills ? L("Tampilkan lebih sedikit") : L("Lihat semua (%lld)", bills.count), isOpen: showAllBills) {
                    withAnimation(.easeInOut(duration: 0.25)) { showAllBills.toggle() }
                }
                .padding(.top, 10)
            }
        }
        .padding(24)
        .padding(.vertical, 4)
    }

    private func billGroup(_ title: String, total: Double?, _ bills: [CardSubscription]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(title)
                Spacer()
                if let total { Text(maskedAmount(total)).monospacedDigit() }
            }
            .font(.app(13))
            .foregroundStyle(Color.appTextSecondary)
            .padding(.top, 14)
            .padding(.bottom, 2)
            ForEach(bills) { billRow($0) }
        }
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

    /// "Hari ini", "Besok", "24 Des, 2 hari lagi" while the period runs, then just the date; a bill on a card says so,
    /// because it does not come out of the balance.
    private func billDue(_ sub: CardSubscription) -> String {
        guard let date = sub.nextBillingDateAsDate else { return "-" }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()), to: date).day ?? 0
        let day = PaydayCycle.dayMonth.string(from: date)
        let due: String = if days <= 0 {
            L("Hari ini")
        } else if days == 1 {
            L("Besok")
        } else if date < PaydayCycle.current.period(containing: Date()).end {
            L("%@, %lld hari lagi", day, days)
        } else {
            // a yearly bill can be a year away: "5 Des" alone would read as this December
            days > 330 ? day + " " + String(calendar.component(.year, from: date)) : day
        }
        let isOnCard = viewModel.accounts.first { $0.id == sub.accountId }?.isCreditCard == true
        return isOnCard ? due + " · " + L("kartu kredit") : due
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
