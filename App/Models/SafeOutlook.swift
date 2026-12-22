import Foundation

/// Beranda's answer to "cukup sampai kapan": what is safe to spend per day until the period ends against what this
/// person usually spends per day.
struct SafeOutlook: Equatable {
    /// Safe to spend per day; nil when the bills take everything.
    let perDay: Double?
    /// Usual spending per day over the finished cycles (the Kesehatan page uses the same figure); 0 when not known yet.
    let usualPerDay: Double
    /// How much the balance falls short of the bills.
    let shortfall: Double

    init(safeToSpend: Double, daysLeft: Int, usualPerDay: Double) {
        perDay = safeToSpend > 0 ? (safeToSpend / Double(max(daysLeft, 1))).rounded(.down) : nil
        self.usualPerDay = usualPerDay
        shortfall = max(0, -safeToSpend)
    }

    var isEnough: Bool { perDay.map { $0 >= usualPerDay } ?? false }
}
