import SwiftUI

/// One budget as a pocket: full while nothing is spent, empty once the limit is reached.
struct BudgetPocket: View {
    /// nil leaves the icon out, for small pockets.
    var icon: String?
    /// What is left, 0...1; nil draws an empty dashed outline, for a budget without an amount.
    let left: Double?
    let color: Color
    var width: CGFloat = 66
    /// How long the level takes to move to a new value.
    var duration: Double = 0.5
    /// A filled grey pocket: nothing chosen yet, or a category without a budget.
    var isPlain = false
    /// The grey of a plain pocket. On a sheet it needs `appSheetField`: in dark `appFill` is the sheet's own colour.
    var plainFill = Color.appFill
    /// What was left before one expense, 0...1: the part it took stays visible as a paler band above the level.
    var usedFrom: Double?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if isPlain { face(ink: .appTextSecondary, stitch: .appBorder, fill: plainFill) }
            Group {
                face(ink: color, stitch: color.opacity(0.55), fill: color.opacity(0.13))
                PocketOutline().fill(color.opacity(0.3))
                    .mask(alignment: .bottom) { Rectangle().frame(height: level(usedFrom ?? 0)) }
                    .opacity(usedFrom == nil ? 0 : 1)
                // the same pocket in full colour, cut off at the level, so the icon stays readable where the level crosses it
                face(ink: .white, stitch: .white.opacity(0.6), fill: color)
                    .mask(alignment: .bottom) { Rectangle().frame(height: level(left ?? 0)) }
            }
            // kept while there is no amount, so the level rises from empty with the first one
            .opacity(left == nil || isPlain ? 0 : 1)
            if left == nil, !isPlain {
                PocketOutline().stroke(Color.appBorder, style: StrokeStyle(lineWidth: 1.6 * max(66 / width, 1), lineCap: .round, dash: [5, 4]))
                symbol(.appTextTertiary)
            }
        }
        .animation(reduceMotion ? nil : .settle(duration), value: left)
        .frame(width: 64, height: 60)
        .scaleEffect(width / 64)
        .frame(width: width, height: width * 60 / 64)
        .accessibilityHidden(true)
    }

    private func level(_ value: Double) -> CGFloat { 2 + 56 * min(max(value, 0), 1) }

    private func face(ink: Color, stitch: Color, fill: Color) -> some View {
        ZStack {
            PocketOutline().fill(fill)
            Path { p in
                p.move(to: CGPoint(x: 9, y: 9.5))
                p.addLine(to: CGPoint(x: 55, y: 9.5))
            }
            .stroke(stitch, style: StrokeStyle(lineWidth: 1.9, lineCap: .round, dash: [5, 4]))
            symbol(ink)
        }
    }

    @ViewBuilder
    private func symbol(_ ink: Color) -> some View {
        if let icon {
            Image(systemName: icon).font(.system(size: 21)).foregroundStyle(ink)
                .frame(width: 26, height: 26)
                .position(x: 32, y: 32)
        }
    }
}

/// The pocket's shape, drawn in a box of 64 x 60 and scaled to the frame.
struct PocketOutline: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 5, y: 2))
        p.addLine(to: CGPoint(x: 59, y: 2))
        p.addQuadCurve(to: CGPoint(x: 63, y: 6), control: CGPoint(x: 63, y: 2))
        p.addLine(to: CGPoint(x: 63, y: 28))
        p.addArc(center: .zero, radius: 1, startAngle: .zero, endAngle: .degrees(180), clockwise: false,
                 transform: CGAffineTransform(translationX: 32, y: 28).scaledBy(x: 31, y: 30))
        p.addLine(to: CGPoint(x: 1, y: 6))
        p.addQuadCurve(to: CGPoint(x: 5, y: 2), control: CGPoint(x: 1, y: 2))
        p.closeSubpath()
        return p.applying(CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: rect.width / 64, y: rect.height / 60))
    }
}
