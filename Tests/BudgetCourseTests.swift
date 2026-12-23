import XCTest
@testable import Sakuu

final class BudgetCourseTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Asia/Jakarta")!
        return c
    }()

    private func day(_ m: Int, _ d: Int, hour: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2026, month: m, day: d, hour: hour))! }

    private func tx(_ id: String, _ amount: Double, _ date: Date, _ type: Transaction.TransactionType = .expense, note: String? = nil) -> Transaction {
        Transaction(id: id, accountId: "a", counterpartyAccountId: nil, categoryId: "c", amount: amount, type: type,
                    description: note, note: nil, date: date, delta: nil)
    }

    /// 25 Nov – 24 Des, seen on 22 Des unless said otherwise.
    private func course(_ transactions: [Transaction], limit: Double = 1_000, now: Date? = nil) -> BudgetCourse {
        BudgetCourse(transactions: transactions, limit: limit, interval: DateInterval(start: day(11, 25), end: day(12, 25)),
                     now: now ?? day(12, 22, hour: 10), calendar: calendar)
    }

    func testTotalsGrowPerDayUpToToday() {
        let c = course([tx("b", 300, day(11, 27)), tx("a", 200, day(11, 25)), tx("in", 900, day(11, 26), .income), tx("old", 50, day(11, 24))])
        XCTAssertEqual(c.dayCount, 30)
        XCTAssertEqual(c.totals.count, 28)
        XCTAssertEqual(Array(c.totals.prefix(4)), [200, 200, 500, 500])
        XCTAssertEqual(c.daysLeft, 3)
        XCTAssertEqual(c.spent, 500)
    }

    /// The one that crosses the limit, in order of time, also when several fall on one day or come unsorted.
    func testOverSince() {
        let c = course([tx("late", 400, day(12, 14, hour: 20)), tx("tips", 200, day(12, 14, hour: 9)), tx("first", 900, day(12, 1)),
                        tx("last", 5, day(12, 20))])
        XCTAssertEqual(c.news, .over(transactionId: "tips"))
        XCTAssertEqual(course([tx("a", 1_500, day(11, 25))]).news, .over(transactionId: "a"), "over on the first day")
    }

    func testOtherNews() {
        XCTAssertEqual(course([tx("a", 1_000, day(12, 1))]).news, .usedUp)
        XCTAssertEqual(course([tx("a", 400, day(12, 1))]).news, .perDay(200))
        XCTAssertEqual(course([tx("a", 400, day(12, 1))], now: day(12, 24, hour: 23)).news, .perDay(600), "last day")
        XCTAssertEqual(course([tx("a", 400, day(12, 1))], now: day(12, 25)).news, .spent)
    }

    /// Whatever the spending looks like, the line ends on the total and never goes down.
    func testLineEndsOnTotalAndNeverFalls() {
        let many: [Transaction] = (0..<80).map { i in
            let amount = Double(i * 37 % 90 + 1)
            return tx("\(i)", amount, day(11, 25).addingTimeInterval(Double(i * 13 % 28) * 86_400))
        }
        let cases: [([Transaction], Date)] = [
            ([], day(12, 22)), ([tx("a", 700, day(11, 25))], day(11, 25)), ([tx("a", 700, day(11, 26))], day(11, 27)),
            ([tx("a", 700, day(12, 24))], day(12, 25)),
            (many, day(12, 22)),
        ]
        for (transactions, now) in cases {
            let c = course(transactions, now: now)
            XCTAssertEqual(c.line.count, c.totals.count)
            XCTAssertEqual(c.line.last, c.spent)
            for (a, b) in zip(c.line, c.line.dropFirst()) { XCTAssertGreaterThanOrEqual(b, a - 0.001) }
        }
    }

    func testDatedAheadCountsToday() {
        XCTAssertEqual(course([tx("a", 100, day(12, 24))]).totals.last, 100)
    }

    func testShortName() {
        XCTAssertNil(tx("a", 1, day(12, 1)).shortName)
        XCTAssertEqual(tx("a", 1, day(12, 1), note: "Uniqlo\nOne District").shortName, "Uniqlo One District")
        XCTAssertEqual(tx("a", 1, day(12, 1), note: String(repeating: "x", count: 60)).shortName?.count, 40)
    }

    /// What one expense did to the budget: "went over" falls on the same one as "over since".
    func testShare() {
        let first = tx("first", 900, day(12, 1)), tips = tx("tips", 200, day(12, 14, hour: 9)), late = tx("late", 5, day(12, 14, hour: 20))
        let c = course([late, tips, first])
        XCTAssertEqual(c.share(of: first)?.line, .uses(percent: 90))
        XCTAssertEqual(c.share(of: tips)?.line, .tips(percent: 20))
        XCTAssertEqual(c.tipping?.id, "tips")
        XCTAssertEqual(c.share(of: late)?.line, .alreadyOver(100))
        XCTAssertEqual(c.share(of: tips)?.before, 900)
    }

    func testShareEdges() {
        let full = tx("full", 1_000, day(12, 1)), next = tx("next", 50, day(12, 2))
        XCTAssertEqual(course([next, full]).share(of: full)?.line, .uses(percent: 100))
        XCTAssertEqual(course([next, full]).share(of: next)?.line, .alreadyUsedUp)
        XCTAssertEqual(course([tx("small", 9, day(12, 1))]).share(of: tx("small", 9, day(12, 1)))?.line, .uses(percent: 0))
        XCTAssertNil(course([full], limit: 0).share(of: full))
        // several at the same moment count in the order of the list, newest first
        let same = [tx("b", 300, day(12, 3)), tx("a", 200, day(12, 3))]
        XCTAssertEqual(course(same).share(of: same[0])?.before, 200)
        XCTAssertEqual(course(same).share(of: same[1])?.before, 0)
        // edited but not loaded again yet: the new amount and date count, not the listed ones
        XCTAssertEqual(course([next, full]).share(of: tx("full", 400, day(12, 5)))?.before, 50)
    }
}
