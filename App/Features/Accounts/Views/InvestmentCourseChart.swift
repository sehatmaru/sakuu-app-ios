import Charts
import SwiftUI

/// The value of one investment wallet over its whole history, against the capital put in. Sliding a finger sideways over it
/// reads a point.
struct InvestmentCourseChart: View {
    let points: [InvestmentSeries.Point]
    @State private var picked: Int?

    private static let height: CGFloat = 116

    /// nil when there is no line to draw. Of changes on the same day the last one counts.
    init?(series: InvestmentSeries) {
        points = series.points.reduce(into: []) { list, point in
            if let last = list.last, Calendar.current.isDate(last.date, inSameDayAs: point.date) { list.removeLast() }
            list.append(point)
        }
        guard points.count >= 2 else { return nil }
    }

    private func short(_ amount: Double) -> String {
        "Rp" + amount.abbreviatedRupiah().replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    /// Where a point sits, as a share of the width.
    private func share(_ index: Int) -> CGFloat {
        let first = points[0].date, last = points[points.count - 1].date
        return points[index].date.timeIntervalSince(first) / last.timeIntervalSince(first)
    }

    var body: some View {
        let last = points.count - 1
        let dot = picked ?? last
        let bounds = InvestmentSeries(points: points).valueBounds
        VStack(spacing: 8) {
            GeometryReader { geo in
                let size = geo.size
                let y = { (value: Double) -> CGFloat in size.height * (bounds.upperBound - value) / (bounds.upperBound - bounds.lowerBound) }
                lines(bounds)
                capitalLabel(size: size, y: y)
                if picked != nil {
                    Rectangle().fill(Color.appText.opacity(0.25)).frame(width: 1, height: size.height)
                        .position(x: size.width * share(dot), y: size.height / 2)
                }
                Circle().fill(Color.appText).frame(width: 13, height: 13).padding(3)
                    .background(Color.appBackground, in: Circle())
                    .position(x: size.width * share(dot), y: y(points[dot].value))
            }
            .frame(height: Self.height)
            HStack {
                Text(TransactionDates.dayName(points[0].date, weekday: false)).foregroundStyle(Color.appTextSecondary)
                Spacer()
                Text(TransactionDates.dayName(points[last].date, weekday: false)).fontWeight(.medium).foregroundStyle(Color.appText)
            }
            .font(.app(12))
        }
        .overlay(alignment: .topLeading) {
            if let picked {
                ChartBubble(title: TransactionDates.dayMonth.string(from: points[picked].date) + ", " + short(points[picked].value), x: share(picked))
                    .offset(y: -28)
            }
        }
        .overlay {
            GeometryReader { geo in
                Color.clear.contentShape(Rectangle())
                    .gesture(SidewaysPan(onMove: { x, _ in pick(x / max(geo.size.width, 1)) }, onEnd: { _ in picked = nil }))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Grafik nilai dan modal"))
        .accessibilityValue(short(points[last].value) + ", " + L("Modal %@", short(points[last].capital)))
    }

    private func pick(_ x: CGFloat) {
        guard let nearest = points.indices.min(by: { abs(share($0) - x) < abs(share($1) - x) }), nearest != picked else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        picked = nearest
    }

    private func lines(_ bounds: ClosedRange<Double>) -> some View {
        Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                AreaMark(x: .value("x", point.date), yStart: .value("y", bounds.lowerBound), yEnd: .value("y", point.value))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(.linearGradient(colors: [Color.appText.opacity(0.16), Color.appText.opacity(0)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("x", point.date), y: .value("y", point.capital), series: .value("s", "modal"))
                    .foregroundStyle(Color.appTextTertiary)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.1, 6]))
                LineMark(x: .value("x", point.date), y: .value("y", point.value), series: .value("s", "nilai"))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(Color.appText)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
        }
        .chartXScale(domain: points[0].date...points[points.count - 1].date)
        .chartYScale(domain: bounds)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
    }

    /// Today's capital, on the left while it never changed and at the end of its line when it did. It sits above the line,
    /// or under it when the value runs closer than 18 there.
    private func capitalLabel(size: CGSize, y: @escaping (Double) -> CGFloat) -> some View {
        let last = points[points.count - 1]
        let isFlat = points.allSatisfy { abs($0.capital - last.capital) < 1 }
        let lineY = y(last.capital)
        // the value over the part of the width the label covers
        let near = points.indices.filter { isFlat ? share($0) <= 0.35 : share($0) >= 0.65 }.map { y(points[$0].value) }
        let isAboveTaken = near.contains { $0 < lineY + 1 && $0 > lineY - 18 }
        let isBelow = (isAboveTaken || lineY < 18) && lineY + 20 < size.height
        return Text(L("Modal %@", short(last.capital)))
            .font(.app(12)).foregroundStyle(Color.appTextSecondary).lineLimit(1)
            .frame(width: size.width, height: 16, alignment: isFlat ? .leading : .trailing)
            .offset(y: isBelow ? lineY + 4 : lineY - 20)
    }
}
