import Foundation

/// One month of a wallet's recurring bills: which day each one falls on, and what is still to come.
struct BillCalendar {
    let subscriptions: [CardSubscription]
    /// The first of the month.
    let month: Date
    private let today: Date
    private let calendar: Calendar

    /// `offset` months from the one we are in.
    init(subscriptions: [CardSubscription], offset: Int = 0, now: Date = Date(), calendar: Calendar = .current) {
        let thisMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: now)) ?? now
        self.subscriptions = subscriptions
        self.calendar = calendar
        today = calendar.startOfDay(for: now)
        month = calendar.date(byAdding: .month, value: offset, to: thisMonth) ?? thisMonth
    }

    var length: Int { calendar.range(of: .day, in: .month, for: month)?.count ?? 30 }
    /// Empty cells before the 1st in a Monday-first week.
    var leadingBlanks: Int { (calendar.component(.weekday, from: month) + 5) % 7 }

    func date(_ day: Int) -> Date { calendar.date(byAdding: .day, value: day - 1, to: month) ?? month }
    func isToday(_ day: Int) -> Bool { date(day) == today }
    func isPast(_ day: Int) -> Bool { date(day) < today }
    /// The 31st is the last day of a shorter month.
    func clamped(_ day: Int) -> Int { min(day, length) }

    /// The day a bill falls on this month; nil for a yearly one in another month, and for days gone by before it was made.
    func day(of bill: CardSubscription) -> Int? {
        guard let next = bill.nextBillingDateAsDate else { return nil }
        if bill.frequency == .yearly, calendar.component(.month, from: next) != calendar.component(.month, from: month) { return nil }
        let day = clamped(calendar.component(.day, from: next))
        if isPast(day), let created = bill.createdAt {
            let parts = calendar.dateComponents([.year, .month, .day], from: date(day))
            let due = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
            // one made from a transaction was paid that month already
            let precision = bill.sourceTransactionId == nil ? 10 : 7
            if due.prefix(precision) < created.prefix(precision) { return nil }
        }
        return day
    }

    /// Everything on one day, the running ones first.
    func bills(on day: Int) -> [CardSubscription] {
        let all = subscriptions.filter { self.day(of: $0) == day }
        return all.filter(\.isActive) + all.filter { !$0.isActive }
    }

    private var active: [(day: Int, bill: CardSubscription)] {
        subscriptions.filter(\.isActive).compactMap { bill in day(of: bill).map { ($0, bill) } }.sorted { $0.day < $1.day }
    }

    /// From today to the end of the month.
    var coming: [(day: Int, bill: CardSubscription)] { active.filter { !isPast($0.day) } }
    var recorded: [(day: Int, bill: CardSubscription)] { active.filter { isPast($0.day) } }
}
