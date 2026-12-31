import XCTest

/// What someone sees and can do about their data. The demo asks no server, whatever is answered.
final class PrivacyFlowTests: DemoCase {
    /// The test catalog has prices, which the demo's hasn't. It asks for them once they are allowed, as the app does; it never asks for pictures.
    private func launchWithPrices(_ extra: [String]) -> XCUIApplication {
        let app = XCUIApplication(); app.launchArguments = ["-uiTesting"] + extra; app.launch()
        XCTAssertTrue(app.buttons["tab-explore"].waitForExistence(timeout: patience)); return app
    }
    private func openPrivacy(_ app: XCUIApplication) {
        tab(app, "profile"); if !app.buttons["open-privacy"].exists { tap(app, "open-settings") }
        seek(app, app.buttons["open-privacy"]).tap(); XCTAssertTrue(app.navigationBars["Privacy and data"].waitForExistence(timeout: patience)); settle()
    }
    private func isOn(_ s: XCUIElement) -> Bool { s.value as? String == "1" }

    /// Asked once, before anything is loaded. No is as easy as yes, and can be taken back.
    func testNothingIsLoadedWithoutAYes() {
        let app = launchWithPrices(["-demoAsk", "-openCard", "english/base-set/4"])
        let no = app.buttons["online-no"], yes = app.buttons["online-yes"]
        XCTAssertTrue(no.waitForExistence(timeout: patience)); shot(app, "x01-question", wait: 1)
        XCTAssertTrue(yes.exists); XCTAssertEqual(no.frame.width, yes.frame.width, accuracy: 2, "both are as big"); XCTAssertEqual(no.frame.height, yes.frame.height, accuracy: 2)
        app.swipeDown(velocity: 2500); settle(); XCTAssertTrue(no.exists, "swiping it away is no answer")
        no.tap(); XCTAssertTrue(no.waitForNonExistence(timeout: patience))
        let off = contains(app, "Prices are switched off"); seek(app, off); shot(app, "x02-card-without-prices", wait: 0.8); off.tap()
        XCTAssertTrue(app.navigationBars["Privacy and data"].waitForExistence(timeout: patience)); let prices = app.switches["allow-prices"].firstMatch
        XCTAssertTrue(prices.waitForExistence(timeout: patience)); XCTAssertFalse(isOn(prices))
        prices.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap(); XCTAssertTrue(wait { self.isOn(prices) }, "a no can be taken back"); shot(app, "x03-prices-on", wait: 0.8)
        back(app); XCTAssertTrue(off.waitForNonExistence(timeout: patience))
    }

    /// Builds of main come without prices for now: no page may offer, ask about or miss them.
    func testABuildWithoutPrices() {
        let app = launchWithPrices(["-demoAsk", "-withoutPrices", "-openCard", "english/base-set/4"])
        let yes = app.buttons["online-yes"]; XCTAssertTrue(yes.waitForExistence(timeout: patience)); XCTAssertTrue(contains(app, "Load pictures?").exists); XCTAssertFalse(contains(app, "arket price").exists)
        shot(app, "x05-question-without-prices", wait: 1); yes.tap(); XCTAssertTrue(yes.waitForNonExistence(timeout: patience)); settle()
        pages(app, "x06-card", 3); XCTAssertFalse(contains(app, "Prices are switched off").exists); XCTAssertFalse(app.staticTexts["Market price"].exists)
        tab(app, "explore"); pages(app, "x07-home", 2)
        openPrivacy(app); XCTAssertTrue(app.buttons["privacy-pictures"].exists); XCTAssertFalse(app.switches["allow-prices"].exists); shot(app, "x08-privacy-without-prices")
    }

    func testPrivacyAndLicenses() {
        let app = launch(); openPrivacy(app); pages(app, "x10-privacy", 3)
        for _ in 0..<4 { app.swipeDown(velocity: 3000) }
        seek(app, app.buttons["privacy-pictures"]).tap(); XCTAssertTrue(app.navigationBars["Card pictures"].waitForExistence(timeout: patience)); back(app); back(app)
        seek(app, app.buttons["open-licenses"]).tap(); XCTAssertTrue(app.navigationBars["Licenses"].waitForExistence(timeout: patience)); shot(app, "x11-licenses", wait: 0.8)
        for id in ["cardcorpus-data", "cardcorpus-scanner", "pokeapi", "tcgdex"] { XCTAssertTrue(app.buttons["license-\(id)"].exists, id) }
        app.buttons["license-cardcorpus-scanner"].tap(); XCTAssertTrue(contains(app, "Apache License").waitForExistence(timeout: patience), "the whole text is there"); shot(app, "x12-license-text", wait: 0.8)
    }

    /// Everything goes, stays gone after a restart, and the app still works.
    func testErasingEverything() {
        var app = launch(["-keepData", "-resetData"])
        openPrivacy(app); seek(app, app.buttons["erase-everything"]).tap()
        let keep = app.buttons["Erase, but keep the backups"], all = app.buttons["Erase the backups too"]
        XCTAssertTrue(all.waitForExistence(timeout: patience)); XCTAssertTrue(keep.exists); shot(app, "x20-erase-question", wait: 0.8)
        app.buttons["Cancel"].firstMatch.tap(); XCTAssertTrue(all.waitForNonExistence(timeout: patience)); XCTAssertTrue(app.navigationBars["Privacy and data"].exists, "nothing happens without a yes")
        app.buttons["erase-everything"].tap(); press(all)
        XCTAssertTrue(contains(app, "Everything you recorded is erased").waitForExistence(timeout: patience)); shot(app, "x21-erased")
        tab(app, "binders"); XCTAssertTrue(app.buttons["open-binder"].waitForNonExistence(timeout: patience), "no binder is left"); shot(app, "x22-binders-empty", wait: 0.8)
        tab(app, "pokedex"); shot(app, "x23-pokedex-still-works", wait: 0.8); app.terminate()

        app = XCUIApplication(); app.launchArguments = ["-demoCatalog", folder, "-keepData"]; app.launch()   // without its made-up collection
        XCTAssertTrue(app.buttons["tab-binders"].waitForExistence(timeout: patience)); tab(app, "binders"); settle()
        XCTAssertFalse(app.buttons["open-binder"].exists, "and they don't come back"); shot(app, "x24-after-a-restart", wait: 0.8)
    }
}
