import Foundation

/// How one budget was spent over one period, day by day: the total after each day, the smoothed line the chart draws,
/// and the expense that took it over its limit.
struct BudgetCourse {
    let interval: DateInterval
    let limit: Double
    let isRunning: Bool
    /// The period's expenses, newest first.
    let transactions: [Transaction]
    /// Days in the period.
    let dayCount: Int
    /// The total after each day, up to today or the period's last day.
    let totals: [Double]
    private let calendar: Calendar

    enum News: Equatable {
        /// Over since the day of this expense.
        case over(transactionId: String)
        case usedUp
        /// Running with money left: what can be spent per day, today included.
        case perDay(Double)
        /// Finished with money left.
        case spent
    }

    init(transactions: [Transaction], limit: Double, interval: DateInterval, now: Date = Date(), calendar: Calendar = .current) {
        self.interval = interval
        self.limit = limit
        self.calendar = calendar
        isRunning = now >= interval.start && now < interval.end
        self.transactions = transactions.filter { $0.type == .expense && $0.date >= interval.start && $0.date < interval.end }.newestFirst()
        func dayIndex(_ date: Date) -> Int {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: interval.start), to: calendar.startOfDay(for: date)).day ?? 0
        }
        dayCount = max(dayIndex(interval.end), 1)
        let last = min(max(isRunning ? dayIndex(now) : dayCount - 1, 0), dayCount - 1)
        var daily = Array(repeating: 0.0, count: last + 1)
        // an expense dated ahead of today counts today, so the line ends on what the budget has spent
        for tx in self.transactions { daily[min(max(dayIndex(tx.date), 0), last)] += tx.amount }
        var sum = 0.0
        totals = daily.map { sum += $0; return sum }
    }

    var spent: Double { totals.last ?? 0 }
    var left: Double { limit - spent }
    var isOver: Bool { spent > limit }
    /// Today or the period's last day, counted from 0.
    var lastDay: Int { totals.count - 1 }
    /// Days left to spend in, today included.
    var daysLeft: Int { dayCount - lastDay }

    func date(ofDay index: Int) -> Date { calendar.date(byAdding: .day, value: index, to: interval.start) ?? interval.start }
    func transactions(onDay index: Int) -> [Transaction] {
        let day = date(ofDay: index)
        return transactions.filter { calendar.isDate($0.date, inSameDayAs: day) }
    }

    /// The first expense, in order of time, that took the total over the limit.
    var tipping: Transaction? {
        var sum = 0.0
        return transactions.reversed().first { sum += $0.amount; return sum > limit }
    }

    /// What one expense did to this budget: what was spent before it, and the part of the budget it took.
    struct Share: Equatable {
        let limit: Double
        let before: Double
        let amount: Double

        enum Line: Equatable {
            case alreadyOver(Double), alreadyUsedUp
            /// Whole percent of the budget; 0 = less than 1%.
            case tips(percent: Int), uses(percent: Int)
        }

        var after: Double { before + amount }
        var line: Line {
            if before > limit { return .alreadyOver(before - limit) }
            if before == limit { return .alreadyUsedUp }
            let part = amount / limit * 100
            let percent = part < 1 ? 0 : Int(part.rounded())
            return after > limit ? .tips(percent: percent) : .uses(percent: percent)
        }
    }

    /// Counts what is older than `transaction`, in the same order as `tipping`. The amount and date are the ones passed in,
    /// so a transaction that was just saved is right before the list has loaded it again. nil without a budget amount.
    func share(of transaction: Transaction) -> Share? {
        guard limit > 0 else { return nil }
        let place = transactions.firstIndex { $0.id == transaction.id } ?? -1
        let before = transactions.enumerated()
            .filter { $1.id != transaction.id && ($1.date < transaction.date || ($1.date == transaction.date && $0 > place)) }
            .reduce(0) { $0 + $1.element.amount }
        return Share(limit: limit, before: before, amount: transaction.amount)
    }

    var news: News {
        if let tipping { return .over(transactionId: tipping.id) }
        guard let perDay = Budget.perDay(amount: limit, spent: spent, daysLeft: daysLeft) else { return .usedUp }
        return isRunning ? .perDay(perDay) : .spent
    }

    /// `totals` averaged with the days around them (Gauss, sigma 1.9, 6 days each way), for the shape of the line only.
    /// Past both ends the data is mirrored, so the line starts at 0, ends exactly on the total and never goes down.
    var line: [Double] {
        let last = lastDay
        func at(_ day: Int) -> Double {
            day < 0 ? -at(-day - 1) : day > last ? 2 * totals[last] - at(2 * last - day) : totals[day]
        }
        let weights = (-6...6).map { (offset: $0, weight: exp(-Double($0 * $0) / (2 * 1.9 * 1.9))) }
        let sum = weights.reduce(0) { $0 + $1.weight }
        var smooth = totals.indices.map { day in max(0, weights.reduce(0) { $0 + $1.weight * at(day + $1.offset) } / sum) }
        smooth[last] = totals[last]
        return smooth
    }
}

extension Transaction {
    /// What a sentence calls it: its note, on one line and not too long; nil without one.
    var shortName: String? {
        guard let name = recurringName ?? displayNote else { return nil }
        let line = name.split(whereSeparator: \.isNewline).joined(separator: " ")
        return line.count > 40 ? line.prefix(39).trimmingCharacters(in: .whitespaces) + "…" : line
    }
}
