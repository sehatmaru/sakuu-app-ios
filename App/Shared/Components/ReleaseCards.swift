import SwiftUI

extension View {
    /// `Font.app` at a size that follows the Text Size setting.
    func scaledFont(_ size: CGFloat, weight: Font.Weight = .regular) -> some View { modifier(ScaledFont(size: size, weight: weight)) }
}

private struct ScaledFont: ViewModifier {
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    let size: CGFloat
    let weight: Font.Weight

    func body(content: Content) -> some View { content.font(.app(size * scale, weight: weight)) }
}

/// What is new in one build: a card each, swiped sideways. One card alone fills the width.
/// Place it with 24 between it and the right edge: the row runs on to that edge, so the next card shows cut off there.
struct ReleaseCards: View {
    let cards: [ReleaseCard]
    /// In a sheet the cards are wider, one grey lighter in dark, and also run to the left edge.
    var inSheet = false

    private static let margin: CGFloat = 24

    var body: some View {
        if cards.count == 1 {
            card(cards[0])
        } else {
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(cards.indices, id: \.self) { card(cards[$0]).frame(width: inSheet ? 224 : 208) }
                }
                // every card as tall as the tallest
                .fixedSize(horizontal: false, vertical: true)
                .scrollTargetLayout()
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.trailing, Self.margin, for: .scrollContent)
            .contentMargins(.leading, inSheet ? Self.margin : 0, for: .scrollContent)
            .padding(.trailing, -Self.margin)
            .padding(.leading, inSheet ? -Self.margin : 0)
        }
    }

    private func card(_ card: ReleaseCard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let icon = card.icon, UIImage(systemName: icon) != nil {
                Image(systemName: icon).font(.system(size: 22)).foregroundStyle(Color.appPrimaryText)
                    .frame(width: 26, height: 26)
                    .accessibilityHidden(true)
            }
            Spacer(minLength: 18)
            Text(verbatim: card.title).scaledFont(16, weight: .semibold).foregroundStyle(Color.appText)
            if let detail = card.detail, !detail.isEmpty {
                Text(verbatim: detail).scaledFont(14).foregroundStyle(Color.appTextSecondary).padding(.top, 3)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 152, maxHeight: .infinity, alignment: .leading)
        .background(inSheet ? Color.appSheetField : .appFill, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The pocket with a note sticking out, for "Yang baru". No face: that belongs to `PocketFace` alone.
struct ReleasePocket: View {
    /// 0 = the note is hidden in the pocket, 1 = out; a spring may go past 1.
    var paper: CGFloat = 1
    var width: CGFloat = 44

    var body: some View {
        ZStack(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 3.5).fill(Color.appPaper)
                    .frame(width: 26, height: 34).offset(x: 9, y: 2)
                Path { p in
                    for y in [10.0, 16] {
                        p.move(to: CGPoint(x: 14.5, y: y))
                        p.addLine(to: CGPoint(x: 29.5, y: y))
                    }
                }
                .stroke(Color.appPaperLine, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            }
            .offset(y: 26 * (1 - paper))
            // the pocket narrows towards the bottom, so a hidden note would show at its corners
            .mask(alignment: .top) { Rectangle().frame(height: 48).offset(y: -8) }
            Path { p in
                p.move(to: CGPoint(x: 4, y: 22))
                p.addLine(to: CGPoint(x: 40, y: 22))
                p.addQuadCurve(to: CGPoint(x: 44, y: 26), control: CGPoint(x: 44, y: 22))
                p.addLine(to: CGPoint(x: 44, y: 43))
                p.addArc(center: .zero, radius: 1, startAngle: .zero, endAngle: .degrees(180), clockwise: false,
                         transform: CGAffineTransform(translationX: 22, y: 43).scaledBy(x: 22, y: 21))
                p.addLine(to: CGPoint(x: 0, y: 26))
                p.addQuadCurve(to: CGPoint(x: 4, y: 22), control: CGPoint(x: 0, y: 22))
            }
            .fill(Color.appBrand)
            Path { p in
                p.move(to: CGPoint(x: 6, y: 28.5))
                p.addLine(to: CGPoint(x: 38, y: 28.5))
            }
            .stroke(Color.appStitch, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [4, 3]))
        }
        .frame(width: 44, height: 66, alignment: .topLeading)
        .scaleEffect(width / 44, anchor: .topLeading)
        .frame(width: width, height: width * 1.5, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}
