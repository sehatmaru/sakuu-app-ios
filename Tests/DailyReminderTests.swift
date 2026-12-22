import XCTest
@testable import Sakuu

@MainActor
final class DailyReminderTests: XCTestCase {
    private let cal = Calendar.current
    private func date(_ day: Int, _ hour: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))! }

    func testTodayRingsOnlyWhenNothingIsRecordedAndTheTimeIsAhead() {
        let open = NotificationManager.dailyReminderDates(now: date(22, 9), minutes: 20 * 60, recordedToday: false)
        XCTAssertEqual(open.first, date(22, 20))
        XCTAssertEqual(open.count, 14)

        let recorded = NotificationManager.dailyReminderDates(now: date(22, 9), minutes: 20 * 60, recordedToday: true)
        XCTAssertEqual(recorded.first, date(23, 20))

        let late = NotificationManager.dailyReminderDates(now: date(22, 21), minutes: 20 * 60, recordedToday: false)
        XCTAssertEqual(late.first, date(23, 20))
    }
}
