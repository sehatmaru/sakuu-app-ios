import XCTest
@testable import Sakuu

final class WalletPullTests: XCTestCase {
    func testCardStartsInItsStackAndEndsAtRest() {
        XCTAssertEqual(WalletPull.y(0, from: 400), 400, accuracy: 0.01)
        XCTAssertEqual(WalletPull.y(WalletPull.lifted, from: 400), 342, accuracy: 0.5)
        XCTAssertEqual(WalletPull.y(1, from: 400), 0, accuracy: 0.01)
        XCTAssertEqual(WalletPull.height(0, from: 54, to: 150), 54, accuracy: 0.01)
        XCTAssertEqual(WalletPull.height(1, from: 54, to: 150), 150, accuracy: 0.01)
    }

    func testCardNearItsPlaceDoesNotOvershoot() {
        XCTAssertEqual(WalletPull.y(WalletPull.lifted, from: 30), 0, accuracy: 0.5)
        XCTAssertEqual(WalletPull.y(WalletPull.lifted, from: -40), -40, accuracy: 0.5)
    }

    func testBackwardsShareFadesOut() {
        XCTAssertEqual(WalletPull.share(0, 0.25, 0), 1)
        XCTAssertEqual(WalletPull.share(0.5, 0.25, 0), 0)
    }
}
