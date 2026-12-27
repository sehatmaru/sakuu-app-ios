import SwiftUI

/// Where everything stands on a screen with the celebrating pocket, measured from the very top of the screen. The saving
/// screen of setup and the welcome screen after it are two views: both read their places here, so the pocket never jumps.
struct PocketStage {
    let size: CGSize

    /// iPhone SE: a smaller pocket and tighter lines.
    var isShort: Bool { size.height < 700 }
    var scale: CGFloat { isShort ? 0.68 : 1 }
    private var unit: CGFloat { size.height / (isShort ? 667 : 852) }
    /// Top of the pocket while setup is saved, and in the celebration.
    var waitingTop: CGFloat { (isShort ? 230 : 250) * unit }
    var shownTop: CGFloat { (isShort ? 72 : 104) * unit }
    var savingText: CGFloat { (isShort ? 452 : 556) * unit }
    var text: CGFloat { (isShort ? 272 : 412) * unit }
    var bottom: CGFloat { isShort ? 14 : 30 }
    /// The middle of the cards, where everything flies out from.
    var burst: CGPoint { CGPoint(x: size.width / 2, y: shownTop + 100 * scale) }

    static let pocket = CGSize(width: 220, height: 260)
    /// The pocket's edge in that box: what goes in disappears below it.
    static let edge: CGFloat = 128
}

/// The logo at the size of the celebration, dipping a little each time `bumps` goes up.
struct StagePocket: View {
    let stage: PocketStage
    var isOpen = false
    var color = Color.white
    var front = Color.appCardNavy
    var bumps = 0

    var body: some View {
        PocketLogo(isOpen: isOpen, stagger: 0.1, duration: 0.7, motion: { .timingCurve(0.3, 1.5, 0.5, 1, duration: $0) },
                   frontFirst: true, pocket: color, front: front)
            .frame(width: PocketStage.pocket.width * stage.scale, height: PocketStage.pocket.height * stage.scale)
            .keyframeAnimator(initialValue: Bump(), trigger: bumps) { view, bump in
                view.scaleEffect(x: bump.x, y: bump.y).offset(y: bump.drop)
            } keyframes: { _ in
                KeyframeTrack(\.drop) { CubicKeyframe(12, duration: 0.1); CubicKeyframe(-5, duration: 0.1); CubicKeyframe(0, duration: 0.09) }
                KeyframeTrack(\.x) { CubicKeyframe(1.03, duration: 0.1); CubicKeyframe(1, duration: 0.12) }
                KeyframeTrack(\.y) { CubicKeyframe(0.95, duration: 0.1); CubicKeyframe(1, duration: 0.12) }
            }
            .accessibilityHidden(true)
    }

    private struct Bump { var drop: CGFloat = 0; var x: CGFloat = 1; var y: CGFloat = 1 }
}

/// Its colours, the same in light and dark.
enum CelebrationLook {
    case free, pro

    var background: Color { self == .free ? .appBrand : .appNight }
    /// The amount and the main button.
    var accent: Color { self == .free ? .white : .appCardYellow }
    /// On the main button.
    var ink: Color { self == .free ? .appBrandInk : .appNight }
    var quiet: Color { self == .free ? .white : .appNightQuiet }
}

/// The pocket's big moment: a circle of colour opens, the pocket rises, its cards fan out and confetti flies, then the words
/// and the buttons come in. Setup and the page after a purchase are both this one. Nothing in it waits for the animation:
/// a button works as soon as it shows. With Reduce Motion the finished screen fades in.
struct PocketCelebration<Words: View, Buttons: View>: View {
    let look: CelebrationLook
    /// Less of a party: Pro came back instead of being bought.
    var isCalm = false
    /// Two bank notifications drop into the pocket: what automatic recording does.
    var showsBankNotifications = false
    /// The paywall's infinity sign, in global coordinates: everything starts from it. Nil after setup, where the pocket does.
    var sign: CGRect?
    /// The animation is over. Turning the clock white redraws everything, so it waits until nothing moves.
    var onSettled: () -> Void = {}
    /// Gets whether the words are in, to rise with.
    @ViewBuilder let words: (Bool, PocketStage) -> Words
    @ViewBuilder let buttons: Buttons

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var isOn = false
    @State private var cardsOut = false
    @State private var showsButtons = false
    @State private var bumps = 0
    @State private var start: Date?

    private var isPro: Bool { look == .pro }
    /// After a purchase the sign flies first and the pocket follows.
    private var lead: Double { sign == nil ? 0 : 0.7 }

    var body: some View {
        GeometryReader { geo in
            let safe = geo.safeAreaInsets
            let size = CGSize(width: geo.size.width, height: geo.size.height + safe.top + safe.bottom)
            let stage = PocketStage(size: size)
            let origin = geo.frame(in: .global).origin
            let from = sign.map { $0.offsetBy(dx: -origin.x, dy: safe.top - origin.y) }
            ZStack(alignment: .top) {
                if sign == nil { Color.appBackground }
                circles(center: from.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: size.width / 2, y: stage.waitingTop + 180 * stage.scale))
                if let start { ProBurst(stage: stage, start: start, lead: lead, amount: burst, isInFront: false) }
                pocket(stage)
                if let start, isPro { ProBurst(stage: stage, start: start, lead: lead, amount: burst, isInFront: true) }
                words(reduceMotion || isOn, stage)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.top, stage.text)
                VStack(spacing: 4) { buttons }
                    .padding(.horizontal, 24)
                    .padding(.bottom, stage.bottom)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .rise(reduceMotion || showsButtons, fade: 0.4, move: 0.5)
                    .allowsHitTesting(reduceMotion || showsButtons)
                if showsBankNotifications, !reduceMotion {
                    ForEach(0..<2, id: \.self) { index in
                        BankNotification(index: index, isOn: isOn, fall: stage.shownTop + PocketStage.edge * stage.scale - (max(safe.top, 14) + 36))
                            .padding(.horizontal, 12)
                            .padding(.top, max(safe.top, 14) + 4)
                    }
                }
                if let from, !reduceMotion { FlyingSign(from: from, to: CGPoint(x: 24, y: stage.text), isOn: isOn) }
            }
            .frame(width: size.width, height: size.height, alignment: .top)
            .offset(y: -safe.top)
            .foregroundStyle(.white)
            .opacity(reduceMotion && !isOn ? 0 : 1)
            .animation(.easeOut(duration: 0.3), value: reduceMotion && isOn)
        }
        .background { if sign == nil { Color.appBackground.ignoresSafeArea() } }
        .task { await run() }
    }

    private var burst: ProBurst.Amount { !isPro ? .free : isCalm ? .calm : .full }

    private func run() async {
        func wait(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
        isOn = true
        if isPro { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        guard !reduceMotion else { await wait(0.3); onSettled(); return }
        start = .now
        await wait(0.55 + lead)
        cardsOut = true
        await wait(1.6 - 0.55 - lead)
        showsButtons = true
        if showsBankNotifications {
            await wait(BankNotification.landing(0) - 1.6)
            bumps += 1
            await wait(BankNotification.interval)
            bumps += 1
        }
        await wait(start.map { (isPro ? ProBurst.length + lead : 2.4) + $0.timeIntervalSinceNow } ?? 0)
        guard !Task.isCancelled else { return }
        start = nil
        onSettled()
    }

    private func circles(center: CGPoint) -> some View {
        ForEach(isPro ? [Color.appCardYellow, look.background] : [look.background], id: \.self) { color in
            Circle().fill(color).frame(width: 2200, height: 2200)
                .scaleEffect(isOn || reduceMotion ? 1 : 0.0001)
                .animation(.timingCurve(0.3, 0.7, 0.2, 1, duration: sign == nil ? 0.8 : 0.75).delay(isPro && color == look.background ? 0.16 : 0), value: isOn)
                .position(center)
        }
        .accessibilityHidden(true)
    }

    private func pocket(_ stage: PocketStage) -> some View {
        let isUp = isOn || reduceMotion
        let waiting = sign == nil ? stage.waitingTop : stage.size.height + 50
        return StagePocket(stage: stage, isOpen: cardsOut || reduceMotion, color: isUp || sign != nil || scheme == .dark ? .white : .appBrand,
                           front: isPro ? .appCardBlue : .appCardNavy, bumps: bumps)
            .animation(.easeInOut(duration: 0.3).delay(0.1), value: isUp)
            .offset(y: isUp ? stage.shownTop : waiting)
            .animation(sign == nil ? .timingCurve(0.25, 1.1, 0.35, 1, duration: 0.75) : .timingCurve(0.25, 1.15, 0.35, 1, duration: 0.8).delay(0.62), value: isUp)
    }
}

// MARK: - Words and buttons

/// "∞ Sakuu Pro" over the title. After a purchase the sign is still on its way when the words come in.
struct ProLine: View {
    var signIsFlying = false
    let isShown: Bool
    let delay: Double
    @State private var hasLanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let signWidth: CGFloat = 44
    static let height: CGFloat = 24

    var body: some View {
        HStack(spacing: 10) {
            InfinityLoop().stroke(style: StrokeStyle(lineWidth: 22 * Self.signWidth / 300, lineCap: .round))
                .frame(width: Self.signWidth, height: Self.signWidth * 130 / 300)
                .opacity(signIsFlying && !hasLanded && !reduceMotion ? 0 : 1)
            Text(verbatim: "Sakuu Pro").font(.app(19, weight: .semibold))
                .rise(signIsFlying ? isShown : true, delay: delay, move: 0.6)
        }
        .foregroundStyle(Color.appCardYellow)
        .frame(height: Self.height)
        .rise(signIsFlying || isShown, delay: delay, move: 0.6)
        .task {
            guard signIsFlying else { return }
            try? await Task.sleep(for: .seconds(FlyingSign.length))
            hasLanded = true
        }
    }
}

/// The title: VoiceOver goes to it once it is there.
struct CelebrationTitle: View {
    let text: String
    let size: CGFloat
    var lines = 1
    @AccessibilityFocusState private var isFocused: Bool

    var body: some View {
        Text(text).font(.app(size, weight: .bold)).tracking(-0.7)
            .lineLimit(lines).minimumScaleFactor(0.5)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($isFocused)
            .task {
                try? await Task.sleep(for: .seconds(1.2))
                isFocused = true
            }
    }
}

/// The two buttons at the bottom: a filled one, and words only under it.
struct CelebrationButtons: View {
    let accent: Color
    let ink: Color
    let primary: String
    let secondary: String?
    let onPrimary: () -> Void
    let onSecondary: () -> Void

    var body: some View {
        Button(action: onPrimary) {
            Text(primary).font(.app(17, weight: .semibold)).foregroundStyle(ink)
                .frame(maxWidth: .infinity).frame(height: 52).background(accent, in: Capsule())
        }
        .buttonStyle(PressScaleStyle())
        if let secondary {
            Button(action: onSecondary) {
                Text(secondary).font(.app(16, weight: .medium)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 46).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - What flies

/// The paywall's infinity sign turning yellow and shrinking into the "∞ Sakuu Pro" line.
private struct FlyingSign: View {
    let from: CGRect
    /// The top left corner of the line.
    let to: CGPoint
    let isOn: Bool
    @State private var hasMoved = false
    @State private var isGone = false

    static let length = 0.95

    var body: some View {
        let k = ProLine.signWidth / max(from.width, 1)
        InfinityLoop()
            .stroke(isOn ? Color.appCardYellow : .appPrimary,
                    style: StrokeStyle(lineWidth: (hasMoved ? 22 : 9) * from.width / 300, lineCap: .round, lineJoin: .round))
            .frame(width: from.width, height: from.width * 130 / 300)
            .scaleEffect(hasMoved ? k : isOn ? 1.12 : 1)
            .position(x: hasMoved ? to.x + ProLine.signWidth / 2 : from.midX, y: hasMoved ? to.y + ProLine.height / 2 : from.midY)
            .animation(.easeOut(duration: 0.28), value: isOn)
            .animation(.timingCurve(0.5, 0, 0.2, 1, duration: Self.length - 0.28), value: hasMoved)
            .opacity(isGone ? 0 : 1)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task {
                try? await Task.sleep(for: .seconds(0.28))
                hasMoved = true
                try? await Task.sleep(for: .seconds(Self.length - 0.28 + 0.05))
                isGone = true
            }
    }
}

/// A made-up bank notification: comes down, stays for a moment and is dropped into the pocket. Only a picture, in the
/// words of the banks.
private struct BankNotification: View {
    let index: Int
    let isOn: Bool
    /// From its place at the top to the pocket's edge.
    let fall: CGFloat

    static let interval = 3.3
    private static let length = 2.7
    private static func delay(_ index: Int) -> Double { 3.3 + Double(index) * interval }
    static func landing(_ index: Int) -> Double { delay(index) + length - 0.14 }

    private struct Place { var y: CGFloat = -140; var scale: CGFloat = 1; var opacity = 0.0 }

    var body: some View {
        let bank = [(logo: "bca", name: "myBCA", text: "Pembayaran Rp45.000 berhasil"),
                    (logo: "mandiri", name: "Livin' by Mandiri", text: "Transfer Rp120.000 berhasil")][index]
        let wait = Self.delay(index)
        HStack(spacing: 11) {
            Image(bank.logo).resizable().scaledToFit().frame(width: 32, height: 20)
                .frame(width: 38, height: 38).background(.white, in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: bank.name).font(.app(15, weight: .semibold))
                Text(verbatim: bank.text).font(.app(14)).foregroundStyle(Color.appNightQuiet)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).frame(height: 64)
        .background(Color.appNightRaised, in: RoundedRectangle(cornerRadius: 20))
        .keyframeAnimator(initialValue: Place(), trigger: isOn) { view, place in
            view.scaleEffect(place.scale).offset(y: place.y).opacity(place.opacity)
        } keyframes: { _ in
            KeyframeTrack(\.opacity) {
                LinearKeyframe(0, duration: wait)
                LinearKeyframe(1, duration: 0.2)
                LinearKeyframe(1, duration: Self.length - 0.4)
                LinearKeyframe(0, duration: 0.2)
            }
            KeyframeTrack(\.y) {
                LinearKeyframe(-140, duration: wait)
                LinearKeyframe(0, duration: 0.43, timingCurve: .bezier(startControlPoint: .init(x: 0.2, y: 0.9), endControlPoint: .init(x: 0.3, y: 1)))
                LinearKeyframe(0, duration: 1.35)
                LinearKeyframe(fall, duration: 0.9, timingCurve: .bezier(startControlPoint: .init(x: 0.5, y: 0), endControlPoint: .init(x: 0.8, y: 0.5)))
            }
            KeyframeTrack(\.scale) {
                LinearKeyframe(1, duration: wait + 1.78)
                LinearKeyframe(0.3, duration: 0.9, timingCurve: .easeIn)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Everything thrown around the pocket, drawn in one canvas: small cards, rings and a pop of confetti behind it, the long
/// rain of confetti in front. Where each piece goes only depends on its number, so every party looks the same.
struct ProBurst: View {
    enum Amount { case free, calm, full }

    let stage: PocketStage
    let start: Date
    /// Seconds everything waits for the paywall's sign.
    let lead: Double
    let amount: Amount
    let isInFront: Bool

    /// When the last piece has left the screen.
    static let length = 7.8

    private static let colors: [Color] = [.appCardYellow, .appCardPurple, .appCardBlue, .appBrand, .appPaper, .appStitch, .white]
    private static func random(_ i: Int) -> Double {
        let x = sin(Double(i) * 127.1 + 11.7) * 43758.5453
        return x - x.rounded(.down)
    }

    var body: some View {
        TimelineView(.animation) { context in
            Canvas { canvas, size in
                let t = context.date.timeIntervalSince(start) - lead
                if isInFront { rain(canvas, size, t) } else {
                    if amount != .free { rings(canvas, t) }
                    if amount == .full { cards(canvas, t) }
                    if lead == 0 { pop(canvas, t) }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func piece(_ canvas: GraphicsContext, _ at: CGPoint, turn: Double, squeeze: CGFloat = 1, opacity: Double = 1, draw: (GraphicsContext) -> Void) {
        var c = canvas
        c.translateBy(x: at.x, y: at.y)
        c.rotate(by: .degrees(turn))
        c.scaleBy(x: squeeze, y: 1)
        c.opacity = opacity
        draw(c)
    }

    private static func box(_ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> Path {
        Path(roundedRect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), cornerRadius: r)
    }

    /// Two waves from above, tumbling through the whole screen.
    private func rain(_ canvas: GraphicsContext, _ size: CGSize, _ t: Double) {
        for i in 0..<(amount == .calm ? 45 : 110) {
            let p = (t - 0.35 - Self.random(i + 61) * (i < 60 ? 0.5 : 2.9)) / (2.6 + Self.random(i + 31) * 1.9)
            guard p > 0, p < 1 else { continue }
            let side: Double = Self.random(i + 77) > 0.5 ? 1 : -1, swing = side * (18 + Self.random(i + 5) * 34), h = size.height
            // time, sideways, down, turn, width
            let marks: [(Double, Double, Double, Double, Double)] = [
                (0, 0, -30, 0, 1), (0.28, swing, h * 0.27, side * 190, 0.3), (0.56, -swing * 0.6, h * 0.55, side * 380, 1),
                (0.8, swing * 0.8, h * 0.8, side * 560, 0.35), (1, 0, h + 30, side * 760, 1),
            ]
            let k = marks.firstIndex { $0.0 > p } ?? 4, a = marks[k - 1], b = marks[k], q = (p - a.0) / (b.0 - a.0)
            let w = 6 + Self.random(i) * 6, isDot = i % 4 == 0
            piece(canvas, CGPoint(x: Self.random(i + 200) * size.width + a.1 + (b.1 - a.1) * q, y: a.2 + (b.2 - a.2) * q),
                  turn: a.3 + (b.3 - a.3) * q, squeeze: a.4 + (b.4 - a.4) * q) {
                $0.fill(Self.box(w, isDot ? w : w * 1.8, isDot ? w / 2 : 2), with: .color(Self.colors[i % 7]))
            }
        }
    }

    /// Small wallet cards shot out of the pocket, gone before they reach the words.
    private func cards(_ canvas: GraphicsContext, _ t: Double) {
        let from = stage.burst, floor = stage.text - from.y - 34
        for i in 0..<16 {
            let p = (t - 0.48 - Double(i) * 0.055) / (1.9 + Self.random(i + 3) * 0.6)
            guard p > 0, p < 1 else { continue }
            let angle = (-150 + Self.random(i) * 120) * .pi / 180, reach = (170 + Self.random(i + 40) * 190) * stage.scale
            let x = cos(angle) * reach, y = sin(angle) * reach, side: Double = Self.random(i + 9) > 0.5 ? 1 : -1
            let out = 1 - pow(1 - min(p / 0.4, 1), 3), down = pow(max(p - 0.4, 0) / 0.6, 2)
            piece(canvas, CGPoint(x: from.x + x * (out + 0.4 * down), y: from.y + 20 * (1 - out) + y * out + (floor - y) * down),
                  turn: side * (70 * out + 160 * down), opacity: min(p / 0.05, 1) * (1 - pow(down, 2))) {
                $0.fill(Self.box(54, 35, 7), with: .color(Self.colors[i % 4]))
                $0.fill(Path(roundedRect: CGRect(x: -21, y: -10.5, width: 11, height: 8), cornerRadius: 2), with: .color(.appPaper))
            }
        }
    }

    private func rings(_ canvas: GraphicsContext, _ t: Double) {
        for i in 0..<3 {
            let p = (t - 0.3 - Double(i) * 0.26) / 1.5
            guard p > 0, p < 1 else { continue }
            let grown = 1 - pow(1 - p, 2.4), r = 110 * (0.4 + 3.2 * grown)
            canvas.stroke(Path(ellipseIn: CGRect(x: stage.burst.x - r, y: stage.burst.y + 30 - r, width: r * 2, height: r * 2)),
                          with: .color(.appCardYellow.opacity(0.9 * (1 - grown))), lineWidth: 3 * r / 110)
        }
    }

    /// The first small pop, on the green screen the only one.
    private func pop(_ canvas: GraphicsContext, _ t: Double) {
        let colors: [Color] = [.appCardYellow, .appStitch, .white, .appPaper]
        for i in 0..<18 {
            let p = (t - 0.62) / 1.5
            guard p > 0, p < 1 else { continue }
            let angle = (-160 + Double(i) * 8.2) * .pi / 180, reach = (130 + Double(i * 37 % 80)) * stage.scale
            let out = 1 - pow(1 - min(p / 0.45, 1), 3), down = pow(max(p - 0.45, 0) / 0.55, 2)
            piece(canvas, CGPoint(x: stage.burst.x + cos(angle) * reach * out, y: stage.burst.y + sin(angle) * reach * out + 160 * down),
                  turn: Double(i) * 50 * (out + down), opacity: min(p / 0.08, 1) * (1 - down)) {
                $0.fill(Self.box(9, 9, i % 3 == 0 ? 4.5 : 2), with: .color(colors[i % 4]))
            }
        }
    }
}
