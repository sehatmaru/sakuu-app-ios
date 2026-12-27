import SwiftUI

extension Animation {
    /// The revamp's shared ease-out, cubic-bezier(.2,.9,.25,1).
    static func settle(_ duration: Double) -> Animation {
        .timingCurve(0.2, 0.9, 0.25, 1, duration: duration)
    }
}

extension View {
    /// Fades in and slides up from `y` when `isShown` turns true.
    func rise(_ isShown: Bool, y: CGFloat = 18, delay: Double = 0, fade: Double = 0.5, move: Double = 0.7) -> some View {
        opacity(isShown ? 1 : 0)
            .animation(.easeInOut(duration: fade).delay(delay), value: isShown)
            .offset(y: isShown ? 0 : y)
            .animation(.settle(move).delay(delay), value: isShown)
    }
}

/// Row of flat segments that fill one after another as `filled` grows.
struct SegmentTrack: View {
    let count: Int
    let filled: Int
    var color: Color = .appPrimary
    var track: Color = .appDivider
    var gap: CGFloat = 2
    var delay: Double = 0
    var step: Double = 0
    var duration: Double = 0.2

    var body: some View {
        HStack(spacing: gap) {
            ForEach(0..<count, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1)
                    .fill(i < filled ? color : track)
                    .animation(.easeOut(duration: duration).delay(delay + Double(i) * step), value: filled)
            }
        }
    }
}

/// Live logo for Sakuu green: three cards rise out of the white pocket and fan out when `isOpen`. Open, it matches
/// `sakuu-tanda-putih.svg`, and every number below is in that drawing's units. Anywhere it stands still, use the files.
struct PocketLogo: View {
    var isOpen: Bool
    var stagger = 0.12
    var duration = 0.9
    /// Curve of the card motion for a given duration; the splash passes a springy one.
    var motion: (Double) -> Animation = { .settle($0) }
    /// The front card leaves first instead of the back one.
    var frontFirst = false
    var pocket = Color.white
    var front = Color.appCardNavy

    private static let origin = CGPoint(x: 176, y: 108.55)
    private static let size = CGSize(width: 672, height: 794.33)
    /// The see-through line between two cards, and between the cards and the pocket.
    private static let gap: CGFloat = 17.28

    /// Middle of the top edge, width and tilt, from the back card to the front one.
    private var cards: [(color: Color, x: CGFloat, y: CGFloat, width: CGFloat, angle: Double)] { [
        (.appCardYellow, 449.86, 139.72, 457, -10),
        (.appCardPurple, 553.19, 237.7, 464.6, 6),
        (front, 512, 357.6, 587.52, 0),
    ] }

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.height / Self.size.height
            ZStack(alignment: .top) {
                ZStack(alignment: .top) {
                    ForEach(cards.indices, id: \.self) { i in
                        let c = cards[i]
                        cutOut(RoundedRectangle(cornerRadius: 53.76 * s, style: .circular), c.color, s)
                            .overlay(alignment: .topLeading) {
                                if i == cards.count - 1 {
                                    RoundedRectangle(cornerRadius: 21.12 * s, style: .circular).fill(Color.appPaper)
                                        .frame(width: 99.84 * s, height: 72.96 * s)
                                        .offset(x: 48 * s, y: 36.48 * s)
                                }
                            }
                            .frame(width: c.width * s, height: 520 * s)
                            .rotationEffect(.degrees(isOpen ? c.angle : 0), anchor: .top)
                            .offset(x: isOpen ? (c.x - 512) * s : 0)
                            .animation(motion(duration * 0.9), value: isOpen)
                            // closed, all three wait just under the pocket's edge
                            .offset(y: ((isOpen ? c.y : 520) - Self.origin.y) * s)
                            .animation(motion(duration).delay(Double(frontFirst ? cards.count - 1 - i : i) * stagger), value: isOpen)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                // Cards must not peek out under the pocket's curve.
                .mask(alignment: .bottom) {
                    Rectangle().frame(width: 900 * s, height: 900 * s).padding(.bottom, 303 * s)
                }

                cutOut(LogoPocket(), pocket, s)
                    .overlay(alignment: .top) {
                        HStack(spacing: 34.24 * s) {
                            ForEach(0..<4, id: \.self) { _ in
                                Capsule(style: .circular).fill(Color.appStitch).frame(width: 96.72 * s, height: 36.48 * s)
                            }
                        }
                        .offset(y: 79.68 * s)
                    }
                    .frame(width: 672 * s, height: 405.12 * s)
                    .offset(y: 389.21 * s)
            }
            .compositingGroup()
        }
        .aspectRatio(Self.size.width / Self.size.height, contentMode: .fit)
        // The colours are the drawing's own: the front card stays navy in dark mode too.
        .environment(\.colorScheme, .light)
        .accessibilityElement()
        .accessibilityLabel("Sakuu")
    }

    /// A filled shape that also erases a thin line around itself from whatever is behind it in the logo.
    private func cutOut(_ shape: some Shape, _ color: Color, _ s: CGFloat) -> some View {
        ZStack {
            shape.stroke(style: StrokeStyle(lineWidth: Self.gap * 2 * s, lineJoin: .round)).blendMode(.destinationOut)
            shape.fill(color)
        }
    }
}

/// The pocket of the logo: a flat top with soft corners over a half circle.
private struct LogoPocket: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 49.92))
        p.addQuadCurve(to: CGPoint(x: 49.92, y: 0), control: .zero)
        p.addLine(to: CGPoint(x: 622.08, y: 0))
        p.addQuadCurve(to: CGPoint(x: 672, y: 49.92), control: CGPoint(x: 672, y: 0))
        p.addLine(to: CGPoint(x: 672, y: 69.12))
        p.addArc(center: CGPoint(x: 336, y: 69.12), radius: 336, startAngle: .zero, endAngle: .degrees(180), clockwise: false)
        p.closeSubpath()
        return p.applying(CGAffineTransform(scaleX: r.width / 672, y: r.height / 405.12))
    }
}
