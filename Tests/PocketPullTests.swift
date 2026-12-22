import XCTest
@testable import Sakuu

final class PocketPullTests: XCTestCase {
    func testFollowsTheFingerThenLagsPastTheOpeningPoint() {
        XCTAssertEqual(PocketPull.distance(for: 30), 0)      // to the right
        XCTAssertEqual(PocketPull.distance(for: -50), 50)
        XCTAssertEqual(PocketPull.distance(for: -184), 129, accuracy: 0.01)
        XCTAssertEqual(PocketPull.distance(for: -900), 150)
    }

    func testOpensFrom84() {
        XCTAssertFalse(PocketPull.opens(at: 83.9))
        XCTAssertTrue(PocketPull.opens(at: 84))
    }

    func testBalanceIsGoneAt48BeforeTheTipShows() {
        XCTAssertEqual(PocketPull.balanceOpacity(at: 18), 1)
        XCTAssertEqual(PocketPull.balanceOpacity(at: 48), 0)
        XCTAssertEqual(PocketPull.tipOpacity(at: 48), 0)
        XCTAssertGreaterThan(PocketPull.tipOpacity(at: 60), 0)
    }
}
