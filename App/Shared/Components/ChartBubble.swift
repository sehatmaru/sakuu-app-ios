import SwiftUI

/// The dark label over a chart while a finger slides over it. It follows `x` (a share of the width) and stays inside the chart.
struct ChartBubble: View {
    let title: String
    var detail = ""
    let x: CGFloat

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                Text(title).font(.app(13)).monospacedDigit()
                if !detail.isEmpty { Text(detail).font(.app(12)).opacity(0.7) }
            }
            .lineLimit(1)
            .foregroundStyle(Color.appBackground)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.appText, in: RoundedRectangle(cornerRadius: 12))
            .frame(maxWidth: 260)
            .fixedSize()
            .alignmentGuide(.leading) { -min(max(geo.size.width * x - $0.width / 2, 0), geo.size.width - $0.width) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .offset(y: -10)
        }
        .allowsHitTesting(false)
    }
}
