import Charts
import SwiftUI

// The parts of the Statistik page. What they show is worked out in `PeriodRecap`.

// MARK: - Verdict

/// The pocket beside the verdict. It says nothing about the financial health score.
struct RecapFace: View {
    let verdict: PeriodRecap.Verdict
    @State private var isShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let (level, color): (FinancialHealth.Level?, Color?) = switch verdict {
        case .saved: (.healthy, .appPrimary)
        case .overspent: (.attention, .appWarning)
        case .same, .first: (.fair, .appPrimary)
        case .tooEarly, .nothingBefore: (nil, nil)
        }
        let isShown = isShown || reduceMotion
        PocketDrawing(level: level, stage: 3, size: 62, color: color)
            .scaleEffect(isShown ? 1 : 0.8)
            .opacity(isShown ? 1 : 0)
            .onAppear { withAnimation(.spring(duration: 0.5, bounce: 0.4).delay(0.1)) { self.isShown = true } }
            .accessibilityHidden(true)
    }
}

// MARK: - Chart

/// Spending adding up over the period, and the whole period before it as a dashed line. A finger moved sideways picks a day.
struct RecapChart: View {
    let recap: PeriodRecap
    let isVisible: Bool

    private static let top: CGFloat = 40, bottom: CGFloat = 26
    @State private var picked: Int?
    @State private var startWidth: CGFloat = 0
    /// The line draws itself once per period.
    @State private var hasDrawn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var money: StatistikMoney { StatistikMoney(isVisible: isVisible) }
    private var previous: [Double] { recap.previousLine ?? [] }
    /// The longer period sets the width.
    private var days: Int { max(recap.dayCount, previous.count, 2) }
    private var lastDay: Int { max(recap.line.count - 1, 0) }
    private var ceiling: Double { max(recap.line.last ?? 0, previous.last ?? 0, 1) * 1.04 }
    private var tint: Color { recap.isOverspent ? .appWarning : .appPrimary }
    private var previousName: String { recap.isRunning ? L("Periode lalu") : L("Sebelumnya") }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in plot(geo.size) }.padding(.top, Self.top)
            dates.frame(height: Self.bottom, alignment: .bottom)
        }
        .frame(height: 206)
        .overlay(alignment: .topLeading) { if let picked { bubble(picked) } }
        .overlay {
            GeometryReader { geo in
                Color.clear.contentShape(Rectangle())
                    .gesture(SidewaysPan(onMove: { x, _ in pick(x, width: geo.size.width) }, onEnd: { _ in picked = nil }))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(summary)
        .accessibilityChartDescriptor(RecapDescriptor(recap: recap, title: summary, previousName: previousName, money: money.full))
    }

    /// "Grafik pengeluaran kumulatif, Rp5.640.000, Periode lalu Rp6.406.000": the earlier figure covers the same number of days.
    private var summary: String {
        [L("Grafik pengeluaran kumulatif"), money.full(recap.expense), recap.compares ? previousName + " " + money.full(recap.previousExpense) : nil]
            .compactMap { $0 }.joined(separator: ", ")
    }

    private func date(_ day: Int) -> String {
        TransactionDates.dayMonth.string(from: Calendar.current.date(byAdding: .day, value: day, to: recap.interval.start) ?? recap.interval.start)
    }

    private func pick(_ x: CGFloat, width: CGFloat) {
        let day = min(max(Int(x / max(width, 1) * CGFloat(days)), 0), max(lastDay, previous.count - 1))
        guard day != picked else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        picked = day
    }

    /// Where a day sits, as a share of the width.
    private func share(_ day: Int) -> CGFloat { (CGFloat(day) + 0.5) / CGFloat(days) }

    // MARK: Lines

    private func plot(_ size: CGSize) -> some View {
        func point(_ day: Int, _ value: Double) -> CGPoint { CGPoint(x: size.width * share(day), y: size.height * (1 - value / ceiling)) }
        let isDrawn = hasDrawn || reduceMotion
        let day = picked ?? lastDay
        return ZStack(alignment: .topLeading) {
            if !previous.isEmpty {
                curve(previous, .appTextTertiary, StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 6]), isFilled: false)
                previousLabel(size)
            }
            curve(recap.line, tint, StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round), isFilled: true)
                .mask { Rectangle().padding(-4).scaleEffect(x: isDrawn ? 1 : 0, anchor: .leading) }
            if picked != nil {
                Rectangle().fill(Color.appText.opacity(0.25)).frame(width: 1, height: size.height)
                    .position(x: size.width * share(day), y: size.height / 2)
            }
            if recap.line.indices.contains(day) {
                Circle().fill(tint).frame(width: 13, height: 13).padding(3).background(Color.appBackground, in: Circle())
                    .position(point(day, recap.line[day]))
                    .opacity(isDrawn ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.2).delay(0.6), value: hasDrawn)
            }
        }
        .onAppear { withAnimation(.easeInOut(duration: 0.75)) { hasDrawn = true } }
    }

    private func curve(_ values: [Double], _ color: Color, _ stroke: StrokeStyle, isFilled: Bool) -> some View {
        // each day sits in the middle of its slot; the line starts at 0 on the period's edge
        let points = [(x: 0.0, y: 0.0)] + values.enumerated().map { (x: Double($0.offset) + 0.5, y: $0.element) }
        return Chart(points, id: \.x) { point in
            if isFilled {
                AreaMark(x: .value("x", point.x), y: .value("y", point.y))
                    .interpolationMethod(.monotone)
                    .foregroundStyle(.linearGradient(colors: [color.opacity(0.2), color.opacity(0)], startPoint: .top, endPoint: .bottom))
            }
            LineMark(x: .value("x", point.x), y: .value("y", point.y))
                .interpolationMethod(.monotone)
                .lineStyle(stroke)
                .foregroundStyle(color)
        }
        .chartXScale(domain: 0...Double(days))
        .chartYScale(domain: 0...ceiling)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
    }

    /// Above the end of the dashed line; under both lines when this period's line runs through that place.
    private func previousLabel(_ size: CGSize) -> some View {
        func y(_ value: Double) -> CGFloat { size.height * (1 - value / ceiling) }
        let end = y(previous.last ?? 0)
        // the label is about 90 wide: the days it covers
        let covered = max(previous.count - Int((90 / max(size.width, 1) * CGFloat(days)).rounded(.up)), 0)..<previous.count
        let mine = recap.line.indices.filter(covered.contains).map { y(recap.line[$0]) }
        let collides = mine.contains { $0 < end + 6 && $0 > end - 30 }
        let lowest = max(mine.max() ?? 0, y(previous[covered.lowerBound]))
        return Text(previousName).font(.app(12)).foregroundStyle(Color.appTextSecondary).lineLimit(1)
            .frame(width: size.width * CGFloat(previous.count) / CGFloat(days), height: 16, alignment: .trailing)
            .offset(y: collides ? min(lowest + 8, size.height - 18) : end - 24)
    }

    // MARK: Labels

    /// The first day on the left, today or the last day under the end of the line.
    private var dates: some View {
        GeometryReader { geo in
            let end = geo.size.width * share(lastDay)
            ZStack(alignment: .bottomLeading) {
                Text(date(0)).foregroundStyle(Color.appTextSecondary)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { startWidth = $0 }
                    .opacity(end < startWidth + 40 ? 0 : 1)
                Text(recap.isRunning ? L("Hari ini") : date(lastDay)).fontWeight(.medium).foregroundStyle(Color.appText)
                    .alignmentGuide(.leading) { -min(max(end - $0.width / 2, 0), geo.size.width - $0.width) }
            }
            .font(.app(12))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
    }

    /// "12 Des, Rp4,1 jt" and "Lalu Rp5 jt"; after today only the period before has a figure.
    private func bubble(_ day: Int) -> some View {
        let mine = recap.line.indices.contains(day) ? date(day) + ", " + money.tight(recap.line[day]) : nil
        let other = previous.indices.contains(day)
            ? (recap.isRunning ? L("Lalu %@", money.tight(previous[day])) : L("Sebelumnya %@", money.tight(previous[day]))) : nil
        return ChartBubble(title: mine ?? other ?? "", detail: mine == nil ? "" : other ?? "", x: share(day))
    }
}

/// Both lines for VoiceOver's audio graph; with amounts hidden the shape stays and the values are dots.
private struct RecapDescriptor: AXChartDescriptorRepresentable {
    let recap: PeriodRecap
    let title: String
    let previousName: String
    let money: (Double) -> String

    func makeChartDescriptor() -> AXChartDescriptor {
        let previous = recap.previousLine ?? []
        let days = AXNumericDataAxisDescriptor(title: L("Tanggal"), range: 0...Double(max(recap.line.count, previous.count, 2) - 1), gridlinePositions: []) {
            TransactionDates.dayMonthLong.string(from: Calendar.current.date(byAdding: .day, value: Int($0.rounded()), to: recap.interval.start) ?? recap.interval.start)
        }
        let totals = AXNumericDataAxisDescriptor(title: L("Pengeluaran"), range: 0...max(recap.line.last ?? 0, previous.last ?? 0, 1),
                                                 gridlinePositions: [], valueDescriptionProvider: money)
        func series(_ name: String, _ values: [Double]) -> AXDataSeriesDescriptor {
            AXDataSeriesDescriptor(name: name, isContinuous: true, dataPoints: values.enumerated().map { AXDataPoint(x: Double($0.offset), y: $0.element) })
        }
        return AXChartDescriptor(title: title, summary: nil, xAxis: days, yAxis: totals, additionalAxes: [],
                                 series: [series(L("Pengeluaran"), recap.line)] + (previous.isEmpty ? [] : [series(previousName, previous)]))
    }

    func updateChartDescriptor(_ descriptor: AXChartDescriptor) {
        let new = makeChartDescriptor()
        descriptor.title = new.title
        descriptor.xAxis = new.xAxis
        descriptor.yAxis = new.yAxis
        descriptor.series = new.series
    }
}

// MARK: - Rows

/// 66 high: a drawing, two lines, and one figure on the right.
struct RecapRow<Leading: View>: View {
    let title: String
    let detail: String?
    var value: String?
    var tone: Color = .appText
    var isStrong = true
    @ViewBuilder let leading: Leading

    var body: some View {
        HStack(spacing: 14) {
            leading.frame(width: 42)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.app(16, weight: .medium)).foregroundStyle(Color.appText)
                if let detail { Text(detail).font(.app(13)).foregroundStyle(Color.appTextSecondary) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let value {
                Text(value).font(.app(15, weight: isStrong ? .semibold : .medium)).foregroundStyle(tone).lineLimit(1).fixedSize()
            }
        }
        .monospacedDigit()
        .frame(height: 66)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// How one category's pocket is filled: down = what is left of the earlier amount, up = full, about the same = grey.
struct RecapPocket {
    let row: PeriodRecap.Row
    let icon: String
    var isPlain = false
    var isIncome = false

    var level: Double { isIncome || row.trend != .down || row.previous <= 0 ? 1 : row.amount / row.previous }
    var color: Color { isIncome || row.trend == .down ? .appPrimary : .appWarning }
}

/// The pocket rises to its level when it appears, a little after the one above it.
struct FillingPocket: View {
    let pocket: RecapPocket
    var index = 0
    @State private var isFilled = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        BudgetPocket(icon: pocket.icon, left: isFilled || reduceMotion ? pocket.level : 0, color: pocket.color, width: 42, isPlain: pocket.isPlain)
            .task {
                try? await Task.sleep(for: .milliseconds(80 + 50 * min(index, 6)))
                isFilled = true
            }
    }
}

struct AssetSpark: View {
    let values: [Double]

    var body: some View {
        GeometryReader { geo in
            let low = values.min() ?? 0, span = max((values.max() ?? 0) - low, 1)
            Path { p in
                for (index, value) in values.enumerated() {
                    let point = CGPoint(x: geo.size.width * CGFloat(index) / CGFloat(max(values.count - 1, 1)),
                                        y: geo.size.height * (1 - (value - low) / span))
                    if index == 0 { p.move(to: point) } else { p.addLine(to: point) }
                }
            }
            .stroke(Color.appPrimary, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
        .frame(width: 38, height: 22)
        .accessibilityHidden(true)
    }
}

struct WeekdayBars: View {
    let weekday: PeriodRecap.Weekday

    var body: some View {
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(weekday.averages.indices, id: \.self) { day in
                Capsule().fill(day == weekday.peak ? Color.appPrimary : .appBorder)
                    .frame(width: 3.5, height: max(3.5, 26 * weekday.averages[day] / weekday.averages[weekday.peak]))
            }
        }
        .frame(height: 26, alignment: .bottom)
        .accessibilityHidden(true)
    }
}

// MARK: - Category

/// One category in one period: its amount, how far it moved, and every transaction in it.
struct CategoryRecapSheet: View {
    let name: String
    let type: Transaction.TransactionType
    let recap: PeriodRecap
    let transactions: [Transaction]
    let categories: [Category]
    let accounts: [Account]
    let money: StatistikMoney
    @State private var detail: Transaction?

    /// Read again on every change; a category that has just been emptied counts as nothing.
    private var row: PeriodRecap.Row {
        (type == .income ? recap.incomeRows : recap.groups.flatMap(\.rows)).first { $0.name == name } ?? .init(name: name, amount: 0, previous: 0)
    }

    var body: some View {
        let row = row
        let rows = PeriodRecap.transactions(of: name, type: type, in: recap.interval, from: transactions, categories: categories)
        let days = Dictionary(grouping: rows) { Calendar.current.startOfDay(for: $0.date) }.sorted { $0.key > $1.key }
        LazyVStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Text(name).font(.app(22, weight: .bold)).foregroundStyle(Color.appText).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                let icon = categories.first { $0.name == name && $0.type == (type == .income ? .income : .expense) }?.icon ?? "tag"
                FillingPocket(pocket: RecapPocket(row: row, icon: icon, isPlain: type == .expense && (!recap.compares || row.trend == .same), isIncome: type == .income))
            }
            HeroAmount(value: row.amount, size: .category, isVisible: money.isVisible, weight: .ultraLight).padding(.top, 10)
            if recap.compares { change(row).font(.app(15)).foregroundStyle(Color.appTextSecondary).lineSpacing(3).monospacedDigit().padding(.top, 4) }
            ForEach(days, id: \.key) { day, rows in
                Text(TransactionDates.dayName(day)).font(.app(13, weight: .medium)).foregroundStyle(Color.appTextSecondary)
                    .padding(.top, 22).padding(.bottom, 2).accessibilityAddTraits(.isHeader)
                ForEach(rows) { transaction in
                    Button { detail = transaction } label: {
                        TransactionRowView(transaction: transaction, categories: categories, accounts: accounts, showBalance: money.isVisible,
                                           showDate: false, showWalletChip: true, isDense: true)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(RowPressStyle())
                }
            }
        }
        .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 24)
        .filterSheet()
        // the root's toast is behind this sheet: Urungkan after a delete has to be reachable here
        .toastHost()
        .sheet(item: $detail) { transaction in
            // no limit: the sheet leaves out what it says about a budget
            TransactionDetailView(transaction: transaction, categories: categories, accounts: accounts,
                                  isEditable: !WorkspaceStore.shared.activeBlocksWriting,
                                  course: BudgetCourse(transactions: rows, limit: 0, interval: recap.interval))
        }
    }

    private func change(_ row: PeriodRecap.Row) -> Text {
        guard row.previous > 0 else { return Text(L("Baru di periode ini")) }
        let format = recap.isRunning ? L("%1$@ dari %2$@ di hari yang sama periode lalu.") : L("%1$@ dari %2$@ di periode sebelumnya.")
        return .filling(format, (money.move(row.change), true), (money.full(row.previous), false))
    }
}

// MARK: - Web

/// A laptop with the pocket's stitching, in a box of 100 x 70.
struct LaptopDrawing: View {
    let width: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6).fill(Color.appPrimary).frame(width: 74, height: 50).position(x: 50, y: 29)
            Path { p in p.move(to: CGPoint(x: 20, y: 11)); p.addLine(to: CGPoint(x: 80, y: 11)) }
                .stroke(.white.opacity(0.6), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, dash: [4.5, 4]))
            Path { p in
                p.addLines([(22, 43), (34, 35), (45, 38), (58, 25), (68, 28), (78, 18)].map { CGPoint(x: $0.0, y: $0.1) })
            }
            .stroke(.white, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
            Path { p in
                p.move(to: CGPoint(x: 3, y: 58))
                p.addLine(to: CGPoint(x: 97, y: 58))
                p.addQuadCurve(to: CGPoint(x: 88, y: 66), control: CGPoint(x: 96, y: 66))
                p.addLine(to: CGPoint(x: 12, y: 66))
                p.addQuadCurve(to: CGPoint(x: 3, y: 58), control: CGPoint(x: 4, y: 66))
                p.closeSubpath()
            }
            .fill(Color.appPrimary.opacity(0.28))
        }
        .frame(width: 100, height: 70)
        .scaleEffect(width / 100)
        .frame(width: width, height: width * 0.7)
        .accessibilityHidden(true)
    }
}

/// The web dashboard's address, to copy. It is never opened here: the dashboard turns phones away.
struct WebAddressSheet: View {
    @State private var copies = 0
    @State private var isCopied = false

    var body: some View {
        VStack(spacing: 0) {
            LaptopDrawing(width: 120)
            Button(action: copy) {
                VStack(spacing: 8) {
                    Text(verbatim: LegalLinks.dashboard.replacingOccurrences(of: "https://", with: ""))
                        .font(.app(32, weight: .ultraLight)).tracking(-0.8).foregroundStyle(Color.appText)
                        .lineLimit(1).minimumScaleFactor(0.7)
                    Label(isCopied ? L("Alamat disalin") : L("Ketuk untuk menyalin"), systemImage: isCopied ? "checkmark" : "doc.on.doc")
                        .font(.app(15, weight: .semibold)).foregroundStyle(Color.appPrimaryText)
                        .contentTransition(.opacity)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPressStyle())
            .padding(.top, 14)
            Text("Buka alamat ini di laptop atau tablet, lalu masuk dengan akun yang sama.")
                .font(.app(15)).foregroundStyle(Color.appTextSecondary).multilineTextAlignment(.center).lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
        }
        .padding(.horizontal, 24).padding(.top, 40).padding(.bottom, 24)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Dashboard web"))
        .task(id: copies) {
            guard copies > 0 else { return }
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { isCopied = false } }
        }
        .filterSheet(isSnug: true)
    }

    private func copy() {
        UIPasteboard.general.string = LegalLinks.dashboard
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        UIAccessibility.post(notification: .announcement, argument: L("Alamat disalin"))
        withAnimation(.easeOut(duration: 0.2)) { isCopied = true }
        copies += 1
    }
}
