import XCTest

/// Launches the app on the synthetic fixture catalog and screenshots every major screen.
final class ScreenshotTour: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"] + extra
        app.launch()
        return app
    }

    func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.screenshot())
        a.name = name; a.lifetime = .keepAlways
        add(a)
    }

    func tab(_ app: XCUIApplication, _ id: String) {
        let b = app.buttons["tab-\(id)"]
        XCTAssertTrue(b.waitForExistence(timeout: 10), "tab \(id) exists")
        b.tap()
    }

    func testTour() {
        let app = launch()
        XCTAssertTrue(app.otherElements["fixture-banner"].waitForExistence(timeout: 10) || app.staticTexts["FIXTURE DATA: synthetic test catalog, not the production catalog"].exists)
        // Gated tabs must not exist.
        XCTAssertFalse(app.buttons["tab-scan"].exists)
        shot(app, "01-explore")

        app.buttons["explore-catalogEN"].tap()
        XCTAssertTrue(app.navigationBars["English catalog"].waitForExistence(timeout: 5))
        shot(app, "02-catalog-en")
        openFirstSet(app); settle()
        shot(app, "03-set")
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["explore-pokedex"].tap()
        shot(app, "04-pokedex")
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["explore-finishGuide"].tap()
        shot(app, "05-finish-guide")
        app.navigationBars.buttons.firstMatch.tap()

        app.buttons["explore-search"].tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap(); field.typeText("Charizard")
        sleep(1)
        shot(app, "06-search")
        // The keyboard covers the tab bar while you type; Search puts it away, as it would for a person.
        let tip = app.buttons["Continue"]
        if tip.waitForExistence(timeout: 2) { tip.tap() }   // the simulator's own first-keyboard tip
        field.typeText("\n")
        let bar = app.buttons["tab-collection"]
        wait(for: [expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: bar)], timeout: 8)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Charizard'")).firstMatch.exists, "the results stay when the keyboard goes")

        tab(app, "collection"); shot(app, "10-collection-empty")
        tab(app, "binders"); shot(app, "20-binders-empty")
        tab(app, "lists"); shot(app, "30-lists")
        app.buttons["open-wishlist"].tap()
        _ = app.navigationBars["Wishlist"].waitForExistence(timeout: 5); settle(); shot(app, "31-wishlist")
        tab(app, "profile"); shot(app, "40-profile")
        app.buttons["open-settings"].tap()
        _ = app.navigationBars["Settings"].waitForExistence(timeout: 5); settle(); shot(app, "41-settings")
    }

    /// Taps the first set on the catalog page and checks its page opened.
    func openFirstSet(_ app: XCUIApplication) {
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'set-english/'")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 5), "sets are listed")
        tile.tap()
        XCTAssertTrue(app.buttons["make-master-set"].waitForExistence(timeout: 5), "the set's page opens")
    }

    /// Lets a push animation finish so the screenshot isn't caught mid-slide.
    func settle() { usleep(600_000) }

    /// Dark mode and a second palette: the paper background and accent must read well in both.
    /// Settings are @AppStorage, so "-key value" launch arguments set them for this run only.
    func testDarkModeAndPalette() {
        var app = launch(["-appearance", "dark"])
        XCTAssertTrue(app.buttons["tab-explore"].waitForExistence(timeout: 10))
        shot(app, "90-dark-explore")
        app.buttons["explore-catalogEN"].tap()
        XCTAssertTrue(app.navigationBars["English catalog"].waitForExistence(timeout: 5))
        openFirstSet(app); settle(); shot(app, "91-dark-set")
        tab(app, "collection"); shot(app, "92-dark-collection")
        tab(app, "profile"); shot(app, "93-dark-profile")
        app.terminate()

        app = launch(["-appearance", "dark", "-openSet", "japanese/pokemon-card-151"])
        XCTAssertTrue(app.otherElements["set-grid"].waitForExistence(timeout: 10) || app.scrollViews.firstMatch.waitForExistence(timeout: 10))
        shot(app, "94-dark-set-grid")
        app.terminate()

        app = launch(["-appearance", "light", "-palette", "slate"])
        XCTAssertTrue(app.buttons["tab-explore"].waitForExistence(timeout: 10))
        shot(app, "95-slate-explore")
        tab(app, "lists"); shot(app, "96-slate-lists")
    }

    func testCardDetailAndAdd() {
        let app = launch(["-openCard", "english/base-set/4"])
        XCTAssertTrue(app.buttons["add-unlimited-holo"].waitForExistence(timeout: 10))
        shot(app, "50-card-detail")
        app.swipeUp(); shot(app, "51-card-detail-variants")
        app.buttons["add-unlimited-holo"].tap()
        XCTAssertTrue(app.buttons["confirm-add"].waitForExistence(timeout: 5))
        shot(app, "52-add-holding")
        app.buttons["confirm-add"].tap()
        tab(app, "collection")
        // Other tabs stay alive behind this one, so look for the card marked as owned, not just its name.
        let owned = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Charizard' AND label CONTAINS 'In collection'")).firstMatch
        XCTAssertTrue(owned.waitForExistence(timeout: 5), "added holding appears")
        shot(app, "53-collection-with-card")
    }

    func contains(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    func testJapaneseCardEnglishFirst() {
        let app = launch(["-openCard", "japanese/expansion-pack-base-set/no-006"])
        XCTAssertTrue(contains(app, "リザードン").waitForExistence(timeout: 10), "Japanese name shown")
        XCTAssertTrue(contains(app, "Charizard").exists, "English name shown first")
        shot(app, "54-card-japanese")
    }

    func testSetGrid() {
        let app = launch(["-openSet", "japanese/pokemon-card-151"])
        XCTAssertTrue(app.otherElements["set-grid"].waitForExistence(timeout: 10) || app.scrollViews.firstMatch.waitForExistence(timeout: 10))
        shot(app, "55-set-grid-ja")
    }

    func testSpeciesPageAndBinder() {
        let app = launch(["-openRoute", "species:6"])
        XCTAssertTrue(contains(app, "リザードン").waitForExistence(timeout: 10))
        shot(app, "60-species")
        app.buttons["Create binder"].tap()
        app.buttons["Unique Artwork"].tap()
        tab(app, "binders")
        let made = app.buttons["open-binder"].firstMatch
        XCTAssertTrue(made.waitForExistence(timeout: 5), "the new binder is on the shelf")
        shot(app, "60b-binder-shelf")
        made.tap()
        XCTAssertTrue(app.otherElements["binder-editor"].waitForExistence(timeout: 5) || app.scrollViews.firstMatch.exists)
        shot(app, "61-binder-editor")
        // Toolbar Menu buttons reject XCUITest's AX scroll-to-visible; tap by coordinate instead.
        let menu = app.buttons["binder-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); shot(app, "62-binder-menu")
        let print = app.buttons["Print / PDF…"]
        XCTAssertTrue(print.waitForExistence(timeout: 5))
        print.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        shot(app, "63-print-setup")
    }

    func testUnknownRouteHasNoDeadEnd() {
        let app = launch(["-openRoute", "nonsense:1"])
        XCTAssertTrue(app.buttons["tab-explore"].waitForExistence(timeout: 10))
        shot(app, "70-unknown-route-ignored")
    }

    func testDiscoverySections() {
        for (route, name, title) in [("page:artists", "71-artists", "Artists"), ("page:cameos", "72-cameos", "Cameos"),
                                     ("page:connecting", "73-connecting", "Connecting cards"), ("page:museum", "74-museum", "History museum"),
                                     ("page:palette", "75-palette", "Colour palette"), ("page:artwork", "76-artwork", "Artwork explorer"),
                                     ("page:stats", "77-stats", "Statistics"), ("cameos:16", "78-cameo-pidgey", "Pidgey cameos"),
                                     ("familyTree:english/base-set/1", "79-family-tree", "Family tree"),
                                     ("distribution:base-set-cosmos-holo-test-print", "7a-distribution", nil)] {
            let app = launch(["-openRoute", route])
            if let title { XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 10), "\(route) opens \(title)") } else { sleep(2) }
            shot(app, name)
            app.terminate()
        }
    }

    func testMuseumTabsAndArtist() {
        let app = launch(["-openRoute", "page:museum"])
        XCTAssertTrue(app.navigationBars["History museum"].waitForExistence(timeout: 10))
        for (i, tab) in ["Releases", "Exhibits", "Errors"].enumerated() {
            app.buttons[tab].tap(); shot(app, "7\(i + 5)-museum-\(tab.lowercased())")
        }
        app.terminate()
        let a2 = launch(["-openRoute", "page:artists"])
        let first = a2.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'artist-'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        first.tap(); shot(a2, "7b-artist")
        a2.buttons["make-master-set"].tap()
        XCTAssertTrue(a2.staticTexts.containing(NSPredicate(format: "label CONTAINS 'Master set'")).firstMatch.waitForExistence(timeout: 5))
        shot(a2, "7c-artist-master-set-created")
    }

    func testAboutAndDataStatus() {
        var app = launch(["-openRoute", "about"]); shot(app, "80-about"); app.terminate()
        app = launch(["-openRoute", "dataStatus"]); shot(app, "81-data-status"); app.terminate()
        app = launch(["-openRoute", "imageHealth"]); shot(app, "82-image-health")
    }
}
