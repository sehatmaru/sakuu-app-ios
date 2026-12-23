import SwiftUI

/// Who read the draft: "AI" or "Aturan" (the on-device rules).
struct ReaderBadge: View {
    let reader: Draft.Reader

    var body: some View {
        Group {
            if reader == .ai { Label("AI", systemImage: "sparkles").labelStyle(.titleAndIcon) } else { Text(L("Aturan")) }
        }
        .font(.app(13, weight: .bold))
        .foregroundStyle(reader == .ai ? Color.appPrimaryText : Color.appTextSecondary)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(reader == .ai ? Color.appPrimary.opacity(0.12) : Color.stChip, in: Capsule())
    }
}

extension Draft {
    /// Where it came from, in words ("Suara", "Notifikasi BCA").
    var sourceLabel: String {
        switch source {
        case .typed: return L("Ketikan")
        case .voice: return L("Suara")
        case .siri: return "Siri"
        case .share: return L("Dibagikan")
        case .notification: return sourceName.map { L("Notifikasi %@", $0) } ?? L("Notifikasi")
        case .photo: return L("Foto")
        }
    }

    var sourceIcon: String {
        switch source {
        case .typed: return "keyboard"
        case .voice: return "mic"
        case .siri: return "waveform"
        case .share: return "square.and.arrow.up"
        case .notification: return "bell"
        case .photo: return "photo"
        }
    }

    var kindColor: Color {
        switch kind {
        case .expense: return Color.stExpense
        case .income: return Color.stGreen
        case .transfer: return Color.stTransfer
        case .cardPayment: return Color.stCardPayment
        }
    }

    var kindTitle: String {
        switch kind {
        case .expense: return L("Pengeluaran")
        case .income: return L("Pemasukan")
        case .transfer: return L("Transfer")
        case .cardPayment: return L("Bayar kartu")
        }
    }

    var kindIcon: String {
        switch kind {
        case .expense: return "arrow.up.right"
        case .income: return "arrow.down.left"
        case .transfer: return "arrow.left.arrow.right"
        case .cardPayment: return "creditcard"
        }
    }
}

/// "Draf Transaksi": every draft is a card you can fix in place (`DraftCard`). Simpan and Abaikan can be undone from the
/// toast. "Simpan semua" only takes the complete ones.
struct DraftQueueView: View {
    let userId: String
    @ObservedObject private var store = DraftStore.shared
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedId: UUID?

    /// Counted for the sentence on the last screen (`DraftsDone`).
    @State private var saved = 0
    @State private var ignored = 0
    @State private var saving: Set<UUID> = []
@State private var periodChoice: Draft?
    @State private var failures: [UUID: Failure] = [:]
    @State private var sheet: DraftSheet?
    @State private var showsSaveAll = false
    @State private var showsDeleteAll = false
    @State private var page = PageState()
    /// For the pockets and the sentence on the cards. Budgets are nil until they are loaded.
    @State private var budgets: [Budget]?
    @State private var history: [Transaction] = []
    @State private var frequent: [CategoryType: [Category]] = [:]
    @State private var cardVersion = 0
    /// Goes up when something was saved, here or by Urungkan: balances and budgets moved.
    @State private var dataChanges = 0
    /// The last card (or the whole stack, for Abaikan semua) stays drawn while it leaves for the pocket.
    @State private var leaving: [StackItem] = []
    @State private var leavesSaved = true
    @State private var exitProgress: CGFloat = 0
    /// Cards on their way down after Simpan semua.
    @State private var falling: Set<UUID> = []

    struct Failure {
        let isOffline: Bool
        let message: String

        init(_ error: Error) {
            let ns = error as NSError
            let offlineCodes = [NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut,
                                NSURLErrorCannotConnectToHost, NSURLErrorDataNotAllowed]
            isOffline = ns.domain == NSURLErrorDomain && offlineCodes.contains(ns.code)
            message = FreeLimits.friendly(error).localizedDescription
        }
    }

    struct DraftSheet: Identifiable {
        let draftId: UUID
        let kind: DraftFieldSheet.Kind
        var id: String { "\(draftId)-\(kind)" }
    }

    struct Toast: Identifiable {
        enum Kind { case saved, ignored }
        let id = UUID()
        let text: String
        let drafts: [Draft]
        let transactionIds: [String]
        let kind: Kind
    }

    @State private var rescanning: Set<UUID> = []
    @State private var rescanFailed: Set<UUID> = []
    /// AI read the text and found no transaction: the card suggests ignoring the draft.
    @State private var rescanEmpty: Set<UUID> = []
    @State private var plusReason: PlusReason?
    @ObservedObject private var quotaStore = AIQuotaStore.shared
    @AppStorage(SmartTrackerConsent.key) private var aiOn = false

    /// A draft the rules read can be read again by AI on request, as long as its original text is still here (only while AI is on).
    private func canRescan(_ d: Draft) -> Bool {
        d.rawText != nil && d.reader != .ai && aiOn && RemoteSmartParser.isAvailable
    }

    private var aiOut: Bool { quotaStore.quota?.isOut == true }

    private func rescan(_ d: Draft) {
        rescanFailed.remove(d.id)
        rescanEmpty.remove(d.id)
        rescanning.insert(d.id)
        Task {
            let result = await store.rescan(d.id)
            rescanning.remove(d.id)
            switch result {
            case .done: break
            case .outOfQuota: plusReason = .aiHelp
            case .failed: rescanFailed.insert(d.id)
            case .noTransaction: withAnimation(.settle(0.3)) { _ = rescanEmpty.insert(d.id) }
            }
        }
    }

    /// Newest first, left to right. "Simpan semua" still records them oldest first.
    private var queue: [Draft] { store.drafts.sorted { $0.createdAt > $1.createdAt } }

    /// The stack: notices already recorded first, then the drafts.
    private enum StackItem: Identifiable {
        case notice(SkippedNotice), draft(Draft)
        var id: UUID { switch self { case .notice(let n): n.id; case .draft(let d): d.id } }
    }

    private var items: [StackItem] { leaving.isEmpty ? store.notices.map(StackItem.notice) + queue.map(StackItem.draft) : leaving }

    private var isDone: Bool { store.drafts.isEmpty && store.notices.isEmpty }

    private var ready: [Draft] { queue.filter { $0.isComplete && !store.needsPeriodChoice($0) } }

    /// Swiping only browses: left brings the next draft to the front, right the one before it, round and round.
    @State private var browse = 0
    @State private var drag: CGFloat = 0

    private var stackPosition: Int {
        let n = items.count
        return n == 0 ? 0 : min(max(browse, 0), n - 1)
    }

    /// True from the first sideways move until a moment after the finger lifts, so a swipe that starts on a chip
    /// or button never counts as a tap on it.
    @State private var swiping = false
    @State private var viewingImage: DraftImageItem?
    @State private var sourceSheet: DraftImageItem?
    @State private var noticeItem: DraftImageItem?
    @State private var dragging = false
    @State private var exiting: UUID?
    @State private var exitDir: CGFloat = 0
    @State private var busy = false
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 20, coordinateSpace: .global)
            .onChanged { value in
                guard items.count > 1, abs(value.translation.width) > abs(value.translation.height) else { return }
                // the first draft cannot be pulled right, the last one cannot be pulled left
                swiping = true
                if (stackPosition == 0 && value.translation.width > 0) || (stackPosition == items.count - 1 && value.translation.width < 0) {
                    drag = 0
                    return
                }
                dragging = true
                drag = value.translation.width
            }
            .onEnded { value in
                dragging = false
                let flick = value.predictedEndTranslation.width
                Task { try? await Task.sleep(for: .milliseconds(350)); swiping = false }
                guard items.count > 1, abs(drag) > 0, abs(drag) > 90 || abs(flick) > 220 else { drag = 0; return }
                commit(step: (drag < 0 || flick < -220) ? 1 : -1)
            }
    }

    /// A draft arriving at the front must not push the card being looked at out of view.
    private func keepFront(_ old: [UUID], _ new: [UUID]) {
        guard !old.isEmpty else { return }
        let front = old[min(max(browse, 0), old.count - 1)]
        guard let at = new.firstIndex(of: front), at != browse else { return }
        var t = SwiftUI.Transaction(); t.disablesAnimations = true
        withTransaction(t) { browse = at }
    }

    /// Brings another draft to the front: the old front card leaves to the side while the next one grows from behind.
    private func commit(step: Int) {
        let target = min(max(stackPosition + step, 0), items.count - 1)
        guard !busy, items.count > 1, target != stackPosition else { drag = 0; return }
        busy = true
        Task { try? await Task.sleep(for: .milliseconds(300)); busy = false }
        focusedId = nil
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        // only a card leaving forward flies off; going back, the old front simply sinks behind the stack
        let leaving = target > stackPosition ? items[stackPosition].id : nil
        exiting = leaving
        exitDir = -1
        Task { try? await Task.sleep(for: .milliseconds(400)); if exiting == leaving { exiting = nil } }
        browse = target
        drag = 0
    }

    /// Where draft `j` sits relative to the front one: 0 front, 1 and 2 behind it, -1 the one before it.
    private func relative(_ j: Int, _ pos: Int, _ n: Int) -> Int { j - pos }

    private static let ease = Animation.timingCurve(0.2, 0.9, 0.25, 1, duration: 0.28)

    /// Every draft is a real card. The front one follows the finger; the ones behind sit higher, smaller and blurred, and
    /// sharpen as the front one is pulled away.
    private var cardStack: some View {
        let n = items.count, pos = stackPosition
        let t = min(abs(drag) / 140, 1)
        return ZStack(alignment: .top) {
            ForEach(Array(items.enumerated()), id: \.element.id) { j, item in
                let d = item
                let rel = relative(j, pos, n)
                if (rel >= -1 && rel <= 2) || d.id == exiting {
                    let front = rel == 0
                    // swiping right brings the previous draft in from the left over the front one
                    let prev = rel == -1 && drag > 0
                    let out = d.id == exiting && !front && !prev
                    let under = drag < 0 && rel > 0
                    let behind = !out && !prev && rel > 0
                    let eff = max(0, Double(abs(rel)) - (under ? t : 0))
                    let sink = front && drag > 0 ? t : 0
                    cardView(item)
                        .frame(height: cardHeight)
                        .allowsHitTesting(front)
                        .modifier(DraftCardSurface(depth: behind ? eff : Double(sink)))
                        .blur(radius: behind ? 2.5 * eff : 2.5 * sink)
                        .scaleEffect(behind ? 1 - 0.06 * eff : 1 - 0.06 * sink, anchor: .top)
                        .opacity(out ? 0 : prev ? 1 : behind ? (eff > 2 ? 0 : 1 - 0.04 * eff) : front ? 1 - 0.04 * sink : 0)
                        .offset(x: prev ? drag - Self.cardWidth : front ? (drag > 0 ? 0 : drag) : out ? exitDir * 520 : behind ? drag * 0.08 * Double(rel) : -520,
                                y: behind ? (eff > 2 ? -32 : -18 * eff) : -18 * sink)
                        // Simpan semua: the saved cards drop one after another
                        .modifier(LastCardExit(progress: falling.contains(d.id) ? 1 : 0, isSaved: true))
                        .zIndex(falling.contains(d.id) ? 10 - Double(max(rel, 0)) : prev ? 7 : out ? 6 : front ? 5 : behind ? 4 - eff : 1)
                        .animation(dragging ? nil : Self.ease, value: drag)
                        .animation(Self.ease, value: pos)
                        .animation(Self.ease, value: exiting)
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: cardHeight, alignment: .top)
        // the strip where the cards behind peek out is part of the swipe area too
        .padding(.top, n > 2 ? 46 : n > 1 ? 28 : 12)
        .contentShape(Rectangle())
        .simultaneousGesture(swipe)
    }

    /// One height for every card, state and kind: the tallest realistic content, capped so it fits small screens.
    private static var cardWidth: CGFloat { UIScreen.main.bounds.width }
    private static let baseCardHeight: CGFloat = 552

    /// Room measured for the list (below the title bar); 0 until the first layout.
    @State private var listHeight: CGFloat = 0
    /// Room left above the keyboard while a field is focused, so the card can shrink to it and keep Simpan reachable.
    @State private var roomAboveKeyboard: CGFloat = 0
    /// The card shrinks to what is left under the notes and above the page marks, so Simpan stays on a small screen
    /// (the rows inside still scroll). Big phones keep the full height.
    private var cardHeight: CGFloat {
        // phones with room (about 700 pt below the title bar or more) keep the designed height untouched
        let room = focusedId != nil && roomAboveKeyboard > 0 ? roomAboveKeyboard : listHeight
        guard room > 0, room < 700 else { return Self.baseCardHeight }
        let notes: CGFloat = (store.expiringSoon > 0 ? 36 : 0)
        let stackTop: CGFloat = items.count > 2 ? 46 : items.count > 1 ? 28 : 12
        let footer: CGFloat = store.drafts.count > 1 && focusedId == nil ? 80 : 0
        return min(Self.baseCardHeight, max(focusedId != nil ? 240 : 320, room - notes - stackTop - footer - 44 - 12))
    }

    // MARK: Body

    var body: some View {
        // Top aligned: when the keyboard shrinks the page the card keeps its place and the keyboard covers its lower part,
        // instead of the card being pushed up under the navigation bar.
        ZStack(alignment: .top) {
            VStack(spacing: 0) {
                if !items.isEmpty {
                    // The card is taller than the room left above the keyboard; pinned to the proposed size it overflows
                    // downward, instead of the whole page being centred and pushed up under the navigation bar.
                    GeometryReader { geo in
                        list.frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                            .onAppear { listHeight = geo.size.height }
                            .onChange(of: geo.size.height) { _, h in
                                roomAboveKeyboard = h
                                if focusedId == nil { listHeight = h }
                            }
                            .animation(.easeInOut(duration: 0.25), value: focusedId)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .fillsBehindKeyboard()
        .animation(.settle(0.4), value: store.drafts.map(\.id))
        // outside the animation above, which would replace this one's timing
        .modifier(LastCardExit(progress: exitProgress, isSaved: leavesSaved))
        .navigationTitle(L("Draf Transaksi"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if items.count > 7 {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(L("Draf Transaksi")).font(.app(17, weight: .semibold)).foregroundStyle(Color.appText)
                        Text(L("%lld dari %lld", stackPosition + 1, items.count)).font(.app(12)).foregroundStyle(Color.appTextSecondary).monospacedDigit()
                    }
                }
            }
        }
        .hidesSmartButton()
        .background(NoSwipeBack())
        .onChange(of: sheet?.id) { focusedId = nil }
        .plusOffer($plusReason)
        .sheet(item: $sheet) { item in sheetContent(item) }
        .fullScreenCover(item: $viewingImage) { DraftImageViewer(id: $0.id) }
        .sheet(item: $noticeItem) { item in
            if let d = store.drafts.first(where: { $0.id == item.id }) { noticeSheet(d) }
        }
        .sheet(item: $sourceSheet) { item in
            if let d = store.drafts.first(where: { $0.id == item.id }) { sourceSheetContent(d) }
        }
        .sheet(isPresented: $showsSaveAll) { saveAllSheet }
.sheet(item: $periodChoice) { d in
    EarlySalarySheet(date: d.date) { choice in
        var chosen = d
        chosen.startsPeriod = choice
        save(chosen)
    }
}
        .confirmDialog(isPresented: $showsDeleteAll, icon: "eye.slash", inkButton: true,
                       title: L("Abaikan semua draf?"),
                       message: L("Semua %lld draf dari Smart Tracker akan dibuang. Transaksi yang sudah tersimpan tidak terpengaruh.", store.drafts.count),
                       confirmTitle: L("Abaikan semua")) { deleteAll() }
        // emptied by something other than Simpan or Abaikan (a notice read, a draft that expired); those two call `show` themselves
        .onChange(of: isDone) { _, isDone in
            if !isDone { leaving = []; exitProgress = 0 } else if leaving.isEmpty, saving.isEmpty { finish(toast: nil) }
        }
        .onDisappear { page.isOnScreen = false }
        .onAppear {
            page.isOnScreen = true
            if let id = store.editRequest, store.drafts.contains(where: { $0.id == id }) {
                store.editRequest = nil
                sheet = DraftSheet(draftId: id, kind: .amount)
            }
        }
        .task { await quotaStore.refresh() }
        .task(id: dataChanges) {
            // Simpan semua changes the data once per draft; only the last one loads
            if dataChanges > 0 { guard (try? await Task.sleep(for: .milliseconds(400))) != nil else { return } }
            await load()
        }
        .onReceive(NotificationCenter.default.publisher(for: .dataDidChange)) { _ in dataChanges += 1 }
        .trackScreen("draft_queue")
    }

    // MARK: List

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            // TC 45: a head-up in the last days before drafts expire (restored after the layout-A redesign dropped it).
            if store.expiringSoon > 0 {
                Label(L("%lld draf akan dihapus dalam 3 hari jika tidak diproses.", store.expiringSoon), systemImage: "clock")
                    .font(.app(13))
                    .foregroundStyle(Color.appWarning)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.top, 10)
            }

            if !items.isEmpty {
                cardStack
                    .padding(.horizontal, 20)
                    .onChange(of: items.map(\.id)) { old, new in keepFront(old, new) }
                // the marks sit halfway between the card and the bar below
                Spacer(minLength: 0)
                Group {
                    if items.count > 1 { pageDots } else { Color.clear.frame(height: 44) }
                }
                Spacer(minLength: 0)
            } else {
                Spacer(minLength: 0)
            }

        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // nothing can be changed while the cards are being saved and dropping
        .allowsHitTesting(leaving.isEmpty)
        .pinnedFooter(separator: false) {
            if store.drafts.count > 1 && focusedId == nil { bulkBar.allowsHitTesting(leaving.isEmpty) }
        }
    }

    /// One small pocket per card: full when the draft is complete, an outline while something is missing, grey when there is
    /// nothing to record. The track slides so the front one is centred; the ones further away shrink and fade out.
    @State private var dotStart: Int?

    /// One gesture on the strip: a short touch jumps to the mark under the finger, a drag scrubs through the drafts, one
    /// per mark, and the card stays on whichever draft the finger was lifted over.
    private func dotGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { v in
                guard !items.isEmpty, abs(v.translation.width) > 8 else { return }
                swiping = true
                let start = dotStart ?? stackPosition
                dotStart = start
                let target = min(max(start - Int((v.translation.width / Self.markStep).rounded()), 0), items.count - 1)
                guard target != stackPosition else { return }
                focusedId = nil
                UISelectionFeedbackGenerator().selectionChanged()
                browse = target
            }
            .onEnded { v in
                let scrubbed = dotStart != nil
                dotStart = nil
                if scrubbed {
                    Task { try? await Task.sleep(for: .milliseconds(350)); swiping = false }
                } else if abs(v.translation.width) <= 8, abs(v.translation.height) <= 12 {
                    // a tap: the strip's first mark sits at width/2 - step * position - step/2
                    let k = Int(((v.startLocation.x - width / 2) / Self.markStep + CGFloat(stackPosition) + 0.5).rounded(.down))
                    if k >= 0 && k < items.count && abs(k - stackPosition) <= 3 { commit(step: k - stackPosition) }
                }
            }
    }

    private static let markStep: CGFloat = 28

    private var pageDots: some View {
        let sizes: [CGFloat] = [26, 20, 15, 11]
        let n = items.count, pos = stackPosition, step = Self.markStep
        let curve = Animation.timingCurve(0.22, 0.9, 0.25, 1, duration: 0.45)
        return GeometryReader { geo in
            HStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { k, item in
                    let dist = abs(k - pos)
                    mark(item, width: sizes[min(dist, 3)])
                        .opacity(dist > 3 ? 0 : dist == 0 ? 1 : 0.55)
                        .frame(width: step, height: 44)
                        .accessibilityElement()
                        .accessibilityLabel(itemTitle(item))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { commit(step: k - pos) }
                }
            }
            .frame(width: CGFloat(n) * step, alignment: .leading)
            .offset(x: geo.size.width / 2 - step * CGFloat(pos) - step / 2)
            .animation(curve, value: pos)
            .frame(width: geo.size.width, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(dotGesture(width: geo.size.width))
        }
        .frame(height: 44)
        .clipped()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("%lld dari %lld", pos + 1, n))
    }

    @ViewBuilder private func mark(_ item: StackItem, width: CGFloat) -> some View {
        let line = 5 * width / 64
        let color: Color? = switch item {
        case .notice: .appTextTertiary
        case .draft(let d): rescanEmpty.contains(d.id) ? .appTextTertiary : d.isComplete ? .appPrimary : nil
        }
        Group {
            if let color {
                PocketOutline().fill(color)
            } else {
                PocketOutline().stroke(Color.appTextSecondary, style: StrokeStyle(lineWidth: line, dash: [11 * width / 64, 8 * width / 64]))
            }
        }
        .frame(width: width, height: width * 60 / 64)
    }

    /// Both ask first. With nothing complete the green one stays, pale, and says why.
    private var bulkBar: some View {
        HStack(spacing: 12) {
            Button { showsDeleteAll = true } label: {
                Text(L("Abaikan semua")).font(.app(16, weight: .medium)).foregroundStyle(Color.appTextSecondary)
                    .lineLimit(1).frame(height: 50).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Spacer(minLength: 0)
            Button {
                if ready.isEmpty { ToastCenter.shared.show(L("Belum ada draf yang lengkap"), icon: .error) } else { showsSaveAll = true }
            } label: {
                Text(L("Simpan semua (%lld)", ready.count))
                    .font(.app(17, weight: .semibold)).monospacedDigit().lineLimit(1)
                    .foregroundStyle(ready.isEmpty ? Color.appPrimaryText : .white)
                    .padding(.horizontal, 26)
                    .frame(minWidth: 150).frame(height: 50)
                    .background(ready.isEmpty ? Color.appPrimary.opacity(0.12) : .appPrimary, in: Capsule())
            }
            .buttonStyle(PressScaleStyle())
        }
        .animation(.easeOut(duration: 0.3), value: ready.isEmpty)
    }

    // MARK: Card

    private func load() async {
        async let reference: Void = store.refreshReferenceData(userId: userId)
        async let fetchedBudgets = SupabaseRepository.shared.fetchBudgets(userId: userId)
        async let fetchedHistory = TransactionStore.shared.fetchAll(userId: userId)
        async let fetchedPreferences = SupabaseRepository.shared.fetchCategoryPreferences()
        if let all = try? await fetchedHistory { history = all }
        budgets = (try? await fetchedBudgets) ?? budgets
        let preferences = (try? await fetchedPreferences) ?? []
        await reference
        for (type, kind) in [(CategoryType.expense, Transaction.TransactionType.expense), (.income, .income)] {
            frequent[type] = store.categories.filter { $0.type == type && !CategoryCatalog.isSystem($0) }
                .arranged(by: preferences).shown.mostUsed(for: kind, in: history)
        }
        cardVersion += 1
    }

    private func reread(_ d: Draft) -> DraftSource.Reread {
        guard canRescan(d), !rescanning.contains(d.id) else { return .none }
        return aiOut ? .outOfQuota : rescanFailed.contains(d.id) ? .failed : .ready
    }

    private func issues(_ d: Draft) -> [DraftIssue] {
        d.issues(failure: failures[d.id].map { $0.isOffline ? L("Kamu sedang offline. Draf tetap aman di sini, coba lagi saat tersambung.") : $0.message })
    }

    private func card(_ d: Draft) -> some View {
        if rescanEmpty.contains(d.id) { return AnyView(notTransactionBody(d).id(d.id)) }
        let model = DraftCard.Model(draft: d, accounts: store.accounts, categories: store.categories,
                                    frequent: frequent[d.kind == .income ? .income : .expense] ?? [],
                                    issues: issues(d), reread: reread(d), isReading: rescanning.contains(d.id),
                                    isSaving: saving.contains(d.id), version: cardVersion)
        // a swipe that starts on a button is not a tap on it
        return AnyView(DraftCard(model: model, budgets: budgets, history: history, title: nameBinding(d), titleFocused: $focusedId,
                         onOpen: { kind in if !swiping { sheet = DraftSheet(draftId: d.id, kind: kind) } },
                         onEdit: { change in if !swiping { edit(d.id, change) } },
                         onIssues: { if !swiping { noticeItem = DraftImageItem(id: d.id) } },
                         onSource: { if !swiping { sourceSheet = DraftImageItem(id: d.id) } },
                         onRead: { if !swiping { if aiOut { plusReason = .aiHelp } else { rescan(d) } } },
                         onIgnore: { if !swiping { ignore(d) } },
                         onSave: { if !swiping { save(d) } })
            .equatable()
            .id(d.id))
    }

    /// AI read the words and found no money in or out: the form gives way to one sentence and two answers.
    private func notTransactionBody(_ d: Draft) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L("AI tidak menemukan uang masuk atau keluar di teks ini. Sepertinya bukan transaksi."))
                .font(.app(16)).foregroundStyle(Color.appTextSecondary).lineSpacing(3)
            Spacer(minLength: 16)
            SmartSheetFooter(primary: L("Abaikan draf"), secondary: L("Tetap catat"),
                             onPrimary: { if !swiping { ignore(d) } },
                             onSecondary: { withAnimation(.settle(0.3)) { _ = rescanEmpty.remove(d.id) } })
        }
        .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The sentence on the card names the first issue; here is each of them.
    @ViewBuilder private func noticeSheet(_ d: Draft) -> some View {
        let items = issues(d)
        let title: (DraftIssue) -> String = { $0.title.hasSuffix(".") ? String($0.title.dropLast()) : $0.title }
        if items.count == 1, let n = items.first {
            SmartSheet(tone: n.kind == .failed ? .destructive : .neutral, icon: "exclamationmark.triangle", title: title(n), message: n.detail) {
                SmartSheetFooter(primary: L("Mengerti"), onPrimary: { noticeItem = nil })
            }
        } else {
            SmartSheet(tone: .neutral, icon: "exclamationmark.triangle", title: L("Yang perlu kamu tahu"),
                       promises: items.map { SmartPromise(icon: $0.icon, title: title($0), detail: $0.detail) }) {
                SmartSheetFooter(primary: L("Mengerti"), onPrimary: { noticeItem = nil })
            }
        }
    }

    /// The source of a draft: the picture it was read from (full height) or the words it was made from (as tall as the text).
    @ViewBuilder private func sourceSheetContent(_ d: Draft) -> some View {
        let words = d.rawText?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let image = d.imageId.flatMap { DraftImageStore.image($0) }
        let content = VStack(alignment: .leading, spacing: 12) {
            Text(image != nil ? L("Gambar asli") : L("Teks asli")).font(.app(22, weight: .bold)).tracking(-0.3)
            Text(sourceLine(d, reading: false)).font(.app(14)).foregroundStyle(Color.appTextSecondary)
            if let why = d.fallbackReason { Text(L("Dibaca tanpa AI · %@", why)).font(.app(13)).foregroundStyle(Color.appTextSecondary) }
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.appDivider, lineWidth: 1))
                    .padding(.top, 4)
            } else if !words.isEmpty {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "quote.opening").font(.system(size: 12, weight: .heavy)).foregroundStyle(Color.appTextTertiary).padding(.top, 3)
                    Text(words).font(.system(size: 14, design: .monospaced)).foregroundStyle(Color.appText).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .foregroundStyle(Color.appText)
        .padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        let close = PrimaryButton(title: L("Tutup")) { sourceSheet = nil }
        if image != nil { content.filterSheet(fullHeight: true) { close } } else { content.filterSheet { close } }
    }

    /// "Notifikasi BCA · Masuk 09.41 · AI": shown when the source icon is tapped.
    private func sourceLine(_ d: Draft, reading: Bool) -> String {
        if reading { return L("Membaca dengan AI") }
        let reader = d.reader.map { $0 == .ai ? " · AI" : " · " + L("Aturan") } ?? ""
        return d.sourceLabel + " · " + Self.arrival(d.createdAt) + reader
    }

    /// "Notifikasi BCA sudah tercatat sebagai cicilan iPhone 15": information only, with Batalkan (K5).
    private func cardView(_ item: StackItem) -> some View {
        switch item {
        case .draft(let d): AnyView(card(d))
        case .notice(let n): AnyView(noticeCard(n))
        }
    }

    private func itemTitle(_ item: StackItem) -> String {
        switch item {
        case .draft(let d): d.kindTitle
        case .notice: L("Sudah tercatat")
        }
    }

    private static let noticeGray = Color(light: 0x5F5E5A, dark: 0x4A4944)

    /// "Notifikasi myBCA sudah tercatat sebagai tagihan berulang Spotify": a card at the front of the stack, same size as
    /// a draft. Information only: Mengerti dismisses it for good, Batalkan hands the notification back as a draft (K5).
    private func noticeCard(_ n: SkippedNotice) -> some View {
        let d = n.draft
        let (kind, name): (String, String) = switch n.match {
        case .installment(let t): (L("cicilan"), t)
        case .bill(let b): (L("tagihan berulang"), b)
        }
        return VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Label(L("Sudah tercatat"), systemImage: "checkmark.circle")
                        .font(.app(14, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(height: 36)
                        .background(Color.white.opacity(0.22), in: Capsule())
                    Spacer(minLength: 0)
                    Label(DateFormatter.arrivalTime.string(from: n.at), systemImage: "clock")
                        .font(.app(12, weight: .medium)).monospacedDigit().foregroundStyle(.white.opacity(0.92))
                }
                if let amount = d.amount {
                    HStack(alignment: .top, spacing: 2) {
                        Text("Rp").font(.app(16, weight: .medium)).opacity(0.85).padding(.top, 6)
                        Text(amount.formattedAsDigits())
                            .font(.app(amount.formattedAsDigits().count > 7 ? 38 : 46, weight: .light)).tracking(-1.5).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.5)
                    }
                    .foregroundStyle(.white)
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 16)
            .frame(maxWidth: .infinity, minHeight: 176, maxHeight: 176, alignment: .topLeading)
            .background(Self.noticeGray, in: RoundedRectangle(cornerRadius: 32))
            VStack(alignment: .leading, spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        noticeRow(L("Judul"), name)
                        noticeRow(L("Tanggal"), Self.dateLabel(d.date), icon: "calendar")
                        HStack(alignment: .top, spacing: 12) {
                            Text(L("Notifikasi")).font(.app(15)).foregroundStyle(Color.appTextSecondary)
                                .frame(width: 76, alignment: .leading)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(d.sourceName ?? d.sourceLabel).font(.app(16, weight: .medium)).foregroundStyle(Color.appText)
                                if let words = d.rawText?.trimmingCharacters(in: .whitespacesAndNewlines), !words.isEmpty {
                                    Text(words).font(.app(14)).foregroundStyle(Color.appTextSecondary).lineLimit(2)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.vertical, 13)
                        richText(L("Sudah ada di %@ **%@**, jadi notifikasi ini tidak dibuat draf agar tidak tercatat dua kali. Bukan itu? Ketuk **Batalkan**.", kind, name))
                            .font(.app(14)).foregroundStyle(Color.appText).lineSpacing(2)
                            .padding(.horizontal, 14).padding(.vertical, 12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.stGreen.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
                            .overlay(alignment: .leading) { Capsule().fill(Color.stGreen).frame(width: 3).padding(.vertical, 8) }
                            .padding(.top, 14)
                    }
                }
                .scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden)
                Spacer(minLength: 8)
                HStack(spacing: 12) {
                    Button { if !swiping { withAnimation(.settle(0.3)) { store.cancelNotice(n) } } } label: {
                        Text("Batalkan").font(.app(16, weight: .medium)).foregroundStyle(Color.appTextSecondary)
                            .padding(.horizontal, 12).frame(height: 48)
                    }
                    .buttonStyle(.plain)
                    Button { if !swiping { withAnimation(.settle(0.3)) { store.dismissNotice(n) } } } label: {
                        Text("Mengerti").font(.app(17, weight: .semibold)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 48)
                            .background(Color.appPrimary, in: Capsule())
                    }
                    .buttonStyle(PressScaleStyle())
                }
            }
            .padding(.horizontal, 24).padding(.top, 20).padding(.bottom, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .clipShape(RoundedRectangle(cornerRadius: 32))
        .id(n.id)
    }

    /// Same row as the draft fields, without the chevron.
    private func noticeRow(_ label: String, _ value: String, icon: String? = nil) -> some View {
        DetailRow(label: label, value: value, icon: icon, showsChevron: false, height: 48)
            .padding(.horizontal, -24).padding(.trailing, 4)
    }

    // MARK: Sheets

    @ViewBuilder private func sheetContent(_ item: DraftSheet) -> some View {
        if let d = store.drafts.first(where: { $0.id == item.draftId }) {
            DraftFieldSheet(draft: d, kind: item.kind, accounts: store.accounts, categories: store.categories,
                            edit: { change in edit(d.id, change) }, close: { sheet = nil })
        }
    }

    private var saveAllSheet: some View {
        let rest = store.drafts.count - ready.count
        return SmartSheet(tone: .consent, icon: "checkmark.circle", title: L("Simpan %lld transaksi yang lengkap?", ready.count),
                          message: rest > 0 ? L("%lld draf yang belum lengkap tetap di daftar supaya bisa kamu cek nanti.", rest)
                              : L("Semua draf akan disimpan ke transaksimu.")) {
            SmartSheetFooter(primary: L("Simpan %lld transaksi", ready.count), secondary: L("Batal"),
                             onPrimary: { saveAllComplete() }) { showsSaveAll = false }
        }
    }

    // MARK: Editing

    private func edit(_ id: UUID, _ change: (inout Draft) -> Void) {
        guard var draft = store.drafts.first(where: { $0.id == id }) else { return }
        change(&draft)
        // everything is filled in by hand: the words that could not be read no longer hold it back
        if draft.missing.isEmpty { draft.clearUnreadable() }
        failures[id] = nil
        store.update(draft)
    }

    private func nameBinding(_ d: Draft) -> Binding<String> {
        Binding(get: { d.isUnreadable ? "" : d.title },
                set: { value in edit(d.id) { $0.clearUnreadable(); $0.title = value } })
    }

    // MARK: Actions

    private func save(_ d: Draft) {
        guard d.isComplete else { return }
        guard !saving.contains(d.id) else { return }
        if store.needsPeriodChoice(d) { periodChoice = d; return }
        focusedId = nil
        saving.insert(d.id)
        failures[d.id] = nil
        Task {
            do {
                let transactionId = try await store.save(d, userId: userId)
                saving.remove(d.id)
                saved += 1
                show(Toast(text: Self.savedText(d.kind), drafts: [d], transactionIds: transactionId.map { [$0] } ?? [], kind: .saved))
            } catch {
                saving.remove(d.id)
                failures[d.id] = Failure(error)
            }
        }
    }

    private func saveAllComplete() {
        let batch = Array(ready.reversed())
        showsSaveAll = false
        focusedId = nil
        // the stack stands still until everything is saved, then the saved cards drop together
        leaving = items
        Task {
            var done: [Draft] = []
            var ids: [String] = []
            saving.formUnion(batch.map(\.id))
            for d in batch {
                do {
                    if let id = try await store.save(d, userId: userId) { ids.append(id) }
                    done.append(d)
                    saved += 1
                } catch {
                    failures[d.id] = Failure(error)
                }
            }
            let last = await drop(Set(done.map(\.id)))
            saving.subtract(batch.map(\.id))
            if done.isEmpty { return }
            show(Toast(text: done.count > 1 ? L("%lld transaksi tersimpan", done.count) : Self.savedText(done[0].kind),
                       drafts: done, transactionIds: ids, kind: .saved), last: last)
        }
    }

    /// The saved cards in view fall 0.09 s apart, front one first, and the stack closes over them. When nothing is left the
    /// last of them is returned instead: it falls into the pocket.
    private func drop(_ done: Set<UUID>) async -> StackItem? {
        let pos = stackPosition
        var cards = leaving.enumerated().filter { done.contains($1.id) && ($0 >= pos && $0 <= pos + 2) }.map(\.element)
        if cards.isEmpty { cards = leaving.filter { done.contains($0.id) }.suffix(1) }
        let last = isDone ? cards.popLast() : nil
        if page.isOnScreen, !cards.isEmpty {
            for card in cards {
                withAnimation(.linear(duration: 0.43)) { _ = falling.insert(card.id) }
                try? await Task.sleep(for: .milliseconds(90))
            }
            try? await Task.sleep(for: .milliseconds(isDone ? 250 : 350))
        }
        withAnimation(Self.ease) { leaving = last.map { [$0] } ?? [] }
        falling = []
        return last
    }

    private func ignore(_ d: Draft) {
        focusedId = nil
        store.discard(d.id)
        ignored += 1
        show(Toast(text: L("Draf diabaikan"), drafts: [d], transactionIds: [], kind: .ignored))
    }

    private func deleteAll() {
        showsDeleteAll = false
        let all = store.drafts
        all.forEach { store.discard($0.id) }
        ignored += all.count
        show(Toast(text: L("%lld draf dihapus", all.count), drafts: all, transactionIds: [], kind: .ignored))
    }

    /// Urungkan: a saved transaction is removed again (balances go back) and its draft returns; an ignored draft just returns.
    /// Also tapped on Beranda after this page is gone, so it only leans on the stores.
    private func undo(_ t: Toast) {
        Task {
            do {
                for id in t.transactionIds { try await SupabaseRepository.shared.softDeleteTransaction(id: id) }
                if !t.transactionIds.isEmpty { NotificationCenter.default.post(name: .dataDidChange, object: nil) }
                t.drafts.forEach { store.restore($0) }
                if t.kind == .saved { saved -= t.drafts.count } else { ignored -= t.drafts.count }
            } catch {
                ToastCenter.shared.show(FreeLimits.friendly(error).localizedDescription, icon: .error, duration: 3.8)
            }
        }
    }

    /// The toast of the action that empties the queue waits until Beranda shows.
    private func show(_ t: Toast, last: StackItem? = nil) {
        let toast = { ToastCenter.shared.show(t.text, icon: t.kind == .saved ? .success : .trash, undo: .init(run: { undo(t) }), duration: 6) }
        guard isDone, page.isOnScreen else { return toast() }
        leavesSaved = t.kind == .saved
        // saved one by one, only the last card is still there; ignored together, the whole stack is
        leaving = last.map { [$0] } ?? (leavesSaved ? Array(t.drafts.suffix(1)) : t.drafts.sorted { $0.createdAt > $1.createdAt }).map(StackItem.draft)
        withAnimation(.linear(duration: 0.43)) { exitProgress = 1 }
        finish(toast: toast)
    }

    private func finish(toast: (() -> Void)?) {
        DraftsDone.shared.start(saved: saved, ignored: ignored, toast: toast, close: { dismiss() })
    }

    // MARK: Words

    private static func savedText(_ kind: Draft.Kind) -> String {
        switch kind {
        case .expense: return L("Pengeluaran tersimpan")
        case .income: return L("Pemasukan tersimpan")
        case .transfer, .cardPayment: return L("Transfer tersimpan")
        }
    }

    /// "Masuk 09.41", "Masuk kemarin 09.41" or "Masuk 10 Okt 09.41": when the draft arrived.
    private static func arrival(_ date: Date) -> String {
        let time = DateFormatter.arrivalTime.string(from: date)
        if Calendar.current.isDateInToday(date) { return L("Masuk %@", time) }
        if Calendar.current.isDateInYesterday(date) { return L("Masuk kemarin %@", time) }
        return L("Masuk %@ %@", DateFormatter.shortDay.string(from: date), time)
    }

    private static func dateLabel(_ date: Date) -> String {
        let cal = Calendar.current
        let day = DateFormatter.shortDay.string(from: date)
        if cal.isDateInToday(date) { return L("Hari ini") + ", " + day }
        if cal.isDateInYesterday(date) { return L("Kemarin") + ", " + day }
        return day
    }
}

extension DateFormatter {
    /// Computed, not cached: the language can change while the app runs.
    static var shortDay: DateFormatter {
        let f = DateFormatter()
        f.dateFormat = "d MMM"
        f.locale = AppLanguage.locale
        return f
    }

    static var arrivalTime: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX") // always 24-hour, whatever the phone's clock setting
        f.dateFormat = "HH.mm"
        return f
    }
}

/// Turns the edge-swipe back gesture off while the screen is open, so a swipe on the card stack never pops the page.
/// The back button still works.
private struct NoSwipeBack: UIViewControllerRepresentable {
    final class Host: UIViewController {
        /// Both back gestures: the one from the left edge and, on newer iOS, the one that works from anywhere on the page.
        private func setBackSwipe(_ enabled: Bool) {
            navigationController?.interactivePopGestureRecognizer?.isEnabled = enabled
            if #available(iOS 26.0, *) {
                navigationController?.interactiveContentPopGestureRecognizer?.isEnabled = enabled
            }
        }
        override func viewWillAppear(_ animated: Bool) { super.viewWillAppear(animated); setBackSwipe(false) }
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); setBackSwipe(false) }
        // SwiftUI may turn the gesture back on while it lays the page out
        override func viewDidLayoutSubviews() { super.viewDidLayoutSubviews(); setBackSwipe(false) }
        override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); setBackSwipe(true) }
    }
    func makeUIViewController(context: Context) -> Host { Host() }
    func updateUIViewController(_ uiViewController: Host, context: Context) {}
}

/// Read by a save that finishes after the page has closed, when view state no longer answers.
@MainActor
private final class PageState {
    var isOnScreen = false
}

/// The last card leaving: saved, it lifts a little, shrinks and falls to the middle; ignored, it goes out to the left.
private struct LastCardExit: ViewModifier, Animatable {
    var progress: CGFloat
    let isSaved: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let lift = min(progress / 0.35, 1), fall = max(0, (progress - 0.35) / 0.65)
        let still = reduceMotion || progress == 0
        content
            .scaleEffect(still || !isSaved ? 1 : 1 - 0.38 * lift - 0.42 * fall)
            .rotationEffect(.degrees(still || isSaved ? 0 : -7 * progress * progress))
            .offset(x: still || isSaved ? 0 : -430 * progress * progress, y: still || !isSaved ? 0 : -34 * lift + 58 * fall)
            .opacity(reduceMotion || !isSaved ? 1 - progress : 1 - fall)
    }
}
