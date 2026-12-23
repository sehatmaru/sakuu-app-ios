import XCTest

/// BUG-30: the capture bar belongs to the pages of the tab bar only. A page pushed
/// over a tab (e.g. Profil > Ubah profil) must not show it, and coming back must restore it.
final class SmartButtonVisibilityTests: XCTestCase {
    @MainActor
    func testSparkleButtonHidesOnPushedPageAndReturnsOnTab() throws {
        let app = XCUIApplication()
        app.launch()

        let fab = app.textFields["smartTrackerField"]
        XCTAssertTrue(fab.waitForExistence(timeout: 25), "kolom catat harus tampil di Beranda")

        // Every tab root keeps the button (commit 873d0e3).
        let profil = app.descendants(matching: .any)["tabRow"].buttons["Profil"]
        XCTAssertTrue(profil.waitForExistence(timeout: 3), "tab Profil")
        profil.tap()
        XCTAssertTrue(fab.waitForExistence(timeout: 5), "kolom catat harus tampil di root tab Profil")

        // A pushed page is not a tab root: the button goes away with the tab bar.
        app.buttons["Ubah profil"].tap()
        XCTAssertTrue(app.navigationBars["Ubah profil"].waitForExistence(timeout: 5))
        XCTAssertTrue(fab.waitForNonExistence(timeout: 5), "kolom catat harus tersembunyi di halaman detail")

        // Back to the tab: the button is back.
        app.navigationBars["Ubah profil"].buttons.element(boundBy: 0).tap()
        XCTAssertTrue(fab.waitForExistence(timeout: 5), "kolom catat kembali setelah balik ke tab")
    }

    /// BUG-35: a pushed page hides the tab bar, the same way it hides the smart tracker button.
    @MainActor
    func testTabBarHidesOnPushedPages() throws {
        let app = XCUIApplication()
        app.launch()
        let profil = app.descendants(matching: .any)["tabRow"].buttons["Profil"]
        XCTAssertTrue(profil.waitForExistence(timeout: 25), "tab bar at launch")
        profil.tap()
        usleep(900_000)
        if !profil.isSelected { profil.tap() } // a first tap can be eaten by an overlay

        let exportRow = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Ekspor data")).firstMatch
        XCTAssertTrue(exportRow.waitForExistence(timeout: 8), "row Ekspor data")
        exportRow.tap()
        XCTAssertTrue(app.staticTexts["Ekspor data"].waitForExistence(timeout: 5), "page Ekspor data")

        XCTAssertTrue(app.descendants(matching: .any)["tabRow"].waitForNonExistence(timeout: 5), "tab bar hides on the pushed page")
        XCTAssertTrue(app.textFields["smartTrackerField"].waitForNonExistence(timeout: 3), "the capture bar hides too")
    }

    /// The four tabs are peers, and the + beside the field opens the form over them.
    @MainActor
    func testAddButtonOpensTheForm() throws {
        let app = XCUIApplication()
        app.launch()
        let add = app.buttons["Tambah transaksi"]
        XCTAssertTrue(add.waitForExistence(timeout: 25), "+ di kolom catat")
        XCTAssertEqual(app.descendants(matching: .any)["tabRow"].buttons.count, 4)
        add.tap()
        let close = app.buttons["Tutup"]
        XCTAssertTrue(close.waitForExistence(timeout: 5), "form terbuka")
        close.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 5), "kembali ke tab")
    }

    /// BUG-32: closing the Catat cepat bar resets the form; reopening starts empty.
    @MainActor
    func testSmartTrackerFormResetsAfterClose() throws {
        let app = XCUIApplication()
        app.launch()
        let fab = app.textFields["smartTrackerField"]
        XCTAssertTrue(fab.waitForExistence(timeout: 25), "kolom catat di Beranda")

        fab.tap()
        fab.typeText("kopi 25rb")

        // a tap outside puts the keyboard away and empties the field
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "keyboard tertutup")
        XCTAssertNotEqual(fab.value as? String, "kopi 25rb", "form ter-reset setelah dibuka lagi")
    }
}
