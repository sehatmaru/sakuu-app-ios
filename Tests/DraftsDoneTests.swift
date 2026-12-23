import UserNotifications
import XCTest
@testable import Sakuu

@MainActor
final class DraftsDoneTests: XCTestCase {
    private func run(_ saved: Int, _ ignored: Int) -> DraftsDone.Run {
        .init(saved: saved, ignored: ignored, toast: nil, close: {}, reopen: nil)
    }

    func testCardsStopAtThreeAndFaceFollowsWhatWasSaved() {
        XCTAssertEqual([0, 1, 3, 9].map { run($0, 1).cards }, [0, 1, 3, 3])
        XCTAssertEqual(run(1, 4).level, .healthy)
        XCTAssertEqual(run(0, 4).level, .fair)
    }

    func testTitleDoesNotClaimDraftsWereCheckedWhenNothingHappened() {
        XCTAssertNotEqual(run(0, 0).title, run(0, 1).title)
        XCTAssertTrue(run(0, 0).words.strong.isEmpty)
        XCTAssertTrue(run(3, 1).words.strong.contains("3"))
        XCTAssertTrue(run(3, 1).words.rest.contains("1"))
        XCTAssertTrue(run(2, 0).words.rest.isEmpty)
    }

    func testOnlyNotificationsWithTheDraftRouteAreCleared() {
        let content = UNMutableNotificationContent()
        let request = { UNNotificationRequest(identifier: "draft-1", content: content, trigger: nil) }
        XCTAssertFalse(DraftNotifier.isAboutDrafts(request()), "explain has the same id prefix but no route")
        content.userInfo = ["route": DraftNotifier.route]
        XCTAssertTrue(DraftNotifier.isAboutDrafts(request()))
        content.userInfo = ["route": NotificationManager.dailyRoute]
        XCTAssertFalse(DraftNotifier.isAboutDrafts(request()))
    }
}
