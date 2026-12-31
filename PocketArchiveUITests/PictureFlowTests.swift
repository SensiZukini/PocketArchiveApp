import XCTest

/// Card pictures the pack doesn't have. The demo's own stand in for those of the server, which no test ever asks.
final class PictureFlowTests: DemoCase {
    private func slips(_ app: XCUIApplication) -> Int {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Not on this iPhone' OR label CONTAINS 'This picture didn'")).count
    }
    private func openPictures(_ app: XCUIApplication) {
        tab(app, "profile"); tap(app, "open-settings"); seek(app, app.buttons["open-pictures"]).tap()
        XCTAssertTrue(any(app, "picture-stock").waitForExistence(timeout: patience)); settle()
    }

    func testPicturesComeWhileBrowsing() {
        let app = launch(["-demoPictures", "online", "-openCard", "english/base-set/4"])
        XCTAssertTrue(app.buttons["open-viewer"].waitForExistence(timeout: patience)); XCTAssertTrue(wait(patience) { self.slips(app) == 0 }, "the card's picture came"); shot(app, "p1-card", wait: 1)
        app.buttons["open-viewer"].tap(); XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: patience)); shot(app, "p2-viewer", wait: 1.5); app.buttons["Close"].firstMatch.tap()
        tab(app, "explore"); shot(app, "p3-home", wait: 2); XCTAssertEqual(slips(app), 0)
        seek(app, app.buttons["all-eras"]).tap(); XCTAssertTrue(app.navigationBars["Eras"].waitForExistence(timeout: patience)); shot(app, "p3b-eras-with-logos", wait: 3)
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'era-'")).firstMatch.tap(); shot(app, "p3c-era-with-logos", wait: 3); back(app); back(app)

        openPictures(app); shot(app, "p4-pictures")
        let load = app.buttons["load-mine"]
        seek(app, load); shot(app, "p5-mine"); load.tap()
        // The button gives way to "Loading 1 of 610" at once. A slow Mac takes a minute and more for them all.
        let stop = app.buttons["stop-loading"]
        XCTAssertTrue(stop.waitForExistence(timeout: patience), "one sees that they load"); shot(app, "p6-loading")
        XCTAssertTrue(stop.waitForNonExistence(timeout: 240), "it comes to an end"); XCTAssertFalse(load.exists, "all of them are loaded"); shot(app, "p6b-loaded", wait: 1)
        let remove = seek(app, app.buttons["remove-loaded"]); XCTAssertTrue(wait(patience) { remove.isEnabled }); shot(app, "p7-space"); remove.tap()
        press(app.buttons["Remove"]); XCTAssertTrue(remove.waitForNonExistence(timeout: patience), "none are left"); shot(app, "p8-removed", wait: 1)

        // Off: what isn't here says why, and nothing is asked for.
        app.swipeDown(velocity: 3000); settle(); app.swipeDown(velocity: 3000); settle()
        tap(app, "Off"); settle(); shot(app, "p9-off")
        tab(app, "pokedex"); shot(app, "p10-pokedex-off", wait: 1)
    }

    func testWithoutAConnection() {
        let app = launch(["-demoPictures", "offline", "-openCard", "english/base-set/4"])
        XCTAssertTrue(app.buttons["open-viewer"].waitForExistence(timeout: patience)); XCTAssertTrue(contains(app, "It loads once you're online").waitForExistence(timeout: patience), "the card says why"); shot(app, "q1-card", wait: 1)
        app.buttons["open-viewer"].tap(); XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: patience)); shot(app, "q2-viewer", wait: 1.5); app.buttons["Close"].firstMatch.tap(); settle()
        tab(app, "explore"); pages(app, "q3-home", 2)
        openBinder(app, "Base Set holos"); shot(app, "q4-binder", wait: 1)
        openCollection(app); showCards(app); shot(app, "q4b-collection", wait: 1)
        openPictures(app); shot(app, "q5-pictures"); seek(app, app.buttons["load-mine"]); XCTAssertFalse(app.buttons["load-mine"].isEnabled); shot(app, "q6-mine")
    }
}
