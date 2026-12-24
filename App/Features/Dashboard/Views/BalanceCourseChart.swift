import Charts
import SwiftUI

/// The balance so far as a solid line and where it goes until the period ends as a dashed one, from 0 up.
/// Sliding a finger sideways over it picks a day.
struct BalanceCourseChart: View {
    let course: BalanceCourse
    let isVisible: Bool

    private static let height: CGFloat = 116, top: CGFloat = 32, bottom: CGFloat = 24
    /// The point under the finger, nil when nothing is touched.
    @State private var picked: Int?
    @State private var hasDrawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tint: Color { course.runsOutAt == nil ? .appPrimary : .appWarning }
    private func share(_ point: Double) -> CGFloat { CGFloat(point / Double(course.end)) }

    var body: some View {
        let line = course.line
        let ceiling = max(line.map(\.y).max() ?? 0, 1) * 1.05
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                chart(line, ceiling: ceiling, size: size)
                dates(line, ceiling: ceiling, size: size)
            }
        }
        .frame(height: Self.height)
        .padding(.top, Self.top)
        .padding(.bottom, Self.bottom)
        .overlay(alignment: .topLeading) {
            if let picked { ChartBubble(title: title(picked), x: share(min(Double(picked), course.stop))) }
        }
        .overlay {
            GeometryReader { geo in
                Color.clear.contentShape(Rectangle())
                    .gesture(SidewaysPan(onMove: { x, _ in pick(x, width: geo.size.width) }, onEnd: { _ in picked = nil }))
            }
        }
        .onAppear { hasDrawn = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
        .accessibilityChartDescriptor(BalanceDescriptor(course: course, title: summary, money: full))
    }

    private func pick(_ x: CGFloat, width: CGFloat) {
        let point = min(max(Int((x / max(width, 1) * CGFloat(course.end)).rounded()), 0), Int(course.stop.rounded(.up)))
        guard point != picked else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        picked = point
    }

    // MARK: Words

    /// "12 Jan, Rp31,2 jt", or "Perkiraan 22 Jan, Rp9,6 jt" for a day still to come.
    private func title(_ point: Int) -> String {
        let day = TransactionDates.dayMonth.string(from: course.date(ofPoint: point))
        let isAhead = point > course.today
        let amount = isAhead ? max(course.balances[point], 0) : course.balances[point]
        let money = isVisible ? (amount < 0 ? "−Rp" : "Rp") + amount.abbreviatedRupiah() : "Rp" + hiddenAmount
        return (isAhead ? L("Perkiraan %@", day) : day) + ", " + money
    }

    private func full(_ amount: Double) -> String { isVisible ? amount.formattedAsCurrency() : "Rp" + hiddenAmount }

    private var summary: String {
        let now = full(course.balances[course.today])
        if let day = course.runsOutOn { return L("Saldo hari ini %1$@, perkiraan habis sekitar %2$@", now, TransactionDates.dayMonthLong.string(from: day)) }
        return L("Saldo hari ini %1$@, perkiraan sisa %2$@ di %3$@", now, full(course.left),
                 TransactionDates.dayMonthLong.string(from: course.date(ofPoint: course.end)))
    }

    // MARK: Line

    @ViewBuilder
    private func chart(_ line: [(x: Double, y: Double)], ceiling: Double, size: CGSize) -> some View {
        let todayX = size.width * share(Double(course.today))
        let todayY = size.height * (1 - line[course.today].y / ceiling)
        let isDrawn = hasDrawn || reduceMotion
        // on the last day the forecast would sit under today's dot
        let showsForecast = size.width * share(course.stop) - todayX >= 18
        let fade: Animation? = reduceMotion ? nil : .easeOut(duration: 0.25).delay(0.95)

        ZStack {
            // one curve, drawn whole and cut at today, so the two halves meet without a corner
            curve(line, ceiling: ceiling, area: .appText, from: 0).mask { side(before: todayX, of: size) }
            curve(line, ceiling: ceiling, area: tint, from: todayY / size.height).mask { side(after: todayX, of: size) }
        }
        .opacity(isDrawn ? 1 : 0).animation(fade, value: hasDrawn)

        Path { p in
            p.move(to: CGPoint(x: 0, y: size.height))
            p.addLine(to: CGPoint(x: size.width, y: size.height))
        }
        .stroke(Color.appBorder, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [0.1, 6]))

        curve(line, ceiling: ceiling, ink: tint, dash: [4.5, 7]).mask { side(after: todayX, of: size) }
            .opacity(isDrawn && showsForecast ? 1 : 0).animation(fade, value: hasDrawn)
        curve(line, ceiling: ceiling, ink: .appText)
            .mask { side(before: todayX, of: size).scaleEffect(x: isDrawn ? 1 : 0, anchor: .leading) }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.7).delay(0.25), value: hasDrawn)

        Group {
            if showsForecast {
                Circle().fill(Color.appBackground).stroke(tint, lineWidth: 3)
                    .frame(width: 10, height: 10)
                    .position(x: size.width * share(course.stop), y: size.height * (1 - (line.last?.y ?? 0) / ceiling))
            }
            dot(.appText).position(x: todayX, y: todayY)
        }
        .opacity(isDrawn ? 1 : 0).animation(fade, value: hasDrawn)

        if let picked {
            let point = picked < line.count ? line[picked] : line[line.count - 1]
            let x = size.width * share(point.x)
            Rectangle().fill(Color.appText.opacity(0.25)).frame(width: 1, height: size.height).position(x: x, y: size.height / 2)
            dot(picked > course.today ? tint : .appText).position(x: x, y: size.height * (1 - point.y / ceiling))
        }
    }

    private func dot(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 13, height: 13).padding(3).background(Color.appBackground, in: Circle())
    }

    /// The part of the plot before or after today, reaching past the outer edges so the round line is not cut.
    private func side(before x: CGFloat, of size: CGSize) -> some View {
        Rectangle().frame(width: x + 4, height: size.height + 8).position(x: x / 2 - 2, y: size.height / 2)
    }

    private func side(after x: CGFloat, of size: CGSize) -> some View {
        Rectangle().frame(width: size.width - x + 4, height: size.height + 8).position(x: (size.width + x) / 2 + 2, y: size.height / 2)
    }

    private func plot(_ line: [(x: Double, y: Double)], ceiling: Double, @ChartContentBuilder mark: @escaping (Double, Double) -> some ChartContent) -> some View {
        Chart(line, id: \.x) { mark($0.x, $0.y) }
            .chartXScale(domain: 0...Double(course.end))
            .chartYScale(domain: 0...ceiling)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
    }

    private func curve(_ line: [(x: Double, y: Double)], ceiling: Double, area: Color, from top: CGFloat) -> some View {
        plot(line, ceiling: ceiling) { x, y in
            AreaMark(x: .value("x", x), y: .value("y", y))
                .interpolationMethod(.monotone)
                .foregroundStyle(.linearGradient(colors: [area.opacity(0.16), area.opacity(0)], startPoint: UnitPoint(x: 0.5, y: min(top, 0.99)), endPoint: .bottom))
                .alignsMarkStylesWithPlotArea()
        }
    }

    private func curve(_ line: [(x: Double, y: Double)], ceiling: Double, ink: Color, dash: [CGFloat] = []) -> some View {
        plot(line, ceiling: ceiling) { x, y in
            LineMark(x: .value("x", x), y: .value("y", y))
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: dash))
                .foregroundStyle(ink)
        }
    }

    // MARK: Dates

    /// The first and last day at the edges, today under its dot (over it near the right edge), and the day the money runs out.
    /// Where two would touch, the day it runs out stays.
    @ViewBuilder
    private func dates(_ line: [(x: Double, y: Double)], ceiling: Double, size: CGSize) -> some View {
        let format = TransactionDates.dayMonth
        let label = size.height + 16
        let todayX = size.width * share(Double(course.today))
        let isAbove = size.width - todayX < 76
        let start = place(format.string(from: course.interval.start), at: 0, in: size.width)
        let end = place(format.string(from: course.date(ofPoint: course.end)), at: size.width, in: size.width)
        let today = place(L("Hari ini"), at: todayX, in: size.width)
        let out = course.runsOutOn.map { place(format.string(from: $0), at: size.width * share(course.stop), in: size.width) }
        let hidesToday = !isAbove && touches(today, out)

        if !(touches(start, out) || (!isAbove && !hidesToday && touches(start, today))) {
            text(start, .appTextSecondary).position(x: start.x, y: label)
        }
        if !touches(end, out) { text(end, .appTextSecondary).position(x: end.x, y: label) }
        if let out { text(out, .appWarning, weight: .medium).position(x: out.x, y: label) }
        if isAbove {
            // above whatever the line does behind the words
            let under = line.filter { abs(size.width * share($0.x) - today.x) <= today.width / 2 + 8 }.map(\.y).max() ?? 0
            text(today, .appText, weight: .medium)
                .position(x: today.x, y: size.height * (1 - max(under, line[course.today].y) / ceiling) - 18)
                .opacity(picked == nil && (hasDrawn || reduceMotion) ? 1 : 0)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.25).delay(0.95), value: hasDrawn)
        } else if !hidesToday {
            text(today, .appText, weight: .medium).position(x: today.x, y: label)
        }
    }

    private typealias Label = (text: String, x: CGFloat, width: CGFloat)

    /// Centred on `x`, but never outside the chart.
    private func place(_ text: String, at x: CGFloat, in width: CGFloat) -> Label {
        let own = ceil((text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: 12, weight: .medium)]).width)
        return (text, min(max(x, own / 2), width - own / 2), own)
    }

    private func touches(_ a: Label, _ b: Label?) -> Bool {
        guard let b else { return false }
        return abs(a.x - b.x) < (a.width + b.width) / 2 + 8
    }

    private func text(_ label: Label, _ color: Color, weight: Font.Weight = .regular) -> some View {
        Text(verbatim: label.text).font(.app(12, weight: weight)).foregroundStyle(color).lineLimit(1).fixedSize()
    }
}

/// The balances for VoiceOver's audio graph, the forecast as a series of its own.
private struct BalanceDescriptor: AXChartDescriptorRepresentable {
    let course: BalanceCourse
    let title: String
    let money: (Double) -> String

    func makeChartDescriptor() -> AXChartDescriptor {
        let last = Int(course.stop.rounded(.up))
        let days = AXNumericDataAxisDescriptor(title: L("Tanggal"), range: 0...Double(course.end), gridlinePositions: []) {
            TransactionDates.dayMonthLong.string(from: course.date(ofPoint: Int($0.rounded())))
        }
        let low = min(course.balances[...course.today].min() ?? 0, 0), high = max(course.balances.max() ?? 0, 1)
        let amounts = AXNumericDataAxisDescriptor(title: L("Saldo"), range: low...high, gridlinePositions: [], valueDescriptionProvider: money)
        let series = [(L("Saldo"), 0...course.today), (L("Perkiraan"), course.today...last)].map { name, points in
            AXDataSeriesDescriptor(name: name, isContinuous: true, dataPoints: points.map {
                AXDataPoint(x: Double($0), y: $0 > course.today ? max(course.balances[$0], 0) : course.balances[$0])
            })
        }
        return AXChartDescriptor(title: title, summary: nil, xAxis: days, yAxis: amounts, additionalAxes: [], series: series)
    }

    func updateChartDescriptor(_ descriptor: AXChartDescriptor) {
        let new = makeChartDescriptor()
        descriptor.title = new.title
        descriptor.xAxis = new.xAxis
        descriptor.yAxis = new.yAxis
        descriptor.series = new.series
    }
}
