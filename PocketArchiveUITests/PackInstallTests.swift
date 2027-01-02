import XCTest

/// Production-mode install of a catalog pack, the way a user does it over USB: CI copies a pack into the
/// app's Documents, then this test taps Install on Data status. Runs only in the CI install job.
final class PackInstallTests: TourCase {
    /// The real app, but it asks no server: these packs lack pictures of real cards, and the screenshots of this test are public.
    /// The first test says so itself, when the app asks. For the second one it has been answered.
    private static let quiet = ["-cardPictures", "off"], answered = ["-onlineVersion", "1", "-marketPrices", "NO"]

    func testInstallPackFromDocuments() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PACK_INSTALL_TEST"] == "1", "CI install job only")
        untilPressesArrive()
        let app = XCUIApplication(); app.launchArguments = Self.quiet   // no -uiTesting: real store, real importer, no bundled fixture
        app.launch()
        func shot(_ n: String) { let a = XCTAttachment(screenshot: app.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a) }
        shot("90-first-launch-no-catalog")
        tab(app, "profile")   // one press: if it gets lost now, the app lost it
        tap(app, "catalog-notice")   // only there while something is missing
        let install = app.buttons["install-local-pack"]
        XCTAssertTrue(install.waitForExistence(timeout: patience), "pack copied into Documents is listed")
        shot("91-data-status-pack-found")
        install.tap()
        // As soon as there is a catalog the app asks whether it may load anything, once.
        let no = app.buttons["online-no"]
        XCTAssertTrue(no.waitForExistence(timeout: 120)); shot("91b-may-it-load"); no.tap(); XCTAssertTrue(no.waitForNonExistence(timeout: patience))
        let msg = app.staticTexts["import-message"]
        XCTAssertTrue(msg.waitForExistence(timeout: 120))
        shot("92-pack-installed")
        XCTAssertTrue(msg.label.hasPrefix("Installed catalog pack"), msg.label)
        tab(app, "explore")
        XCTAssertTrue(app.buttons["all-eras"].waitForExistence(timeout: patience), "the eras are on the home page after install")
        shot("93-explore-after-install")
        oldestEra(app)
    }

    /// A brand-new simulator now and then loses the first press of all: the page is drawn, nothing on it moves, and a minute later it is
    /// still there. Apple's own Settings app takes the first ones, until it answers. This never fails; the log says how many were lost.
    private func untilPressesArrive() {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences"); settings.launch()
        func row(_ name: String) -> XCUIElement { settings.descendants(matching: .any).matching(NSPredicate(format: "label == %@", name)).firstMatch }
        var presses = 0
        if row("General").waitForExistence(timeout: patience) {
            while presses < 6, !row("About").exists {
                guard row("General").exists, row("General").isHittable else { break }
                row("General").tap(); presses += 1; _ = row("About").waitForExistence(timeout: 10)
            }
        }
        print("PRESSES", row("About").exists ? "Settings answered number \(presses)" : "Settings answered none of \(presses)")
        settings.terminate()
    }

    private func oldestEra(_ app: XCUIApplication, _ why: String = "every era can be browsed") {
        if app.buttons["all-eras"].waitForExistence(timeout: 5) { reach(app, app.buttons["all-eras"]).tap() }
        XCTAssertTrue(app.buttons["era-english/original-series"].waitForExistence(timeout: patience), why)
    }

    /// A newer pack in three parts. Parts 1 and 3 are on the phone; part 3 holds only a picture the first pack installed.
    /// Part 2 holds only a picture too, so the pack can be used without it, and it is added afterwards. CI copies it in when this
    /// test asks for it (scripts/make_ci_packs.py, screenshots.yml).
    func testInstallPackInParts() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["PACK_INSTALL_TEST"] == "1", "CI install job only")
        let app = XCUIApplication(); app.launchArguments = Self.quiet + Self.answered
        app.launch()
        func shot(_ n: String) { let a = XCTAttachment(screenshot: app.screenshot()); a.name = n; a.lifetime = .keepAlways; add(a) }
        func openDataStatus() {   // from Profile, or from Settings when coming back
            let row = app.buttons["open-data-status"]
            if !row.waitForExistence(timeout: 2) { tap(app, "open-settings") }
            XCTAssertTrue(row.waitForExistence(timeout: patience)); row.tap()
        }
        let profile = app.buttons["tab-profile"]
        // Just after a start the simulator can take a few seconds longer to pass presses on than the page takes to be there.
        XCTAssertTrue(profile.waitForExistence(timeout: patience)); XCTAssertTrue(wait(patience) { profile.isHittable }, "it can be pressed"); profile.tap()
        openDataStatus()
        let install = app.buttons["install-local-parts"]
        XCTAssertTrue(install.waitForExistence(timeout: patience), "the parts are listed as one pack")
        XCTAssertTrue(install.label.contains("Install 2 parts"), install.label)
        install.tap()
        let needed = app.staticTexts["parts-needed"]
        XCTAssertTrue(needed.waitForExistence(timeout: 60))
        XCTAssertTrue(NSPredicate(format: "label == %@", "Still needed: part 2.").evaluate(with: needed), needed.label)
        XCTAssertTrue(app.staticTexts["import-message"].waitForExistence(timeout: patience))
        shot("94-part-1-in")
        tab(app, "explore")
        oldestEra(app, "the installed catalog stays in use")

        profile.tap(); let use = app.buttons["use-pack"], message = app.staticTexts["import-message"]
        XCTAssertTrue(use.waitForExistence(timeout: patience), "all it lacks is a picture"); reach(app, use).tap()
        XCTAssertTrue(use.waitForNonExistence(timeout: 60)); XCTAssertTrue(message.waitForExistence(timeout: patience))
        XCTAssertTrue(message.label.hasPrefix("Installed catalog pack"), message.label); XCTAssertFalse(needed.exists); shot("94b-used-without-part-2")

        try Data().write(to: URL(fileURLWithPath: "/tmp/cipack/want-part-2"))
        let last = NSPredicate(format: "label CONTAINS 'Add 1 part with pictures'")
        for _ in 0..<15 {
            app.navigationBars["Data status"].buttons.firstMatch.tap()   // back to Settings, then look again
            openDataStatus()
            if install.waitForExistence(timeout: 5), last.evaluate(with: install) { break }
        }
        XCTAssertTrue(last.evaluate(with: install), install.label)
        shot("95-part-2-found")
        install.tap()
        XCTAssertTrue(install.waitForNonExistence(timeout: 60)); XCTAssertTrue(message.waitForExistence(timeout: patience))
        XCTAssertTrue(message.label.hasPrefix("Installed catalog pack"), message.label)
        XCTAssertFalse(needed.exists, "nothing is missing any more")

        let delete = app.buttons["delete-local-pack"]
        XCTAssertTrue(delete.waitForExistence(timeout: patience)); shot("96-pack-complete")
        delete.tap()
        let confirm = app.buttons["Delete 3 files"]
        XCTAssertTrue(confirm.waitForExistence(timeout: patience)); confirm.tap()
        XCTAssertTrue(delete.waitForNonExistence(timeout: patience))
        // The whole pack of the first test is the older one now: its file can go, but nothing offers to install it.
        XCTAssertTrue(app.buttons["delete-older-pack"].exists); XCTAssertFalse(app.buttons["install-local-pack"].exists); shot("97-older-pack")
        tab(app, "explore")
        oldestEra(app)
    }
}
