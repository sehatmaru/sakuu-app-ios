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
}
