import XCTest
@testable import Sakuu

final class SetupDraftTests: XCTestCase {
    private func freshDefaults() -> UserDefaults {
        let defaults = UserDefaults(suiteName: "SetupDraftTests")!
        defaults.removePersistentDomain(forName: "SetupDraftTests")
        return defaults
    }

    /// TC-01-018: answers, the step and a redeemed referral code come back after the app is killed.
    func testDraftSurvivesARestart() {
        let defaults = freshDefaults()
        let draft = SetupDraft(step: 3, name: "Uji", payday: 25, picked: ["bca"], amounts: ["bca": 100_000], referralAccepted: true,
                               version: SetupDraft.currentVersion, openerDone: true, walletsSkipped: true, card: "bca")
        SetupDraftStore.save(draft, owner: "a", defaults: defaults)
        XCTAssertEqual(SetupDraftStore.load(owner: "a", defaults: defaults), draft)
    }

    /// A draft saved while the Budget and Cara mencatat steps still existed has no version: Budget, Cara mencatat
    /// and Gajian (old 5 to 7) all land on Gajian, and Saku Plus (old 8) on Pro.
    func testDraftsWithoutAVersionLandOnTheRightStep() {
        XCTAssertEqual((1...8).map { SetupDraft(step: $0).currentStep }, [1, 1, 2, 3, 3, 3, 3, 4])
    }

    /// Version 2: name, wallets, balances, categories, payday, Pro.
    func testVersion2StepsMapToTheShorterSetup() {
        XCTAssertEqual((1...6).map { SetupDraft(step: $0, version: 2).currentStep }, [1, 1, 2, 3, 3, 4])
        XCTAssertEqual((1...4).map { SetupDraft(step: $0, version: 3).currentStep }, [1, 2, 3, 4])
    }

    /// What build 14 really wrote still opens: the new fields are missing and the removed ones are still there.
    func testAStoredVersion2DraftCanStillBeRead() throws {
        let json = #"{"step":5,"name":"Dina","selectedCategories":["income_salary"],"payday":25,"picked":["jago","bca"],"amounts":{"bca":50000},"referralCode":"","referralAccepted":false,"version":2}"#
        let draft = try JSONDecoder().decode(SetupDraft.self, from: Data(json.utf8))
        XCTAssertEqual(draft.currentStep, 3)
        XCTAssertTrue(draft.isPastOpener)
        XCTAssertEqual(draft.wallets(from: ["bca", "bni", "jago"]), ["bca", "jago"], "in the order offered, not tapped")
        XCTAssertEqual(draft.amounts["bca"], 50_000)
    }

    func testNoWalletsMeansNoneOnlyFromVersion3() {
        XCTAssertEqual(SetupDraft(version: 2).wallets(from: ["bca", "bni"]), ["bca", "bni"])
        XCTAssertEqual(SetupDraft(version: 3).wallets(from: ["bca", "bni"]), [])
    }

    func testTheOpeningPlaysOnlyWhileTheNameIsNotDone() {
        XCTAssertFalse(SetupDraft(step: 1, version: 2).isPastOpener)
        XCTAssertTrue(SetupDraft(step: 2, version: 2).isPastOpener)
        XCTAssertFalse(SetupDraft(version: 3).isPastOpener)
        XCTAssertTrue(SetupDraft(version: 3, openerDone: true).isPastOpener)
    }

    func testAnalyticsKeepTheOldStepNumbers() {
        XCTAssertEqual(SetupDraft.analyticsStep(1, isAskingName: true), 1)
        XCTAssertEqual((1...4).map { SetupDraft.analyticsStep($0) }, [2, 3, 5, 6])
    }

    func testDraftsAreKeptPerOwnerAndCleared() {
        let defaults = freshDefaults()
        SetupDraftStore.save(SetupDraft(step: 3), owner: "a", defaults: defaults)
        XCTAssertNil(SetupDraftStore.load(owner: "b", defaults: defaults))
        SetupDraftStore.clear(owner: "a", defaults: defaults)
        XCTAssertNil(SetupDraftStore.load(owner: "a", defaults: defaults))
    }
}
