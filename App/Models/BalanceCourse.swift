import Foundation

/// The cash balance over the running period: what it was after each day so far, and where it goes until the period ends
/// when spending stays as usual and every bill leaves on its date.
///
/// Point 0 is the balance the period opened with, a later one the end of that day, `today` the balance now, the last point is the end of the
/// period. A point after today is the end of the day before it, so today's own spending is still ahead.
struct BalanceCourse {
    /// Money that moves on a date: positive comes in for a record, positive goes out for a bill.
    struct Entry: Equatable {
        let date: Date
        let amount: Double
    }

    let interval: DateInterval
    let today: Int
    /// The real figures, one per point. After the money runs out they go on below zero.
    let balances: [Double]
    /// Where the money runs out, as a point between two others; nil when it lasts.
    let runsOutAt: Double?
    private let calendar: Calendar

    /// `isEnough` comes from Beranda (`SafeOutlook`), so the chart can never say otherwise.
    init(balance: Double, records: [Entry], bills: [Entry], usualPerDay: Double, isEnough: Bool,
         interval: DateInterval, now: Date = Date(), calendar: Calendar = .current) {
        func dayIndex(_ date: Date) -> Int {
            calendar.dateComponents([.day], from: calendar.startOfDay(for: interval.start), to: calendar.startOfDay(for: date)).day ?? 0
        }
        let count = max(dayIndex(interval.end), 1)
        let today = min(max(dayIndex(now), 0), count - 1)
        self.interval = interval
        self.today = today
        self.calendar = calendar

        // a record dated ahead of today is already in the balance, so it counts today
        var moved = Array(repeating: 0.0, count: today + 1)
        for record in records where record.date >= interval.start { moved[min(max(dayIndex(record.date), 0), today)] += record.amount }
        var points = Array(repeating: balance, count: count + 1)
        for day in stride(from: today, to: 0, by: -1) { points[day - 1] = points[day] - moved[day] }
        // point 0 is the balance before the first day's records; on the first day itself it has to be the balance now
        if today > 0 { points[0] -= moved[0] }

        // a late bill leaves today, one due after the period is counted on its last day
        var due = Array(repeating: 0.0, count: count)
        for bill in bills { due[min(max(dayIndex(bill.date), today), count - 1)] += bill.amount }
        var runsOut: Double?
        for day in today..<count {
            let next = points[day] - usualPerDay - due[day]
            if !isEnough, runsOut == nil, next <= 0 { runsOut = Double(day) + max(points[day], 0) / max(points[day] - next, 1) }
            points[day + 1] = next
        }
        balances = points
        // the amount per day is rounded down on Beranda: "not enough" can still end a few rupiah above zero
        runsOutAt = isEnough ? nil : min(runsOut ?? Double(count), Double(count))
    }

    /// What each record did to these cash wallets. A transfer between two of them cancels out.
    static func records(_ transactions: [Transaction], cash ids: Set<String>) -> [Entry] {
        transactions.compactMap { txn in
            var amount = SupabaseRepository.balanceEffects(of: txn, isCredit: [:]).reduce(0) { ids.contains($1.0) ? $0 + $1.1 : $0 }
            if txn.type == .adjustment, ids.contains(txn.accountId) { amount = txn.delta ?? txn.amount }
            return amount == 0 ? nil : Entry(date: txn.date, amount: amount)
        }
    }

    /// The last point.
    var end: Int { balances.count - 1 }
    /// Where the drawn line stops.
    var stop: Double { runsOutAt ?? Double(end) }
    /// Left at the end of the period; 0 when it does not last.
    var left: Double { runsOutAt == nil ? max(balances[end], 0) : 0 }

    var runsOutOn: Date? { runsOutAt.map { date(ofDay: min(Int($0), end - 1)) } }

    /// The day a point belongs to. After today it is the end of the day before the point.
    func date(ofPoint point: Int) -> Date { date(ofDay: point > today ? point - 1 : point) }
    private func date(ofDay day: Int) -> Date { calendar.date(byAdding: .day, value: day, to: interval.start) ?? interval.start }

    /// The shape of the line, never a figure to show: smoothed over past and forecast as one, then moved to pass exactly
    /// through the balance now and to end exactly on `stop`.
    var line: [(x: Double, y: Double)] {
        var smooth = Smoothing.gauss(balances)
        let shift = balances[today] - smooth[today]
        for day in smooth.indices { smooth[day] += shift * Smoothing.weight(day - today) }

        let whole = Int(stop.rounded(.down)), rest = stop - Double(whole)
        let atStop = rest == 0 ? smooth[whole] : smooth[whole] * (1 - rest) + smooth[whole + 1] * rest
        let miss = atStop - (runsOutAt == nil ? left : 0)
        var points: [(x: Double, y: Double)] = []
        for day in 0...whole {
            var y = smooth[day]
            if day > today {
                let way = Double(day - today) / (stop - Double(today))
                // a forecast only goes down
                y = min(y - miss * way * way, points[day - 1].y)
            }
            points.append((Double(day), max(y, 0)))
        }
        let last = (x: stop, y: left)
        if rest == 0, whole > today { points[whole] = last } else if stop > Double(whole) { points.append(last) }
        return points
    }
}

/// Rounds a daily line off so it reads as one movement.
enum Smoothing {
    static func weight(_ distance: Int) -> Double { exp(-Double(distance * distance) / (2 * 1.9 * 1.9)) }

    /// Each value averaged with the days around it (Gauss, sigma 1.9, 6 days each way). Past the end the data is mirrored,
    /// before the start too, so the first value stays put. `growsFromZero`: a total that was 0 before its first day.
    static func gauss(_ values: [Double], growsFromZero: Bool = false) -> [Double] {
        let last = values.count - 1
        func at(_ day: Int) -> Double {
            if day < 0 { return growsFromZero ? -at(-day - 1) : 2 * values[0] - at(-day) }
            return day > last ? 2 * values[last] - at(2 * last - day) : values[day]
        }
        let weights = (-6...6).map { (offset: $0, weight: weight($0)) }
        let sum = weights.reduce(0) { $0 + $1.weight }
        return values.indices.map { day in weights.reduce(0) { $0 + $1.weight * at(day + $1.offset) } / sum }
    }
}
