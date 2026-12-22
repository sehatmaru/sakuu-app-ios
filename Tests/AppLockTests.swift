import XCTest
@testable import Sakuu

@MainActor
final class AppLockTests: XCTestCase {
    func testLocksAfterTheChosenTimeAway() {
        XCTAssertTrue(AppLock.shouldLock(away: nil, delayMinutes: 5))   // cold start
        XCTAssertTrue(AppLock.shouldLock(away: .seconds(1), delayMinutes: 0))
        XCTAssertFalse(AppLock.shouldLock(away: .seconds(59), delayMinutes: 1))
        XCTAssertTrue(AppLock.shouldLock(away: .seconds(60), delayMinutes: 1))
        XCTAssertFalse(AppLock.shouldLock(away: .seconds(299), delayMinutes: 5))
    }
}
