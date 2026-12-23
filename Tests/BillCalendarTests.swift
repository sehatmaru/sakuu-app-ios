import XCTest
@testable import Sakuu

final class BillCalendarTests: XCTestCase {
    private func date(_ y: Int, _ m: Int, _ d: Int) -> Date { Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: 9))! }

    private func bill(_ id: String, _ next: String, yearly: Bool = false, active: Bool = true, created: String? = "2026-01-01", source: String? = nil) -> CardSubscription {
        CardSubscription(id: id, accountId: "a", name: id, amount: 1, frequency: yearly ? .yearly : .monthly, nextBillingDate: next, isActive: active,
                         categoryId: nil, note: nil, createdAt: created, updatedAt: nil, sourceTransactionId: source)
    }

    private func month(_ bills: [CardSubscription], offset: Int = 0) -> BillCalendar {
        BillCalendar(subscriptions: bills, offset: offset, now: date(2026, 12, 24))
    }

    func testSplitsTheMonthAtToday() {
        let m = month([bill("late", "2026-12-28"), bill("today", "2027-01-24"), bill("done", "2027-01-10"), bill("paused", "2026-12-26", active: false)])
        XCTAssertEqual(m.coming.map(\.bill.id), ["today", "late"])
        XCTAssertEqual(m.recorded.map(\.bill.id), ["done"])
        XCTAssertEqual(m.bills(on: 26).map(\.id), ["paused"])
    }

    func testThe31stFallsOnTheLastDay() {
        XCTAssertEqual(month([bill("x", "2026-12-31")], offset: 2).day(of: bill("x", "2026-12-31")), 28)
        XCTAssertEqual(month([], offset: 0).day(of: bill("x", "2026-12-31")), 31)
    }

    func testYearlyOnlyInItsMonth() {
        let yearly = bill("y", "2027-03-05", yearly: true)
        XCTAssertNil(month([]).day(of: yearly))
        XCTAssertEqual(month([], offset: 3).day(of: yearly), 5)
    }

    /// Made on 20 Dec for the 10th: nothing was recorded on 10 Dec.
    func testNothingRecordedBeforeItWasMade() {
        XCTAssertNil(month([]).day(of: bill("new", "2027-01-10", created: "2026-12-20T03:00:00+00:00")))
        XCTAssertEqual(month([], offset: 1).day(of: bill("new", "2027-01-10", created: "2026-12-20T03:00:00+00:00")), 10)
        let fromTransaction = bill("tx", "2027-01-10", created: "2026-12-20T03:00:00+00:00", source: "t")
        XCTAssertEqual(month([]).day(of: fromTransaction), 10)
        XCTAssertNil(month([], offset: -1).day(of: fromTransaction))
    }

    func testAYearlyBillKeepsItsMonth() {
        let now = date(2026, 12, 24)
        func next(_ day: Int, _ bill: CardSubscription?) -> DateComponents {
            Calendar.current.dateComponents([.year, .month, .day], from: AddSubscriptionView.nextDate(day: day, for: bill, from: now))
        }
        func ymd(_ y: Int, _ m: Int, _ d: Int) -> DateComponents { DateComponents(year: y, month: m, day: d) }
        XCTAssertEqual(next(20, bill("y", "2027-03-05", yearly: true)), ymd(2027, 3, 20))
        XCTAssertEqual(next(31, bill("y", "2027-02-05", yearly: true)), ymd(2027, 2, 28))
        // passed already: a year later
        XCTAssertEqual(next(10, bill("y", "2026-12-28", yearly: true)), ymd(2027, 12, 10))
        XCTAssertEqual(next(24, bill("y", "2026-12-28", yearly: true)), ymd(2026, 12, 24))
        // the day was not changed
        XCTAssertEqual(next(5, bill("y", "2027-03-05", yearly: true)), ymd(2027, 3, 5))
        // monthly ones move to the next such day, as before
        XCTAssertEqual(next(10, bill("m", "2027-01-05")), ymd(2027, 1, 10))
        XCTAssertEqual(next(31, nil), ymd(2026, 12, 31))
    }

    func testFourPocketsTakeTheMostUsedThenAPickedOne() {
        let all = ["a", "b", "c", "d", "e"].map { Category(id: $0, name: $0, icon: nil, color: nil, type: .expense, systemKey: nil) }
        let row = all.mostUsed(among: ["d", "d", "c", "gone"])
        XCTAssertEqual(row.map(\.id), ["d", "c", "a", "b"])
        XCTAssertEqual(row.pocketRow(with: all[4]).map(\.id), ["d", "c", "a", "e"])
        XCTAssertEqual(row.pocketRow(with: all[0]).map(\.id), ["d", "c", "a", "b"])
    }
}
