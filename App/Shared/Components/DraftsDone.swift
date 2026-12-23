import SwiftUI

/// The end of the draft queue: the pocket takes the cards, smiles, then drops out of the screen and Beranda is there.
/// It lives on the root (`.draftsDoneHost()`), because the pocket has to be seen over Beranda and its tab bar after the
/// draft page has closed. The same layer answers a draft notification whose drafts are already gone ("Sudah beres").
@MainActor
final class DraftsDone: ObservableObject {
    static let shared = DraftsDone()

    /// `waiting`: touches are caught but nothing shows yet, the last card is still leaving.
    enum Stage: Int, Comparable {
        case waiting, covering, dropping, awake, leaving
        static func < (a: Stage, b: Stage) -> Bool { a.rawValue < b.rawValue }
    }

    struct Run: Identifiable {
        let id = UUID()
        let saved: Int
        let ignored: Int
        /// Shown once Beranda is visible, so its seconds start there.
        let toast: (() -> Void)?
        /// Closes the draft page, while the background still hides it.
        let close: () -> Void
        /// Brings the queue back for a draft that arrived; nil when the page is still there.
        let reopen: (() -> Void)?

        var isNothing: Bool { saved + ignored == 0 }
        var cards: Int { min(saved, 3) }
        var level: FinancialHealth.Level { saved > 0 ? .healthy : .fair }
        var title: String { isNothing ? L("Sudah beres") : L("Semua sudah dicek") }
        /// The bold part and the rest of the one sentence.
        var words: (strong: String, rest: String) {
            if isNothing { return ("", L("Tidak ada draf yang perlu dicek.")) }
            if saved == 0 { return ("", L("Semua diabaikan, tidak ada yang dicatat.")) }
            if ignored == 0 { return (L("%lld transaksi tersimpan", saved) + ".", "") }
            return (L("%lld tersimpan", saved), ", " + L("%lld diabaikan", ignored) + ".")
        }
    }

    @Published private(set) var run: Run?
    @Published private(set) var stage = Stage.waiting
    /// The background has begun to clear and Beranda is coming up.
    @Published private(set) var isClearing = false
    private var timeline: Task<Void, Never>?
    private var newDrafts: Task<Void, Never>?
    private var heldToast: (() -> Void)?

    func start(saved: Int, ignored: Int, toast: (() -> Void)?, close: @escaping () -> Void, reopen: (() -> Void)? = nil) {
        guard run == nil else { toast?(); return }
        // an earlier Urungkan would undo something other than the last action
        ToastCenter.shared.dismiss()
        let new = Run(saved: saved, ignored: ignored, toast: toast, close: close, reopen: reopen)
        run = new
        stage = .waiting
        isClearing = false
        newDrafts = Task { [weak self] in
            for await drafts in DraftStore.shared.$drafts.values where !drafts.isEmpty {
                guard !Task.isCancelled else { return }
                self?.bringQueueBack()
                return
            }
        }
        timeline = Task { new.isNothing ? await playNothing() : await play(new) }
    }

    /// A tap anywhere once the face is awake.
    func skip() {
        guard stage == .awake, let run else { return }
        timeline?.cancel()
        timeline = Task { await leave(run) }
    }

    /// Sakuu was left halfway: straight to Beranda, the toast waits for the return.
    func leftApp() {
        guard let run else { return }
        if stage < .leaving { close(run) }
        heldToast = run.toast
        end()
    }

    func cameBack() {
        heldToast?()
        heldToast = nil
    }

    // MARK: - The timeline, counted from the moment the queue was empty

    private func play(_ run: Run) async {
        let start = ContinuousClock.now
        let still = UIAccessibility.isReduceMotionEnabled
        guard await reach(.milliseconds(250), from: start) else { return }
        stage = .covering
        if !still {
            guard await reach(.milliseconds(430), from: start) else { return }
            stage = .dropping
            if run.cards > 0 {
                guard await reach(.milliseconds(750 + 90 * run.cards), from: start) else { return }
                Haptics.snap()
            }
            guard await reach(.milliseconds(1100), from: start) else { return }
        }
        stage = .awake
        guard await reach(.milliseconds(still ? 1750 : 2300), from: start) else { return }
        await leave(run)
    }

    private func playNothing() async {
        // opened from a notification: nothing plays behind the lock or before the app is in front
        while AppLock.shared.isCovering || UIApplication.shared.applicationState != .active {
            guard (try? await Task.sleep(for: .milliseconds(100))) != nil else { return }
        }
        let start = ContinuousClock.now
        // one frame with nothing drawn, so the background fades in instead of cutting
        guard await reach(.milliseconds(30), from: start) else { return }
        stage = .dropping
        guard await reach(.milliseconds(200), from: start) else { return }
        stage = .awake
        guard await reach(.milliseconds(UIAccessibility.isReduceMotionEnabled ? 1700 : 2300), from: start), let run else { return }
        await leave(run)
    }

    private func leave(_ run: Run) async {
        let start = ContinuousClock.now
        newDrafts?.cancel()
        stage = .leaving
        close(run)
        guard await reach(.milliseconds(300), from: start) else { return }
        isClearing = true
        guard await reach(.milliseconds(800), from: start) else { return }
        self.run = nil
        _ = await reach(.milliseconds(900), from: start)
        run.toast?()
    }

    /// False when the timeline was cancelled meanwhile.
    private func reach(_ time: Duration, from start: ContinuousClock.Instant) async -> Bool {
        (try? await Task.sleep(until: start + time, clock: .continuous)) != nil && !Task.isCancelled
    }

    private func close(_ run: Run) {
        var still = SwiftUI.Transaction()
        still.disablesAnimations = true
        withTransaction(still) { run.close() }
    }

    /// A draft arrived before the pocket went down: the queue shows again, and the last action can still be undone.
    private func bringQueueBack() {
        guard let run, stage < .leaving else { return }
        end()
        run.reopen?()
        run.toast?()
    }

    private func end() {
        timeline?.cancel()
        newDrafts?.cancel()
        withAnimation(.easeOut(duration: 0.2)) { run = nil }
    }
}

/// The layer itself: background, pocket with its cards, and the words.
struct DraftsDoneView: View {
    let run: DraftsDone.Run
    let stage: DraftsDone.Stage
    var isClearing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isLeaving: Bool { stage == .leaving }
    private var isAwake: Bool { stage >= .awake }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.appBackground.ignoresSafeArea()
                    .opacity(stage == .waiting || isClearing ? 0 : 1)
                    .animation(.easeOut(duration: isClearing ? 0.34 : 0.18), value: stage == .waiting || isClearing)
                VStack(spacing: 0) {
                    pocket(fall: geo.size.height * 0.75)
                    words
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 92)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
        .accessibilityAddTraits(.isModal)
        .onChange(of: isAwake) { _, isAwake in
            if isAwake { AccessibilityNotification.Announcement(spoken).post() }
        }
    }

    private var spoken: String { run.title + ". " + run.words.strong + run.words.rest }

    private var words: some View {
        VStack(spacing: 6) {
            Text(run.title).scaledFont(24, weight: .semibold).tracking(-0.4).foregroundStyle(Color.appText)
                .modifier(Rise(isIn: isAwake, delay: 0))
            (Text(run.words.strong).fontWeight(.semibold).foregroundStyle(Color.appText) + Text(run.words.rest))
                .scaledFont(16).foregroundStyle(Color.appTextSecondary)
                .modifier(Rise(isIn: isAwake, delay: 0.1))
        }
        .multilineTextAlignment(.center)
        .padding(.top, 26)
        .opacity(isLeaving ? 0 : 1)
        .animation(.easeOut(duration: 0.16), value: isLeaving)
    }

    // MARK: - Pocket

    private static let cards: [(color: Color, width: CGFloat, tilt: Double)] = [
        (Color(hex: "D9A93A"), 88, -14), (Color(hex: "472B91"), 95, 10), (Color(hex: "1A1F71"), 102, -6),
    ]

    private func pocket(fall: CGFloat) -> some View {
        ZStack(alignment: .top) {
            ForEach(3 - run.cards..<3, id: \.self) { place in
                let card = Self.cards[place], isIn = stage >= .dropping || reduceMotion
                RoundedRectangle(cornerRadius: 10).fill(card.color)
                    .overlay(RoundedRectangle(cornerRadius: 10).inset(by: -0.75).stroke(Color.appBackground, lineWidth: 1.5))
                    .frame(width: card.width, height: 90)
                    .rotationEffect(.degrees(isIn ? 0 : card.tilt))
                    .offset(y: isIn ? 0 : -120)
                    .opacity(isIn ? 1 : 0)
                    .animation(.timingCurve(0.3, 0.9, 0.3, 1, duration: 0.55).delay(0.07 + 0.09 * Double(place - 3 + run.cards)), value: isIn)
                    .padding(.top, 10 + 11 * CGFloat(place))
            }
            PocketDrawing(level: run.level, stage: isAwake ? 3 : 1, size: 130, color: .appPrimary, stitch: .appStitch)
                .keyframeAnimator(initialValue: CGSize(width: 1, height: 1), trigger: run.cards > 0 && stage >= .dropping && !reduceMotion) { view, scale in
                    view.scaleEffect(scale, anchor: .bottom)
                } keyframes: { _ in
                    KeyframeTrack(\.width) {
                        LinearKeyframe(1, duration: 0.34)
                        CubicKeyframe(1.07, duration: 0.17)
                        CubicKeyframe(1, duration: 0.3)
                    }
                    KeyframeTrack(\.height) {
                        LinearKeyframe(1, duration: 0.34)
                        CubicKeyframe(0.92, duration: 0.17)
                        CubicKeyframe(1, duration: 0.3)
                    }
                }
                .padding(.top, 42)
        }
        .frame(width: 150, height: 172, alignment: .top)
        .opacity(stage == .waiting || (reduceMotion && isClearing) ? 0 : 1)
        .animation(.easeOut(duration: 0.18), value: stage == .waiting)
        .animation(.easeOut(duration: 0.34), value: isClearing)
        .keyframeAnimator(initialValue: Drop(), trigger: isLeaving && !reduceMotion) { view, drop in
            view.scaleEffect(x: drop.x, y: drop.y).offset(y: drop.offset)
        } keyframes: { _ in
            // bends, jumps, then falls faster and faster
            KeyframeTrack(\.offset) {
                LinearKeyframe(7, duration: 0.11, timingCurve: Self.bend)
                LinearKeyframe(-34, duration: 0.17, timingCurve: Self.jump)
                LinearKeyframe(fall, duration: 0.5, timingCurve: Self.fall)
            }
            KeyframeTrack(\.x) {
                LinearKeyframe(1.05, duration: 0.11, timingCurve: Self.bend)
                LinearKeyframe(0.97, duration: 0.17, timingCurve: Self.jump)
                LinearKeyframe(0.94, duration: 0.5, timingCurve: Self.fall)
            }
            KeyframeTrack(\.y) {
                LinearKeyframe(0.93, duration: 0.11, timingCurve: Self.bend)
                LinearKeyframe(1.04, duration: 0.17, timingCurve: Self.jump)
                LinearKeyframe(1.08, duration: 0.5, timingCurve: Self.fall)
            }
        }
    }

    private struct Drop { var offset: CGFloat = 0; var x: CGFloat = 1; var y: CGFloat = 1 }
    private static let bend = UnitCurve.bezier(startControlPoint: .init(x: 0.3, y: 0), endControlPoint: .init(x: 0.5, y: 1))
    private static let jump = UnitCurve.bezier(startControlPoint: .init(x: 0.2, y: 0.7), endControlPoint: .init(x: 0.4, y: 1))
    private static let fall = UnitCurve.bezier(startControlPoint: .init(x: 0.55, y: 0), endControlPoint: .init(x: 0.95, y: 0.55))
}

/// Words that come up into place.
private struct Rise: ViewModifier {
    let isIn: Bool
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(y: isIn || reduceMotion ? 0 : 12)
            .opacity(isIn ? 1 : 0)
            .animation(.timingCurve(0.2, 0.9, 0.25, 1, duration: 0.45).delay(delay), value: isIn)
    }
}

private struct DraftsDoneHost: ViewModifier {
    @ObservedObject private var center = DraftsDone.shared
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Beranda waits 22 pt lower while the background still hides it.
    private var sinks: Bool { center.stage == .leaving && !center.isClearing && center.run != nil && !reduceMotion }

    func body(content: Content) -> some View {
        content
            .offset(y: sinks ? 22 : 0)
            .animation(sinks ? nil : .timingCurve(0.2, 0.9, 0.25, 1, duration: 0.5), value: sinks)
            // the strip Beranda leaves while it sits lower would show the black window
            .background { if center.run != nil { Color.appBackground.ignoresSafeArea() } }
            .accessibilityHidden(center.run != nil)
            .overlay {
                if let run = center.run {
                    DraftsDoneView(run: run, stage: center.stage, isClearing: center.isClearing)
                        .onTapGesture { center.skip() }
                        .allowsHitTesting(!center.isClearing)
                        .id(run.id)
                        .transition(.opacity)
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .background { center.leftApp() }
                if phase == .active { center.cameBack() }
            }
    }
}

extension View {
    /// Draws the end of the draft queue. Put it once on the root view, under the toast.
    func draftsDoneHost() -> some View { modifier(DraftsDoneHost()) }
}
