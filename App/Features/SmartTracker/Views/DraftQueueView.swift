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

    var kindTitle: String { kind.title }

    var kindIcon: String {
        switch kind {
        case .expense: return "arrow.up.right"
        case .income: return "arrow.down.left"
        case .transfer: return "arrow.left.arrow.right"
        case .cardPayment: return "creditcard"
        }
    }
}

/// "Draf": every draft is a card to check (`DraftCard`), with Abaikan and Simpan for the front one under the stack. Both can
/// be undone from the toast. "Simpan semua" only takes the complete ones.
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
    /// The sheet that is open, until it has slid away: whether the next missing field opens by itself.
    @State private var filling: Filling?
    @State private var showsSaveAll = false
    @State private var showsDeleteAll = false
    @State private var page = PageState()
    /// For the pockets and the sentence on the cards. Budgets are nil until they are loaded.
    @State private var budgets: [Budget]?
    @State private var history: [Transaction] = []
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

    private struct Filling {
        let draftId: UUID
        let kind: DraftFieldSheet.Kind
        /// How much was missing when it opened.
        let missing: Int
        /// Closed by a pick or by Terapkan, not swiped away.
        var isApplied = false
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
    /// Kept between launches, so AI is not asked about the same text again. ponytail: ids of drafts long gone stay, a few bytes each.
    @State private var rescanEmpty = Set((UserDefaults.standard.stringArray(forKey: "draftsNotTransaction") ?? []).compactMap(UUID.init))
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

    /// The draft as it is shown, checked and saved: with the main wallet when it has none. The stored one keeps none.
    private func filled(_ d: Draft) -> Draft { d.resolved(with: store.accounts) }

    private var ready: [Draft] {
        queue.filter { d in
            let full = filled(d)
            return full.isComplete && !store.needsPeriodChoice(full)
        }
    }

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
    @State private var sourceSheet: Draft?
    @State private var noticeItem: Draft?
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
                        .accessibilityHidden(!front)
                        .modifier(DraftCardSurface(depth: behind ? eff : Double(sink)))
                        .blur(radius: behind ? 2.5 * eff : 2.5 * sink)
                        .scaleEffect(behind ? 1 - 0.06 * eff : 1 - 0.06 * sink, anchor: .top)
                        .opacity(out ? 0 : prev ? 1 : behind ? (eff > 2 ? 0 : 1 - 0.04 * eff) : front ? 1 - 0.04 * sink : 0)
                        .offset(x: prev ? drag - Self.cardWidth : front ? (drag > 0 ? 0 : drag) : out ? exitDir * 520 : behind ? drag * 0.08 * Double(rel) : -520,
                                y: peek * (behind ? (eff > 2 ? -32 : -18 * eff) : -18 * sink))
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
        .padding(.top, stackTop)
        .contentShape(Rectangle())
        .simultaneousGesture(swipe)
    }

    /// How much of the cards behind shows above the front one, against the full stack.
    private var peek: CGFloat { isTyping ? 0.25 : Self.isSmall ? 0.5 : 1 }
    private var stackTop: CGFloat {
        let n = items.count
        if isTyping { return n > 1 ? 14 : 6 }
        return (n > 2 ? 46 : n > 1 ? 28 : 12) * (Self.isSmall ? 0.5 : 1)
    }

    private var isTyping: Bool { focusedId != nil }
    /// 375 x 667: everything is a little lower so the form still fits without scrolling.
    static let isSmall = UIScreen.main.bounds.height < 700
    private static var cardWidth: CGFloat { UIScreen.main.bounds.width }
    private static let baseCardHeight: CGFloat = 438

    /// Room measured for the list (below the title bar); 0 until the first layout.
    @State private var listHeight: CGFloat = 0
    /// Room left above the keyboard while the title is typed, so the card can shrink to it.
    @State private var roomAboveKeyboard: CGFloat = 0
    /// One height for every card, whatever is in it: 438, or what the buttons below leave. While the title is
    /// typed the card ends 10 above the keyboard.
    private var cardHeight: CGFloat {
        let notes: CGFloat = store.expiringSoon > 0 ? 36 : 0
        if isTyping, roomAboveKeyboard > 0 { return min(Self.baseCardHeight, max(240, roomAboveKeyboard - notes - stackTop - 10)) }
        guard listHeight > 0 else { return Self.baseCardHeight }
        let below: CGFloat = Self.isSmall ? 84 : 101
        return min(Self.baseCardHeight, max(320, listHeight - notes - stackTop - markHeight - below - (store.drafts.count > 1 ? saveAllHeight : 0)))
    }
    private var markHeight: CGFloat { Self.isSmall ? 38 : 44 }
    private var saveAllHeight: CGFloat { Self.isSmall ? 44 : 54 }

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
        .navigationTitle(L("Draf"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(L("Draf")).font(.app(17, weight: .semibold)).foregroundStyle(Color.appText)
                    if items.count > 1 {
                        Text(L("%lld dari %lld", stackPosition + 1, items.count)).font(.app(12)).foregroundStyle(Color.appTextSecondary).monospacedDigit()
                    }
                }
            }
            if store.drafts.count > 1, leaving.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { focusedId = nil; showsDeleteAll = true } label: {
                        Text(L("Abaikan semua")).font(.app(15, weight: .medium)).foregroundStyle(Color.appTextSecondary)
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .withoutGlass()
            }
        }
        .hidesSmartButton()
        .background(NoSwipeBack())
        .onChange(of: sheet?.id) { focusedId = nil }
        .onChange(of: rescanEmpty) { _, ids in UserDefaults.standard.set(ids.map(\.uuidString), forKey: "draftsNotTransaction") }
        .plusOffer($plusReason)
        .sheet(item: $sheet, onDismiss: fillNext) { item in sheetContent(item) }
        .sheet(item: $noticeItem) { noticeSheet($0) }
        .sheet(item: $sourceSheet) { sourceSheetContent($0) }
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
                open(id, .amount)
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
                if !isTyping {
                    VStack(spacing: 0) {
                        // one draft has no marks; the buttons keep their distance
                        if items.count > 1 { pageDots } else { Color.clear.frame(height: markHeight) }
                        actions.padding(.top, 4)
                        if store.drafts.count > 1 { saveAllButton.padding(.top, saveAllHeight - 44) }
                    }
                    .frame(maxWidth: .infinity)
                    // the last card leaves alone
                    .opacity(isDone || exitProgress > 0 ? 0 : 1)
                    .animation(.easeOut(duration: 0.15), value: isDone)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .contentShape(Rectangle())
        // a tap beside the card ends typing
        .gesture(TapGesture().onEnded { focusedId = nil }, including: isTyping ? .all : .subviews)
        // nothing can be changed while the cards are being saved and dropping
        .allowsHitTesting(leaving.isEmpty)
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
                        .frame(width: step, height: markHeight)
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
        .frame(height: markHeight)
        .clipped()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("%lld dari %lld", pos + 1, n))
    }

    @ViewBuilder private func mark(_ item: StackItem, width: CGFloat) -> some View {
        let line = 5 * width / 64
        let color: Color? = switch item {
        case .notice: .appTextTertiary
        case .draft(let d): rescanEmpty.contains(d.id) ? .appTextTertiary : filled(d).isComplete ? .appPrimary : nil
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

    /// Asks first. Its place stays when nothing is complete yet, so nothing above it moves.
    private var saveAllButton: some View {
        Button { showsSaveAll = true } label: {
            Text(L("Simpan semua (%lld)", ready.count))
                .font(.app(16, weight: .semibold)).monospacedDigit().foregroundStyle(Color.appPrimaryText)
                .padding(.horizontal, 20).frame(height: 44).contentShape(Rectangle())
        }
        .buttonStyle(PressScaleStyle())
        .opacity(ready.isEmpty ? 0 : 1)
        .disabled(ready.isEmpty)
        .accessibilityHidden(ready.isEmpty)
        .animation(.easeOut(duration: 0.3), value: ready.isEmpty)
    }

    /// Abaikan and Simpan, or the two answers of a card that is not a form, for the card in front.
    @ViewBuilder private var actions: some View {
        if items.indices.contains(stackPosition) {
            switch items[stackPosition] {
            case .notice(let n):
                DraftActions(id: n.id, left: action(L("Batalkan")) { withAnimation(.settle(0.3)) { store.cancelNotice(n) } },
                             right: action(L("Mengerti")) { withAnimation(.settle(0.3)) { store.dismissNotice(n) } }, isSmall: Self.isSmall)
            case .draft(let d) where rescanEmpty.contains(d.id):
                DraftActions(id: d.id, left: action(L("Abaikan")) { ignore(d) },
                             right: action(L("Tetap catat")) { withAnimation(.settle(0.3)) { _ = rescanEmpty.remove(d.id) } }, isSmall: Self.isSmall)
            case .draft(let d):
                let isReading = rescanning.contains(d.id), isReady = filled(d).isComplete && !isReading, isSaving = saving.contains(d.id)
                DraftActions(id: d.id, left: action(L("Abaikan")) { ignore(d) },
                             right: action(isSaving ? L("Menyimpan…") : isReady && failures[d.id] != nil ? L("Coba lagi") : L("Simpan")) {
                                 if isReady { save(d) } else if !isReading { openMissing(d) }
                             },
                             isReady: isReady, isBusy: isSaving, isSmall: Self.isSmall, isCovered: filling != nil)
            }
        }
    }

    /// Nothing happens while the cards move: the one in front may be about to change.
    private func action(_ title: String, _ run: @escaping () -> Void) -> DraftCardAction {
        .init(title: title) { if !swiping, !busy { run() } }
    }

    // MARK: Card

    private func load() async {
        async let reference: Void = store.refreshReferenceData(userId: userId)
        async let fetchedBudgets = SupabaseRepository.shared.fetchBudgets(userId: userId)
        async let fetchedHistory = TransactionStore.shared.fetchAll(userId: userId)
        if let all = try? await fetchedHistory { history = all }
        budgets = (try? await fetchedBudgets) ?? budgets
        await reference
        cardVersion += 1
    }

    private func reread(_ d: Draft) -> DraftSource.Reread {
        if rescanning.contains(d.id) { return .reading }
        if d.reader == .ai { return .read }
        guard canRescan(d) else { return .none }
        return aiOut ? .outOfQuota : rescanFailed.contains(d.id) ? .failed : .ready
    }

    private func issues(_ d: Draft) -> [DraftIssue] {
        d.issues(failure: failures[d.id].map { $0.isOffline ? L("Kamu sedang offline. Draf tetap aman di sini, coba lagi saat tersambung.") : $0.message })
    }

    private func card(_ d: Draft) -> some View {
        if rescanEmpty.contains(d.id) { return AnyView(notTransactionBody(d).id(d.id)) }
        let full = filled(d)
        let model = DraftCard.Model(draft: full, isDefaultWallet: full.accountId != d.accountId, accounts: store.accounts, categories: store.categories,
                                    issues: issues(d), reread: reread(d), isTyping: isTyping, isSmall: Self.isSmall, version: cardVersion)
        // a swipe that starts on a button is not a tap on it
        return AnyView(DraftCard(model: model, budgets: budgets, history: history, title: nameBinding(d), titleFocused: $focusedId,
                         onOpen: { kind in if !swiping { open(d.id, kind) } },
                         onIssues: { if !swiping { noticeItem = d } },
                         onSource: { if !swiping { sourceSheet = d } },
                         onRead: { if !swiping { if aiOut { plusReason = .aiHelp } else { rescan(d) } } })
            .equatable()
            .id(d.id))
    }

    /// AI read the words and found no money in or out: the form gives way to the words themselves and two answers.
    private func notTransactionBody(_ d: Draft) -> some View {
        DraftCardShell(isSmall: Self.isSmall,
                       source: DraftSource(draft: d, showsWords: false, onOpen: { if !swiping { sourceSheet = d } })) {
            VStack(alignment: .leading, spacing: 0) {
                plainTitle(L("Bukan transaksi"))
                Text("“" + d.words + "”")
                    .font(.app(Self.isSmall ? 22 : 25, weight: .light)).tracking(-0.4).lineSpacing(3).lineLimit(6)
                    .foregroundStyle(Color.appText)
                    .padding(.top, Self.isSmall ? 14 : 26)
                Text(L("AI tidak menemukan uang masuk atau keluar di teks ini."))
                    .font(.app(15)).lineSpacing(2).foregroundStyle(Color.appTextSecondary)
                    .padding(.top, 18)
            }
        }
    }

    private func plainTitle(_ title: String) -> some View {
        Text(title).font(.app(16, weight: .semibold)).foregroundStyle(Color.appText)
            .frame(height: Self.isSmall ? 42 : 44)
            .accessibilityAddTraits(.isHeader)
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

    /// The source of a draft: its picture, its words, or both. Title, source and time stay put while the rest scrolls.
    @ViewBuilder private func sourceSheetContent(_ d: Draft) -> some View {
        let words = d.words
        let image = d.imageId.flatMap { DraftImageStore.image($0) }
        let content = LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
            Section {
                VStack(alignment: .leading, spacing: 16) {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.appDivider, lineWidth: 1))
                    }
                    if !words.isEmpty {
                        Text(words).font(.system(size: 14, design: .monospaced)).lineSpacing(4).foregroundStyle(Color.appText).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 24)
            } header: {
                VStack(alignment: .leading, spacing: 6) {
                    Text(image != nil ? L("Gambar asli") : L("Teks asli")).font(.app(22, weight: .bold)).tracking(-0.3).foregroundStyle(Color.appText)
                    Text(sourceLine(d)).font(.app(14)).foregroundStyle(Color.appTextSecondary)
                    if let why = d.fallbackReason { Text(L("Dibaca tanpa AI · %@", why)).font(.app(13)).foregroundStyle(Color.appTextSecondary) }
                }
                .padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.appBackground)
            }
        }
        let close = PrimaryButton(title: L("Tutup")) { sourceSheet = nil }
        if image != nil { content.filterSheet(fullHeight: true) { close } } else { content.filterSheet { close } }
    }

    /// "Notifikasi BCA · Masuk 09.41 · AI".
    private func sourceLine(_ d: Draft) -> String {
        let reader = d.reader.map { $0 == .ai ? " · AI" : " · " + L("Aturan") } ?? ""
        return d.sourceLabel + " · " + Self.arrival(d.createdAt) + reader
    }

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

    /// A notification that is already a recurring bill or an installment. Information only: Mengerti dismisses it for good,
    /// Batalkan hands the notification back as a draft (K5).
    private func noticeCard(_ n: SkippedNotice) -> some View {
        let d = n.draft, amount = Int(d.amount ?? 0)
        let (kind, name): (String, String) = switch n.match {
        case .installment(let t): (L("cicilan"), t)
        case .bill(let b): (L("tagihan berulang"), b)
        }
        return DraftCardShell(isSmall: Self.isSmall,
                              source: DraftSource(draft: d, onOpen: { if !swiping { sourceSheet = d } })) {
            VStack(alignment: .leading, spacing: 0) {
                plainTitle(L("Sudah tercatat"))
                FormAmount(amount: amount, isTyping: false, fixedSize: DraftCard.amountSize(amount, most: Self.isSmall ? 48 : 58))
                    .frame(height: Self.isSmall ? 56 : 70)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L("Nominal Rp%@", amount.formatted()))
                Text.filling(L("Sudah ada di %1$@ %2$@, jadi tidak dicatat dua kali."), (kind, false), (name, true))
                    .font(.app(15)).lineSpacing(2).foregroundStyle(Color.appTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 42, alignment: .topLeading)
                    .padding(.top, 4)
                HStack(spacing: 16) {
                    Image(systemName: "calendar").font(.system(size: 19)).foregroundStyle(Color.appTextSecondary).frame(width: 24)
                    Text(TransactionDates.dayName(d.date, weekday: false)).font(.app(17, weight: .medium)).foregroundStyle(Color.appText)
                }
                .frame(height: 46)
                .padding(.top, 14)
            }
        }
        .id(n.id)
    }

    // MARK: Sheets

    @ViewBuilder private func sheetContent(_ item: DraftSheet) -> some View {
        if let d = store.drafts.first(where: { $0.id == item.draftId }) {
            DraftFieldSheet(draft: filled(d), kind: item.kind, accounts: store.accounts, categories: store.categories,
                            edit: { change in edit(d.id, change) }, close: { filling?.isApplied = true; sheet = nil })
        }
    }

    private func open(_ id: UUID, _ kind: DraftFieldSheet.Kind) {
        guard let d = store.drafts.first(where: { $0.id == id }) else { return }
        filling = Filling(draftId: id, kind: kind, missing: filled(d).steps.count)
        sheet = DraftSheet(draftId: id, kind: kind)
    }

    /// Simpan on a draft that isn't complete.
    private func openMissing(_ d: Draft) {
        if let step = filled(d).steps.first { open(d.id, step.field) } else { edit(d.id) { $0.clearUnreadable() } }
    }

    /// A sheet that filled in something missing is followed by the one for what is missing next.
    private func fillNext() {
        let closed = filling
        filling = nil
        guard let last = closed, last.isApplied, last.kind != .type, last.draftId == frontId,
              let d = store.drafts.first(where: { $0.id == last.draftId }), filled(d).steps.count < last.missing else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(320))
            guard page.isOnScreen, frontId == d.id, sheet == nil, noticeItem == nil, sourceSheet == nil, !showsSaveAll, !showsDeleteAll,
                  focusedId == nil, !swiping, !busy, let now = store.drafts.first(where: { $0.id == d.id }),
                  let step = filled(now).steps.first else { return }
            open(d.id, step.field)
        }
    }

    private var frontId: UUID? { items.indices.contains(stackPosition) ? items[stackPosition].id : nil }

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
        if filled(draft).missing.isEmpty { draft.clearUnreadable() }
        failures[id] = nil
        store.update(draft)
    }

    private func nameBinding(_ d: Draft) -> Binding<String> {
        Binding(get: { d.isUnreadable ? "" : d.title },
                set: { value in edit(d.id) { $0.clearUnreadable(); $0.title = value } })
    }

    // MARK: Actions

    private func save(_ d: Draft) {
        let full = filled(d)
        guard full.isComplete else { return }
        guard !saving.contains(d.id) else { return }
        if store.needsPeriodChoice(full) { periodChoice = d; return }
        focusedId = nil
        saving.insert(d.id)
        failures[d.id] = nil
        Task {
            do {
                let transactionId = try await store.save(full, userId: userId)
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
                    if let id = try await store.save(filled(d), userId: userId) { ids.append(id) }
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
