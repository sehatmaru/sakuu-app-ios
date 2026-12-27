import SwiftUI

/// A path written in the design's coordinates, scaled to its frame.
private struct BoxShape: Shape {
    var width: CGFloat = 60
    let build: @Sendable (inout Path) -> Void

    func path(in rect: CGRect) -> Path {
        var path = Path()
        build(&path)
        return path.applying(CGAffineTransform(scaleX: rect.width / width, y: rect.width / width))
    }
}

private extension Path {
    mutating func line(_ points: (CGFloat, CGFloat)...) {
        addLines(points.map { CGPoint(x: $0.0, y: $0.1) })
    }
}

private extension View {
    /// Runs `content` from 0 to 1 over `duration` each time `trigger` changes and stays at 1. Whole and still with Reduce Motion.
    @ViewBuilder func replay<V: View>(_ trigger: Int, _ duration: Double, still: Bool,
                                      @ViewBuilder content: @escaping @Sendable (PlaceholderContentView<Self>, Double) -> V) -> some View {
        keyframeAnimator(initialValue: still ? 1.0 : 0.0, trigger: still ? 0 : trigger, content: content) { _ in
            MoveKeyframe(still ? 1 : 0)
            LinearKeyframe(1, duration: duration)
        }
    }
}

/// The line of the infinity sign, 300 × 130 in the design's units.
struct InfinityLoop: Shape {
    var end: CGFloat = 1
    func path(in rect: CGRect) -> Path {
        BoxShape(width: 300) { p in
            func c(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat, _ x: CGFloat, _ y: CGFloat) {
                p.addCurve(to: CGPoint(x: x, y: y), control1: CGPoint(x: x1, y: y1), control2: CGPoint(x: x2, y: y2))
            }
            p.move(to: CGPoint(x: 150, y: 65))
            c(120, 30, 98, 12, 68, 12); c(35, 12, 12, 35, 12, 65); c(12, 95, 35, 118, 68, 118); c(98, 118, 120, 100, 150, 65)
            c(180, 30, 202, 12, 232, 12); c(265, 12, 288, 35, 288, 65); c(288, 95, 265, 118, 232, 118); c(202, 118, 180, 100, 150, 65)
        }
        .path(in: rect).trimmedPath(from: 0, to: end)
    }
}

/// The large infinity sign: draws itself once, and again when tapped.
struct InfinitySign: View {
    let width: CGFloat
    @State private var draws = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let color = scheme == .dark ? Color.appPrimaryText : .appPrimary
        let style = StrokeStyle(lineWidth: 9 * width / 300, lineCap: .round, lineJoin: .round)
        Color.clear
            .frame(width: width, height: width * 130 / 300)
            .replay(draws, 1.5, still: reduceMotion) { view, t in
                view.overlay { InfinityLoop(end: t * t * (3 - 2 * t)).stroke(color, style: style).opacity(t > 0 ? 1 : 0) }
            }
            .contentShape(Rectangle())
            .onTapGesture { draws += 1 }
            .onAppear { draws += 1 }
            .accessibilityHidden(true)
    }
}

/// The four things only Pro has, side by side. They play one after another, then one at a time while the paywall is in view.
struct ProFeatureRow: View {
    let small: Bool
    /// The app is in the background or something covers the paywall.
    let isPaused: Bool
    @State private var plays = [0, 0, 0, 0]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var names: [String] { [L("Notifikasi bank"), L("Foto struk"), L("Dashboard web"), L("Laporan PDF")] }

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            ForEach(ProFeatureDrawing.Kind.allCases, id: \.self) { kind in
                let i = kind.rawValue
                VStack(alignment: .leading, spacing: small ? 7 : 10) {
                    ProFeatureDrawing(kind: kind, size: small ? 44 : 56, plays: plays[i])
                        .offset(x: -2)
                    // one word per line, so the four names always take two lines
                    Text(names[i].replacingOccurrences(of: " ", with: "\n"))
                        .font(.app(small ? 13 : 14, weight: .medium)).foregroundStyle(Color.appText)
                        .lineLimit(2).minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture { plays[i] += 1 }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(names[i])
            }
        }
        .task(id: isPaused) {
            guard !isPaused, !reduceMotion else { return }
            do {
                if plays == [0, 0, 0, 0] {
                    try await Task.sleep(for: .seconds(0.9))
                    for i in plays.indices {
                        plays[i] += 1
                        try await Task.sleep(for: .seconds(0.11))
                    }
                    try await Task.sleep(for: .seconds(3.2))
                }
                var next = 0
                while true {
                    plays[next] += 1
                    next = (next + 1) % plays.count
                    try await Task.sleep(for: .seconds(2))
                }
            } catch {}
        }
    }
}

/// One drawing in a 60 x 60 box: outline 2 `appText`, filling 2 `appBorder`, and one green part that moves.
private struct ProFeatureDrawing: View {
    enum Kind: Int, CaseIterable { case notification, receipt, web, pdf }
    let kind: Kind
    let size: CGFloat
    let plays: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    private var s: CGFloat { size / 60 }

    private func pen(_ width: CGFloat) -> StrokeStyle { StrokeStyle(lineWidth: width * s, lineCap: .round, lineJoin: .round) }

    var body: some View {
        ZStack {
            outline.stroke(Color.appText, style: pen(2))
            filling.stroke(Color.appBorder, style: pen(kind == .web ? 4.5 : 2))
            if kind == .web {
                BoxShape { p in p.line((9, 14), (9.01, 14)); p.line((14, 14), (14.01, 14)) }.stroke(Color.appBorder, style: pen(2))
            }
            let (kind, s) = (kind, s)
            green.replay(plays, kind == .receipt ? 1.3 : 0.7, still: reduceMotion) { view, t in
                view.scaleEffect(y: kind == .web ? max(0.001, Self.land(t)) : 1, anchor: UnitPoint(x: 0.5, y: 44 / 60))
                    .offset(y: Self.lift(kind, t) * s)
                    .opacity(min(1, t * 3))
            }
        }
        .frame(width: size, height: size)
    }

    /// Ease out that passes the end a little and settles.
    private nonisolated static func land(_ t: Double) -> Double {
        let u = t - 1
        return 1 + 2.4 * u * u * u + 1.4 * u * u
    }

    private nonisolated static func lift(_ kind: Kind, _ t: Double) -> Double {
        func ease(_ x: Double) -> Double { x * x * (3 - 2 * x) }
        switch kind {
        case .notification: return -16 * (1 - land(t))
        case .pdf: return -12 * (1 - land(t))
        case .receipt: return t < 0.5 ? -17 + 31 * ease(t * 2) : 14 * (1 - ease(t * 2 - 1))
        case .web: return 0
        }
    }

    private var outline: BoxShape {
        switch kind {
        case .notification: BoxShape { p in
            p.addRoundedRect(in: CGRect(x: 9, y: 3, width: 32, height: 54), cornerSize: CGSize(width: 7, height: 7))
            p.line((22, 9), (28, 9))
        }
        case .receipt: BoxShape { p in
            p.move(to: CGPoint(x: 11, y: 55))
            p.addLine(to: CGPoint(x: 11, y: 7))
            p.addArc(tangent1End: CGPoint(x: 11, y: 3), tangent2End: CGPoint(x: 15, y: 3), radius: 4)
            p.addArc(tangent1End: CGPoint(x: 47, y: 3), tangent2End: CGPoint(x: 47, y: 7), radius: 4)
            for (x, y) in [(47, 55), (41, 50.5), (35, 55), (29, 50.5), (23, 55), (17, 50.5)] as [(CGFloat, CGFloat)] { p.addLine(to: CGPoint(x: x, y: y)) }
            p.closeSubpath()
        }
        case .web: BoxShape { p in
            p.addRoundedRect(in: CGRect(x: 3, y: 9, width: 54, height: 42), cornerSize: CGSize(width: 5, height: 5))
            p.line((3, 19), (57, 19))
        }
        case .pdf: BoxShape { p in
            p.move(to: CGPoint(x: 35, y: 3))
            p.addLine(to: CGPoint(x: 48, y: 16))
            p.addArc(tangent1End: CGPoint(x: 48, y: 57), tangent2End: CGPoint(x: 44, y: 57), radius: 4)
            p.addArc(tangent1End: CGPoint(x: 11, y: 57), tangent2End: CGPoint(x: 11, y: 53), radius: 4)
            p.addArc(tangent1End: CGPoint(x: 11, y: 3), tangent2End: CGPoint(x: 15, y: 3), radius: 4)
            p.closeSubpath()
            p.line((35, 3), (35, 16), (48, 16))
        }
        }
    }

    private var filling: BoxShape {
        switch kind {
        case .notification: BoxShape { p in p.line((16, 38), (34, 38)); p.line((16, 45), (27, 45)) }
        case .receipt: BoxShape { p in
            p.line((18, 13), (31, 13)); p.line((37, 13), (40, 13)); p.line((18, 21), (27, 21)); p.line((35, 21), (40, 21))
            p.line((18, 41), (25, 41)); p.line((33, 41), (40, 41))
        }
        case .web: BoxShape { p in p.line((13, 44), (13, 36)); p.line((22, 44), (22, 32)); p.line((40, 44), (40, 34)); p.line((49, 44), (49, 32)) }
        case .pdf: BoxShape { p in p.line((19, 14), (27, 14)); p.line((19, 21), (27, 21)); p.line((19, 50), (32, 50)) }
        }
    }

    @ViewBuilder private var green: some View {
        let thin = scheme == .dark ? Color.appPrimaryText : .appPrimary
        switch kind {
        case .notification:
            ZStack {
                label(CGRect(x: 15, y: 16, width: 42, height: 15), radius: 5)
                BoxShape { p in p.line((21, 23.5), (21.01, 23.5)) }.stroke(.white, style: pen(5))
                BoxShape { p in p.line((28, 23.5), (48, 23.5)) }.stroke(.white, style: pen(2.2))
            }
        case .receipt: BoxShape { p in p.line((4, 31), (54, 31)) }.stroke(thin, style: pen(3.5))
        case .web: BoxShape { p in p.line((31, 44), (31, 27)) }.stroke(thin, style: pen(4.5))
        case .pdf:
            ZStack {
                label(CGRect(x: 3, y: 27, width: 40, height: 17), radius: 4.5)
                // part of the drawing: it scales with it, not with the text size
                Text(verbatim: "PDF").font(.system(size: 12 * s, weight: .heavy)).tracking(0.5 * s).foregroundStyle(.white)
                    .position(x: 23 * s, y: 35.5 * s)
            }
        }
    }

    private func label(_ rect: CGRect, radius: CGFloat) -> some View {
        let shape = BoxShape { p in p.addRoundedRect(in: rect, cornerSize: CGSize(width: radius, height: radius)) }
        return shape.fill(Color.appPrimary).overlay { shape.stroke(Color.appBackground, style: pen(2.5)) }
    }
}
