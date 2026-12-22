import XCTest
@testable import Sakuu

final class TransactionDaysTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Jakarta")!
        return c
    }()

    private func day(_ m: Int, _ d: Int, hour: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2026, month: m, day: d, hour: hour))! }

    private func tx(_ amount: Double, _ m: Int, _ d: Int, _ type: Transaction.TransactionType = .expense, hour: Int = 9) -> Transaction {
        Transaction(id: UUID().uuidString, accountId: "a", counterpartyAccountId: nil, categoryId: nil, amount: amount, type: type,
                    description: nil, note: nil, date: day(m, d, hour: hour), delta: nil)
    }

    /// Today is Tuesday 22 Dec, payday 25.
    private func build(_ list: [Transaction], since: Date? = .distantPast, first: Date? = nil, cycle: PaydayCycle = PaydayCycle(day: 25)) -> TransactionDays {
        TransactionDays(list, loadedSince: since, first: first, cycle: cycle, now: day(12, 22, hour: 10), calendar: calendar)
    }

    func testPeriodTotalsLeaveTransfersOut() {
        let days = build([tx(100, 12, 22), tx(500, 12, 20, .transfer), tx(900, 11, 25, .income), tx(40, 11, 24), tx(70, 10, 25)])
        XCTAssertEqual(days.periods.count, 2)
        XCTAssertEqual(days.periods[0].expense, 100)
        XCTAssertEqual(days.periods[0].income, 900)
        XCTAssertEqual(days.periods[0].net, 800)
        XCTAssertEqual(days.period(containing: day(11, 24)).expense, 110)
        XCTAssertEqual(days.day(day(12, 20))?.expense, 0)
        XCTAssertEqual(days.day(day(12, 20))?.transactions.count, 1)
    }

    /// Cells, day headers and the period all add up to the same number, on any payday and with an early one.
    func testDaysAddUpToTheirPeriod() {
        let list = (1...30).flatMap { [tx(Double($0), 11, $0), tx(Double($0) * 2, 10, $0)] } + [tx(5, 12, 1), tx(7, 12, 22)]
        for cycle in [PaydayCycle(day: 1), PaydayCycle(day: 25), PaydayCycle(day: 31), PaydayCycle(day: 25, shifts: [day(11, 20)])] {
            let days = build(list, cycle: cycle)
            for period in days.periods {
                var sum = 0.0
                var date = period.interval.start
                while date < period.interval.end { sum += days.day(date)?.expense ?? 0; date = calendar.date(byAdding: .day, value: 1, to: date)! }
                XCTAssertEqual(sum, period.expense)
            }
            XCTAssertEqual(days.periods.reduce(0) { $0 + $1.expense }, list.reduce(0) { $0 + $1.amount })
        }
    }

    func testAPeriodNotFullyLoadedIsNotComplete() {
        let days = build([tx(1, 12, 1), tx(1, 10, 2)], since: day(10, 1), first: day(8, 3))
        XCTAssertTrue(days.period(containing: day(10, 25)).isComplete)
        XCTAssertFalse(days.period(containing: day(10, 24)).isComplete, "25 Sep on is still missing")
        XCTAssertEqual(days.weeks.first, day(8, 3))
        XCTAssertEqual(days.weeks.last, day(12, 21))
    }

    func testSwipePicksTheLastDayWithTransactions() {
        let days = build([tx(1, 12, 21), tx(1, 12, 10), tx(9, 12, 8, .income), tx(1, 11, 1)])
        XCTAssertEqual(days.lastDay(inWeek: day(12, 21)), day(12, 21))
        XCTAssertEqual(days.lastDay(inWeek: day(12, 7)), day(12, 10))
        XCTAssertEqual(days.lastDay(inWeek: day(12, 7), flow: .income), day(12, 8))
        XCTAssertEqual(days.lastDay(inWeek: day(11, 23)), day(11, 29), "an empty week gives its Sunday")
        XCTAssertEqual(build([]).lastDay(inWeek: day(12, 21)), day(12, 22), "never a day still to come")
        XCTAssertEqual(days.lastDay(of: days.periods[0]), day(12, 22))
        XCTAssertEqual(days.lastDay(of: days.periods[1]), day(11, 24))
        XCTAssertEqual(days.lastIncomeDay(upTo: day(12, 22)), day(12, 8))
        XCTAssertNil(days.lastIncomeDay(upTo: day(12, 7)))
    }

    private func sketch(_ items: [TransactionDays.Item]) -> String {
        items.map { item in
            switch item {
            case .period: "P"
            case .header(_, let total): total.map { "H\(Int($0))" } ?? "H"
            case .row: "r"
            case .emptyDay: "e"
            case .emptyWeek: "w"
            }
        }.joined(separator: " ")
    }

    func testListStartsAtTheDayAndMarksPeriods() {
        let days = build([tx(5, 12, 22), tx(3, 12, 20), tx(4, 12, 20, hour: 11), tx(9, 11, 25, .income), tx(2, 11, 24), tx(8, 11, 3, .income)])
        XCTAssertEqual(sketch(days.items(from: day(12, 22), flow: nil)), "H5 r H7 r r H r P H2 r H r")
        XCTAssertEqual(sketch(days.items(from: day(12, 21), flow: nil)), "H e H7 r r H r P H2 r H r")
        XCTAssertEqual(sketch(days.items(from: day(12, 20), flow: .expense)), "H7 r r P H2 r")
        XCTAssertEqual(sketch(days.items(from: day(12, 22), flow: .income)), "w H9 r P H8 r")
        XCTAssertEqual(sketch(days.items(from: day(11, 26), flow: .income)), "H e H9 r P H8 r")
        XCTAssertEqual(sketch(build([]).items(from: day(12, 22), flow: nil)), "H e")
    }

    /// Each day is shaded on its own period's scale, not the whole history's.
    func testShadeFollowsItsPeriod() {
        let days = build([tx(1000, 12, 1), tx(900, 12, 2), tx(800, 12, 3), tx(100, 12, 4), tx(100, 11, 4), tx(10, 11, 5), tx(9, 11, 6), tx(8, 11, 7)])
        XCTAssertEqual(days.day(day(12, 4))?.level, 1)
        XCTAssertEqual(days.day(day(11, 4))?.level, 4)
    }
}
