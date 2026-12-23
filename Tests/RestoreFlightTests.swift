import XCTest
@testable import Sakuu

final class RestoreFlightTests: XCTestCase {
    func testStartsInItsPlaceAndEndsAboveTheScreen() {
        for start: CGFloat in [70, 400, 800] {
            XCTAssertEqual(RestoreFlight.y(0, from: start), start)
            XCTAssertEqual(RestoreFlight.y(0.4, from: start), start - 56, accuracy: 0.5)
            XCTAssertEqual(RestoreFlight.y(1, from: start), -180, accuracy: 0.5)
        }
    }

    /// Also for a card that was already scrolled out at the top.
    func testNeverMovesDown() {
        for start: CGFloat in [-200, 70, 800] {
            let places = stride(from: CGFloat(0), through: 1, by: 0.05).map { RestoreFlight.y($0, from: start) }
            XCTAssertEqual(places, places.sorted(by: >))
        }
    }

    func testIsWholeOnceItIsOut() {
        XCTAssertEqual(RestoreFlight.opening(0), 0)
        XCTAssertEqual(RestoreFlight.opening(0.4), 1)
    }
}
