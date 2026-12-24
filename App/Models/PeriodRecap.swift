import Foundation

/// Everything the Statistik page says about one payday period against the one before it: the verdict, which categories
/// went up or down, and the asset and weekday lines. Every rule of the page lives here, on top of `StatistikBlocks`.
struct PeriodRecap {
    enum Verdict: Equatable {
        /// No records before this period.
        case first
        /// Days 1 to 3 of the running period, counted from 1.
        case tooEarly(day: Int)
        /// The days compared with have no spending.
        case nothingBefore
        /// Fractions of the earlier spending, always positive.
        case saved(Double), overspent(Double)
        /// Less than 3% apart; the amount between them.
        case same(Double)
    }

    enum Trend { case down, up, new, same }

    /// One category in this period and in the days it is compared with.
    struct Row: Identifiable, Equatable {
        var id: String { name }
        let name: String
        let amount: Double
        let previous: Double
        var change: Double { amount - previous }

        var trend: Trend {
            guard let fraction = StatistikBlocks.change(amount, previous) else { return amount > 0 ? .new : .same }
            return abs(fraction) < threshold ? .same : fraction < 0 ? .down : .up
        }
    }

    struct Group: Identifiable, Equatable {
        /// `all` is the only group while there is nothing to compare with.
        enum Kind { case down, up, same, all }
        var id: Kind { kind }
        let kind: Kind
        let rows: [Row]
        var change: Double { rows.reduce(0) { $0 + $1.change } }
    }

    struct Weekday: Equatable {
        /// Average spending per weekday, Monday first.
        let averages: [Double]
        let peak: Int
    }

    struct Assets: Equatable {
        let total: Double
        /// Since the end of the period before; nil when there is nothing to compare with.
        let change: Double?
        /// The total after each day of the period so far.
        let course: [Double]
    }

    /// A smaller change than this counts as none.
    static let threshold = 0.03

    let interval: DateInterval
    /// The days the figures are compared with: as many as have passed here.
    let compared: DateInterval
    let isRunning: Bool
    /// No income or expense in the period.
    let isEmpty: Bool
    let verdict: Verdict
    let expense: Double, income: Double
    let previousExpense: Double, previousIncome: Double
    let groups: [Group]
    /// Biggest first.
    let incomeRows: [Row]
    /// The category that moved the total most, in the direction the total went.
    let driver: Row?
    /// Spending added up day by day, to today or the period's last day.
    let line: [Double]
    /// The same for the whole period before; nil when it is not drawn.
    let previousLine: [Double]?
    let dayCount: Int
    let weekday: Weekday?
    let assets: Assets?

    var compares: Bool {
        switch verdict {
        case .first, .tooEarly, .nothingBefore: false
        case .saved, .overspent, .same: true
        }
    }

    var isOverspent: Bool { if case .overspent = verdict { true } else { false } }

    init(transactions: [Transaction], categories: [Category], history: WealthHistory?, interval: DateInterval, cycle: PaydayCycle,
         now: Date = Date(), calendar: Calendar = .current) {
        let before = cycle.period(offset: -1, from: interval.start, calendar: calendar)
        let compared = StatistikBlocks.comparable(before, to: interval, now: now, calendar: calendar)
        let isRunning = now >= interval.start && now < interval.end
        let elapsed = StatistikBlocks.elapsedDays(interval, now: now, calendar: calendar)
        let counted = transactions.filter { $0.type == .income || $0.type == .expense }
        let flow = StatistikBlocks.flow(counted, in: interval), previous = StatistikBlocks.flow(counted, in: compared)

        let verdict: Verdict = if !counted.contains(where: { $0.date < interval.start }) {
            .first
        } else if isRunning, elapsed <= 3 {
            .tooEarly(day: elapsed)
        } else if let change = StatistikBlocks.change(flow.expense, previous.expense) {
            abs(change) < Self.threshold ? .same(abs(flow.expense - previous.expense)) : change < 0 ? .saved(-change) : .overspent(change)
        } else {
            .nothingBefore
        }

        self.interval = interval
        self.compared = compared
        self.isRunning = isRunning
        self.verdict = verdict
        isEmpty = !counted.contains { $0.date >= interval.start && $0.date < interval.end }
        (expense, income) = (flow.expense, flow.income)
        (previousExpense, previousIncome) = (previous.expense, previous.income)

        /// Both periods' categories, so one that is no longer used still counts in the difference.
        func rows(_ type: Transaction.TransactionType) -> [Row] {
            let here = StatistikBlocks.byCategory(counted, categories: categories, type: type, in: interval)
            let there = StatistikBlocks.byCategory(counted, categories: categories, type: type, in: compared)
            let amounts = Dictionary(uniqueKeysWithValues: here.map { ($0.name, $0.amount) })
            let earlier = Dictionary(uniqueKeysWithValues: there.map { ($0.name, $0.amount) })
            return Set(amounts.keys).union(earlier.keys)
                .map { Row(name: $0, amount: amounts[$0] ?? 0, previous: earlier[$0] ?? 0) }
                .sorted { ($1.amount, $0.name) < ($0.amount, $1.name) }
        }
        let spending = rows(.expense)
        incomeRows = rows(.income).filter { $0.amount > 0 }

        let compares = switch verdict {
        case .first, .tooEarly, .nothingBefore: false
        case .saved, .overspent, .same: true
        }
        if compares {
            func group(_ kind: Group.Kind, _ trends: Set<Trend>) -> Group {
                let rows = spending.filter { trends.contains($0.trend) }
                return Group(kind: kind, rows: kind == .same ? rows : rows.sorted { abs($0.change) > abs($1.change) })
            }
            let down = group(.down, [.down]), up = group(.up, [.up, .new])
            groups = ((flow.expense < previous.expense ? [down, up] : [up, down]) + [group(.same, [.same])]).filter { !$0.rows.isEmpty }
        } else {
            groups = [Group(kind: .all, rows: spending.filter { $0.amount > 0 })].filter { !$0.rows.isEmpty }
        }
        driver = switch verdict {
        case .saved: spending.min { $0.change < $1.change }
        case .overspent: spending.max { $0.change < $1.change }
        default: nil
        }

        let daily = StatistikBlocks.daily(counted, in: interval, calendar: calendar)
        line = StatistikBlocks.cumulative(daily, through: elapsed)
        dayCount = daily.count
        previousLine = verdict == .first || verdict == .nothingBefore ? nil
            : StatistikBlocks.cumulative(StatistikBlocks.daily(counted, in: before, calendar: calendar))

        let averages = StatistikBlocks.weekdayAverages(Array(daily.prefix(elapsed)), start: interval.start, calendar: calendar)
        weekday = averages.indices.max { averages[$0] < averages[$1] }.flatMap { averages[$0] > 0 ? Weekday(averages: averages, peak: $0) : nil }

        assets = history.flatMap { history in
            func wealth(_ date: Date) -> Double? { StatistikBlocks.wealth(on: date, history: history, calendar: calendar)?.total }
            let course = (0..<elapsed).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start).flatMap(wealth) }
            guard let total = course.last else { return nil }
            let end = calendar.date(byAdding: .day, value: -1, to: interval.start)
            return Assets(total: total, change: compares ? end.flatMap(wealth).map { total - $0 } : nil, course: course)
        }
    }

    /// What a row adds up, newest first: the same records `StatistikBlocks.byCategory` counts under that name.
    static func transactions(of name: String, type: Transaction.TransactionType, in interval: DateInterval,
                             from transactions: [Transaction], categories: [Category]) -> [Transaction] {
        let names = Dictionary(categories.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return StatistikBlocks.rows(transactions, in: interval, type: type)
            .filter { ($0.categoryId.flatMap { names[$0] } ?? L("Tanpa kategori")) == name }
            .newestFirst()
    }
}
