import Charts
import SwiftUI

/// The total of one budget growing over its period, against its limit. Sliding a finger sideways over it picks a day.
struct BudgetCourseChart: View {
    let course: BudgetCourse
    let isEstimate: Bool
    let isVisible: Bool
    /// The day under the finger, nil when nothing is touched.
    @Binding var picked: Int?

    private static let top: CGFloat = 34, bottom: CGFloat = 26
    @State private var bubbleWidth: CGFloat = 0
    @State private var startWidth: CGFloat = 0

    private func short(_ amount: Double) -> String {
        "Rp" + (isVisible ? amount.abbreviatedRupiah().replacingOccurrences(of: " ", with: "\u{00A0}") : hiddenAmount)
    }

    var body: some View {
        let line = course.line
        let ceiling = max(course.spent, course.limit, 1) * 1.05
        let day = picked.map { min($0, course.lastDay) }
        VStack(spacing: 0) {
            chart(line, ceiling: ceiling, day: day)
                .padding(.top, Self.top)
            dates.frame(height: Self.bottom, alignment: .bottom)
        }
        .frame(height: 176)
        .overlay(alignment: .topLeading) { if let day { bubble(day) } }
        .overlay {
            GeometryReader { geo in
                Color.clear.contentShape(Rectangle())
                    .gesture(SidewaysPan(onMove: { x, _ in pick(x, width: geo.size.width) }, onEnd: { _ in picked = nil }))
            }
        }
    }

    private func pick(_ x: CGFloat, width: CGFloat) {
        let day = min(max(Int(x / max(width, 1) * CGFloat(course.dayCount)), 0), course.lastDay)
        guard day != picked else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        picked = day
    }

    // MARK: Line

    private func chart(_ line: [Double], ceiling: Double, day: Int?) -> some View {
        // each day sits in the middle of its slot; the line starts at 0 on the period's edge
        let points = [(x: 0.0, y: 0.0)] + line.enumerated().map { (x: Double($0.offset) + 0.5, y: $0.element) }
        let tint: Color = course.isOver ? .appError : .appText
        let limitAt = 1 - course.limit / ceiling
        let ink = course.isOver
            ? [Gradient.Stop(color: .appError, location: limitAt), Gradient.Stop(color: .appText, location: limitAt)]
            : [Gradient.Stop(color: .appText, location: 0), Gradient.Stop(color: .appText, location: 1)]
        let dot = day ?? course.lastDay
        let crossesEarly = line.prefix(course.dayCount * 3 / 5).contains { $0 > course.limit + 0.5 }
        return Chart {
            ForEach(points, id: \.x) { point in
                AreaMark(x: .value("x", point.x), y: .value("y", point.y))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(.linearGradient(colors: [tint.opacity(0.16), tint.opacity(0)], startPoint: .top, endPoint: .bottom))
                    .alignsMarkStylesWithPlotArea()
            }
            RuleMark(y: .value("limit", course.limit))
                .lineStyle(StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.1, 6]))
                .foregroundStyle(Color.appBorder)
                // a line that goes over early would run through the words: they move below the limit, to the right
                .annotation(position: crossesEarly ? .bottom : .top, alignment: crossesEarly ? .trailing : .leading, spacing: crossesEarly ? 11 : 5) {
                    Text(isEstimate ? L("Budget %@, perkiraan", short(course.limit)) : L("Budget %@", short(course.limit)))
                        .font(.app(12)).foregroundStyle(Color.appTextSecondary).fixedSize()
                }
            ForEach(points, id: \.x) { point in
                LineMark(x: .value("x", point.x), y: .value("y", point.y))
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(.linearGradient(stops: ink, startPoint: .top, endPoint: .bottom))
                    .alignsMarkStylesWithPlotArea()
            }
            if day != nil {
                RuleMark(x: .value("x", Double(dot) + 0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1))
                    .foregroundStyle(Color.appText.opacity(0.25))
            }
            PointMark(x: .value("x", Double(dot) + 0.5), y: .value("y", line[dot]))
                .symbol {
                    Circle().fill(course.totals[dot] > course.limit ? Color.appError : .appText)
                        .frame(width: 13, height: 13)
                        .padding(3)
                        .background(Color.appBackground, in: Circle())
                }
        }
        .chartXScale(domain: 0...Double(course.dayCount))
        .chartYScale(domain: 0...ceiling)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
    }

    // MARK: Labels

    /// Where a day sits, as a share of the width.
    private func share(_ day: Int) -> CGFloat { (CGFloat(day) + 0.5) / CGFloat(course.dayCount) }

    /// The first day on the left, today or the last day under the end of the line.
    private var dates: some View {
        GeometryReader { geo in
            let end = geo.size.width * share(course.lastDay)
            ZStack(alignment: .bottomLeading) {
                Text(TransactionDates.dayMonth.string(from: course.interval.start))
                    .foregroundStyle(Color.appTextSecondary)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { startWidth = $0 }
                    .opacity(end < startWidth + 40 ? 0 : 1)
                Text(course.isRunning ? L("Hari ini") : TransactionDates.dayMonth.string(from: course.date(ofDay: course.lastDay)))
                    .fontWeight(.medium)
                    .foregroundStyle(Color.appText)
                    .alignmentGuide(.leading) { -min(max(end - $0.width / 2, 0), geo.size.width - $0.width) }
            }
            .font(.app(12))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
    }

    /// "14 Des, Rp5,7 jt" and what was bought that day.
    private func bubble(_ day: Int) -> some View {
        let names = course.transactions(onDay: day).map { $0.shortName ?? Lx("Transaksi", en: "Transaction") }
        let detail = names.count > 2 ? L("%@ dan %lld lainnya", names[0], names.count - 1) : names.joined(separator: ", ")
        return GeometryReader { geo in
            VStack(spacing: 0) {
                Text(TransactionDates.dayMonth.string(from: course.date(ofDay: day)) + ", " + short(course.totals[day]))
                    .font(.app(13)).monospacedDigit()
                if !detail.isEmpty { Text(detail).font(.app(12)).opacity(0.7) }
            }
            .lineLimit(1)
            .foregroundStyle(Color.appBackground)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.appText, in: RoundedRectangle(cornerRadius: 12))
            .frame(maxWidth: 260)
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { bubbleWidth = $0 }
            .offset(x: min(max(geo.size.width * share(day) - bubbleWidth / 2, 0), geo.size.width - bubbleWidth), y: -10)
        }
        .allowsHitTesting(false)
    }
}
