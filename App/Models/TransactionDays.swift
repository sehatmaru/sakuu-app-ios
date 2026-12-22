import Foundation

/// The numbers behind the Transaksi page: every day and every payday period of the history, worked out once from the loaded
/// transactions. The hero, the weekly calendar and the list all read this, so a day or a period has one total everywhere.
struct TransactionDays {
    /// What Keluar or Masuk narrows the page to.
    enum Flow { case expense, income }

    struct Day {
        let date: Date
        /// Newest first.
        fileprivate(set) var transactions: [Transaction] = []
        fileprivate(set) var expense: Double = 0
        fileprivate(set) var income: Double = 0
        /// How dark its calendar cell is, 0...4, on the scale of its own period.
        fileprivate(set) var level = 0

        func rows(_ flow: Flow?) -> [Transaction] {
            switch flow {
            case nil: transactions
            case .expense: transactions.filter { $0.type == .expense }
            case .income: transactions.filter { $0.type == .income }
            }
        }

        fileprivate func has(_ flow: Flow?) -> Bool {
            guard let flow else { return !transactions.isEmpty }
            return transactions.contains { $0.type == (flow == .expense ? .expense : .income) }
        }
    }

    struct Period: Identifiable, Equatable {
        var id: Date { interval.start }
        let interval: DateInterval
        fileprivate(set) var expense: Double = 0
        fileprivate(set) var income: Double = 0
        /// False while part of it is not downloaded yet: its figures and shades would still change.
        let isComplete: Bool
        var net: Double { income - expense }
    }

    /// One line of the list.
    enum Item: Identifiable {
        /// The list goes on in an older period.
        case period(Period)
        /// `total` is nil when the day has none to show.
        case header(date: Date, total: Double?)
        case row(Transaction, day: Date)
        case emptyDay(Date)
        /// Under Masuk, a whole week without income.
        case emptyWeek(Date)

        var id: String {
            switch self {
            case .period(let period): "p\(period.id.timeIntervalSince1970)"
            case .header(let date, _): "d\(date.timeIntervalSince1970)"
            case .row(let transaction, _): transaction.id
            case .emptyDay: "emptyDay"
            case .emptyWeek: "emptyWeek"
            }
        }
    }

    let today: Date
    /// Newest first, back to the first transaction; never empty.
    let periods: [Period]
    /// The Mondays from the first transaction's week to this one.
    let weeks: [Date]
    private let byDate: [Date: Day]
    /// Days with transactions, newest first.
    private let dates: [Date]
    private let calendar: Calendar

    /// `loadedSince` is the first day downloaded; `first` the oldest transaction's date, when known before it is downloaded.
    init(_ transactions: [Transaction], loadedSince: Date?, first: Date? = nil, cycle: PaydayCycle, now: Date = Date(), calendar: Calendar = .current) {
        let today = calendar.startOfDay(for: now)
        var byDate: [Date: Day] = [:]
        // the rows come in day order, so most of them fall in the same day as the one before
        var last = DateInterval(start: .distantPast, duration: 0)
        for transaction in transactions {
            if transaction.date < last.start || transaction.date >= last.end {
                let start = calendar.startOfDay(for: transaction.date)
                last = DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: start) ?? start)
            }
            var day = byDate.removeValue(forKey: last.start) ?? Day(date: last.start)
            day.transactions.append(transaction)
            switch transaction.type {
            case .expense: day.expense += transaction.amount
            case .income: day.income += transaction.amount
            case .transfer, .adjustment, .cardPayment: break
            }
            byDate[last.start] = day
        }
        byDate = byDate.mapValues { day in
            var day = day
            day.transactions = day.transactions.newestFirst()
            return day
        }
        let dates = byDate.keys.sorted(by: >)

        let oldest = min(first.map(calendar.startOfDay(for:)) ?? today, dates.last ?? today, today)
        var periods: [Period] = []
        var interval = cycle.period(containing: today, calendar: calendar)
        while true {
            var period = Period(interval: interval, isComplete: loadedSince.map { $0 <= interval.start } ?? false)
            let days = dates.filter { $0 >= interval.start && $0 < interval.end }
            let level = PeriodStatistics.heatLevels(for: days.map { byDate[$0]!.expense })
            for date in days {
                let expense = byDate[date]!.expense
                period.expense += expense
                period.income += byDate[date]!.income
                byDate[date]!.level = level(expense)
            }
            periods.append(period)
            guard interval.start > oldest, let before = calendar.date(byAdding: .day, value: -1, to: interval.start) else { break }
            interval = cycle.period(containing: before, calendar: calendar)
        }

        self.today = today
        self.calendar = calendar
        self.byDate = byDate
        self.dates = dates
        self.periods = periods
        var weeks = [Self.monday(of: oldest, calendar)]
        let thisWeek = Self.monday(of: today, calendar)
        while let week = weeks.last, week < thisWeek, let next = calendar.date(byAdding: .day, value: 7, to: week) { weeks.append(next) }
        self.weeks = weeks
    }

    // MARK: Lookups

    func day(_ date: Date) -> Day? { byDate[date] }

    func period(containing date: Date) -> Period { periods.first { $0.interval.start <= date } ?? periods[periods.count - 1] }

    func week(of date: Date) -> Date { Self.monday(of: date, calendar) }

    /// Monday to Sunday.
    func days(inWeek monday: Date) -> [Date] { (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) } }

    private static func monday(of date: Date, _ calendar: Calendar) -> Date {
        let back = (calendar.component(.weekday, from: date) + 5) % 7
        return calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: date)) ?? date
    }

    // MARK: Which day gets selected

    /// After a swipe: the week's last day with transactions, else its last day so far.
    func lastDay(inWeek monday: Date, flow: Flow? = nil) -> Date {
        let days = days(inWeek: monday).filter { $0 <= today }
        return days.last { byDate[$0]?.has(flow) == true } ?? days.last ?? today
    }

    /// After picking a period: its last day, or today in the running one.
    func lastDay(of period: Period) -> Date {
        min(calendar.date(byAdding: .day, value: -1, to: period.interval.end) ?? today, today)
    }

    /// After tapping Masuk: the last day with income, counted back from `date`.
    func lastIncomeDay(upTo date: Date) -> Date? { dates.first { $0 <= date && byDate[$0]!.has(.income) } }

    // MARK: List

    /// The list from `start` back to the oldest day loaded.
    func items(from start: Date, flow: Flow?) -> [Item] {
        var items: [Item] = []
        if byDate[start]?.has(flow) != true {
            let week = week(of: start)
            if flow == .income, !days(inWeek: week).contains(where: { byDate[$0]?.has(.income) == true }) {
                items.append(.emptyWeek(start))
            } else {
                items += [.header(date: start, total: nil), .emptyDay(start)]
            }
        }
        var current = period(containing: start)
        for date in dates where date <= start {
            let day = byDate[date]!
            let rows = day.rows(flow)
            guard !rows.isEmpty else { continue }
            if date < current.interval.start {
                current = period(containing: date)
                items.append(.period(current))
            }
            let total = flow == .income ? day.income : day.expense
            items.append(.header(date: date, total: total > 0 ? total : nil))
            items += rows.map { .row($0, day: date) }
        }
        return items
    }
}
