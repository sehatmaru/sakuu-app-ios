import SwiftUI

/// The Sakuu pocket with a face that follows the Kesehatan finansial score: laughing, smiling, flat, sad, or asleep while
/// there is no score. It wakes up once per launch and then stays still, or each time it appears with `wakesEveryTime`. Drawn on the design's 52 pt grid.
struct PocketFace: View {
    /// nil = no score yet.
    let level: FinancialHealth.Level?
    let size: CGFloat

    @MainActor private enum Intro { static var played = false }
    /// 0 no face, 1 eyes shut, 2 eyes open, 3 the real expression.
    @State private var stage: Int
    private let wakesEveryTime: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(level: FinancialHealth.Level?, size: CGFloat = 36, wakesEveryTime: Bool = false) {
        self.level = level
        self.size = size
        self.wakesEveryTime = wakesEveryTime
        _stage = State(initialValue: Intro.played && !wakesEveryTime ? 3 : 0)
    }

    var body: some View {
        PocketDrawing(level: level, stage: stage, size: size)
            .accessibilityHidden(true)
            .task { await wakeUp() }
    }

    private func wakeUp() async {
        if !wakesEveryTime {
            guard !Intro.played else { return }
            Intro.played = true
        }
        guard !reduceMotion else { stage = 3; return }
        let start = ContinuousClock.now
        for (ms, next) in [(150, 1), (300, 2), (500, 3)] {
            try? await Task.sleep(until: start + .milliseconds(ms), clock: .continuous)
            stage = next
        }
    }
}

/// Only the drawing: which face, how awake, in which colours. `PocketFace` decides those from the score,
/// `DraftsDoneView` from what happened to the drafts.
struct PocketDrawing: View {
    let level: FinancialHealth.Level?
    /// 0 no face, 1 eyes shut, 2 eyes open, 3 the real expression.
    let stage: Int
    let size: CGFloat
    /// nil = the colour of the level.
    var color: Color?
    var stitch = Color.white.opacity(0.6)

    private enum Eyes: CaseIterable { case shut, dots, happy }

    private var eyes: Eyes? {
        switch stage {
        case 0: nil
        case 1: .shut
        case 2: level == nil ? .shut : .dots
        default: level == nil ? .shut : level == .healthy ? .happy : .dots
        }
    }

    var body: some View {
        let line = StrokeStyle(lineWidth: 3.8 * size / 52, lineCap: .round)
        ZStack {
            GridShape { Self.pocket(&$0) }
                .fill(color ?? level?.color ?? Color.appTextTertiary)
            GridShape { p in
                p.move(to: CGPoint(x: 12.5, y: 13))
                p.addLine(to: CGPoint(x: 45.5, y: 13))
            }
            .stroke(stitch, style: StrokeStyle(lineWidth: 2.2 * size / 52, dash: [4.5 * size / 52, 4 * size / 52]))

            GridShape { p in
                for x in [15.5, 33.5] { p.move(to: CGPoint(x: x, y: 24.5)); p.addLine(to: CGPoint(x: x + 9, y: 24.5)) }
            }
            .stroke(.white, style: line).opacity(eyes == .shut ? 1 : 0)
            GridShape { p in
                for x in [20.0, 38.0] { p.addEllipse(in: CGRect(x: x - 3.5, y: 20.5, width: 7, height: 7)) }
            }
            .fill(.white).opacity(eyes == .dots ? 1 : 0)
            GridShape { p in
                for x in [15.5, 33.5] { Self.curve(&p, x, 26, 4.5, -6, 9) }
            }
            .stroke(.white, style: line).opacity(eyes == .happy ? 1 : 0)

            GridShape { p in
                switch level {
                case .healthy: Self.curve(&p, 18.5, 34, 10.5, 11, 21)
                case .fair: Self.curve(&p, 21, 36, 8, 5.5, 16)
                case .attention: Self.curve(&p, 22, 38, 7, 0, 14)
                case .poor: Self.curve(&p, 21, 40.5, 8, -7, 16)
                case nil: Self.curve(&p, 26, 37.5, 3, 0, 6)
                }
            }
            .stroke(.white, style: line).opacity(stage == 3 ? 1 : 0)
        }
        .frame(width: size, height: size)
        .animation(.settle(0.2), value: stage)
    }

    /// A curve like SVG's relative "q": from (x, y), control offset (cx, cy), ending `width` to the right.
    private static func curve(_ p: inout Path, _ x: CGFloat, _ y: CGFloat, _ cx: CGFloat, _ cy: CGFloat, _ width: CGFloat) {
        p.move(to: CGPoint(x: x, y: y))
        p.addQuadCurve(to: CGPoint(x: x + width, y: y), control: CGPoint(x: x + cx, y: y + cy))
    }

    private static func pocket(_ p: inout Path) {
        let k: CGFloat = 0.5523
        p.move(to: CGPoint(x: 9, y: 6))
        p.addLine(to: CGPoint(x: 49, y: 6))
        p.addQuadCurve(to: CGPoint(x: 53, y: 10), control: CGPoint(x: 53, y: 6))
        p.addLine(to: CGPoint(x: 53, y: 29))
        p.addCurve(to: CGPoint(x: 29, y: 52), control1: CGPoint(x: 53, y: 29 + 23 * k), control2: CGPoint(x: 29 + 24 * k, y: 52))
        p.addCurve(to: CGPoint(x: 5, y: 29), control1: CGPoint(x: 29 - 24 * k, y: 52), control2: CGPoint(x: 5, y: 29 + 23 * k))
        p.addLine(to: CGPoint(x: 5, y: 10))
        p.addQuadCurve(to: CGPoint(x: 9, y: 6), control: CGPoint(x: 5, y: 6))
        p.closeSubpath()
    }
}

/// A path written in the design's coordinates (viewBox 3 3 52 52), scaled to its frame.
private struct GridShape: Shape {
    let build: @Sendable (inout Path) -> Void

    func path(in rect: CGRect) -> Path {
        var path = Path()
        build(&path)
        let s = rect.width / 52
        return path.applying(CGAffineTransform(translationX: -3, y: -3).concatenating(CGAffineTransform(scaleX: s, y: s)))
    }
}
