import SwiftUI

/// Pengeluaran, Pemasukan or Transfer, each as what its money does: a card leaves the pocket, goes in, or moves to another.
struct DraftTypeSheet: View {
    let selected: Draft.Kind
    let onDone: () -> Void
    let onPick: (Draft.Kind) -> Void

    @State private var plays: [Draft.Kind: Int] = [:]
    @State private var closing: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let kinds: [Draft.Kind] = [.expense, .income, .transfer]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Jenis transaksi")).font(.app(22, weight: .bold)).tracking(-0.3)
                .padding(.horizontal, 24)
                .accessibilityAddTraits(.isHeader)
            HStack(spacing: 4) {
                ForEach(Array(Self.kinds.enumerated()), id: \.element) { index, kind in choice(kind, place: index) }
            }
            .padding(.horizontal, 16)
        }
        .foregroundStyle(Color.appText)
        .padding(.top, 22)
        .padding(.bottom, 16)
        .filterSheet()
        .onAppear { if !reduceMotion { for kind in Self.kinds { plays[kind] = 1 } } }
        .onDisappear { closing?.cancel() }
    }

    private func choice(_ kind: Draft.Kind, place: Int) -> some View {
        let isOn = kind == selected, play = plays[kind] ?? 0
        return Button { pick(kind) } label: {
            VStack(spacing: 10) {
                // one after another when the sheet opens, at once when tapped
                DraftKindArt(kind: kind, isOn: isOn, play: play, delay: play > 1 ? 0.01 : 0.14 + 0.09 * Double(place))
                Text(kind.title)
                    .font(.app(15, weight: isOn ? .semibold : .medium))
                    .foregroundStyle(isOn ? Color.appText : .appTextSecondary)
                    .lineLimit(1).minimumScaleFactor(0.85)
                    .padding(.bottom, 7)
                    .overlay(alignment: .bottom) {
                        if isOn { DashedLine().stroke(Color.appPrimary, style: StrokeStyle(lineWidth: 2.5, dash: [6, 4])).frame(height: 2.5) }
                    }
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    /// The pick counts at once; the sheet stays a moment longer so its drawing can be seen moving.
    private func pick(_ kind: Draft.Kind) {
        guard closing == nil else { return }
        let isNew = kind != selected
        if !reduceMotion { plays[kind, default: 1] += 1 }
        onPick(kind)
        closing = Task {
            guard (try? await Task.sleep(for: .milliseconds(isNew && !reduceMotion ? 560 : 200))) != nil else { return }
            onDone()
        }
    }
}

/// The drawing of one type, in a box of 100 x 112.
private struct DraftKindArt: View {
    let kind: Draft.Kind
    let isOn: Bool
    /// Goes up to play the movement once.
    let play: Int
    let delay: Double

    private struct Pose { var first: CGFloat = 0, second: CGFloat = 0, opacity: Double = 1, arrow: CGFloat = 1 }

    /// Where the card starts, and how far it goes past its place.
    private var travel: (from: CGFloat, past: CGFloat) {
        switch kind {
        case .income: (-18, 6)
        case .transfer, .cardPayment: (20, -2)
        case .expense: (38, -4)
        }
    }

    var body: some View {
        KeyframeAnimator(initialValue: Pose(), trigger: play) { drawing($0) } keyframes: { _ in
            KeyframeTrack(\.first) {
                MoveKeyframe(travel.from)
                LinearKeyframe(travel.from, duration: delay)
                CubicKeyframe(travel.past, duration: 0.34)
                CubicKeyframe(0, duration: 0.18)
            }
            KeyframeTrack(\.second) {
                MoveKeyframe(travel.from)
                LinearKeyframe(travel.from, duration: delay + 0.16)
                CubicKeyframe(travel.past, duration: 0.34)
                CubicKeyframe(0, duration: 0.18)
            }
            KeyframeTrack(\.opacity) {
                MoveKeyframe(kind == .income ? 0 : 1)
                LinearKeyframe(kind == .income ? 0 : 1, duration: delay)
                LinearKeyframe(1, duration: 0.3)
            }
            KeyframeTrack(\.arrow) {
                MoveKeyframe(0)
                LinearKeyframe(0, duration: delay + 0.12)
                CubicKeyframe(1, duration: 0.5)
            }
        }
        .frame(width: 100, height: 112)
        .accessibilityHidden(true)
    }

    private func drawing(_ pose: Pose) -> some View {
        ZStack(alignment: .topLeading) {
            switch kind {
            case .expense:
                card(.appCardYellow, x: 27, y: 8, width: 46, arrow: [[(50, 28), (50, 15)], [(44.5, 20.5), (50, 15), (55.5, 20.5)]])
                    .offset(y: pose.first)
                pocket(x: 12, y: 38, scale: 1.19)
            case .income:
                card(.appCardBlue, x: 27, y: 2, width: 46, arrow: [[(50, 9), (50, 22)], [(44.5, 16.5), (50, 22), (55.5, 16.5)]])
                    .offset(y: pose.first).opacity(pose.opacity)
                pocket(x: 12, y: 38, scale: 1.19)
            case .transfer, .cardPayment:
                card(.appCardYellow, x: 4, y: 34, width: 34, arrow: []).offset(y: pose.first)
                card(.appCardBlue, x: 62, y: 34, width: 34, arrow: []).offset(y: pose.second)
                pocket(x: -3, y: 56, scale: 0.74)
                pocket(x: 55, y: 56, scale: 0.74)
                Path { p in
                    p.move(to: CGPoint(x: 27, y: 22))
                    p.addQuadCurve(to: CGPoint(x: 73, y: 22), control: CGPoint(x: 50, y: 2))
                    p.move(to: CGPoint(x: 64.5, y: 20.5))
                    p.addLine(to: CGPoint(x: 73, y: 22))
                    p.addLine(to: CGPoint(x: 75, y: 13.5))
                }
                .trim(from: 0, to: pose.arrow)
                .stroke(Color.appPrimary, style: StrokeStyle(lineWidth: 2.8, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: 100, height: 112, alignment: .topLeading)
    }

    private func card(_ color: Color, x: CGFloat, y: CGFloat, width: CGFloat, arrow: [[(CGFloat, CGFloat)]]) -> some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 6).fill(color).frame(width: width, height: width * 0.72).offset(x: x, y: y)
            ArtLines(lines: arrow).stroke(.white, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
        }
    }

    /// The pale one is opaque: the card goes behind it.
    private func pocket(x: CGFloat, y: CGFloat, scale: CGFloat) -> some View {
        ArtPocket(scale: scale, stitch: isOn ? .appStitch : .appPrimary, stitchWidth: 2.2, dash: [5, 4]) {
            PocketOutline().fill(Color.appBackground)
            PocketOutline().fill(Color.appPrimary.opacity(isOn ? 1 : 0.15))
        }
        .offset(x: x, y: y)
        .animation(.easeOut(duration: 0.3), value: isOn)
    }
}

/// The same drawing small and still, 30 x 33, for the type row of a draft card.
struct DraftKindIcon: View {
    let kind: Draft.Kind

    var body: some View {
        ZStack(alignment: .topLeading) {
            switch kind {
            case .expense:
                card(.appCardYellow, x: 8, y: 0.5, width: 14)
                arrow([[(15, 9), (15, 4)], [(12.5, 6.2), (15, 3.7), (17.5, 6.2)]])
                pocket(x: 3.5, y: 11.5, scale: 0.36)
            case .income:
                card(.appCardBlue, x: 8, y: 0.5, width: 14)
                arrow([[(15, 3.5), (15, 8.5)], [(12.5, 6.3), (15, 8.8), (17.5, 6.3)]])
                pocket(x: 3.5, y: 11.5, scale: 0.36)
            case .transfer, .cardPayment:
                card(.appCardYellow, x: 1.5, y: 10, width: 9.5)
                card(.appCardBlue, x: 19, y: 10, width: 9.5)
                pocket(x: -0.6, y: 16.5, scale: 0.215)
                pocket(x: 16.9, y: 16.5, scale: 0.215)
                Path { p in
                    p.move(to: CGPoint(x: 7, y: 5.5))
                    p.addQuadCurve(to: CGPoint(x: 22.5, y: 5), control: CGPoint(x: 15, y: -0.5))
                    p.move(to: CGPoint(x: 19.3, y: 5.4))
                    p.addLine(to: CGPoint(x: 22.8, y: 5.3))
                    p.addLine(to: CGPoint(x: 23, y: 1.8))
                }
                .stroke(Color.appPrimary, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }
        }
        .frame(width: 30, height: 33, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private func card(_ color: Color, x: CGFloat, y: CGFloat, width: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 2).fill(color).frame(width: width, height: width * 0.8).offset(x: x, y: y)
    }

    private func arrow(_ lines: [[(CGFloat, CGFloat)]]) -> some View {
        ArtLines(lines: lines).stroke(.white, style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
    }

    private func pocket(x: CGFloat, y: CGFloat, scale: CGFloat) -> some View {
        ArtPocket(scale: scale, stitch: .appStitch, stitchWidth: 4.5, dash: [8, 6]) { PocketOutline().fill(Color.appPrimary) }
            .offset(x: x, y: y)
    }
}

/// A pocket and its seam, drawn in 64 x 60 and scaled from its top left corner.
private struct ArtPocket<Fill: View>: View {
    let scale: CGFloat
    let stitch: Color
    let stitchWidth: CGFloat
    let dash: [CGFloat]
    @ViewBuilder let fill: Fill

    var body: some View {
        ZStack(alignment: .topLeading) {
            fill
            ArtLines(lines: [[(10, 10), (54, 10)]]).stroke(stitch, style: StrokeStyle(lineWidth: stitchWidth, lineCap: .round, dash: dash))
        }
        .frame(width: 64, height: 60)
        .scaleEffect(scale, anchor: .topLeading)
        .frame(width: 64 * scale, height: 60 * scale, alignment: .topLeading)
    }
}

private struct ArtLines: Shape {
    let lines: [[(CGFloat, CGFloat)]]

    func path(in rect: CGRect) -> Path {
        var p = Path()
        for line in lines { p.addLines(line.map { CGPoint(x: $0.0, y: $0.1) }) }
        return p
    }
}
