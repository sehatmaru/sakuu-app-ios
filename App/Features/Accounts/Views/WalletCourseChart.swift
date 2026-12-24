import Charts
import SwiftUI

/// One wallet over time: an investment's value since it began, against the capital put in, or any other wallet's balance over
/// the last 30 days, a card's against its limit. Sliding a finger sideways over it reads a point.
struct WalletCourseChart: View {
    private struct Point {
        let date: Date
        let value: Double
        /// Where the line runs: rounded off for a daily balance, never a figure to show.
        let drawn: Double
        /// The dotted line: capital, or a card's limit.
        var reference: Double?
    }

    private let points: [Point]
    private let bounds: ClosedRange<Double>
    /// The shade fills between the line and this.
    private let base: Double
    private let referenceName: (String) -> String
    private let label: String
    @State private var picked: Int?

    private static let height: CGFloat = 116

    /// nil when there is no line to draw. Of changes on the same day the last one counts.
    init?(series: InvestmentSeries) {
        let changes: [InvestmentSeries.Point] = series.points.reduce(into: []) { list, point in
            if let last = list.last, Calendar.current.isDate(last.date, inSameDayAs: point.date) { list.removeLast() }
            list.append(point)
        }
        guard changes.count >= 2 else { return nil }
        points = changes.map { Point(date: $0.date, value: $0.value, drawn: $0.value, reference: $0.capital) }
        // room above the capital line for its name
        let range = InvestmentSeries(points: changes).valueBounds, capital = changes.map(\.capital).max() ?? 0
        let low = range.lowerBound, room = 22 / Self.height
        bounds = low...max(range.upperBound, low + (capital - low) / (1 - room))
        base = bounds.lowerBound
        referenceName = { L("Modal %@", $0) }
        label = L("Grafik nilai dan modal")
    }

    init(course: WalletCourse, account: Account) {
        let limit = account.isCreditCard ? account.creditLimit.flatMap { $0 > 0 ? $0 : nil } : nil
        let line = Smoothing.gauss(course.balances)
        points = course.dates.indices.map { Point(date: course.dates[$0], value: course.balances[$0], drawn: line[$0], reference: limit) }
        // zero always shows, with room for the line's width, the dot and the limit's name
        let all = line + course.balances + [0, limit ?? 0]
        let low = all.min() ?? 0, high = all.max() ?? 0, span = max(high - low, 1)
        let room = (top: limit == nil ? 8.0 : 22, bottom: 8.0)
        let perPoint = span / (Self.height - room.top - room.bottom)
        bounds = (low - room.bottom * perPoint)...(high + room.top * perPoint)
        base = 0
        referenceName = { L("Limit %@", $0) }
        label = account.isCreditCard ? L("Grafik utang") : L("Grafik saldo")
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
        VStack(spacing: 8) {
            GeometryReader { geo in
                let size = geo.size
                let y = { (value: Double) -> CGFloat in size.height * (bounds.upperBound - value) / (bounds.upperBound - bounds.lowerBound) }
                lines
                referenceLabel(size: size, y: y)
                if picked != nil {
                    Rectangle().fill(Color.appText.opacity(0.25)).frame(width: 1, height: size.height)
                        .position(x: size.width * share(dot), y: size.height / 2)
                }
                Circle().fill(Color.appText).frame(width: 13, height: 13).padding(3)
                    .background(Color.appBackground, in: Circle())
                    .position(x: size.width * share(dot), y: y(points[dot].drawn))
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
        .accessibilityLabel(label)
        .accessibilityValue([short(points[last].value), points[last].reference.map { referenceName(short($0)) }].compactMap { $0 }.joined(separator: ", "))
    }

    private func pick(_ x: CGFloat) {
        guard let nearest = points.indices.min(by: { abs(share($0) - x) < abs(share($1) - x) }), nearest != picked else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        picked = nearest
    }

    /// Dark at the line, gone at `base`, on either side of it.
    private var shade: LinearGradient {
        let place = { (value: Double) in (bounds.upperBound - value) / (bounds.upperBound - bounds.lowerBound) }
        let drawn = points.map(\.drawn), end = place(base), ink = Color.appText.opacity(0.16)
        return LinearGradient(stops: [.init(color: ink, location: min(place(drawn.max() ?? 0), end)), .init(color: Color.appText.opacity(0), location: end),
                                      .init(color: ink, location: max(place(drawn.min() ?? 0), end))], startPoint: .top, endPoint: .bottom)
    }

    private var lines: some View {
        Chart {
            ForEach(Array(points.enumerated()), id: \.offset) { _, point in
                AreaMark(x: .value("x", point.date), yStart: .value("y", base), yEnd: .value("y", point.drawn))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(shade)
                    .alignsMarkStylesWithPlotArea()
                if let reference = point.reference {
                    LineMark(x: .value("x", point.date), y: .value("y", reference), series: .value("s", "batas"))
                        .foregroundStyle(Color.appTextTertiary)
                        .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.1, 6]))
                }
                LineMark(x: .value("x", point.date), y: .value("y", point.drawn), series: .value("s", "nilai"))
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

    /// Today's capital or limit, on the left while it never changed and at the end of its line when it did. It sits above
    /// the line, or under it when the value runs closer than 18 there.
    @ViewBuilder private func referenceLabel(size: CGSize, y: @escaping (Double) -> CGFloat) -> some View {
        if let current = points[points.count - 1].reference {
            let isFlat = points.allSatisfy { abs(($0.reference ?? current) - current) < 1 }
            let lineY = y(current)
            // the value over the part of the width the label covers
            let near = points.indices.filter { isFlat ? share($0) <= 0.35 : share($0) >= 0.65 }.map { y(points[$0].drawn) }
            let isAboveTaken = near.contains { $0 < lineY + 1 && $0 > lineY - 18 }
            let isBelow = (isAboveTaken || lineY < 18) && lineY + 20 < size.height
            Text(referenceName(short(current)))
                .font(.app(12)).foregroundStyle(Color.appTextSecondary).lineLimit(1)
                .frame(width: size.width, height: 16, alignment: isFlat ? .leading : .trailing)
                .offset(y: isBelow ? lineY + 4 : lineY - 20)
        }
    }
}
