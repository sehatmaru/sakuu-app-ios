import Foundation

/// Beranda's upcoming bills, soonest first, split at the end of the running period.
struct UpcomingBills {
    let untilPeriodEnd: [CardSubscription]
    let later: [CardSubscription]

    /// `periodEnd` is the first moment of the next period.
    init(_ bills: [CardSubscription], periodEnd: Date) {
        let sorted = bills.filter { $0.nextBillingDateAsDate != nil }.sorted { ($0.nextBillingDate ?? "") < ($1.nextBillingDate ?? "") }
        let split = sorted.firstIndex { ($0.nextBillingDateAsDate ?? periodEnd) >= periodEnd } ?? sorted.count
        untilPeriodEnd = Array(sorted[..<split])
        later = Array(sorted[split...])
    }

    var count: Int { untilPeriodEnd.count + later.count }
    var totalUntilPeriodEnd: Double { untilPeriodEnd.reduce(0) { $0 + $1.amount } }

    /// The first `limit` rows over both groups, or all of them.
    func shown(limit: Int?) -> (untilPeriodEnd: [CardSubscription], later: [CardSubscription]) {
        guard let limit else { return (untilPeriodEnd, later) }
        let first = Array(untilPeriodEnd.prefix(limit))
        return (first, Array(later.prefix(limit - first.count)))
    }
}
