import SwiftUI

/// The four tab icons, drawn on a 24 grid: one shape with a seam of exactly three stitches. On, the shape is filled and
/// the seam is cut out of it, so whatever lies behind the icon shows through.
struct TabIcon: View {
    enum Kind: CaseIterable { case home, transactions, budget, profile }

    let kind: Kind
    var isActive = false
    var size: CGFloat = 25

    var body: some View {
        let unit = size / 24
        let outline = StrokeStyle(lineWidth: 1.7 * unit, lineCap: .round, lineJoin: .round)
        let seam = kind.seam
        let length = seam.to - seam.from
        ZStack {
            if isActive { TabIconShape(data: kind.outline).fill() }
            TabIconShape(data: kind.outline).stroke(style: outline)
            Group {
                TabIconShape(data: "M \(seam.from) \(seam.y) L \(seam.to) \(seam.y)")
                    .stroke(style: StrokeStyle(lineWidth: 1.5 * unit, dash: [length * 0.245 * unit, length * 0.1325 * unit]))
                if kind == .transactions {
                    TabIconShape(data: "M 8.7 11.3 L 15.3 11.3 M 8.7 14.7 L 12.3 14.7").stroke(style: outline)
                }
            }
            .blendMode(isActive ? .destinationOut : .normal)
        }
        .compositingGroup()
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The profile photo in the shape of the budget pocket.
struct TabPhoto: View {
    let image: UIImage
    var isActive = false
    var size: CGFloat = 25

    var body: some View {
        let pocket = TabIconShape(data: TabIcon.Kind.budget.outline)
        Image(uiImage: image).resizable().scaledToFill()
            .frame(width: size, height: size)
            .clipShape(pocket)
            .overlay {
                pocket.stroke(isActive ? Color.appPrimaryText : Color.appTextSecondary.opacity(0.5),
                              style: StrokeStyle(lineWidth: isActive ? 2 : 1, lineJoin: .round))
            }
            .accessibilityHidden(true)
    }
}

private extension TabIcon.Kind {
    var outline: String {
        switch self {
        case .home:
            "M 4.2 10.6 L 10.9 4.7 C 11.526 4.14 12.474 4.14 13.1 4.7 L 19.8 10.6 L 19.8 16.6 C 19.8 18.809 18.009 20.6 15.8 20.6 L 8.2 20.6 C 5.991 20.6 4.2 18.809 4.2 16.6 Z"
        case .transactions:
            "M 5.3 5.2 C 5.3 4.261 6.061 3.5 7 3.5 L 17 3.5 C 17.939 3.5 18.7 4.261 18.7 5.2 L 18.7 20.5 L 16.2 18.8 L 14.1 20.5 L 12 18.8 L 9.9 20.5 L 7.8 18.8 L 5.3 20.5 Z"
        case .budget:
            "M 5 4.3 L 19 4.3 C 19.828 4.3 20.5 4.972 20.5 5.8 L 20.5 11.7 C 20.5 16.505 16.694 20.4 12 20.4 C 7.306 20.4 3.5 16.505 3.5 11.7 L 3.5 5.8 C 3.5 4.972 4.172 4.3 5 4.3 Z"
        case .profile:
            "M 12 3.3 C 14.099 3.3 15.8 5.001 15.8 7.1 C 15.8 9.199 14.099 10.9 12 10.9 C 9.901 10.9 8.2 9.199 8.2 7.1 C 8.2 5.001 9.901 3.3 12 3.3 Z M 9.8 13.7 L 14.2 13.7 C 17.072 13.7 19.4 16.028 19.4 18.9 L 19.4 19.5 C 19.4 20.163 18.863 20.7 18.2 20.7 L 5.8 20.7 C 5.137 20.7 4.6 20.163 4.6 19.5 L 4.6 18.9 C 4.6 16.028 6.928 13.7 9.8 13.7 Z"
        }
    }

    var seam: (from: CGFloat, to: CGFloat, y: CGFloat) {
        switch self {
        case .home: (7.9, 16.1, 13)
        case .transactions: (8.5, 15.5, 7.5)
        case .budget: (7, 17, 8)
        case .profile: (8.5, 15.5, 17.3)
        }
    }
}

/// Path data on the 24 grid with absolute M, L, C and Z only, every part separated by a space.
private struct TabIconShape: Shape {
    let data: String

    func path(in rect: CGRect) -> Path {
        var path = Path()
        var parts = data.split(separator: " ")[...]
        func point() -> CGPoint {
            let xy = parts.prefix(2).map { CGFloat(Double($0) ?? 0) }
            parts = parts.dropFirst(2)
            return CGPoint(x: rect.minX + xy[0] * rect.width / 24, y: rect.minY + xy[1] * rect.height / 24)
        }
        while let command = parts.popFirst() {
            switch command {
            case "M": path.move(to: point())
            case "L": path.addLine(to: point())
            case "C":
                let first = point(), second = point()
                path.addCurve(to: point(), control1: first, control2: second)
            default: path.closeSubpath()
            }
        }
        return path
    }
}
