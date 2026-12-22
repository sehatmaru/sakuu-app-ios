import SwiftUI

/// One payday period as a calendar: a square per day, darker the more was spent, the amount inside. Monday first.
/// Used by the Kalender card on Statistik and by "Bulan ini" on Beranda; amounts follow the privacy switch.
struct SpendingCalendarGrid: View {
    let calendar: PeriodStatistics.SpendingCalendar
    let money: StatistikMoney
    /// Beranda's version: days can be picked, one week or the whole period, bigger text and no legend. nil on Statistik.
    var home: Home?

    struct Home {
        /// Day index in the period.
        let selected: Int
        /// Only the week of the selected day.
        let weekOnly: Bool
        /// Fills the last row with faded days of the next period.
        let nextPeriodStart: Date
        let onPick: (Int) -> Void
    }

    /// A square: a day of the period with its index, or a faded one of the period before or after.
    private struct Cell {
        let day: PeriodStatistics.CalendarDay
        let index: Int?
    }

    var body: some View {
        // Rows of seven: the leading blanks, then the days, padded to a full last row.
        // the blanks show the last days of the period before, faded, when they are known
        let previous = calendar.leading.count == calendar.leadingBlanks && calendar.leadingBlanks > 0
        let lead: [Cell?] = previous
            ? calendar.leading.map { Cell(day: $0, index: nil) }
            : Array(repeating: nil, count: calendar.leadingBlanks)
        let period: [Cell?] = lead + calendar.days.enumerated().map { Cell(day: $1, index: $0) }
        let cells = period + trailing(after: period.count)
        let weeks = stride(from: 0, to: cells.count, by: 7).map { Array(cells[$0..<min($0 + 7, cells.count)]) }
        let rows = home.map { home in home.weekOnly ? weeks.filter { $0.contains { $0?.index == home.selected } } : weeks } ?? weeks
        let gap: CGFloat = home == nil ? 3 : 4
        return VStack(alignment: .leading, spacing: 14) {
            Grid(horizontalSpacing: gap, verticalSpacing: gap) {
                GridRow {
                    ForEach(StatistikMoney.weekdays.indices, id: \.self) { index in
                        Text(StatistikMoney.weekdays[index].short).font(.app(11)).foregroundStyle(Color.appTextSecondary).padding(.bottom, 2)
                            .frame(maxWidth: .infinity)
                    }
                }
                ForEach(rows.indices, id: \.self) { row in
                    GridRow {
                        ForEach(0..<7, id: \.self) { column in
                            if column < rows[row].count, let cell = rows[row][column] {
                                if let home, let index = cell.index, cell.day.amount != nil {
                                    Button { home.onPick(index) } label: { square(cell).contentShape(Rectangle()) }
                                        .buttonStyle(.plain)
                                        .accessibilityAddTraits(index == home.selected ? .isSelected : [])
                                } else {
                                    square(cell)
                                }
                            } else {
                                Color.clear.frame(maxWidth: .infinity, minHeight: squareHeight, maxHeight: squareHeight)
                            }
                        }
                    }
                }
            }
            if home == nil { HStack(spacing: 6) {
                Text("Rendah").font(.app(12)).foregroundStyle(Color.appTextSecondary)
                ForEach(1..<5, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 2).fill(Color.appText.opacity(SpendingDayCell.heat[level])).frame(width: 14, height: 8)
                }
                Text("Tinggi").font(.app(12)).foregroundStyle(Color.appTextSecondary)
            } }
        }
    }

    private func trailing(after count: Int) -> [Cell?] {
        guard let home, count % 7 != 0 else { return [] }
        return (0..<(7 - count % 7)).map { offset in
            let date = Calendar.current.date(byAdding: .day, value: offset, to: home.nextPeriodStart) ?? home.nextPeriodStart
            return Cell(day: .init(day: Calendar.current.component(.day, from: date), amount: nil, level: 0), index: nil)
        }
    }

    private var squareHeight: CGFloat { SpendingDayCell.height(isCompact: home == nil) }

    private func square(_ cell: Cell) -> some View {
        let day = cell.day
        // on Beranda a day without an amount to show keeps its number in the middle
        let hasLine = home == nil || (day.amount != nil && money.isVisible)
        return SpendingDayCell(day: day.day, amount: hasLine ? day.amount.flatMap { $0 > 0 ? money.cell($0) : nil } ?? " " : nil,
                               shade: day.amount == nil ? .future(outlined: home != nil && cell.index != nil) : .level(day.level),
                               isSelected: home != nil && cell.index == home?.selected, isCompact: home == nil)
            .opacity(cell.index == nil ? 0.4 : 1)
    }
}

/// One day of a spending calendar: its number, the amount under it, and a square that is darker the more was spent.
/// Used by Beranda, the week on Transaksi and, smaller, by Statistik.
struct SpendingDayCell: View {
    enum Shade: Equatable {
        /// 0 = nothing spent, 1...4 by intensity (`PeriodStatistics`).
        case level(Int)
        /// A day money came in.
        case income
        case future(outlined: Bool)
        /// Its amount is still on its way.
        case loading
    }

    static let heat: [Double] = [0.04, 0.12, 0.24, 0.38, 0.80]
    /// Beranda's days stand upright, a little taller than wide.
    static func height(isCompact: Bool = false) -> CGFloat { isCompact ? 42 : 50 }

    let day: Int
    /// nil puts the number alone in the middle; a space keeps the line empty.
    let amount: String?
    let shade: Shade
    var isSelected = false
    /// Statistik's smaller squares.
    var isCompact = false

    private var ink: Color {
        switch shade {
        case .future: .appTextTertiary
        case .loading: .appTextSecondary
        case .level(let level): level >= 4 ? .appBackground : .appText
        case .income: .appText
        }
    }

    private var fill: Color {
        switch shade {
        case .future: .clear
        case .loading: .appFill
        case .level(let level): .appText.opacity(Self.heat[level])
        case .income: .appPrimary.opacity(0.2)
        }
    }

    var body: some View {
        let radius: CGFloat = isCompact ? 7 : 10
        VStack(spacing: isCompact ? 1 : 2) {
            Text("\(day)").font(.app(isCompact ? 10 : 12, weight: .semibold))
            if let amount {
                Text(amount).font(.app(isCompact ? 9.5 : 11)).lineLimit(1).minimumScaleFactor(0.6)
            }
        }
        .monospacedDigit()
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity, minHeight: Self.height(isCompact: isCompact), maxHeight: Self.height(isCompact: isCompact))
        .background(fill, in: RoundedRectangle(cornerRadius: radius))
        .overlay {
            if isSelected {
                // the light line inside keeps the frame visible on the darkest days
                RoundedRectangle(cornerRadius: radius).strokeBorder(Color.appText, lineWidth: 2)
                RoundedRectangle(cornerRadius: radius - 2).inset(by: 2).strokeBorder(Color.appBackground, lineWidth: 2)
            } else if shade == .future(outlined: true) {
                RoundedRectangle(cornerRadius: radius).strokeBorder(Color.appDivider, lineWidth: 1)
            }
        }
    }
}
