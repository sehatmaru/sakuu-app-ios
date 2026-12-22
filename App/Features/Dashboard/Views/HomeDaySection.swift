import SwiftUI

/// Beranda, one day of the running period: its date and total, a bar chart or a calendar to pick another day from, and what
/// was spent that day. Title, chart, calendar and list all read the same picked day, which starts at today.
struct HomeDaySection: View {
    let start: Date
    let totalDays: Int
    /// The expenses of each day so far, today last.
    let days: [[Transaction]]
    let spending: PeriodStatistics.SpendingCalendar
    /// The usual spending per day, the figure the pocket block names; 0 when not known yet.
    let average: Double
    let categories: [Category]
    let accounts: [Account]
    let isVisible: Bool
    let onOpen: (Transaction) -> Void
    /// Brings the view with this id up, above the buttons floating over the page.
    let onReveal: (String) -> Void

    @AppStorage("homeShowsCalendar") private var showsCalendar = false
    /// The picked day and when it was picked: a pick only counts on the day it was made, so tomorrow starts at today again.
    @State private var picked: (day: Date, on: Date)?
    @State private var showsWholePeriod = false
    @State private var showsAllRows = false
    @State private var toggleBottom: CGFloat = 0

    private static let toggleId = "homeCalendarToggle"
    private var today: Int { max(days.count - 1, 0) }

    private var selected: Int {
        guard let picked, Calendar.current.isDateInToday(picked.on),
              let index = Calendar.current.dateComponents([.day], from: start, to: picked.day).day, days.indices.contains(index) else { return today }
        return index
    }

    private func date(_ index: Int) -> Date { Calendar.current.date(byAdding: .day, value: index, to: start) ?? start }

    private func pick(_ index: Int) {
        guard days.indices.contains(index), index != selected else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        picked = (date(index), Date())
        showsAllRows = false
    }

    private var title: String { selected == today ? L("Hari ini") : TransactionDates.weekdayDayMonth.string(from: date(selected)) }
    private func money(_ amount: Double) -> String { "Rp" + (isVisible ? amount.formattedAsDigits() : hiddenAmount) }

    var body: some View {
        let expenses = days.indices.contains(selected) ? days[selected] : []
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                (Text(title + "  ").fontWeight(.semibold) + Text(money(expenses.reduce(0) { $0 + $1.amount })))
                    .font(.app(16))
                    .monospacedDigit()
                    .foregroundStyle(Color.appText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                modeSwitch
            }
            if showsCalendar { calendar } else { chart }
            list(expenses)
        }
    }

    // MARK: Chart or calendar

    private var modeSwitch: some View {
        HStack(spacing: 0) {
            modeButton("chart.bar", L("Grafik"), calendar: false)
            modeButton("calendar", L("Kalender"), calendar: true)
        }
        .background { Capsule().fill(Color.appFill).frame(height: 36) }
    }

    private func modeButton(_ icon: String, _ label: String, calendar: Bool) -> some View {
        let isOn = showsCalendar == calendar
        return Button { withAnimation(.settle(0.3)) { showsCalendar = calendar; showsWholePeriod = false } } label: {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(isOn ? Color.appText : Color.appTextSecondary)
                .frame(width: 44, height: 44)
                .background { if isOn { Capsule().fill(Color.appBackground).frame(width: 38, height: 30) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var chart: some View {
        VStack(spacing: 7) {
            DayBars(daily: days.map { $0.reduce(0) { $0 + $1.amount } }, totalDays: totalDays, average: average, selected: selected, onPick: pick)
                .accessibilityElement()
                .accessibilityLabel(L("Grafik"))
                .accessibilityValue(title + ", " + money(days.indices.contains(selected) ? days[selected].reduce(0) { $0 + $1.amount } : 0))
                .accessibilityAdjustableAction { pick(selected + ($0 == .increment ? 1 : -1)) }
            HStack {
                Text(TransactionDates.dayMonth.string(from: start))
                Spacer()
                if average > 0 {
                    HStack(spacing: 5) {
                        DashedRule().frame(width: 14, height: 1.5)
                        Text(L("rata-rata %@", "Rp" + (isVisible ? average.abbreviatedRupiah() : hiddenAmount)))
                    }
                    Spacer()
                }
                Text(PaydayCycle.current.lastDayLabel())
            }
            .font(.app(11))
            .monospacedDigit()
            .foregroundStyle(Color.appTextSecondary)
        }
        .padding(.top, 12)
    }

    private var calendar: some View {
        VStack(spacing: 12) {
            SpendingCalendarGrid(calendar: spending, money: StatistikMoney(isVisible: isVisible),
                                 home: .init(selected: selected, weekOnly: !showsWholePeriod,
                                             nextPeriodStart: date(totalDays), onPick: pick))
            ExpandButton(title: showsWholePeriod ? L("Tampilkan lebih sedikit") : L("Lihat semua"), isOpen: showsWholePeriod) {
                withAnimation(.easeInOut(duration: 0.25)) { showsWholePeriod.toggle() }
                guard showsWholePeriod else { return }
                Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    // only when the opened calendar pushed its own button under the floating ones
                    if toggleBottom > UIScreen.main.bounds.height - 160 { onReveal(Self.toggleId) }
                }
            }
            .id(Self.toggleId)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { toggleBottom = $0 }
        }
        .padding(.top, 10)
    }

    // MARK: Transactions

    @ViewBuilder private func list(_ expenses: [Transaction]) -> some View {
        if expenses.isEmpty {
            Text(L("Tidak ada pengeluaran."))
                .font(.app(15))
                .foregroundStyle(Color.appTextSecondary)
                .padding(.top, 18)
        } else {
            VStack(spacing: 0) {
                ForEach(showsAllRows ? expenses : Array(expenses.prefix(3))) { row($0) }
            }
            .padding(.top, 8)
            if expenses.count > 3 {
                ExpandButton(title: showsAllRows ? L("Tampilkan lebih sedikit") : L("Lihat semua (%lld)", expenses.count), isOpen: showsAllRows) {
                    withAnimation(.easeInOut(duration: 0.25)) { showsAllRows.toggle() }
                }
                .padding(.top, 8)
            }
        }
    }

    private func row(_ transaction: Transaction) -> some View {
        let category = categories.first { $0.id == transaction.categoryId }
        return Button { onOpen(transaction) } label: {
            HStack(spacing: 14) {
                Image(systemName: category?.icon ?? "arrow.up")
                    .font(.system(size: 19))
                    .foregroundStyle(Color.appTextSecondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text(transaction.recurringName ?? transaction.displayNote ?? category?.name ?? L("Pengeluaran"))
                        .font(.app(16, weight: .medium))
                        .foregroundStyle(Color.appText)
                    if let wallet = accounts.first(where: { $0.id == transaction.accountId }) {
                        Text(wallet.name).font(.app(13)).foregroundStyle(Color.appTextSecondary)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                Text(money(transaction.amount))
                    .font(.app(15))
                    .monospacedDigit()
                    .foregroundStyle(Color.appText)
            }
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowPressStyle())
    }
}

/// One bar per day of the period. A day far above the usual one would flatten all the others, so bars stop at three times
/// the average, with a gap near the top that marks the cut. Tap or slide sideways to pick a day.
private struct DayBars: View {
    let daily: [Double]
    let totalDays: Int
    let average: Double
    let selected: Int
    let onPick: (Int) -> Void

    private static let plot: CGFloat = 98
    private static let gap: CGFloat = 3
    private static let tip: CGFloat = 7

    /// The amount that fills the plot, and whether anything goes over it.
    static func scale(_ daily: [Double], average: Double) -> Double {
        let spent = daily.filter { $0 > 0 }
        let usual = average > 0 ? average : spent.reduce(0, +) / Double(max(spent.count, 1))
        return max(min(spent.max() ?? 0, usual * 3), average, 1)
    }

    var body: some View {
        let top = Self.scale(daily, average: average)
        GeometryReader { geo in
            HStack(alignment: .bottom, spacing: Self.gap) {
                ForEach(0..<max(totalDays, 1), id: \.self) { index in bar(index, top: top) }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .overlay(alignment: .bottom) {
                if average > 0 {
                    DashedRule().frame(height: 1.5).offset(y: -Self.plot * average / top)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { onPick(index(at: $0.x, width: geo.size.width)) }
            .gesture(SidewaysPan { x, _ in onPick(index(at: x, width: geo.size.width)) })
        }
        .frame(height: Self.plot + Self.gap + Self.tip)
    }

    private func index(at x: CGFloat, width: CGFloat) -> Int {
        min(max(Int(x / max(width, 1) * CGFloat(totalDays)), 0), max(daily.count - 1, 0))
    }

    private func bar(_ index: Int, top: Double) -> some View {
        let amount = daily.indices.contains(index) ? daily[index] : nil
        let color: Color = amount == nil ? .appDivider : index == selected ? .appText : .appBorder
        let isCut = (amount ?? 0) > top
        return VStack(spacing: Self.gap) {
            if isCut { RoundedRectangle(cornerRadius: 2).fill(color).frame(height: Self.tip) }
            RoundedRectangle(cornerRadius: 2).fill(color)
                .frame(height: max(5, Self.plot * min((amount ?? 0) / top, 1)))
        }
        .frame(maxWidth: .infinity)
    }
}

private struct DashedRule: View {
    var body: some View {
        GeometryReader { geo in
            Path { p in
                p.move(to: CGPoint(x: 0, y: geo.size.height / 2))
                p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height / 2))
            }
            .stroke(Color.appTextTertiary, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        }
    }
}

/// A drag that only starts when the finger moves sideways, so scrolling the page up and down stays untouched.
struct SidewaysPan: UIGestureRecognizerRepresentable {
    /// Ignores a drag that starts to the right.
    var leftOnly = false
    /// Where the finger is in the view, and how far it has moved sideways.
    let onMove: (_ x: CGFloat, _ translation: CGFloat) -> Void
    /// False when the system took the drag away.
    var onEnd: (_ finished: Bool) -> Void = { _ in }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        let leftOnly: Bool
        init(leftOnly: Bool) { self.leftOnly = leftOnly }

        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > abs(speed.y) && !(leftOnly && speed.x > 0)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator(leftOnly: leftOnly) }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: onMove(context.converter.localLocation.x, recognizer.translation(in: recognizer.view).x)
        case .ended: onEnd(true)
        case .cancelled, .failed: onEnd(false)
        default: break
        }
    }
}
