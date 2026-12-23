import SwiftUI

/// The way a card leaves its stack and becomes its page, on one clock from 0 (in the list) to 1 (open).
/// Closing runs the same clock back.
enum WalletPull {
    static let duration = 0.6
    /// The card stands clear of its stack.
    static let lifted: CGFloat = 0.36
    static let liftHeight: CGFloat = 58
    static let first = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.22, y: 1), endControlPoint: UnitPoint(x: 0.3, y: 1))
    static let rest = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.5, y: 0), endControlPoint: UnitPoint(x: 0.2, y: 1))

    /// How far `pull` is between two moments, 0 to 1. The moments may run backwards.
    static func share(_ pull: CGFloat, _ from: CGFloat, _ to: CGFloat) -> CGFloat {
        min(max((pull - from) / (to - from), 0), 1)
    }

    /// Up out of the stack, then to `rest`; never past it on the way up.
    static func y(_ pull: CGFloat, from start: CGFloat) -> CGFloat {
        let lift = max(start - liftHeight, min(start, 0))
        return pull < lifted ? start + (lift - start) * first.value(at: share(pull, 0, lifted))
            : lift * (1 - rest.value(at: share(pull, lifted, 0.85)))
    }

    static func height(_ pull: CGFloat, from start: CGFloat, to end: CGFloat) -> CGFloat {
        let middle: CGFloat = 112
        return pull < lifted ? start + (middle - start) * first.value(at: share(pull, 0, lifted))
            : middle + (end - middle) * rest.value(at: share(pull, lifted, 0.8))
    }
}

/// Where the card came from, in the page's own coordinates.
struct CardOrigin {
    var y: CGFloat = 0
    var scale: CGFloat = 1
    var isShown = true
    /// What shows of it above the next card, and that card's corner, which bites into its bottom edge.
    var height = StackPlace.strip
    var bite = WalletStrip.radius
}

/// Fades in between two moments of the pull, rising into place when `rise` is set.
private struct PullFade: ViewModifier, Animatable {
    var animatableData: CGFloat
    let from: CGFloat
    let to: CGFloat
    let rise: CGFloat

    func body(content: Content) -> some View {
        let share = WalletPull.share(animatableData, from, to)
        let shown = rise > 0 ? WalletPull.first.value(at: share) : share
        content.opacity(shown).offset(y: rise * (1 - shown))
    }
}

/// The stacks drop off the screen. Ignored by layout, so where they stand can still be measured.
private struct PullFall: GeometryEffect {
    var animatableData: CGFloat

    func effectValue(size: CGSize) -> ProjectionTransform {
        // ponytail: further than any iPhone is tall, whatever the stack's place
        ProjectionTransform(CGAffineTransform(translationX: 0, y: 1000 * WalletPull.rest.value(at: WalletPull.share(animatableData, 0, 0.8))))
    }
}

extension View {
    func pullFade(_ pull: CGFloat, from: CGFloat, to: CGFloat, rise: CGFloat = 0) -> some View {
        modifier(PullFade(animatableData: pull, from: from, to: to, rise: rise))
    }

    /// The page's parts come one after the other once the card has almost arrived.
    func pullRise(_ pull: CGFloat, index: Int) -> some View {
        pullFade(pull, from: min(0.8, 0.56 + CGFloat(index) * 0.035), to: 1, rise: 14)
    }

    func pullFall(_ pull: CGFloat) -> some View {
        modifier(PullFall(animatableData: pull).ignoredByLayout())
    }
}

/// A card whose bottom edge is either its own round corners (`edge` above 0) or bitten by the card in front (below 0).
struct CardOutline: Shape {
    var edge: CGFloat

    func path(in rect: CGRect) -> Path {
        let corner = WalletStrip.radius
        let radius = min(abs(edge), rect.width / 2)
        // both arcs leave the side `radius` away from the bottom line and meet it `radius` in from the side
        let side = edge < 0 ? rect.maxY + radius : rect.maxY - radius
        return Path { p in
            p.move(to: CGPoint(x: rect.minX, y: max(side, rect.minY)))
            p.addArc(tangent1End: rect.origin, tangent2End: CGPoint(x: rect.midX, y: rect.minY), radius: corner)
            p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY), tangent2End: CGPoint(x: rect.maxX, y: max(side, rect.minY)), radius: corner)
            p.addLine(to: CGPoint(x: rect.maxX, y: side))
            p.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY), tangent2End: CGPoint(x: rect.midX, y: rect.maxY), radius: radius)
            p.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY), tangent2End: CGPoint(x: rect.minX, y: side), radius: radius)
            p.closeSubpath()
        }
    }
}
