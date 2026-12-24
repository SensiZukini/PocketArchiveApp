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
        // A slow test Mac draws the first page seconds before it answers to taps.
        let end = Date().addingTimeInterval(30)
        while !b.isHittable && Date() < end { settle() }
        b.tap()
    }

    func testTour() {
        let app = launch()
        XCTAssertTrue(app.otherElements["fixture-banner"].waitForExistence(timeout: 10) || app.staticTexts["FIXTURE DATA: synthetic test catalog, not the production catalog"].exists)
        for t in ["explore", "pokedex", "artists", "binders", "profile"] { XCTAssertTrue(app.buttons["tab-\(t)"].exists, "\(t) is in the bar") }
        for t in ["scan", "collection", "lists"] { XCTAssertFalse(app.buttons["tab-\(t)"].exists, "\(t) is not in the bar") }
        shot(app, "01-home")

        tab(app, "pokedex")
        XCTAssertTrue(app.navigationBars["Pokédex"].waitForExistence(timeout: 5)); settle()
        shot(app, "04-pokedex")
        app.buttons["species-1"].tap()
        XCTAssertTrue(contains(app, "Bulbasaur").waitForExistence(timeout: 5)); settle(); shot(app, "04b-pokedex-species")
        tab(app, "pokedex")
        XCTAssertTrue(app.buttons["species-1"].waitForExistence(timeout: 5), "tapping the tab again goes back to its first page")

        tab(app, "explore")
        reach(app, app.buttons["explore-finishGuide"]).tap(); settle()
        shot(app, "05-finish-guide")
        app.navigationBars.buttons.firstMatch.tap()

        let search = app.buttons["explore-search"]
        for _ in 0..<8 where !search.isHittable { app.swipeDown(velocity: 2500) }
        search.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap(); field.typeText("Charizard")
        sleep(1)
        shot(app, "06-search")
        // The keyboard covers the tab bar while you type; Search puts it away, as it would for a person.
        let tip = app.buttons["Continue"]
        if tip.waitForExistence(timeout: 2) { tip.tap() }   // the simulator's own first-keyboard tip
        field.typeText("\n")
        let bar = app.buttons["tab-binders"]
        wait(for: [expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: bar)], timeout: 8)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Charizard'")).firstMatch.exists, "the results stay when the keyboard goes")

        tab(app, "binders"); settle(); shot(app, "20-binders-empty")
        tab(app, "profile"); settle(); shot(app, "40-profile")
        app.buttons["open-collection"].tap()
        XCTAssertTrue(app.navigationBars["Collection"].waitForExistence(timeout: 5), "Profile opens the collection"); settle(); shot(app, "10-collection-empty")
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(app.buttons["open-lists"].waitForExistence(timeout: 5)); app.buttons["open-lists"].tap()
        XCTAssertTrue(app.navigationBars["Lists"].waitForExistence(timeout: 5), "Profile opens the lists"); settle(); shot(app, "30-lists")
        app.buttons["open-wishlist"].tap()
        XCTAssertTrue(app.navigationBars["Wishlist"].waitForExistence(timeout: 5)); settle(); shot(app, "31-wishlist")
        tab(app, "profile")   // the tab you are on goes back to its first page
        app.buttons["open-settings"].tap()
        _ = app.navigationBars["Settings"].waitForExistence(timeout: 5); settle(); shot(app, "41-settings")
    }

    /// Home → language → era → set → card, in both languages, and back.
    func testEraBrowsing() {
        let app = launch()
        for (language, era, set, card, others) in [
            ("English", "english/scarlet-violet", "english/scarlet-violet-151", "english/scarlet-violet-151/1", ["english/original-series", "english/black-white"]),
            ("Japanese", "japanese/original-era", "japanese/expansion-pack-base-set", "japanese/expansion-pack-base-set/no-001", ["japanese/scarlet-violet"])] {
            reach(app, app.buttons[language]).tap(); settle()
            for e in others + [era] { XCTAssertTrue(app.buttons["era-\(e)"].waitForExistence(timeout: 5), "\(e) is on the home page") }
            let foreign = language == "English" ? "japanese/" : "english/"
            XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "era-" + foreign)).firstMatch.exists, "only the eras of the chosen language")
            shot(app, "02-eras-\(language.lowercased())")
            openSet(app, era: era, set: set)
            shot(app, "03-set-\(language.lowercased())")
            let tile = reach(app, app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "card-\(set)/")).firstMatch)
            shot(app, "03b-set-cards-\(language.lowercased())")
            tile.tap()
            XCTAssertTrue(app.buttons["add-to-collection"].waitForExistence(timeout: 8), "a card of the set opens (\(card))")
            back(app); back(app)
            XCTAssertTrue(app.buttons["set-\(set)"].waitForExistence(timeout: 5), "back on the era")
            back(app)
            XCTAssertTrue(app.buttons["era-\(era)"].waitForExistence(timeout: 5), "back home")
        }
        reach(app, app.buttons["all-sets"], down: false).tap()
        XCTAssertTrue(app.navigationBars["All Japanese sets"].waitForExistence(timeout: 5)); settle(); shot(app, "02c-all-sets")
    }

    /// Bottom bar → illustrator → their cards.
    func testArtistsTab() {
        let app = launch()
        tab(app, "artists")
        XCTAssertTrue(app.navigationBars["Artists"].waitForExistence(timeout: 5)); settle(); shot(app, "71b-artists-tab")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5)); field.tap(); field.typeText("Sugimori")
        let tip = app.buttons["Continue"]
        if tip.waitForExistence(timeout: 2) { tip.tap() }   // the simulator's own first-keyboard tip
        let artist = app.buttons["artist-ken-sugimori"]
        XCTAssertTrue(artist.waitForExistence(timeout: 5)); artist.tap()
        XCTAssertTrue(app.buttons["make-master-set"].waitForExistence(timeout: 5), "the illustrator's page opens")
        reach(app, app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-'")).firstMatch).tap()
        XCTAssertTrue(app.buttons["add-to-collection"].waitForExistence(timeout: 8), "a card of the illustrator opens")
    }

    /// From the home page through an era to a set's page.
    func openSet(_ app: XCUIApplication, era: String, set: String) {
        reach(app, app.buttons["era-\(era)"]).tap()
        let tile = app.buttons["set-\(set)"]
        XCTAssertTrue(tile.waitForExistence(timeout: 8), "the era lists its sets"); settle()
        shot(app, "02b-era-\(era.replacingOccurrences(of: "/", with: "-"))")
        reach(app, tile).tap()
        XCTAssertTrue(app.buttons["make-master-set"].waitForExistence(timeout: 8), "the set's page opens"); settle()
    }

    /// Scrolls until something can be tapped where it is, clear of the bottom bar.
    @discardableResult func reach(_ app: XCUIApplication, _ e: XCUIElement, down: Bool = true) -> XCUIElement {
        XCTAssertTrue(e.waitForExistence(timeout: 8), "\(e) exists")
        let floor = app.buttons["tab-explore"].frame.minY - 20
        for _ in 0..<12 where !e.isHittable || e.frame.midY > floor { if down { app.swipeUp(velocity: 700) } else { app.swipeDown(velocity: 700) }; settle() }
        return e
    }

    func back(_ app: XCUIApplication) { app.navigationBars.buttons.firstMatch.tap(); settle(); settle() }

    func openCollection(_ app: XCUIApplication) {
        tab(app, "profile")
        XCTAssertTrue(app.buttons["open-collection"].waitForExistence(timeout: 5)); app.buttons["open-collection"].tap()
        XCTAssertTrue(app.navigationBars["Collection"].waitForExistence(timeout: 5)); settle()
    }

    /// Lets a push animation finish so the screenshot isn't caught mid-slide.
    func settle() { usleep(600_000) }

    /// Dark mode and a second palette: the paper background and accent must read well in both.
    /// Settings are @AppStorage, so "-key value" launch arguments set them for this run only.
    func testDarkModeAndPalette() {
        var app = launch(["-appearance", "dark"])
        XCTAssertTrue(app.buttons["tab-explore"].waitForExistence(timeout: 10))
        shot(app, "90-dark-explore")
        reach(app, app.buttons["English"]).tap()
        openSet(app, era: "english/original-series", set: "english/base-set"); shot(app, "91-dark-set")
        tab(app, "profile"); settle(); shot(app, "93-dark-profile")
        openCollection(app); shot(app, "92-dark-collection")
        app.terminate()

        app = launch(["-appearance", "dark", "-openSet", "japanese/pokemon-card-151"])
        XCTAssertTrue(app.otherElements["set-grid"].waitForExistence(timeout: 10) || app.scrollViews.firstMatch.waitForExistence(timeout: 10))
        shot(app, "94-dark-set-grid")
        app.terminate()

        app = launch(["-appearance", "light", "-palette", "slate"])
        XCTAssertTrue(app.buttons["tab-explore"].waitForExistence(timeout: 10))
        shot(app, "95-slate-explore")
        tab(app, "profile"); app.buttons["open-lists"].tap(); settle(); shot(app, "96-slate-lists")
    }

    func testCardDetailAndAdd() {
        let app = launch(["-openCard", "english/base-set/4"])
        XCTAssertTrue(app.buttons["add-unlimited-holo"].waitForExistence(timeout: 10))
        shot(app, "50-card-detail")
        app.swipeUp(); shot(app, "51-card-detail-variants")
        reach(app, app.buttons["add-unlimited-holo"]).tap()   // the price chart above it loads late and pushes it down
        XCTAssertTrue(app.buttons["confirm-add"].waitForExistence(timeout: 5))
        shot(app, "52-add-holding")
        app.buttons["confirm-add"].tap()
        openCollection(app)
        // Other tabs stay alive behind this one, so look for the card marked as owned, not just its name.
        let owned = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Charizard' AND label CONTAINS 'In collection'")).firstMatch
        XCTAssertTrue(owned.waitForExistence(timeout: 5), "added holding appears")
        shot(app, "53-collection-with-card")
    }

    /// Scanning with drawn cards and a stand-in for the models: three cards are taken, one gets a look, all are added.
    func testScanReviewAndAdd() {
        let app = launch(["-demoScan"])
        let scan = app.buttons["scan-cards"]
        XCTAssertTrue(scan.waitForExistence(timeout: 20)); settle()
        shot(app, "90-home-with-scanner")
        scan.tap()
        XCTAssertTrue(app.descendants(matching: .any)["scan-latest"].firstMatch.waitForExistence(timeout: 30), "the first card is taken by itself")
        XCTAssertTrue(app.buttons["scan-finish-reverse"].waitForExistence(timeout: 5), "its finishes are one tap apart")
        XCTAssertTrue(app.buttons["scan-finish-reverse"].isSelected, "the finish the scanner saw is filled in")
        shot(app, "91-scan-first")
        let review = app.buttons["scan-review"]
        let enough = NSPredicate(format: "label MATCHES 'Review ([3-9]|[1-9][0-9]+) cards.*'")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: enough, object: review)], timeout: 60), .completed, "a page of cards joins the others: \(review.label)")
        shot(app, "92-scan-page")
        review.tap()
        XCTAssertTrue(contains(app, "Is this the one?").waitForExistence(timeout: 10), "the doubtful one comes first")
        shot(app, "93-scan-review")
        contains(app, "Is this the one?").tap()
        XCTAssertTrue(app.buttons["scan-confirm"].waitForExistence(timeout: 5)); settle()
        shot(app, "94-scan-compare")
        app.buttons["scan-confirm"].tap()
        let add = app.buttons["scan-add"]
        XCTAssertTrue(add.waitForExistence(timeout: 5)); settle()
        XCTAssertFalse(contains(app, "Is this the one?").exists, "it is settled")
        let count = add.label.filter(\.isNumber)
        add.tap()
        XCTAssertTrue(app.buttons["scan-see-collection"].waitForExistence(timeout: 5)); settle()
        shot(app, "95-scan-added")
        app.buttons["scan-see-collection"].tap()
        let total = contains(app, "cards in your collection")
        XCTAssertTrue(total.waitForExistence(timeout: 10)); settle()
        XCTAssertEqual(total.label.filter(\.isNumber), count, "every scanned card joined the collection")
        shot(app, "96-collection-after-scan")
        XCTAssertTrue(app.buttons["collection-scan"].exists, "more cards can be scanned from the collection")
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
