import XCTest
@testable import Sakuu

final class AppUpdateTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testNewerBuildAsksSoftly() {
        XCTAssertEqual(AppUpdatePolicy.decide(current: 7, latest: 8, required: 0, snoozedUntil: nil, now: now), .soft)
    }

    func testSameOrOlderLatestAsksNothing() {
        XCTAssertEqual(AppUpdatePolicy.decide(current: 8, latest: 8, required: 0, snoozedUntil: nil, now: now), .none)
        XCTAssertEqual(AppUpdatePolicy.decide(current: 9, latest: 8, required: 0, snoozedUntil: nil, now: now), .none)
    }

    func testSnoozeHoldsTheSheetBackUntilItEnds() {
        let until = now.addingTimeInterval(60)
        XCTAssertEqual(AppUpdatePolicy.decide(current: 7, latest: 8, required: 0, snoozedUntil: until, now: now), .none)
        XCTAssertEqual(AppUpdatePolicy.decide(current: 7, latest: 8, required: 0, snoozedUntil: until, now: until), .soft)
    }

    func testRequiredBuildBlocksAndIgnoresSnooze() {
        let until = now.addingTimeInterval(3600)
        XCTAssertEqual(AppUpdatePolicy.decide(current: 7, latest: 9, required: 8, snoozedUntil: until, now: now), .blocking)
        XCTAssertEqual(AppUpdatePolicy.decide(current: 8, latest: 9, required: 8, snoozedUntil: nil, now: now), .soft)
    }

    func testChecksAreAtLeastTwelveHoursApartUnlessBlocked() {
        XCTAssertTrue(AppUpdatePolicy.isCheckDue(lastCheck: nil, now: now, blocked: false))
        XCTAssertFalse(AppUpdatePolicy.isCheckDue(lastCheck: now.addingTimeInterval(-11 * 3600), now: now, blocked: false))
        XCTAssertTrue(AppUpdatePolicy.isCheckDue(lastCheck: now.addingTimeInterval(-12 * 3600), now: now, blocked: false))
        XCTAssertTrue(AppUpdatePolicy.isCheckDue(lastCheck: now, now: now, blocked: true))
    }

    func testWhatsNewShowsForAnUpdateAndOnlyOnce() {
        XCTAssertTrue(AppUpdatePolicy.shouldShowWhatsNew(lastSeen: 0, current: 8))
        XCTAssertTrue(AppUpdatePolicy.shouldShowWhatsNew(lastSeen: 7, current: 8))
        XCTAssertFalse(AppUpdatePolicy.shouldShowWhatsNew(lastSeen: 8, current: 8))
    }

    func testReleaseDecodesTheServerShape() throws {
        let json = """
        {"build": 7, "version": "1.0.0", "released_at": "2026-12-16T07:30:00.123456+00:00",
         "notes_id": ["a"], "notes_en": ["b"], "required_build": 0}
        """
        let release = try JSONDecoder().decode(AppRelease.self, from: Data(json.utf8))
        XCTAssertEqual(release.build, 7)
        XCTAssertEqual(release.requiredBuild, 0)
        XCTAssertNotNil(release.date)
        XCTAssertEqual(release.notesEn, ["b"])
        XCTAssertEqual(release.notes(.fixed), [])
        XCTAssertTrue(release.hasNotes)
        let nullRelease = try JSONDecoder().decode(AppRelease?.self, from: Data("null".utf8))
        XCTAssertNil(nullRelease)
    }

    func testGroupsDecodeAndFallBackToIndonesian() throws {
        let json = """
        {"build": 8, "version": "1.0.0", "released_at": "2026-12-17T01:00:00+00:00",
         "notes_id": ["baru"], "notes_en": [], "improved_id": ["lebih baik"], "improved_en": ["better"],
         "fixed_id": [], "fixed_en": [], "required_build": 0}
        """
        let release = try JSONDecoder().decode(AppRelease.self, from: Data(json.utf8))
        XCTAssertEqual(release.notes(.improved).count, 1)
        XCTAssertEqual(release.notes(.new), ["baru"])
        XCTAssertEqual(release.notes(.fixed), [])
    }

    // MARK: - Cards

    private func release(_ fields: [String: Any]) throws -> AppRelease {
        let base: [String: Any] = ["build": 10, "version": "1.0.0", "notes_id": [String](), "notes_en": [String]()]
        return try JSONDecoder().decode(AppRelease.self, from: JSONSerialization.data(withJSONObject: base.merging(fields) { $1 }))
    }

    private func inLanguage(_ code: String, _ body: () throws -> Void) rethrows {
        let old = UserDefaults.standard.string(forKey: "appLanguage")
        UserDefaults.standard.set(code, forKey: "appLanguage")
        defer { UserDefaults.standard.set(old, forKey: "appLanguage") }
        try body()
    }

    func testOldNotesSplitIntoTitleAndDetail() throws {
        try inLanguage("id") {
            let cards = try release(["notes_id": ["Halaman Langganan: lihat paket: semua.", "Siri bahasa Inggris."],
                                     "improved_id": ["Laporan PDF"]]).cards
            XCTAssertEqual(cards, [ReleaseCard(title: "Halaman Langganan", detail: "Lihat paket: semua."),
                                   ReleaseCard(title: "Siri bahasa Inggris"), ReleaseCard(title: "Laporan PDF")])
        }
    }

    func testServerCardsWinAndFallBackToIndonesian() throws {
        let indonesian: [[String: Any]] = [["module": "smart_tracker", "title": "Kolom catat", "detail": "Tulis."]]
        try inLanguage("en") {
            let both = try release(["notes_id": ["lama"], "cards_id": indonesian, "cards_en": [["title": "Quick entry"]]])
            XCTAssertEqual(both.cards, [ReleaseCard(title: "Quick entry")])
            XCTAssertEqual(try release(["notes_id": ["lama"], "cards_id": indonesian, "cards_en": [Any]()]).cards.first?.title, "Kolom catat")
            XCTAssertEqual(try release(["notes_id": ["lama"], "cards_id": NSNull()]).cards.first?.title, "lama")
        }
    }

    func testIconComesFromTheModule() {
        XCTAssertEqual(ReleaseCard(module: "budgets", title: "Dompet").icon, ReleaseModule.budgets.icon)
        XCTAssertEqual(ReleaseCard(module: "belum ada", title: "Filter kategori di Transaksi").icon, ReleaseModule.categories.icon)
        XCTAssertEqual(ReleaseCard(title: "Laporan PDF baru", detail: "Ringkasan dan budget.").icon, ReleaseModule.export.icon)
        XCTAssertEqual(ReleaseCard(title: "Siri in English").icon, ReleaseModule.smartTracker.icon)
        XCTAssertEqual(ReleaseCard(title: "Lebih rapi").icon, ReleaseModule.whatsNew.icon)
    }

    func testHeadlineFallsBackToAFixThenTheVersion() throws {
        try inLanguage("id") {
            XCTAssertEqual(try release(["notes_id": ["Beranda baru: rapi."], "fixed_id": ["warna"]]).headline, "Beranda baru")
            XCTAssertEqual(try release(["fixed_id": ["warna dompet Cash"]]).headline, "Warna dompet Cash")
            let empty = try release([:])
            XCTAssertEqual(empty.headline, "Versi 1.0.0 (10)")
            XCTAssertFalse(empty.hasNotes)
        }
    }

    func testFixesJoinAsPhrasesAndKeepOldSentencesApart() throws {
        try inLanguage("id") {
            XCTAssertNil(try release([:]).fixesLine)
            XCTAssertEqual(try release(["fixed_id": ["a"]]).fixesLine, "Juga diperbaiki: a.")
            XCTAssertEqual(try release(["fixed_id": ["a", "b", "c"]]).fixesLine, "Juga diperbaiki: a, b, dan c.")
            XCTAssertEqual(try release(["fixed_id": ["Satu.", "Dua."]]).fixesLine, "Juga diperbaiki:\nSatu.\nDua.")
        }
        try inLanguage("en") {
            XCTAssertEqual(try release(["fixed_id": ["a"], "fixed_en": ["x", "y"]]).fixesLine, "Also fixed: x and y.")
        }
    }
}
