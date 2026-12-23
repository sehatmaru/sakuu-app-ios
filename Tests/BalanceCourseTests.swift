import XCTest
@testable import Sakuu

final class BalanceCourseTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Jakarta")!
        return c
    }()

    private func day(_ m: Int, _ d: Int, hour: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2026, month: m, day: d, hour: hour))! }

    private func tx(_ type: Transaction.TransactionType, _ amount: Double, _ date: Date, from: String = "bank", to: String? = nil, delta: Double? = nil) -> Transaction {
        Transaction(id: UUID().uuidString, accountId: from, counterpartyAccountId: to, categoryId: nil, amount: amount, type: type,
                    description: nil, note: nil, date: date, delta: delta)
    }

    /// 25 Nov – 24 Des, seen on 15 Des unless said otherwise: 10 days left, today included.
    private func course(_ balance: Double, _ transactions: [Transaction] = [], bills: [BalanceCourse.Entry] = [], usual: Double, now: Date? = nil) -> BalanceCourse {
        let now = now ?? day(12, 15, hour: 10)
        let interval = DateInterval(start: day(11, 25), end: day(12, 25))
        let left = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: interval.end).day!
        let outlook = SafeOutlook(safeToSpend: balance - bills.reduce(0) { $0 + $1.amount }, daysLeft: left, usualPerDay: usual)
        return BalanceCourse(balance: balance, records: BalanceCourse.records(transactions, cash: ["bank", "cash"]), bills: bills,
                             usualPerDay: usual, isEnough: outlook.isEnough, interval: interval, now: now, calendar: calendar)
    }

    /// Opened with 10.000: +5.000 salary, -1.000 lunch, -2.000 to the card, -500 invested, +300 corrected, 700 moved between
    /// two cash wallets, a card expense and a payment from outside that touch no cash.
    func testOpeningBalanceByHand() {
        let c = course(11_800, [
            tx(.income, 5_000, day(11, 25, hour: 9)), tx(.expense, 1_000, day(11, 26)), tx(.transfer, 2_000, day(12, 1), to: "card"),
            tx(.transfer, 500, day(12, 2), to: "bibit"), tx(.adjustment, 300, day(12, 3), delta: 300), tx(.transfer, 700, day(12, 4), to: "cash"),
            tx(.expense, 900, day(12, 5), from: "card"), tx(.cardPayment, 400, day(12, 6), from: "card"), tx(.expense, 50, day(11, 24)),
        ], usual: 100)
        XCTAssertEqual(c.balances[0], 10_000)
        XCTAssertEqual(c.balances[1], 14_000)
        XCTAssertEqual(c.balances[c.today], 11_800)
        XCTAssertEqual(c.date(ofPoint: 1), day(11, 26))
    }

    func testDownwardCorrectionAndDatedAhead() {
        let c = course(1_000, [tx(.adjustment, 400, day(12, 1), delta: -400), tx(.expense, 200, day(12, 20))], usual: 0)
        XCTAssertEqual(c.balances[0], 1_600)
        XCTAssertEqual(c.balances[c.today - 1], 1_200)
        XCTAssertEqual(c.balances[c.today], 1_000)
    }

    /// Late, on its date, after the period: every bill is counted once and the end is what the sentence says.
    func testBillsAddUp() {
        let c = course(10_000, bills: [.init(date: day(12, 10), amount: 1_000), .init(date: day(12, 20), amount: 2_000), .init(date: day(12, 28), amount: 3_000)], usual: 100)
        XCTAssertNil(c.runsOutAt)
        XCTAssertEqual(c.left, 10_000 - 6_000 - 1_000)
        XCTAssertEqual(c.balances[c.today + 1], 8_900)
        XCTAssertEqual(c.balances[c.end - 1] - c.balances[c.end], 3_100)
        XCTAssertEqual(c.date(ofPoint: c.end), day(12, 24))
    }

    func testRunsOutOnTheDayTheMoneyEnds() {
        // 15–18 Des take 400, the bill on the 19th is more than what is left
        let c = course(1_000, bills: [.init(date: day(12, 19), amount: 550)], usual: 100)
        XCTAssertEqual(c.runsOutOn, day(12, 19))
        XCTAssertEqual(c.line.last?.x, c.stop)
        XCTAssertEqual(c.line.last?.y, 0)
        // enough for every whole rupiah a day but the last: still "not enough", so it ends on the last day
        XCTAssertEqual(course(1_005, usual: 100.45).runsOutOn, day(12, 24))
    }

    func testLinePassesTheBalanceNowAndOnlyFallsAfterIt() {
        let salary = tx(.income, 9_000, day(12, 14))
        for c in [course(10_000, [salary], usual: 300), course(2_000, [salary], usual: 300), course(5_000, usual: 100, now: day(11, 25)),
                  course(5_000, [salary], bills: [.init(date: day(12, 24), amount: 4_000)], usual: 50, now: day(12, 24))] {
            let line = c.line
            XCTAssertEqual(line[c.today].y, c.balances[c.today], accuracy: 0.001)
            XCTAssertEqual(line.last?.x, c.stop)
            XCTAssertEqual(line.last?.y ?? -1, c.left, accuracy: 0.001)
            for (a, b) in zip(line[c.today...], line[c.today...].dropFirst()) { XCTAssertLessThanOrEqual(b.y, a.y + 0.001) }
            XCTAssertTrue(line.allSatisfy { $0.y >= 0 })
        }
    }
}
