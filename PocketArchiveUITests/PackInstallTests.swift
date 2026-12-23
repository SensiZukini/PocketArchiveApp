import XCTest

/// Production-mode install of a catalog pack, the way a user does it over USB: CI copies a pack into the
/// app's Documents, then this test taps Install on Data status. Runs only in the CI install job.
final class PackInstallTests: XCTestCase {
    func testInstallPackFromDocuments() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PACK_INSTALL_TEST"] == "1", "CI install job only")
        let app = XCUIApplication()   // no -uiTesting: real store, real importer, no bundled fixture
        app.launch()
        func shot(_ n: String) { let a = XCTAttachment(screenshot: app.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a) }
        shot("90-first-launch-no-catalog")
        app.buttons["tab-profile"].tap()
        let open = app.buttons["open-data-status"]
        XCTAssertTrue(open.waitForExistence(timeout: 10)); open.tap()
        let install = app.buttons["install-local-pack"]
        XCTAssertTrue(install.waitForExistence(timeout: 10), "pack copied into Documents is listed")
        shot("91-data-status-pack-found")
        install.tap()
        let msg = app.staticTexts["import-message"]
        XCTAssertTrue(msg.waitForExistence(timeout: 120))
        shot("92-pack-installed")
        XCTAssertTrue(msg.label.hasPrefix("Installed catalog pack"), msg.label)
        app.buttons["tab-explore"].tap()
        XCTAssertTrue(app.buttons["era-english/original-series"].waitForExistence(timeout: 10), "the eras are on the home page after install")
        shot("93-explore-after-install")
    }
}
