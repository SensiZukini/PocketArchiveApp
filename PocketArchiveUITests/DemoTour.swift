import XCTest

/// Photographs the app with generated card pictures and a made-up collection (scripts/make_demo_pack.py).
/// Runs only where DEMO_CATALOG names that folder; the regular tour covers behaviour on the bundled fixture.
final class DemoTour: XCTestCase {
    private var folder = ""

    override func setUpWithError() throws {
        continueAfterFailure = true
        guard let f = ProcessInfo.processInfo.environment["DEMO_CATALOG"], !f.isEmpty else { throw XCTSkip("DEMO_CATALOG is not set") }
        folder = f
    }

    private func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demoCatalog", folder, "-demoCollection"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["tab-explore"].waitForExistence(timeout: 20))
        return app
    }

    private func shot(_ app: XCUIApplication, _ name: String, wait: TimeInterval = 0.9) {
        Thread.sleep(forTimeInterval: wait)
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways
        add(a)
    }

    /// The page, then the same page scrolled `more` times.
    private func pages(_ app: XCUIApplication, _ name: String, _ more: Int) {
        shot(app, name)
        for i in 0..<more { app.swipeUp(velocity: 900); shot(app, "\(name)-\(i + 1)") }
    }

    private func tab(_ app: XCUIApplication, _ id: String) { app.buttons["tab-\(id)"].tap() }

    func testExploreAndCards() {
        var app = launch()
        pages(app, "a01-home", 6)
        app = launch(["-openSet", "english/scarlet-violet-151"]); pages(app, "a02-set", 2)
        app = launch(["-openSet", "english/legendary-treasures"]); shot(app, "a03-set-unowned")
        app = launch(["-openCard", "english/scarlet-violet-151/199"]); pages(app, "a04-card-fullart", 4)
        app = launch(["-openCard", "english/base-set/4"]); pages(app, "a05-card-classic", 2)
        XCTAssertTrue(app.descendants(matching: .any)["card-text"].exists, "the demo pack carries card text")
        app = launch(["-openCard", "japanese/expansion-pack-base-set/no-006"]); pages(app, "a10-card-japanese", 3)
        app = launch(["-appearance", "dark", "-openCard", "english/scarlet-violet-151/199"]); pages(app, "a11-card-dark", 2)
        app = launch(["-openRoute", "species:6"]); pages(app, "a06-species", 2)
        app = launch(["-openRoute", "familyTree:english/base-set/4"]); shot(app, "a07-family")
        app = launch()
        app.buttons["explore-search"].tap(); shot(app, "a08-search")
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 5) {
            field.tap(); field.typeText("char")
            let tip = app.buttons["Continue"]
            if tip.waitForExistence(timeout: 2) { tip.tap() }   // the simulator's own first-keyboard tip
            shot(app, "a09-search-results")
        }
    }

    private func openCollection(_ app: XCUIApplication) { tab(app, "profile"); tap(app, "open-collection"); Thread.sleep(forTimeInterval: 0.6) }

    /// Every era of both languages, then single eras: a long one, one with sets that have no logo, and Japan's own.
    func testEras() {
        var app = launch()
        let japanese = app.buttons["Japanese"].firstMatch
        for _ in 0..<6 where !japanese.isHittable { app.swipeUp(velocity: 500) }
        japanese.tap(); pages(app, "f01-eras-ja", 5)
        for (n, era) in ["english/scarlet-violet", "english/ex-ruby-sapphire", "english/original-series", "japanese/sword-shield", "japanese/vs-era"].enumerated() {
            app = launch(["-openRoute", "era:\(era)"]); pages(app, "f1\(n)-\(era.replacingOccurrences(of: "/", with: "-"))", n < 2 ? 4 : 1)
        }
        app = launch(["-appearance", "dark", "-openRoute", "era:english/scarlet-violet"]); shot(app, "f20-dark-era")
    }

    /// The scanner over drawn cards: one card, a doubtful one, a page of nine, then the review.
    func testScanner() {
        for (dark, args) in [(false, ["-demoScan"]), (true, ["-demoScan", "-appearance", "dark"])] {
            let app = launch(args), n = dark ? "h1" : "h0"
            shot(app, "\(n)0-home")
            app.buttons["scan-cards"].tap()
            let page = app.buttons["Page"].firstMatch
            if page.waitForExistence(timeout: 10) { shot(app, "\(n)1-empty", wait: 0.3); page.tap(); shot(app, "\(n)1-empty-page", wait: 0.4); app.buttons["Card"].firstMatch.tap() }
            for i in 2...6 { shot(app, "\(n)\(i)-scan", wait: 2.5) }
            app.buttons["scan-review"].tap(); pages(app, "\(n)7-review", 2)
            for _ in 0..<3 { app.swipeDown(velocity: 2500) }
            let doubtful = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Is this the one?'")).firstMatch
            if doubtful.waitForExistence(timeout: 5) { doubtful.tap(); pages(app, "\(n)8-compare", 1) }
        }
    }

    func testCollectionBindersLists() {
        let app = launch()
        openCollection(app); pages(app, "b01-collection", 2)
        app.swipeDown(velocity: 3000); app.swipeDown(velocity: 3000)
        if app.buttons["open-stats"].firstMatch.waitForExistence(timeout: 3) { app.buttons["open-stats"].firstMatch.tap(); pages(app, "b02-stats", 4) }
        tab(app, "binders"); shot(app, "b03-binders")
        app.buttons["open-binder"].firstMatch.tap(); shot(app, "b04-binder")
        let pocket = app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH ', Owned' OR label ENDSWITH ', Need'")).firstMatch
        if pocket.exists { pocket.tap(); shot(app, "b05-binder-picked") }
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["new-binder"].tap(); pages(app, "b06-new-binder", 1); app.buttons["Cancel"].firstMatch.tap()
        tab(app, "profile"); tab(app, "profile"); pages(app, "b09-profile", 1)   // twice: back to the tab's first page
        for _ in 0..<2 { app.swipeDown(velocity: 3000) }
        tap(app, "open-lists"); shot(app, "b07-lists")
        app.buttons["open-wishlist"].tap(); shot(app, "b08-wishlist")
        tab(app, "profile"); app.swipeUp(velocity: 900)
        app.buttons["open-settings"].tap(); pages(app, "b10-settings", 1)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["open-data-status"].tap(); pages(app, "b11-data", 1)
    }

    func testDiscovery() {
        for (n, page) in ["museum", "artists", "cameos", "connecting", "palette", "artwork", "discover"].enumerated() {
            let app = launch(["-openRoute", "page:\(page)"]); pages(app, "c0\(n + 1)-\(page)", 1)
        }
        let app = launch()
        tab(app, "pokedex"); pages(app, "c08-pokedex", 1)
        tab(app, "artists"); pages(app, "c09-artists-tab", 1)
        tab(app, "explore")
        for (i, id) in ["printingExplorer", "finishGuide", "cardShow", "about"].enumerated() {
            let b = app.buttons["explore-\(id)"]
            let floor = app.buttons["tab-explore"].frame.minY - 20   // a row half under the bottom bar would give the tap to the bar
            for _ in 0..<14 where !b.isHittable || b.frame.midY > floor { app.swipeUp(velocity: 1800) }
            guard b.isHittable else { XCTFail("\(id) can't be reached"); continue }
            b.tap(); pages(app, "c1\(i)-\(id)", 1)
            app.navigationBars.buttons.firstMatch.tap(); Thread.sleep(forTimeInterval: 0.6)
        }
    }

    func testDarkAndLargeText() {
        var app = launch(["-appearance", "dark"])
        pages(app, "d01-dark-home", 3)
        openCollection(app); shot(app, "d02-dark-collection")
        tab(app, "binders"); shot(app, "d03-dark-binders"); app.buttons["open-binder"].firstMatch.tap(); shot(app, "d04-dark-binder")
        tab(app, "profile"); tab(app, "profile"); shot(app, "d05-dark-profile")
        tab(app, "artists"); shot(app, "d05b-dark-artists")
        app = launch(["-appearance", "dark", "-openCard", "english/scarlet-violet-151/199"]); pages(app, "d06-dark-card", 2)
        app = launch(["-palette", "slate", "-openSet", "english/base-set"]); shot(app, "d07-water-set")
        app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        pages(app, "d08-xl-home", 3)
        tab(app, "profile"); pages(app, "d08b-xl-profile", 1)
        for _ in 0..<2 { app.swipeDown(velocity: 3000) }
        openCollection(app); shot(app, "d09-xl-collection")
        app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL", "-openCard", "english/base-set/4"]); pages(app, "d10-xl-card", 2)
    }

    /// The pages and sheets one step further in: editors, comparison, printing and single museum, artist and list pages.
    func testDetailScreens() {
        var app = launch(["-openCard", "english/base-set/4"])
        tap(app, "add-to-collection"); shot(app, "e01-add-copy"); app.buttons["Cancel"].firstMatch.tap()
        let compare = app.buttons["Compare printings"].firstMatch
        if compare.waitForExistence(timeout: 5) { compare.tap(); shot(app, "e02-compare") }

        app = launch()
        openCollection(app)
        let asList = app.buttons["Show as a list"]
        for _ in 0..<6 where !asList.isHittable { app.swipeUp(velocity: 900) }
        if asList.isHittable {
            asList.tap(); shot(app, "e03-collection-list")
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'NM' OR label CONTAINS 'PSA'")).firstMatch
            if row.exists { row.tap(); pages(app, "e04-copy", 1) }
        } else { XCTFail("the list switch can't be reached") }
        app = launch()
        openCollection(app)
        let find = app.searchFields.firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 5)); find.tap(); find.typeText("eevee")
        let tip = app.buttons["Continue"]
        if tip.waitForExistence(timeout: 2) { tip.tap() }   // the simulator's own first-keyboard tip
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Matches'")).firstMatch.waitForExistence(timeout: 5), "matches show right under the search field")
        shot(app, "e04b-collection-search")
        app = launch()
        tab(app, "profile"); tap(app, "open-lists")
        tap(app, "create-list"); shot(app, "e05-new-list"); app.buttons["Cancel"].firstMatch.tap()
        let list = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Every Pikachu' AND NOT label BEGINSWITH 'Options'")).firstMatch
        if list.waitForExistence(timeout: 5) { list.tap(); shot(app, "e06-list"); app.navigationBars.buttons.firstMatch.tap() }
        tap(app, "open-wishlist"); Thread.sleep(forTimeInterval: 1)
        let wish = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Scarlet & Violet 151'")).firstMatch
        if wish.waitForExistence(timeout: 5) { wish.tap(); shot(app, "e07-wish") }
        tab(app, "binders")
        tap(app, "open-binder")
        let menu = app.buttons["binder-menu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 8)); Thread.sleep(forTimeInterval: 1)
        // By position: XCTest can't bring a toolbar menu "into view". The lists are open behind this tab, so this also proves nothing covers the button.
        menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let printing = app.buttons["Print / PDF…"].firstMatch
        XCTAssertTrue(printing.waitForExistence(timeout: 5), "the binder's menu opens"); shot(app, "e08-binder-menu")
        printing.tap(); shot(app, "e09-print")

        for (n, route) in ["artist:ken-sugimori", "cameos:16", "distribution:base-set-cosmos-holo-test-print", "connecting:demo-a", "imageHealth", "dataStatus"].enumerated() {
            app = launch(["-openRoute", route]); shot(app, "e1\(n)-\(route.prefix { $0 != ":" })")
        }
    }

    private func tap(_ app: XCUIApplication, _ id: String) {
        let b = app.buttons[id].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 8), "\(id) is on screen"); b.tap()
    }
}
