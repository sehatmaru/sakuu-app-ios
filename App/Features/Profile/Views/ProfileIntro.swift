import SwiftUI

/// The opening of Profil, once per launch: the Sakuu mark turns into the photo, then the menu comes in row by row.
/// Only offset, scale, rotation and opacity move, so the page has its final layout from the first frame.
enum ProfileIntro {
    /// `waiting` is the moment before the page is on screen, `playing` runs the animation, `done` is the page at rest.
    enum Phase { case waiting, playing, done }

    /// In memory only, outside the page: `stackReset` builds the page again, which would forget a `@State`.
    @MainActor static var hasPlayed = false

    static func smooth(_ duration: Double) -> Animation { .timingCurve(0.2, 0.9, 0.25, 1, duration: duration) }
    /// Goes slightly past the end and comes back.
    static func bounce(_ duration: Double) -> Animation { .timingCurve(0.3, 1.55, 0.5, 1, duration: duration) }
    static func rowStart(_ index: Int) -> Double { 0.17 + Double(min(index, 14)) * 0.038 }
}

extension EnvironmentValues {
    @Entry var profileIntro: ProfileIntro.Phase = .done
    /// Rows from this one on start below the screen: they are simply there, also for someone who scrolls right away.
    @Entry var profileIntroRows = 15
}

/// Where a piece comes from and when. In every other phase it is untouched.
private struct IntroStep: ViewModifier {
    var row = 0
    var fades = true
    var scale: CGFloat = 1
    var angle: Double = 0
    var x: CGFloat = 0
    var y: CGFloat = 0
    let animation: Animation
    @Environment(\.profileIntro) private var phase
    @Environment(\.profileIntroRows) private var rows
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let away = phase == .waiting && !reduceMotion && row < rows
        content
            .scaleEffect(away ? scale : 1)
            .rotationEffect(.degrees(away ? angle : 0))
            .offset(x: away ? x : 0, y: away ? y : 0)
            .opacity(away && fades ? 0 : 1)
            .animation(phase == .playing ? animation : nil, value: away)
    }
}

extension View {
    /// The name and the email rise from behind the bottom edge of their own line.
    func introLine(_ height: CGFloat, delay: Double, duration: Double) -> some View {
        modifier(IntroStep(fades: false, y: height, animation: ProfileIntro.smooth(duration).delay(delay)))
            .mask { Rectangle().padding(.horizontal, -8) }
    }

    func introEdit() -> some View { modifier(IntroStep(y: 8, animation: ProfileIntro.smooth(0.38).delay(0.24))) }

    func introIcon(_ row: Int) -> some View {
        modifier(IntroStep(row: row, scale: 0.2, angle: -25, animation: ProfileIntro.bounce(0.42).delay(ProfileIntro.rowStart(row))))
    }

    func introTitle(_ row: Int) -> some View {
        modifier(IntroStep(row: row, x: -12, animation: ProfileIntro.smooth(0.38).delay(ProfileIntro.rowStart(row) + 0.04)))
    }

    func introValue(_ row: Int) -> some View {
        modifier(IntroStep(row: row, x: 8, animation: ProfileIntro.smooth(0.32).delay(ProfileIntro.rowStart(row) + 0.13)))
    }

    func introPill(_ row: Int) -> some View {
        modifier(IntroStep(row: row, scale: 0.6, animation: ProfileIntro.bounce(0.42).delay(ProfileIntro.rowStart(row) + 0.19)))
    }

    func introFade(_ row: Int) -> some View {
        modifier(IntroStep(row: row, animation: .easeOut(duration: 0.26).delay(ProfileIntro.rowStart(row))))
    }

    func introCard(_ row: Int) -> some View {
        modifier(IntroStep(row: row, scale: 0.97, y: 18, animation: ProfileIntro.smooth(0.48).delay(ProfileIntro.rowStart(row))))
    }
}

/// The avatar of Profil. During the opening it starts as the Sakuu mark and turns one and a half times into the photo or
/// the initials; a photo still loading keeps the mark in place. At rest it is `InitialsAvatar` and nothing else.
struct ProfileIntroAvatar: View {
    let initials: String
    let image: UIImage?
    let isLoading: Bool
    /// There is a photo, but loading has not begun yet.
    let isExpected: Bool
    @Environment(\.profileIntro) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var angle = 0.0
    /// The photo came too late for a turn: it fades in instead.
    @State private var isFaded = false
    @State private var started: ContinuousClock.Instant?

    private static let fullTurn = 540.0

    var body: some View {
        let avatar = InitialsAvatar(initials: initials, size: 84, fontSize: 30, image: image, isLoading: isLoading)
        if phase == .done || reduceMotion {
            avatar
        } else {
            Color.clear.frame(width: 84, height: 84)
                .modifier(CoinTurn(angle: angle, isFaded: isFaded, front: avatar, back: mark))
                .modifier(IntroStep(scale: 0.3, animation: ProfileIntro.bounce(0.36)))
                .task(id: [phase == .playing, isLoading, isExpected && image == nil]) { await reveal() }
        }
    }

    private var mark: some View {
        Image("SakuMark").resizable().scaledToFill().frame(width: 84, height: 84)
            .background(Color.appBrand).clipShape(Circle()).accessibilityHidden(true)
    }

    private func reveal() async {
        guard phase == .playing, angle == 0, !isFaded else { return }
        let start = started ?? .now
        started = start
        guard !isLoading else { return }
        if isExpected, image == nil {
            // offline the load may never begin: the mark does not stay for good
            try? await Task.sleep(until: start + .seconds(5))
            guard !Task.isCancelled else { return }
        }
        if start.duration(to: .now) >= .seconds(5) {
            withAnimation(.linear(duration: 0.2)) { isFaded = true }
            return
        }
        try? await Task.sleep(until: start + .seconds(0.26))
        guard !Task.isCancelled else { return }
        withAnimation(.timingCurve(0.45, 0.05, 0.2, 1, duration: 0.9)) { angle = Self.fullTurn }
    }

    /// Two faces on one disc. The angle decides which one shows; the front is set so that it reads the right way at the end.
    private struct CoinTurn<Front: View, Back: View>: ViewModifier, Animatable {
        var angle: Double
        let isFaded: Bool
        let front: Front
        let back: Back
        nonisolated var animatableData: Double {
            get { angle }
            set { angle = newValue }
        }

        func body(content: Content) -> some View {
            let showsBack = cos(angle * .pi / 180) >= 0
            content.overlay {
                ZStack {
                    front.opacity(isFaded || !showsBack ? 1 : 0)
                    back.opacity(!isFaded && showsBack ? 1 : 0)
                }
                .rotation3DEffect(.degrees(showsBack ? angle : angle - fullTurn), axis: (x: 0, y: 1, z: 0), perspective: 0.2)
                .offset(y: -9 * sin(min(angle / fullTurn, 1) * .pi))
            }
        }
    }
}
