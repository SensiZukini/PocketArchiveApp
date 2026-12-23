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
        pages(app, "a01-explore", 3)
        app = launch(["-openSet", "english/scarlet-violet-151"]); pages(app, "a02-set", 2)
        app = launch(["-openSet", "english/legendary-treasures"]); shot(app, "a03-set-unowned")
        app = launch(["-openCard", "english/scarlet-violet-151/199"]); pages(app, "a04-card-fullart", 4)
        app = launch(["-openCard", "english/base-set/4"]); pages(app, "a05-card-classic", 2)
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

    func testCollectionBindersLists() {
        let app = launch()
        tab(app, "collection"); pages(app, "b01-collection", 2)
        app.swipeDown(velocity: 3000); app.swipeDown(velocity: 3000)
        if app.buttons["open-stats"].firstMatch.waitForExistence(timeout: 3) { app.buttons["open-stats"].firstMatch.tap(); pages(app, "b02-stats", 4) }
        tab(app, "binders"); shot(app, "b03-binders")
        app.buttons["open-binder"].firstMatch.tap(); shot(app, "b04-binder")
        let pocket = app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH ', Owned' OR label ENDSWITH ', Need'")).firstMatch
        if pocket.exists { pocket.tap(); shot(app, "b05-binder-picked") }
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["new-binder"].tap(); pages(app, "b06-new-binder", 1); app.buttons["Cancel"].firstMatch.tap()
        tab(app, "lists"); shot(app, "b07-lists")
        app.buttons["open-wishlist"].tap(); shot(app, "b08-wishlist")
        tab(app, "profile"); pages(app, "b09-profile", 1)
        app.buttons["open-settings"].tap(); pages(app, "b10-settings", 1)
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["open-data-status"].tap(); pages(app, "b11-data", 1)
    }

    func testDiscovery() {
        for (n, page) in ["museum", "artists", "cameos", "connecting", "palette", "artwork", "discover"].enumerated() {
            let app = launch(["-openRoute", "page:\(page)"]); pages(app, "c0\(n + 1)-\(page)", 1)
        }
        let app = launch()
        for (i, id) in ["catalogEN", "pokedex", "printingExplorer", "finishGuide", "cardShow", "about"].enumerated() {
            let b = app.buttons["explore-\(id)"]
            for _ in 0..<8 where !b.isHittable { app.swipeUp(velocity: 1200) }
            guard b.isHittable else { XCTFail("\(id) can't be reached"); continue }
            b.tap(); pages(app, "c1\(i)-\(id)", 1)
            app.navigationBars.buttons.firstMatch.tap(); Thread.sleep(forTimeInterval: 0.6)
            for _ in 0..<6 { app.swipeDown(velocity: 3000) }
        }
    }

    func testDarkAndLargeText() {
        var app = launch(["-appearance", "dark"])
        pages(app, "d01-dark-explore", 1)
        tab(app, "collection"); shot(app, "d02-dark-collection")
        tab(app, "binders"); shot(app, "d03-dark-binders"); app.buttons["open-binder"].firstMatch.tap(); shot(app, "d04-dark-binder")
        tab(app, "profile"); shot(app, "d05-dark-profile")
        app = launch(["-appearance", "dark", "-openCard", "english/scarlet-violet-151/199"]); pages(app, "d06-dark-card", 2)
        app = launch(["-palette", "slate", "-openSet", "english/base-set"]); shot(app, "d07-water-set")
        app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        pages(app, "d08-xl-explore", 1)
        tab(app, "collection"); shot(app, "d09-xl-collection")
        app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL", "-openCard", "english/base-set/4"]); pages(app, "d10-xl-card", 2)
    }

    /// The pages and sheets one step further in: editors, comparison, printing and single museum, artist and list pages.
    func testDetailScreens() {
        var app = launch(["-openCard", "english/base-set/4"])
        tap(app, "add-to-collection"); shot(app, "e01-add-copy"); app.buttons["Cancel"].firstMatch.tap()
        let compare = app.buttons["Compare printings"].firstMatch
        if compare.waitForExistence(timeout: 5) { compare.tap(); shot(app, "e02-compare") }

        app = launch()
        tab(app, "collection")
        let asList = app.buttons["Show as a list"]
        for _ in 0..<6 where !asList.isHittable { app.swipeUp(velocity: 900) }
        if asList.isHittable {
            asList.tap(); shot(app, "e03-collection-list")
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'NM' OR label CONTAINS 'PSA'")).firstMatch
            if row.exists { row.tap(); pages(app, "e04-copy", 1) }
        } else { XCTFail("the list switch can't be reached") }
        app = launch()
        tab(app, "collection")
        let find = app.searchFields.firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 5)); find.tap(); find.typeText("eevee")
        let tip = app.buttons["Continue"]
        if tip.waitForExistence(timeout: 2) { tip.tap() }   // the simulator's own first-keyboard tip
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Matches'")).firstMatch.waitForExistence(timeout: 5), "matches show right under the search field")
        shot(app, "e04b-collection-search")
        app = launch()
        tab(app, "lists")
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
        // By position: XCTest can't bring a toolbar menu "into view". Lists is open behind this tab, so this also proves nothing covers the button.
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
