import XCTest

/// Launches the app on the synthetic fixture catalog and screenshots every major screen.
final class ScreenshotTour: TourCase {
    override func setUp() { continueAfterFailure = false }

    func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"] + extra
        app.launch()
        return app
    }

    func testTour() {
        let app = launch()
        XCTAssertTrue(app.otherElements["fixture-banner"].waitForExistence(timeout: patience) || app.staticTexts["FIXTURE DATA: synthetic test catalog, not the production catalog"].exists)
        for t in ["explore", "pokedex", "artists", "binders", "profile"] { XCTAssertTrue(app.buttons["tab-\(t)"].exists, "\(t) is in the bar") }
        for t in ["scan", "collection", "lists"] { XCTAssertFalse(app.buttons["tab-\(t)"].exists, "\(t) is not in the bar") }
        shot(app, "01-home")

        tab(app, "pokedex")
        XCTAssertTrue(app.navigationBars["Species"].waitForExistence(timeout: patience)); settle()
        shot(app, "04-pokedex")
        app.buttons["species-1"].tap()
        XCTAssertTrue(contains(app, "Bulbasaur").waitForExistence(timeout: patience)); settle(); shot(app, "04b-pokedex-species")
        tab(app, "pokedex")
        XCTAssertTrue(app.buttons["species-1"].waitForExistence(timeout: patience), "tapping the tab again goes back to its first page")

        tab(app, "explore")
        seek(app, app.buttons["explore-finishGuide"]).tap(); settle()
        shot(app, "05-finish-guide")
        app.navigationBars.buttons.firstMatch.tap()

        let search = app.buttons["explore-search"]
        for _ in 0..<8 { if search.isHittable { break }; app.swipeDown(velocity: 2500) }
        search.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: patience))
        startTyping(app, in: field); field.typeText("Charizard")
        sleep(1)
        shot(app, "06-search")
        // The keyboard covers the tab bar while you type; Search puts it away, as it would for a person.
        dismissKeyboardTip(app)
        field.typeText("\n")
        let bar = app.buttons["tab-binders"]
        wait(for: [expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: bar)], timeout: patience)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Charizard'")).firstMatch.exists, "the results stay when the keyboard goes")

        tab(app, "binders"); settle(); shot(app, "20-portfolios-empty")
        app.buttons["open-all-cards"].tap()
        XCTAssertTrue(app.navigationBars["All cards"].waitForExistence(timeout: patience), "Portfolios opens all your cards"); settle(); shot(app, "10-collection-empty")
        tab(app, "profile"); settle(); shot(app, "40-profile"); XCTAssertFalse(app.buttons["open-collection"].exists, "the collection lives in Portfolios")
        XCTAssertTrue(app.buttons["open-lists"].waitForExistence(timeout: patience)); app.buttons["open-lists"].tap()
        XCTAssertTrue(app.navigationBars["Lists"].waitForExistence(timeout: patience), "Profile opens the lists"); settle(); shot(app, "30-lists")
        app.buttons["open-wishlist"].tap()
        XCTAssertTrue(app.navigationBars["Wishlist"].waitForExistence(timeout: patience)); settle(); shot(app, "31-wishlist")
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
            let foreign = NSPredicate(format: "identifier BEGINSWITH %@", language == "English" ? "era-japanese/" : "era-english/")
            seek(app, app.buttons[language]).tap(); settle()
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "era-\(language.lowercased())/")).firstMatch.waitForExistence(timeout: patience), "the newest eras are on the home page")
            XCTAssertFalse(app.buttons.matching(foreign).firstMatch.exists, "only the eras of the chosen language")
            shot(app, "02-home-eras-\(language.lowercased())")
            openEras(app)
            for e in others + [era] { XCTAssertTrue(app.buttons["era-\(e)"].waitForExistence(timeout: patience), "\(e) is on the page of all eras") }
            XCTAssertFalse(app.buttons.matching(foreign).firstMatch.exists, "only the eras of the chosen language")
            shot(app, "02-eras-\(language.lowercased())")
            openSet(app, era: era, set: set)
            shot(app, "03-set-\(language.lowercased())")
            let tile = reach(app, app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "card-\(set)/")).firstMatch)
            shot(app, "03b-set-cards-\(language.lowercased())")
            tile.tap()
            XCTAssertTrue(app.buttons["add-to-collection"].waitForExistence(timeout: patience), "a card of the set opens (\(card))")
            back(app); back(app)
            XCTAssertTrue(app.buttons["set-\(set)"].waitForExistence(timeout: patience), "back on the era")
            back(app)
            XCTAssertTrue(app.buttons["era-\(era)"].waitForExistence(timeout: patience), "back on all eras")
            back(app)
            XCTAssertTrue(app.buttons["all-eras"].waitForExistence(timeout: patience) && app.buttons["all-eras"].isHittable, "back home, where it was left")
        }
        reach(app, app.buttons["all-sets"], down: false).tap()
        XCTAssertTrue(app.navigationBars["All Japanese sets"].waitForExistence(timeout: patience)); settle(); shot(app, "02c-all-sets")
    }

    /// From the home page to the page of all eras.
    func openEras(_ app: XCUIApplication) {
        seek(app, app.buttons["all-eras"]).tap()
        XCTAssertTrue(app.navigationBars["Eras"].waitForExistence(timeout: patience)); settle()
    }

    /// Bottom bar → illustrator → their cards.
    func testArtistsTab() {
        let app = launch()
        tab(app, "artists")
        XCTAssertTrue(app.navigationBars["Artists"].waitForExistence(timeout: patience)); settle(); shot(app, "71b-artists-tab")
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: patience)); startTyping(app, in: field); field.typeText("Sugimori")
        dismissKeyboardTip(app)
        let artist = app.buttons["artist-ken-sugimori"]
        XCTAssertTrue(artist.waitForExistence(timeout: patience)); artist.tap()
        XCTAssertTrue(app.buttons["create-binder-of-these"].waitForExistence(timeout: patience), "the illustrator's page opens")
        reach(app, app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-'")).firstMatch).tap()
        XCTAssertTrue(app.buttons["add-to-collection"].waitForExistence(timeout: patience), "a card of the illustrator opens")
    }

    /// From the page of all eras through one of them to a set's page.
    func openSet(_ app: XCUIApplication, era: String, set: String) {
        reach(app, app.buttons["era-\(era)"]).tap()
        let tile = app.buttons["set-\(set)"]
        XCTAssertTrue(tile.waitForExistence(timeout: patience), "the era lists its sets"); settle()
        shot(app, "02b-era-\(era.replacingOccurrences(of: "/", with: "-"))")
        reach(app, tile).tap()
        XCTAssertTrue(app.buttons["create-binder-of-these"].waitForExistence(timeout: patience), "the set's page opens"); settle()
    }

    /// Dark mode and a second palette: the paper background and accent must read well in both.
    /// Settings are @AppStorage, so "-key value" launch arguments set them for this run only.
    func testDarkModeAndPalette() {
        var app = launch(["-appearance", "dark"])
        XCTAssertTrue(app.buttons["tab-explore"].waitForExistence(timeout: patience))
        shot(app, "90-dark-explore")
        seek(app, app.buttons["English"]).tap(); openEras(app)
        openSet(app, era: "english/original-series", set: "english/base-set"); shot(app, "91-dark-set")
        tab(app, "profile"); settle(); shot(app, "93-dark-profile")
        openCollection(app); shot(app, "92-dark-collection")
        app.terminate()

        app = launch(["-appearance", "dark", "-openSet", "japanese/pokemon-card-151"])
        XCTAssertTrue(app.otherElements["set-grid"].waitForExistence(timeout: patience) || app.scrollViews.firstMatch.waitForExistence(timeout: patience))
        shot(app, "94-dark-set-grid")
        app.terminate()

        app = launch(["-appearance", "light", "-palette", "slate"])
        XCTAssertTrue(app.buttons["tab-explore"].waitForExistence(timeout: patience))
        shot(app, "95-slate-explore")
        tab(app, "profile"); app.buttons["open-lists"].tap(); settle(); shot(app, "96-slate-lists")
    }

    func testCardDetailAndAdd() {
        let app = launch(["-openCard", "english/base-set/4"])
        XCTAssertTrue(app.buttons["add-to-collection"].waitForExistence(timeout: patience)); settle()
        shot(app, "50-card-detail")
        app.buttons["version-unlimited-holo"].tap(); settle()   // the chips below the card and the table show the same versions
        XCTAssertTrue(app.buttons["version-unlimited-holo"].isSelected, "the chosen version is marked")
        let add = seek(app, app.buttons["add-unlimited-holo"])   // the price chart above it loads late and pushes it down
        shot(app, "51-card-detail-variants")
        add.tap()
        XCTAssertTrue(app.buttons["confirm-add"].waitForExistence(timeout: patience))
        shot(app, "52-add-holding")
        app.buttons["confirm-add"].tap()
        openCollection(app); shot(app, "53a-looking-through"); showCards(app)
        // Other tabs stay alive behind this one, so look for the card marked as owned, not just its name.
        let owned = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Charizard' AND label CONTAINS 'In collection'")).firstMatch
        XCTAssertTrue(owned.waitForExistence(timeout: patience), "added holding appears")
        shot(app, "53-collection-with-card")
    }

    /// Scanning with drawn cards and a stand-in for the models: three cards are taken, one gets a look, all are added.
    func testScanReviewAndAdd() {
        let app = launch(["-demoScan"])
        let scan = app.buttons["scan-cards"]
        XCTAssertTrue(scan.waitForExistence(timeout: patience)); settle()
        shot(app, "90-home-with-scanner")
        scan.tap()
        XCTAssertTrue(app.descendants(matching: .any)["scan-latest"].firstMatch.waitForExistence(timeout: patience), "the first card is taken by itself")
        XCTAssertTrue(app.buttons["scan-finish-reverse"].waitForExistence(timeout: patience), "its finishes are one tap apart")
        XCTAssertTrue(app.buttons["scan-finish-reverse"].isSelected, "the finish the scanner saw is filled in")
        shot(app, "91-scan-first")
        let review = app.buttons["scan-review"]
        let enough = NSPredicate(format: "label MATCHES 'Review ([3-9]|[1-9][0-9]+) cards.*'")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: enough, object: review)], timeout: 60), .completed, "a page of cards joins the others: \(review.label)")
        shot(app, "92-scan-page")
        review.tap()
        XCTAssertTrue(contains(app, "Is this the one?").waitForExistence(timeout: patience), "the doubtful one comes first")
        shot(app, "93-scan-review")
        XCTAssertTrue(any(app, "scan-worth").exists, "the sum has its place from the start")
        contains(app, "Is this the one?").tap()
        XCTAssertTrue(app.buttons["scan-confirm"].waitForExistence(timeout: patience)); settle()
        shot(app, "94-scan-compare")
        app.buttons["scan-confirm"].tap()
        let add = app.buttons["scan-add"]
        XCTAssertTrue(add.waitForExistence(timeout: patience)); settle()
        XCTAssertFalse(contains(app, "Is this the one?").exists, "it is settled")
        let count = add.label.filter(\.isNumber)
        add.tap()
        XCTAssertTrue(app.buttons["scan-see-collection"].waitForExistence(timeout: patience)); settle()
        shot(app, "95-scan-added")
        app.buttons["scan-see-collection"].tap()
        let total = contains(app, "cards in your collection")
        XCTAssertTrue(total.waitForExistence(timeout: patience)); settle()
        XCTAssertEqual(total.label.filter(\.isNumber), count, "every scanned card joined the collection")
        shot(app, "96-collection-after-scan")
        XCTAssertTrue(app.buttons["collection-scan"].exists, "more cards can be scanned from the collection")
    }

    /// A scan whose card the catalog doesn't have is neither counted nor thrown away.
    func testAScanOfAnUnknownCardWaits() {
        let app = launch(["-demoScan", "-demoLostScan"])
        let scan = app.buttons["scan-cards"]
        XCTAssertTrue(scan.waitForExistence(timeout: patience)); scan.tap()
        XCTAssertTrue(app.descendants(matching: .any)["scan-latest"].firstMatch.waitForExistence(timeout: patience))
        app.buttons["scan-review"].tap()
        let add = app.buttons["scan-add"]
        XCTAssertTrue(add.waitForExistence(timeout: patience)); let count = add.label.filter(\.isNumber)
        let find = seek(app, app.buttons["scan-find"]); shot(app, "97-scan-unknown")
        find.tap(); XCTAssertTrue(app.buttons["scan-search"].waitForExistence(timeout: patience)); settle(); shot(app, "97a-scan-which-card")
        XCTAssertFalse(app.buttons["scan-confirm"].exists, "there is no match to agree with")
        app.buttons["Close"].firstMatch.tap(); settle()
        add.tap()
        let anyway = app.buttons["Add all anyway"]
        if anyway.waitForExistence(timeout: 3) { anyway.tap() }
        let waiting = app.buttons["scan-waiting"]
        XCTAssertTrue(waiting.waitForExistence(timeout: patience), "the page says that one is left"); settle(); shot(app, "97b-scan-added-one-waits")
        XCTAssertTrue(contains(app, count == "1" ? "1 card added" : "\(count) cards added").exists, "only what was added counts: \(count)")
        waiting.tap(); settle()
        XCTAssertTrue(app.buttons["scan-find"].waitForExistence(timeout: patience)); XCTAssertFalse(add.exists, "nothing else is left to add"); shot(app, "97c-scan-only-unknown")
    }

    func testJapaneseCardEnglishFirst() {
        let app = launch(["-openCard", "japanese/expansion-pack-base-set/no-006"])
        XCTAssertTrue(contains(app, "リザードン").waitForExistence(timeout: patience), "Japanese name shown")
        XCTAssertTrue(contains(app, "Charizard").exists, "English name shown first")
        shot(app, "54-card-japanese")
    }

    func testSetGrid() {
        let app = launch(["-openSet", "japanese/pokemon-card-151"])
        XCTAssertTrue(app.otherElements["set-grid"].waitForExistence(timeout: patience) || app.scrollViews.firstMatch.waitForExistence(timeout: patience))
        shot(app, "55-set-grid-ja")
    }

    func testSpeciesPageAndBinder() {
        let app = launch(["-openRoute", "species:6", "-patient"])
        XCTAssertTrue(contains(app, "リザードン").waitForExistence(timeout: patience))
        shot(app, "60-species")
        press(app.buttons["create-binder-of-these"]); press(app.buttons["Master set"])
        XCTAssertTrue(app.buttons["open-made-list"].waitForExistence(timeout: patience), "a list with every card")
        press(app.buttons["create-binder-of-these"]); press(app.buttons["One per artwork"])
        XCTAssertTrue(app.buttons["open-made-binder"].waitForExistence(timeout: patience)); shot(app, "60a-binder-made")
        app.buttons["open-made-binder"].tap()
        XCTAssertTrue(app.buttons["binder-menu"].waitForExistence(timeout: patience), "straight to the new binder"); settle()
        app.navigationBars.buttons["Portfolios"].firstMatch.tap()
        let made = app.buttons["open-binder"].firstMatch
        XCTAssertTrue(made.waitForExistence(timeout: patience), "the new binder is on the shelf"); seek(app, made)
        shot(app, "60b-binder-shelf")
        made.tap()
        XCTAssertTrue(app.otherElements["binder-editor"].waitForExistence(timeout: patience) || app.scrollViews.firstMatch.exists)
        shot(app, "61-binder-editor")
        // Toolbar Menu buttons reject XCUITest's AX scroll-to-visible; tap by coordinate instead.
        let menu = app.buttons["binder-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: patience))
        menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap(); shot(app, "62-binder-menu")
        let print = app.buttons["Print / PDF…"]
        XCTAssertTrue(print.waitForExistence(timeout: patience))
        print.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        shot(app, "63-print-setup")
    }

    func testUnknownRouteHasNoDeadEnd() {
        let app = launch(["-openRoute", "nonsense:1"])
        XCTAssertTrue(app.buttons["tab-explore"].waitForExistence(timeout: patience))
        shot(app, "70-unknown-route-ignored")
    }

    func testDiscoverySections() {
        for (route, name, title) in [("page:artists", "71-artists", "Artists"), ("page:cameos", "72-cameos", "Hidden Pokémon"),
                                     ("page:connecting", "73-connecting", "Connecting cards"), ("page:museum", "74-museum", "History museum"),
                                     ("page:palette", "75-palette", "By color"), ("page:artwork", "76-artwork", "By scene"),
                                     ("page:stats", "77-stats", "Statistics"), ("cameos:16", "78-cameo-pidgey", "Pidgey cameos"),
                                     ("familyTree:english/base-set/1", "79-family-tree", "Same artwork"),
                                     ("distribution:base-set-cosmos-holo-test-print", "7a-distribution", nil)] {
            let app = launch(["-openRoute", route])
            if let title { XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: patience), "\(route) opens \(title)") } else { sleep(2) }
            shot(app, name)
            app.terminate()
        }
    }

    func testMuseumTabsAndArtist() {
        let app = launch(["-openRoute", "page:museum"])
        XCTAssertTrue(app.navigationBars["History museum"].waitForExistence(timeout: patience))
        for (i, tab) in ["Releases", "Exhibits", "Errors"].enumerated() {
            app.buttons[tab].tap(); shot(app, "7\(i + 5)-museum-\(tab.lowercased())")
        }
        app.terminate()
        let a2 = launch(["-openRoute", "page:artists", "-patient"])
        let first = a2.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'artist-'")).firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: patience))
        first.tap(); shot(a2, "7b-artist")
        press(a2.buttons["create-binder-of-these"]); press(a2.buttons["Every printing"])
        let made = a2.buttons["open-made-binder"]
        XCTAssertTrue(made.waitForExistence(timeout: patience)); XCTAssertTrue(made.label.contains("master set"), made.label)
        shot(a2, "7c-artist-master-set-created")
    }

    func testAboutAndDataStatus() {
        var app = launch(["-openRoute", "about"]); XCTAssertTrue(contains(app, "is not produced, endorsed, supported, or affiliated with Nintendo").waitForExistence(timeout: patience)); shot(app, "80-about"); app.terminate()
        app = launch(["-openRoute", "dataStatus"]); shot(app, "81-data-status"); app.terminate()
        app = launch(["-openRoute", "imageHealth"]); shot(app, "82-image-health")
    }
}
