import SwiftUI

/// Dompet: one stack of cards per wallet type, each in its pocket. Tapping a card pulls it out of its stack while the rest
/// falls away, and it becomes the wallet's page; tapping a pocket pushes its cards in or lets them out.
struct AccountListView: View {
    @EnvironmentObject var authViewModel: AuthViewModel
    @StateObject private var viewModel: AccountListViewModel

    /// Opens the add-wallet sheet as soon as the page appears.
    private let startsAdding: Bool
    /// Lifts this card to its detail as soon as the wallets have loaded (from the overdue bill on Beranda).
    private let opensCardId: String?
    @State private var didOpenCard = false
    /// Beranda's navigation path: Dompet is pushed onto it and pushes its own pages there too,
    /// so the system back button and edge swipe work like everywhere else.
    @Binding private var path: NavigationPath

    init(viewModel: AccountListViewModel = AccountListViewModel(), startsAdding: Bool = false, opensCardId: String? = nil,
         path: Binding<NavigationPath>) {
        self.opensCardId = opensCardId
        _viewModel = StateObject(wrappedValue: viewModel)
        self.startsAdding = startsAdding
        _path = path
    }
    /// Follows the eye on Beranda.
    @AppStorage("isBalanceVisible") private var isBalanceVisible = true
    /// Tambah dompet, over the list while it is open.
    @State private var form: WalletForm?
    /// The wallet it saved, on its way into its stack.
    @State private var landingID: String?
    @State private var didStartAdding = false
    @ObservedObject private var plus = PlusStore.shared
    @State private var accountTransactions: [String: [Transaction]] = [:]
    @State private var categories: [Category] = []
    @State private var cachedUserId: String?
    /// The types whose cards are pushed into their pocket; the rest, new types included, are open.
    @State private var closedTypes = Set((UserDefaults.standard.string(forKey: Self.closedTypesKey) ?? "")
        .split(separator: ",").compactMap { Account.AccountType(rawValue: String($0)) })
    private static let closedTypesKey = "closedWalletTypes"
    /// Keeps the tapped pocket in place while the cards above it go in.
    @State private var scrollShift = ScrollShift()
    @State private var scrolledBack: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The wallet whose page is open, also while it opens and closes.
    @State private var openID: String?
    @State private var draft: WalletDraft?
    @State private var isConfirmingDiscard = false
    @State private var saveError: SaveError?
    private enum SaveError { case nameTaken, failed }
    /// Goes to true as its page opens and to false as it starts to close.
    @State private var isPageUp = false
    /// The header's right side and title follow the page: they fade out, change while nothing shows, and fade in.
    @State private var bar = Bar.list
    private enum Bar { case list, wallet, form }
    @State private var isBarFading = false
    @State private var barTask: Task<Void, Never>?
    /// The clock of `WalletPull`: 0 in the list, 1 with the page open.
    @State private var pull: CGFloat = 0
    @State private var deleting: Account?
    @State private var stackTops = StackTops()
    /// Perbarui nilai for an investment wallet.
    @State private var updatingValue: Account?
    /// "Mau diingatkan?", once, after the first investment wallet is made.
    @ObservedObject private var notificationRouter = NotificationRouter.shared
    @State private var payCard: Account?
    /// Catat tagihan: a bill that was already paid, opened from the overdue block.
    @State private var recordCard: Account?
    @State private var archiving: Account?
    /// K36: the wallet being moved to a shared Workspace, asking which one.
    @State private var moving: Account?
    @ObservedObject private var workspaceStore = WorkspaceStore.shared
    /// Rolls the hero's numbers in; replayed when the page opens and when a card closes.
    @State private var odometerOn = false

    /// Stack positions kept outside view state so scrolling doesn't re-render the screen.
    private final class StackTops {
        var values: [Account.AccountType: CGFloat] = [:]
    }

    private static let space = "dompet"
    private struct WalletGroup: Identifiable {
        let type: Account.AccountType
        let accounts: [Account]
        var id: Account.AccountType { type }
    }

    private var groups: [WalletGroup] {
        let active = viewModel.accounts.filter(\.isActive)
        let main = mainWalletID
        return [Account.AccountType.bank, .ewallet, .cash, .credit, .investment].compactMap { type in
            let accounts = active.filter { $0.type == type }
            let ordered = accounts.filter { $0.id == main } + accounts.filter { $0.id != main }
            return ordered.isEmpty ? nil : WalletGroup(type: type, accounts: ordered)
        }
    }

    private var archivedAccounts: [Account] {
        viewModel.accounts.filter { !$0.isActive }
    }

    var body: some View {
        Group {
            ZStack(alignment: .top) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let error = viewModel.errorMessage, !viewModel.hasLoadedOnce {
                        errorStateView(message: error)
                            .padding(24)
                    } else if !viewModel.hasLoadedOnce {
                        skeletonContent
                    } else {
                        if let error = viewModel.errorMessage {
                            ErrorBanner(message: error).padding(.horizontal, 24).padding(.top, 16)
                                .pullFade(listPull, from: 0.25, to: 0)
                        }
                        if groups.isEmpty {
                            emptyState.padding(.top, 120)
                        } else {
                            hero.pullFade(listPull, from: 0.25, to: 0)
                        }
                        ForEach(groups) { group in
                            groupSection(group)
                        }
                    }
                }
                .padding(.bottom, 40)
                .animation(.easeInOut(duration: 0.3), value: viewModel.hasLoadedOnce)
                .scrollShift(scrollShift, total: scrolledBack)
            }
            .scrollDisabled(openID != nil)
            .allowsHitTesting(openID == nil && form == nil)
            .accessibilityHidden(openID != nil || form != nil)

            if let account = allCards.first(where: { $0.id == openID }) {
                page(account)
            }

            // cards fade out under the buttons
            LinearGradient(colors: [.appBackground, .appBackground.opacity(0)], startPoint: .top, endPoint: .bottom)
                .frame(height: 16)
                .opacity(isPageUp ? 0 : 1)
                .animation(.easeOut(duration: 0.15), value: isPageUp)
                .background(alignment: .top) { Color.appBackground.ignoresSafeArea(edges: .top).frame(height: 0) }
                .allowsHitTesting(false)

            if let form { formPage(form) }
            }
            .coordinateSpace(.named(Self.space))
            .background(Color.appBackground)
            .scrollIndicators(.hidden)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            // the page draws its own plain back button
            .navigationBarBackButtonHidden()
            // the edge swipe closes the open wallet instead of leaving the page
            .background { KeepSwipeBack(isOn: openID == nil && form == nil) }
            .toolbar { toolbarItems }
            .confirmDialog(isPresented: $isConfirmingDiscard, icon: "arrow.uturn.backward", destructive: true,
                           title: L("Buang perubahan?"), message: L("Perubahan yang belum disimpan akan hilang."), confirmTitle: L("Buang")) {
                isConfirmingDiscard = false
                draft?.discard()
                closePage()
            }
            .alert(saveError == .nameTaken ? L("Nama dompet ini sudah dipakai. Pakai nama lain.") : L("Gagal menyimpan perubahan"),
                   isPresented: Binding(get: { saveError != nil }, set: { if !$0 { saveError = nil } }), presenting: saveError) { _ in
                Button("OK", role: .cancel) {}
            } message: { error in
                // a taken name is not a connection problem
                if error == .failed { Text("Periksa koneksi lalu coba lagi.") }
            }
            .detailPage()
            .navigationDestination(for: WalletSubscriptionsRoute.self) { route in
                WalletSubscriptionsView(account: route.account,
                                        subscriptions: viewModel.subscriptions.filter { $0.accountId == route.account.id },
                                        categories: categories)
                    .detailPage()
            }
            .navigationDestination(for: String.self) { route in
                ArchivedWalletsView(accounts: archivedAccounts) { account in
                    await viewModel.toggleAccountArchive(id: account.id)
                }
                .detailPage()
            }
            .refreshable { await runRefresh { await refreshWallets() } }
            .onAppear {
                if startsAdding, !didStartAdding { didStartAdding = true; openForm() }
            }
            // the open wallet was deleted or archived: its page goes with it
            .onChange(of: allCards.map(\.id)) { _, ids in
                guard let openID, !ids.contains(openID) else { return }
                self.openID = nil
                isPageUp = false
                pull = 0
                setBar(.list)
                playOdometer(after: 0.3)
            }
            .task {
                guard let userId = authViewModel.currentUser?.id else { return }
                await viewModel.loadAccounts(userId: userId)
                await syncAccountTransactions(userId: userId)
                await syncCategories(userId: userId)
            }
            .onReceive(NotificationCenter.default.publisher(for: .dataDidChange)) { _ in reload() }
            .sheet(item: $deleting) { account in
                DeleteWalletSheet(account: account, transactionCount: accountTransactions[account.id]?.count ?? 0,
                                  onDelete: { deleting = nil; remove(account) },
                                  onArchiveInstead: { deleting = nil; archive(account) })
            }
            .sheet(item: $archiving) { account in
                ArchiveWalletSheet(name: account.name) {
                    archiving = nil
                    archive(account)
                }
            }
            .sheet(item: $moving) { account in
                WorkspaceChoiceSheet(
                    title: L("Pindahkan ke Workspace"),
                    message: L("%@ pindah dengan saldo terakhir, tanpa riwayat. Dompet lama diarsipkan. Pindah ini satu arah.", account.name),
                    options: moveTargets.map { target in .init(title: target.displayName, workspace: target) { move(account, to: target) } })
            }
            .fullScreenCover(item: $payCard) { card in
                if let statement = viewModel.statement(for: card, transactions: accountTransactions[card.id] ?? []) {
                    PayCardBillSheet(card: card, statement: statement, wallets: viewModel.accounts,
                                     onPaid: { _, _, _ in ToastCenter.shared.show(L("Pembayaran tercatat")) })
                }
            }
            .fullScreenCover(item: $recordCard) { card in
                if let statement = viewModel.statement(for: card, transactions: accountTransactions[card.id] ?? []) {
                    PayCardBillSheet(card: card, statement: statement, wallets: viewModel.accounts, mode: .record,
                                     onPaid: { amount, _, isFull in
                        ToastCenter.shared.show(isFull ? L("%@ lunas · pembayaran tercatat", card.name) : L("Pembayaran %@ tercatat", amount.formattedAsCurrency()))
                    })
                }
            }
            .fullScreenCover(item: $updatingValue) { account in
                UpdateValueView(account: account,
                                capital: InvestmentSummary(account: account, transactions: accountTransactions[account.id] ?? []).capital) { value, date, note in
                    let ok = await viewModel.updateInvestmentValue(account: account, newValue: value, date: date, note: note)
                    if ok, let userId = authViewModel.currentUser?.id {
                        await syncAccountTransactions(userId: userId, forceRefresh: true)
                        // the next reminder counts from this update
                        if ReminderSync.ownsReminders { await ReminderSync.run(userId: userId) } else {
                            await NotificationManager.shared.resyncInvestmentReminders(accounts: viewModel.accounts, transactions: accountTransactions.values.flatMap { $0 })
                        }
                    }
                    return ok
                }
            }
            .onChange(of: notificationRouter.pendingInvestmentId) { _, _ in openReminderTarget() }
            .onChange(of: viewModel.accounts.count) { _, _ in openReminderTarget(); openRequestedCard() }
            .onAppear { openReminderTarget(); openRequestedCard() }
        }
    
        .trackScreen("wallets")
    }

    // MARK: Header

    /// Plain icons. On a wallet's page only back stays, beside the page's title.
    @ToolbarContentBuilder
    private var toolbarItems: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            barButton(L("Kembali")) { if form != nil { leaveForm() } else if openID != nil { leavePage() } else if !path.isEmpty { path.removeLast() } } icon: { Image(systemName: "chevron.left") }
        }
        .withoutGlass()
        ToolbarItem(placement: .principal) {
            Group {
                if bar == .form, let form {
                    WalletFormProgress(form: form).transition(.identity)
                } else {
                    Text("Detail wallet").font(.app(17, weight: .semibold)).foregroundStyle(Color.appText).accessibilityAddTraits(.isHeader)
                        .opacity(bar == .wallet ? 1 : 0)
                        .accessibilityHidden(bar != .wallet)
                        .transition(.identity)
                }
            }
            .opacity(isBarFading ? 0 : 1)
            .animation(.easeOut(duration: 0.15), value: isBarFading)
        }
        ToolbarItem(placement: .topBarTrailing) {
            Group {
                switch bar {
                case .list: listActions.transition(.identity)
                case .wallet:
                    if let draft, let account = allCards.first(where: { $0.id == openID }), !account.isCreditCard, !account.isInvestment {
                        DefaultWalletStar(draft: draft).transition(.identity)
                    }
                case .form:
                    if let form, form.asksForDefault { WalletFormStar(form: form).transition(.identity) }
                }
            }
            .opacity(isBarFading ? 0 : 1)
            .animation(.easeOut(duration: 0.15), value: isBarFading)
        }
        .withoutGlass()
    }

    /// On the way up the page's title waits for the card.
    private func setBar(_ next: Bar, animated: Bool = true) {
        barTask?.cancel()
        guard animated else { (bar, isBarFading) = (next, false); return }
        isBarFading = true
        barTask = Task {
            try? await Task.sleep(for: .seconds(next == .wallet && !reduceMotion ? 0.33 : 0.15))
            guard !Task.isCancelled else { return }
            (bar, isBarFading) = (next, false)
        }
    }

    private var listActions: some View {
        HStack(spacing: 0) {
            if !viewModel.hasLoadedOnce || !groups.isEmpty {
                barButton(allClosed ? L("Buka semua") : L("Tutup semua"), action: toggleAll) {
                    FoldIcon(isFolded: allClosed).stroke(style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                        .frame(width: 22, height: 22)
                }
            }
            barButton(L("Diarsipkan")) { path.append("archived") } icon: { Image(systemName: "archivebox") }
            barButton(L("Tambah dompet")) { openForm() } icon: { Image(systemName: "plus") }
        }
        // the actions wait until the wallets are in
        .disabled(!viewModel.hasLoadedOnce)
    }

    private func barButton(_ label: String, action: @escaping () -> Void, @ViewBuilder icon: () -> some View) -> some View {
        Button(action: action) {
            icon().font(.system(size: 20)).foregroundStyle(Color.appText)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private var allClosed: Bool { !groups.isEmpty && groups.allSatisfy { closedTypes.contains($0.type) } }

    private func toggleAll() {
        if allClosed { setClosed([], scrollingBack: 0) } else {
            setClosed(closedTypes.union(groups.map(\.type)), scrollingBack: .infinity)
        }
    }

    private func errorStateView(message: String) -> some View {
        ErrorStateView(message: message) {
            guard let userId = authViewModel.currentUser?.id else { return }
            Task {
                await viewModel.loadAccounts(userId: userId, forceRefresh: true)
                await syncAccountTransactions(userId: userId)
            }
        }
    }

    /// Three pockets with two cards each, in the shape of the real ones.
    private var skeletonContent: some View {
        VStack(spacing: 18) {
            ForEach(0..<3, id: \.self) { _ in
                ZStack(alignment: .top) {
                    ForEach(0..<2, id: \.self) { index in
                        SkeletonBlock(height: WalletStrip.fullHeight, radius: WalletStrip.radius)
                            .background { RoundedRectangle(cornerRadius: WalletStrip.radius + 1.5).fill(Color.appBackground).padding(-1.5) }
                            .padding(.top, CGFloat(index) * StackPlace.strip)
                    }
                    SkeletonBlock(height: StackPlace.pocketHeight, radius: 30)
                        .background { RoundedRectangle(cornerRadius: 31.5).fill(Color.appBackground).padding(-1.5) }
                        .padding(.top, 2 * StackPlace.strip)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 24)
        .accessibilityLabel("Memuat")
    }

    /// 13d: three dashed cards with a + on the front one.
    private var emptyState: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color.appTextTertiary.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .frame(height: 96)
                    .padding(.horizontal, 24)
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.appBackground)
                    .overlay(RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(Color.appTextTertiary.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                    .frame(height: 100)
                    .padding(.horizontal, 12)
                    .padding(.top, 16)
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color.appFill)
                    .frame(height: 100)
                    .overlay(Image(systemName: "plus").font(.system(size: 26)).foregroundStyle(Color.appTextTertiary))
                    .padding(.top, 32)
            }
            .frame(width: 176, height: 132)
            .accessibilityHidden(true)

            Text("Belum ada dompet")
                .font(.app(20, weight: .semibold))
                .tracking(-0.2)
                .foregroundStyle(Color.appText)
                .padding(.top, 28)
            Text("Tambahkan rekening bank, e-wallet, kartu kredit, atau uang tunai.")
                .font(.app(15))
                .foregroundStyle(Color.appTextSecondary)
                .lineSpacing(3)
                .multilineTextAlignment(.center)
                .padding(.top, 8)
            EmptyStateButton(title: L("Tambah dompet")) { openForm() }
                .padding(.top, 24)
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity)
    }

    // MARK: Hero

    /// Total saldo rolling in.
    private var hero: some View {
        let hasAssets = viewModel.accounts.contains { $0.isActive && $0.isInvestment }
        // With an investment wallet the big number is Total kekayaan; without one nothing changes.
        let total = hasAssets ? viewModel.totalBalance + viewModel.assetsTotal : viewModel.totalBalance
        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(hasAssets ? "Total kekayaan" : "Total saldo").font(.app(15)).foregroundStyle(Color.appTextSecondary)
                Spacer()
            }
            HStack(alignment: .top, spacing: 4) {
                Text(total < 0 && isBalanceVisible ? "−Rp" : "Rp")
                    .font(.app(22))
                    .foregroundStyle(Color.appTextSecondary)
                    .padding(.top, 8)
                if isBalanceVisible {
                    OdometerText(text: total.formattedAsDigits(), digitHeight: 52,
                                 font: .app(52, weight: .ultraLight), isOn: odometerOn)
                        .tracking(-2.2)
                } else {
                    Text(hiddenAmount).font(.app(52, weight: .ultraLight)).frame(height: 52)
                }
            }
            .foregroundStyle(Color.appText)
            .padding(.top, 4)
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .padding(.bottom, 6)
        .onAppear { playOdometer(after: 0.3) }
    }

    /// Resets the odometer at once, then rolls it in after `delay`.
    private func playOdometer(after delay: Double) {
        var reset = SwiftUI.Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) { odometerOn = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { odometerOn = true }
    }

    // MARK: Stacks

    private func groupSection(_ group: WalletGroup) -> some View {
        let isOpen = !closedTypes.contains(group.type)
        return WalletStack(type: group.type, accounts: group.accounts, mainID: mainWalletID, isOpen: isOpen, isBalanceVisible: isBalanceVisible,
                    liftedID: reduceMotion ? nil : openID,
                    statement: { viewModel.statement(for: $0, transactions: accountTransactions[$0.id] ?? []) },
                    onToggle: { toggle(group) }, onOpen: { openPage($0) })
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(Self.space)).minY } action: { [stackTops] top in
                stackTops.values[group.type] = top
            }
            .pullFall(listPull)
            // a stack above the screen would cross it on its way down
            .opacity(openID != nil && !reduceMotion && isAboveScreen(group) ? 0 : 1)
            .padding(.horizontal, 24)
            // the default wallet's label stands out above its card
            .padding(.top, group.accounts.first?.id == mainWalletID ? 32 : 18)
    }

    /// The card Beranda asked for: its page is there at once, without the way up from the list.
    private func openRequestedCard() {
        guard !didOpenCard, let id = opensCardId, let account = allCards.first(where: { $0.id == id }) else { return }
        didOpenCard = true
        openPage(account, animated: false)
    }

    /// Tapping the reminder opens Perbarui nilai of that wallet, once the wallets have loaded.
    private func openReminderTarget() {
        guard let id = notificationRouter.pendingInvestmentId,
              let account = viewModel.accounts.first(where: { $0.id == id && $0.isInvestment && $0.isActive }) else { return }
        notificationRouter.pendingInvestmentId = nil
        updatingValue = account
    }

    /// Closing takes the page back by the height the cards leave behind, so the pocket stays under the finger.
    private func toggle(_ group: WalletGroup) {
        let count = group.accounts.count
        let isClosing = !closedTypes.contains(group.type)
        setClosed(closedTypes.symmetricDifference([group.type]),
                  scrollingBack: isClosing ? StackPlace.pocketTop(count: count, isOpen: true) - StackPlace.pocketTop(count: count, isOpen: false) : 0)
    }

    private func setClosed(_ types: Set<Account.AccountType>, scrollingBack distance: CGFloat) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .timingCurve(0.22, 1.08, 0.32, 1, duration: 0.5)) {
            storeClosed(types)
            scrolledBack += min(distance, scrollShift.offset)
        }
    }

    private func storeClosed(_ types: Set<Account.AccountType>) {
        closedTypes = types
        UserDefaults.standard.set(types.map(\.rawValue).sorted().joined(separator: ","), forKey: Self.closedTypesKey)
    }

    // MARK: Wallet detail

    /// All active cards in page order.
    private var allCards: [Account] { groups.flatMap(\.accounts) }

    /// With Reduce Motion the page fades over a list that stays as it is.
    private var listPull: CGFloat { reduceMotion ? 0 : pull }

    private func isAboveScreen(_ group: WalletGroup) -> Bool {
        let height = StackPlace.pocketTop(count: group.accounts.count, isOpen: !closedTypes.contains(group.type)) + StackPlace.pocketHeight
        return (stackTops.values[group.type] ?? 0) + height < 0
    }

    private func openPage(_ account: Account, animated: Bool = true) {
        guard openID == nil else { return }
        draft = WalletDraft(edit(of: account))
        isPageUp = true
        setBar(.wallet, animated: animated)
        // a page that travels starts from its stack once it is on screen
        pull = animated && !reduceMotion ? 0 : 1
        withAnimation(animated && reduceMotion ? .easeOut(duration: 0.2) : nil) { openID = account.id }
    }

    /// Where the open wallet's card belongs in the list right now; a new default wallet has moved to the front.
    private func origin(of account: Account) -> CardOrigin {
        guard let group = groups.first(where: { $0.type == account.type }),
              let index = group.accounts.firstIndex(where: { $0.id == account.id }) else { return CardOrigin() }
        let isOpen = !closedTypes.contains(group.type)
        let place = StackPlace(index: index, count: group.accounts.count, leadsWithMain: group.accounts.first?.id == mainWalletID, isOpen: isOpen)
        return CardOrigin(y: (stackTops.values[group.type] ?? 0) + place.y, scale: place.scale, isShown: place.isShown,
                          height: isOpen ? StackPlace.strip : StackPlace.peek,
                          // the pocket's corner is smaller than a card's; in a closed stack the card in front is wider
                          bite: index == group.accounts.count - 1 ? 14 : isOpen ? WalletStrip.radius : 2.5)
    }

    private func edit(of account: Account) -> WalletEdit {
        let statement = viewModel.statement(for: account, transactions: accountTransactions[account.id] ?? [])
        return WalletEdit(account, billed: statement?.remaining, running: statement?.unbilled)
    }

    /// Back, by button or swipe: asks first when something is not saved.
    private func leavePage() {
        guard draft?.isSaving != true else { return }
        if draft?.isDirty == true { isConfirmingDiscard = true } else { closePage() }
    }

    private func closePage() {
        guard isPageUp else { return }
        isPageUp = false
        setBar(.list)
        guard !reduceMotion else {
            withAnimation(.easeOut(duration: 0.2)) { openID = nil }
            playOdometer(after: 0.1)
            return
        }
        withAnimation(.linear(duration: WalletPull.duration)) { pull = 0 } completion: {
            if !isPageUp { openID = nil }
        }
        playOdometer(after: 0.45)
    }

    @ViewBuilder private func page(_ account: Account) -> some View {
        if let draft {
            let transactions = accountTransactions[account.id] ?? []
            WalletDetailView(
                stored: draft.saving ?? account, draft: draft, transactions: transactions,
                subscriptions: viewModel.subscriptions.filter { $0.accountId == account.id }, categories: categories, accounts: viewModel.accounts,
                statement: viewModel.statement(for: account, transactions: transactions),
                canMove: !account.isCreditCard && !moveTargets.isEmpty, isBalanceVisible: isBalanceVisible,
                pull: pull, origin: origin(of: account), onRefresh: refreshWallets) { action in
                    switch action {
                    case .save: save(draft, on: account)
                    case .pay: payCard = account
                    case .recordPayment: recordCard = account
                    case .subscriptions: path.append(WalletSubscriptionsRoute(account: account))
                    case .move: moving = account
                    case .updateValue: updatingValue = account
                    case .archive: archiving = account
                    case .delete: deleting = account
                    }
                }
                .allowsHitTesting(pull == 1)
                // its own strip beside the rows, so a swipe back never presses one
                .overlay(alignment: .leading) { swipeBack(leavePage) }
                .onChange(of: edit(of: account)) { _, new in draft.follow(new) }
                .onAppear {
                    guard isPageUp, pull < 1 else { return }
                    withAnimation(.linear(duration: WalletPull.duration)) { pull = 1 }
                }
                .transition(.opacity)
        }
    }

    private func swipeBack(_ action: @escaping () -> Void) -> some View {
        Color.clear.frame(width: 20).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 20).onEnded { value in
                if value.translation.width > 70, abs(value.translation.height) < 80 { action() }
            })
    }

    // MARK: Tambah dompet

    private func openForm() {
        guard form == nil, openID == nil else { return }
        setBar(.form)
        withAnimation(reduceMotion ? .easeOut(duration: 0.2) : nil) {
            form = WalletForm { [viewModel] name, type in viewModel.isNameTaken(name, type: type) }
        }
    }

    /// One question back, or out of the page from the first one.
    private func leaveForm() {
        guard let form, landingID == nil, !form.isClosing, !form.back() else { return }
        setBar(.list)
        guard !reduceMotion else {
            withAnimation(.easeOut(duration: 0.2)) { self.form = nil }
            return
        }
        form.isClosing = true
        Task {
            try? await Task.sleep(for: .seconds(0.32))
            self.form = nil
        }
    }

    private func formPage(_ form: WalletForm) -> some View {
        let landing = allCards.first { $0.id == landingID }
        return AddWalletView(form: form, isLimited: { FreeLimits.isWalletLimited($0, in: viewModel.accounts, isPlus: plus.isPlus) },
                             landing: landing, isMain: landingID != nil && landingID == mainWalletID,
                             statement: landing.flatMap { viewModel.statement(for: $0, transactions: accountTransactions[$0.id] ?? []) },
                             isBalanceVisible: isBalanceVisible, pull: pull, origin: landing.map(origin) ?? CardOrigin(), onSave: add)
            .allowsHitTesting(landingID == nil && !form.isClosing)
            .overlay(alignment: .leading) { swipeBack(leaveForm) }
            .transition(.opacity)
    }

    private func add(_ wallet: NewWallet) async -> Bool {
        guard let userId = authViewModel.currentUser?.id else { return false }
        let success = await viewModel.addAccount(
            name: wallet.name, type: wallet.type, openingBalance: wallet.balance, icon: wallet.icon,
            userId: userId, creditLimit: wallet.creditLimit, dueDate: wallet.dueDate,
            statementDay: wallet.statementDay, color: wallet.color, cardNetwork: wallet.cardNetwork,
            openingUnbilledUntil: wallet.openingUnbilledUntil,
            makeDefault: wallet.isDefault)
        guard success else { return false }
        await syncAccountTransactions(userId: userId)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        await land(wallet)
        return true
    }

    /// The new card goes into its stack the way an open one goes back: the page's clock, run backwards.
    private func land(_ wallet: NewWallet) async {
        let toast = L("%@ ditambahkan", wallet.name)
        guard !reduceMotion, let account = allCards.first(where: { $0.type == wallet.type && $0.name.isSameWalletName(as: wallet.name) }) else {
            setBar(.list)
            withAnimation(.easeOut(duration: 0.2)) { form = nil }
            ToastCenter.shared.show(toast, icon: .success)
            return
        }
        // behind the page: its stack opens, and scrolls to where the card will stand
        if closedTypes.contains(account.type) { storeClosed(closedTypes.subtracting([account.type])) }
        draft = nil
        openID = account.id
        pull = 1
        landingID = account.id
        try? await Task.sleep(for: .seconds(0.15))
        let y = origin(of: account).y
        if y < 40 || y > 420 { scrolledBack += min(max(260 - y, -scrollShift.rest), scrollShift.offset) }
        try? await Task.sleep(for: .seconds(0.23))
        setBar(.list)
        playOdometer(after: 0.45)
        withAnimation(.linear(duration: WalletPull.duration)) { pull = 0 } completion: {
            (openID, landingID, form) = (nil, nil, nil)
            ToastCenter.shared.show(toast, icon: .success)
        }
    }

    /// Shared Workspaces a wallet of Workspace Pribadi can move into (K36): not read-only, not waiting to be deleted.
    private var moveTargets: [Workspace] {
        guard workspaceStore.showsSwitcher, workspaceStore.activeIsPersonal else { return [] }
        return workspaceStore.shared.filter { !$0.isReadOnly && $0.daysUntilDeletion == nil }
    }

    private func move(_ account: Account, to target: Workspace) {
        closePage()
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            do {
                try await workspaceStore.moveWallet(account.id, to: target)
                NotificationCenter.default.post(name: .dataDidChange, object: nil)
                ToastCenter.shared.show(L("%@ dipindah ke %@", account.name, target.displayName))
            } catch let error as WorkspaceError {
                ToastCenter.shared.show(error == .walletLimit
                    ? L("Batas dompet gratis di %@ sudah penuh.", target.displayName)
                    : L("Dompet belum bisa dipindah. Coba lagi."))
            } catch { ToastCenter.shared.show(L("Dompet belum bisa dipindah. Coba lagi.")) }
        }
    }

    private var mainWalletID: String? { viewModel.accounts.first(where: \.isDefault)?.id }

    /// Closes the detail first so the card settles back, then it leaves the list.
    private func archive(_ account: Account) {
        closePage()
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            if await viewModel.toggleAccountArchive(id: account.id) {
                ToastCenter.shared.show(L("%@ diarsipkan", account.name))
            }
        }
    }

    /// Closes the detail, then deletes the wallet; a wallet with transactions is archived instead (the sheet offers it).
    private func remove(_ account: Account) {
        closePage()
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            if await viewModel.removeAccount(id: account.id) {
                ToastCenter.shared.show(L("%@ dihapus", account.name))
            }
        }
    }

    /// A new balance is logged as an adjustment by the view model. The page stays open.
    private func save(_ draft: WalletDraft, on account: Account) {
        guard draft.isDirty, !draft.isSaving, let userId = authViewModel.currentUser?.id else { return }
        draft.current.name = draft.current.trimmedName
        let edit = draft.current, saved = draft.saved
        guard !viewModel.isNameTaken(edit.name, type: account.type, excluding: account.id) else { saveError = .nameTaken; return }
        draft.saving = account
        Task {
            // what is stored by now, then whatever changed underneath meanwhile
            var stored = saved
            defer {
                draft.saving = nil
                draft.markSaved(stored)
                if let account = viewModel.accounts.first(where: { $0.id == account.id }) { draft.follow(self.edit(of: account)) }
            }
            var rest = edit
            rest.isDefault = saved.isDefault
            if rest != saved {
                let isCard = account.isCreditCard
                guard await viewModel.rebalanceAccount(
                    id: account.id, name: edit.name, type: account.type, icon: account.icon, isArchived: account.isArchived,
                    newBalance: edit.newBalance(for: account, from: saved), oldBalance: account.balance, userId: userId,
                    creditLimit: isCard ? Double(edit.limit) : nil, dueDate: isCard ? edit.dueDay.map(String.init) : nil,
                    statementDay: isCard ? edit.statementDay : nil, color: edit.color, cardNetwork: account.networkId,
                    billedDelta: Double(edit.billed - saved.billed), runningDelta: Double(edit.running - saved.running))
                else { saveError = .failed; return }
                stored = rest
            }
            if edit.isDefault != saved.isDefault {
                await viewModel.setDefaultAccount(id: account.id, userId: userId)
                NotificationCenter.default.post(name: .dataDidChange, object: nil)
                guard viewModel.accounts.first(where: { $0.id == account.id })?.isDefault == true else { saveError = .failed; return }
                stored = edit
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            ToastCenter.shared.show(L("Perubahan disimpan"), icon: .success)
        }
    }

    // MARK: Data

    /// Same reload as after any write elsewhere.
    private func reload() {
        guard let userId = authViewModel.currentUser?.id else { return }
        Task {
            await viewModel.loadAccounts(userId: userId, forceRefresh: true)
            await syncAccountTransactions(userId: userId, forceRefresh: true)
            await syncCategories(userId: userId)
        }
    }

    /// Pull to refresh on the wallet list and on an open wallet's detail.
    private func refreshWallets() async {
        guard let userId = authViewModel.currentUser?.id else { return }
        await viewModel.loadAccounts(userId: userId, forceRefresh: true)
        await syncAccountTransactions(userId: userId, forceRefresh: true)
        await syncCategories(userId: userId)
    }

    private func syncAccountTransactions(userId: String, forceRefresh: Bool = false) async {
        if forceRefresh {
            AppDataCache.shared.setAccountTransactions([:], for: userId)
        } else if let cached = AppDataCache.shared.accountTransactions(for: userId) {
            accountTransactions = cached
            cachedUserId = userId
            return
        }

        if !forceRefresh, cachedUserId == userId, !accountTransactions.isEmpty { return }

        do {
            let userTransactions = try await TransactionStore.shared.fetchAll(userId: userId)
            let grouped = groupTransactionsByAccount(userTransactions)
            accountTransactions = grouped
            cachedUserId = userId
            AppDataCache.shared.setAccountTransactions(grouped, for: userId)
        } catch is CancellationError {
            // Keep existing detail transactions if task was cancelled.
        } catch {
            print("❌ syncAccountTransactions failed: \(error)")
        }
    }

    private func syncCategories(userId: String) async {
        categories = (try? await SupabaseRepository.shared.fetchCategories()) ?? []
    }

    private func groupTransactionsByAccount(_ transactions: [Transaction]) -> [String: [Transaction]] {
        var grouped: [String: [Transaction]] = [:]
        for transaction in transactions {
            grouped[transaction.accountId, default: []].append(transaction)
            if let counterpartyAccountId = transaction.counterpartyAccountId {
                grouped[counterpartyAccountId, default: []].append(transaction)
            }
        }
        for key in grouped.keys {
            grouped[key] = grouped[key]?.newestFirst()
        }
        return grouped
    }
}

// MARK: - Card

extension Account {
    /// A known bank, e-wallet, card issuer or platform keeps its brand colour; the saved colour is for wallets without one.
    var walletColor: Color {
        // "cash" is the generic cash icon, not a brand; there, and on an investment, the colour picked for the wallet wins
        let isPicked = isInvestment && color?.isEmpty == false
        if let icon, icon != "cash", !isPicked, let brand = WalletIcon.allIcons.first(where: { $0.id == icon }) { return brand.color }
        if let color, !color.isEmpty { return Color(hex: color) }
        return WalletIcon.resolve(icon)?.color ?? .appPrimary
    }

    /// Text on the card: white, or dark on a bright brand colour.
    var cardInk: Color { walletColor.isLight ? Color(hex: "1C1C1E") : .white }

    var walletShortName: String {
        WalletIcon.resolve(icon)?.shortName ?? String(name.prefix(4)).uppercased()
    }

    /// Asset name of the bank or e-wallet logo shown in the card's white box.
    var brandLogo: String? {
        guard let icon, let brand = WalletIcon.allIcons.first(where: { $0.id == icon }) else { return nil }
        switch brand.category {
        case .bank, .ewallet: return brand.id
        // Investment platforms use their logo once it is in the assets; until then the symbol shows.
        case .investment: return UIImage(named: brand.id) != nil ? brand.id : nil
        default: return nil
        }
    }

    /// Card network; cards saved before the network had its own field kept it as the icon.
    var networkId: String? {
        guard isCreditCard else { return nil }
        if let cardNetwork { return cardNetwork }
        return WalletIcon.icons(for: .credit).contains { $0.id == icon } ? icon : nil
    }

    var typeSymbol: String { isInvestment && icon == "emas" ? "dollarsign.circle" : type.cardSymbol }

    var typeLabel: String { type.title }
}

extension Account.AccountType {
    var title: String {
        switch self {
        case .cash: L("Cash")
        case .bank: L("Bank")
        case .ewallet: L("E-Wallet")
        case .credit: L("Kartu kredit")
        case .investment: L("Investasi")
        }
    }

    /// Outline symbol drawn large and faint in the card's corner.
    var cardSymbol: String {
        switch self {
        case .bank: "building.columns"
        case .ewallet: "wallet.bifold"
        case .cash: "banknote"
        case .credit: "creditcard"
        case .investment: "chart.line.uptrend.xyaxis"
        }
    }
}

// MARK: - Card pieces (design 2a/3a)

/// The coloured card body: a soft light sweep from the top-left and the type symbol, faint, in the corner.
struct CardSurface: View {
    let color: Color
    let symbol: String

    static let sweep = LinearGradient(stops: [.init(color: .white.opacity(0.18), location: 0), .init(color: .white.opacity(0), location: 0.55)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing)

    var body: some View {
        RoundedRectangle(cornerRadius: 22)
            .fill(color)
            .overlay(
                Self.sweep
                    .clipShape(RoundedRectangle(cornerRadius: 22))
            )
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: symbol)
                    .font(.system(size: 150, weight: .ultraLight))
                    .foregroundStyle(.white.opacity(0.08))
                    .offset(x: 18, y: 30)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .overlay(
                RoundedRectangle(cornerRadius: 22)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0)], startPoint: .top, endPoint: .center), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.08), radius: 1, y: 1)
            .shadow(color: .black.opacity(0.28), radius: 15, y: 14)
    }
}

/// White 46×30 box with the brand logo, or the type symbol in the card colour.
struct CardLogoBox: View {
    let logo: String?
    let symbol: String
    let color: Color
    var size = CGSize(width: 46, height: 30)
    var radius: CGFloat = 8

    var body: some View {
        RoundedRectangle(cornerRadius: radius)
            .fill(.white)
            .frame(width: size.width, height: size.height)
            .overlay {
                if let logo {
                    Image(logo).resizable().scaledToFit().frame(width: size.width - 12, height: size.height - 12)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(color)
                }
            }
    }
}

/// Network logo on a white 52×32 plate; GPN has no logo, so its name in red.
struct CardNetworkBadge: View {
    let network: String

    var body: some View {
        RoundedRectangle(cornerRadius: 7)
            .fill(.white)
            .frame(width: 52, height: 32)
            .overlay {
                if network == "gpn" {
                    Text("GPN")
                        .font(.app(13, weight: .heavy))
                        .tracking(0.5)
                        .foregroundStyle(Color(hex: "C8102E"))
                } else {
                    Image(network).resizable().scaledToFit().frame(width: 40, height: 22)
                }
            }
    }
}

/// Thin white limit-usage bar with "Terpakai …" and the percentage above it.
struct CardUsageBar: View {
    let usedText: String
    let share: Double
    var ink: Color = .white

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("Terpakai \(usedText)")
                Spacer()
                Text("\(Int((min(max(share, 0), 1) * 100).rounded()))%")
            }
            .font(.app(12))
            .foregroundStyle(ink.opacity(0.82))
            .monospacedDigit()
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(ink.opacity(0.25))
                    Capsule().fill(ink).frame(width: geo.size.width * min(max(share, 0), 1))
                }
            }
            .frame(height: 4)
        }
    }
}

/// Full-size brand-coloured wallet card, on Diarsipkan.
struct WalletCard: View {
    let account: Account
    var showsStripAmount: Bool
    var isBalanceVisible: Bool

    private var ink: Color { account.cardInk }

    private var amountText: String {
        if account.needsCardDetails { return "—" }
        let value = account.isCreditCard ? (account.availableCredit ?? 0) : account.balance
        return isBalanceVisible ? value.formattedAsCurrency() : "Rp" + hiddenAmount
    }

    var body: some View {
        CardSurface(color: account.walletColor, symbol: account.typeSymbol)
            .overlay(alignment: .top) {
                HStack(spacing: 12) {
                    CardLogoBox(logo: account.brandLogo, symbol: account.typeSymbol, color: account.walletColor)
                    Text(account.name).font(.app(17, weight: .semibold)).tracking(-0.2).lineLimit(1)
                    Spacer(minLength: 8)
                    if showsStripAmount {
                        Text(amountText)
                            .font(.app(15, weight: .semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize()
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.22), value: showsStripAmount)
                .frame(height: 56)
                .padding(.horizontal, 20)
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 10) {
                    if account.isCreditCard, let limit = account.creditLimit, limit > 0 {
                        CardUsageBar(usedText: isBalanceVisible ? account.balance.formattedAsCurrency() : "Rp" + hiddenAmount,
                                     share: account.balance / limit, ink: ink)
                    }
                    HStack(alignment: .bottom, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.isCreditCard ? L("Sisa limit") : account.isInvestment ? L("Nilai saat ini") : L("Saldo"))
                                .font(.app(12))
                                .foregroundStyle(ink.opacity(0.8))
                            Text(amountText)
                                .font(.app(32))
                                .tracking(-0.8)
                                .monospacedDigit()
                                .lineLimit(1)
                                .minimumScaleFactor(0.6)
                        }
                        Spacer(minLength: 0)
                        if account.isCreditCard {
                            VStack(alignment: .trailing, spacing: 2) {
                                if let network = account.networkId {
                                    CardNetworkBadge(network: network).padding(.bottom, 6)
                                }
                                if account.needsCardDetails {
                                    Label(L("Lengkapi"), systemImage: "pencil")
                                        .font(.app(13, weight: .semibold))
                                        .padding(.horizontal, 11)
                                        .frame(height: 28)
                                        .background(ink.opacity(0.2), in: Capsule())
                                } else {
                                    Text("Jatuh tempo")
                                        .font(.app(12))
                                        .foregroundStyle(ink.opacity(0.8))
                                    Text(account.dueDay.map { L("Tgl %lld", $0) } ?? "—")
                                        .font(.app(15, weight: .semibold))
                                        .monospacedDigit()
                                }
                            }
                            .padding(.bottom, 3)
                        } else {
                            Text(account.typeLabel)
                                .font(.app(12))
                                .foregroundStyle(ink.opacity(0.82))
                                .padding(.bottom, 5)
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 18)
            }
            .foregroundStyle(ink)
            .contentShape(RoundedRectangle(cornerRadius: 22))
            .accessibilityElement(children: .combine)
    }
}

/// 46×30 mini card used in plain lists (design 3d).
struct MiniWalletCard: View {
    let account: Account

    var body: some View {
        RoundedRectangle(cornerRadius: 7)
            .fill(account.walletColor)
            .overlay(
                LinearGradient(colors: [.white.opacity(0.2), .white.opacity(0)], startPoint: .topLeading, endPoint: .center)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
            )
            .overlay(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(.white)
                    .frame(width: 18, height: 12)
                    .overlay {
                        if let logo = account.brandLogo {
                            Image(logo).resizable().scaledToFit().frame(width: 14, height: 8)
                        }
                    }
                    .padding(5)
            }
            .frame(width: 46, height: 30)
    }
}

// MARK: - Archived

/// Archived wallets, each with "Pulihkan" to bring it back to the list.
struct ArchivedWalletsView: View {
    let accounts: [Account]
    let onRestore: (Account) async -> Bool
    @AppStorage("isBalanceVisible") private var isBalanceVisible = true
    @State private var restoring: Set<String> = []
    @State private var openGroups: Set<Account.AccountType> = []

    private struct ArchiveGroup: Identifiable {
        let type: Account.AccountType
        let title: String
        let accounts: [Account]
        var id: Account.AccountType { type }
    }

    /// Same groups and order as the wallet page.
    private var groups: [ArchiveGroup] {
        let titled: [(Account.AccountType, String)] = [(.bank, L("Bank")), (.ewallet, L("E-Wallet")), (.cash, L("Cash")), (.investment, L("Investasi")), (.credit, L("Kartu kredit"))]
        return titled.compactMap { type, title in
            let list = accounts.filter { $0.type == type }
            return list.isEmpty ? nil : ArchiveGroup(type: type, title: title, accounts: list)
        }
    }

    var body: some View {
        ScrollView {
            if accounts.isEmpty {
                emptyState.padding(.top, 120).transition(.opacity)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                    section(group)
                        .padding(.top, index == 0 ? 12 : 26)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 40)
            .animation(.settle(0.4), value: accounts.map(\.id))
        }
        .background(Color.appBackground)
        .navigationTitle("Diarsipkan")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func section(_ group: ArchiveGroup) -> some View {
        let isOpen = openGroups.contains(group.type) || group.accounts.count < 2
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.timingCurve(0.2, 0.9, 0.25, 1, duration: 0.46)) {
                    if openGroups.contains(group.type) { openGroups.remove(group.type) } else { openGroups.insert(group.type) }
                }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(group.title).font(.app(20, weight: .semibold)).tracking(-0.2).foregroundStyle(Color.appText)
                    Text("\(group.accounts.count)").font(.app(13)).foregroundStyle(Color.appTextTertiary)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(group.accounts.count >= 2)
            .padding(.bottom, 12)

            VStack(spacing: 0) {
                ForEach(Array(group.accounts.enumerated()), id: \.element.id) { index, account in
                    WalletCard(account: account, showsStripAmount: !isOpen && index != group.accounts.count - 1,
                               isBalanceVisible: isBalanceVisible)
                        .frame(height: 216)
                        .overlay(alignment: .topTrailing) {
                            if isOpen { restoreButton(account) }
                        }
                        .padding(.top, index == 0 ? 0 : isOpen ? 12 : 56 - 216)
                        .zIndex(Double(index))
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
        }
    }

    private func restoreButton(_ account: Account) -> some View {
        Button {
            restoring.insert(account.id)
            Task {
                _ = await onRestore(account)
                restoring.remove(account.id)
            }
        } label: {
            Group {
                if restoring.contains(account.id) {
                    ProgressView().controlSize(.small).tint(Color.appText)
                } else {
                    Text("Pulihkan").font(.app(14, weight: .semibold))
                }
            }
            .foregroundStyle(Color.appText)
            .frame(width: 88, height: 34)
            .background(Color.white, in: Capsule())
        }
        .buttonStyle(PressScaleStyle())
        .disabled(restoring.contains(account.id))
        .padding(.top, 11).padding(.trailing, 16)
    }

    /// The wallet page's stacked ghost cards, with the archive box in front.
    private var emptyState: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(Color.appTextTertiary.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .frame(height: 96).padding(.horizontal, 24)
                RoundedRectangle(cornerRadius: 14).fill(Color.appBackground)
                    .overlay(RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(Color.appTextTertiary.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                    .frame(height: 100).padding(.horizontal, 12).padding(.top, 16)
                RoundedRectangle(cornerRadius: 14).fill(Color.appFill).frame(height: 100)
                    .overlay(Image(systemName: "archivebox").font(.system(size: 26)).foregroundStyle(Color.appTextTertiary))
                    .padding(.top, 32)
            }
            .frame(width: 176, height: 132)
            .accessibilityHidden(true)
            Text("Belum ada yang diarsipkan").font(.app(20, weight: .semibold)).tracking(-0.2).foregroundStyle(Color.appText)
                .padding(.top, 28)
            Text("Dompet yang diarsipkan disimpan di sini, lengkap dengan riwayatnya.")
                .font(.app(15)).foregroundStyle(Color.appTextSecondary).lineSpacing(3).multilineTextAlignment(.center)
                .padding(.top, 8)
        }
        .padding(.horizontal, 40)
        .frame(maxWidth: .infinity)
    }
}

/// Pushes a wallet's recurring bills.
struct WalletSubscriptionsRoute: Hashable {
    let account: Account
}

/// "Arsipkan <name>?" on the shared sheet frame.
private struct ArchiveWalletSheet: View {
    let name: String
    let onArchive: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SmartSheet(tone: .neutral, icon: "archivebox", title: L("Arsipkan %@?", name),
                   message: L("Dompet disembunyikan dari daftar dan total. Riwayat transaksi tetap tersimpan dan bisa dipulihkan kapan saja.")) {
            SmartSheetFooter(primary: L("Arsipkan"), secondary: L("Batal"), onPrimary: onArchive) { dismiss() }
        }
    }
}

/// "Hapus dompet ini?" from the open card's detail. A wallet with transactions can't be deleted, so it offers
/// Arsipkan saja instead.
private struct DeleteWalletSheet: View {
    let account: Account
    let transactionCount: Int
    let onDelete: () -> Void
    let onArchiveInstead: () -> Void
    @Environment(\.dismiss) private var dismiss

    private var blocked: Bool { transactionCount > 0 }

    private var message: String {
        if blocked {
            return L("%@ punya %lld transaksi.", account.name, transactionCount) + " "
                + (account.isActive ? L("Arsipkan saja: dompet disembunyikan dari daftar dan total saldo, riwayatnya tetap tersimpan.")
                   : L("Dompet ini sudah diarsipkan, riwayatnya tetap tersimpan."))
        }
        let balance = account.balance
        let rp = balance.formattedAsCurrency()
        if account.isCreditCard {
            return balance > 0 ? L("%@ dan utang %@ akan dihapus dari daftar dan total.", account.name, rp)
                               : L("%@ akan dihapus dari daftar dompet.", account.name)
        }
        return balance != 0 ? L("%@ dan saldonya (%@) akan keluar dari total saldo.", account.name, rp)
                            : L("%@ akan dihapus dari daftar dompet.", account.name)
    }

    var body: some View {
        SmartSheet(tone: blocked ? .neutral : .destructive, icon: blocked ? "archivebox" : "trash",
                   title: blocked ? L("Dompet ini tidak bisa dihapus") : L("Hapus dompet ini?"), message: message,
                   extra: {
                       if !blocked, account.isInvestment, account.balance > 0 {
                           Text(L("Total aset akan berkurang %@", account.balance.formattedAsCurrency()))
                               .font(.app(15, weight: .semibold)).foregroundStyle(Color.appError)
                               .multilineTextAlignment(.center).padding(.top, 14)
                       }
                   }) {
            if !blocked {
                SmartSheetFooter(primary: L("Hapus"), destructive: true, secondary: L("Batal"), onPrimary: onDelete) { dismiss() }
            } else if account.isActive {
                SmartSheetFooter(primary: L("Arsipkan saja"), secondary: L("Batal"), onPrimary: onArchiveInstead) { dismiss() }
            } else {
                SmartSheetFooter(primary: nil, secondary: L("Tutup")) { dismiss() }
            }
        }
    }
}

private extension ToolbarContent {
    /// iOS 26 puts a glass capsule behind every bar button.
    @ToolbarContentBuilder func withoutGlass() -> some ToolbarContent {
        if #available(iOS 26, *) { sharedBackgroundVisibility(.hidden) } else { self }
    }
}

/// Two chevrons: towards each other to close every pocket, apart to open them. SF Symbols only has the second one.
private struct FoldIcon: Shape {
    let isFolded: Bool

    func path(in rect: CGRect) -> Path {
        let unit = rect.width / 24
        let rows: [(edge: CGFloat, tip: CGFloat)] = isFolded ? [(9, 4), (15, 20)] : [(4, 9), (20, 15)]
        return Path { p in
            for row in rows {
                p.addLines([CGPoint(x: 7, y: row.edge), CGPoint(x: 12, y: row.tip), CGPoint(x: 17, y: row.edge)]
                    .map { CGPoint(x: rect.minX + $0.x * unit, y: rect.minY + $0.y * unit) })
            }
        }
    }
}
