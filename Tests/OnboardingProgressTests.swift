import XCTest
@testable import Sakuu

/// BUG-43: a session restored after the app was closed mid-onboarding must show setup again.
final class OnboardingProgressTests: XCTestCase {
    func testInterruptedSetupWithNoWalletsShowsSetup() {
        XCTAssertTrue(OnboardingProgress.needsSetup(markedComplete: false, accountCount: 0))
    }

    func testExistingAccountWithWalletsSkipsSetup() {
        XCTAssertFalse(OnboardingProgress.needsSetup(markedComplete: false, accountCount: 2))
    }

    func testFinishedSetupNeverShowsSetupAgain() {
        XCTAssertFalse(OnboardingProgress.needsSetup(markedComplete: true, accountCount: 0))
    }

    func testUnknownAccountCountDoesNotLockTheUserOut() {
        XCTAssertFalse(OnboardingProgress.needsSetup(markedComplete: false, accountCount: nil))
    }

    /// A guest who skipped the wallets: marked complete when the setup is saved, so the next launch opens Beranda.
    func testNoWalletsAfterAFinishedSetupDoesNotAskAgain() {
        let id = UUID()
        defer { UserDefaults.standard.removeObject(forKey: "setupCompleted." + id.uuidString) }
        XCTAssertTrue(OnboardingProgress.needsSetup(markedComplete: OnboardingProgress.isComplete(authUserId: id), accountCount: 0))
        OnboardingProgress.markComplete(authUserId: id)
        XCTAssertFalse(OnboardingProgress.needsSetup(markedComplete: OnboardingProgress.isComplete(authUserId: id), accountCount: 0))
    }
}
