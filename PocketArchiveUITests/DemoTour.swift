import XCTest

/// Photographs every page of the app, screen by screen, so each one can be looked at.
final class DemoTour: DemoCase {
    func testExploreAndCards() {
        var app = launch()
        pages(app, "a01-home", 3)
        app = launch(["-openSet", "english/scarlet-violet-151"]); pages(app, "a02-set", 2)
        app = launch(["-openSet", "english/legendary-treasures"]); shot(app, "a03-set-unowned", wait: 0.9)
        app = launch(["-openCard", "english/base-set/4"]); pages(app, "a05-card-classic", 1)
        for _ in 0..<2 { app.swipeDown(velocity: 2500) }
        tap(app, "Card text"); XCTAssertTrue(any(app, "card-text").waitForExistence(timeout: 5), "the demo pack carries card text"); pages(app, "a05b-card-text", 1)
        app = launch(["-openCard", "japanese/expansion-pack-base-set/no-006"]); pages(app, "a10-card-japanese", 1)
        app = launch(["-appearance", "dark", "-openCard", "english/scarlet-violet-151/199"]); pages(app, "a11-card-dark", 2)
        app = launch(["-openRoute", "species:6"]); pages(app, "a06-species", 2)
        app = launch(["-openRoute", "familyTree:english/base-set/4"]); shot(app, "a07-family", wait: 0.9)
        app = launch()
        app.buttons["explore-search"].tap(); shot(app, "a08-search", wait: 0.9)
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 5) {
            field.tap(); field.typeText("char")
            dismissKeyboardTip(app)
            shot(app, "a09-search-results", wait: 0.9)
        }
    }

    /// Every era of both languages, then single eras: a long one, one with sets that have no logo, and Japan's own.
    func testEras() {
        var app = launch(["-openRoute", "page:eras"]); pages(app, "f00-eras-en", 1)
        for _ in 0..<2 { app.swipeDown(velocity: 2500) }
        tap(app, "Japanese"); pages(app, "f01-eras-ja", 2)
        for (n, era) in ["english/scarlet-violet", "english/ex-ruby-sapphire", "english/original-series", "japanese/sword-shield", "japanese/vs-era"].enumerated() {
            app = launch(["-openRoute", "era:\(era)"]); pages(app, "f1\(n)-\(era.replacingOccurrences(of: "/", with: "-"))", n < 2 ? 2 : 1)
        }
        app = launch(["-appearance", "dark", "-openRoute", "era:english/scarlet-violet"]); shot(app, "f20-dark-era", wait: 0.9)
    }

    /// The scanner over drawn cards: one card, a doubtful one, a page of nine, then the review.
    func testScanner() {
        for (dark, args) in [(false, ["-demoScan"]), (true, ["-demoScan", "-appearance", "dark"])] {
            let app = launch(args), n = dark ? "h1" : "h0"
            shot(app, "\(n)0-home", wait: 0.9)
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
        for _ in 0..<3 { app.swipeDown(velocity: 3000) }
        tap(app, "Sets"); pages(app, "b01b-collection-sets", 1)
        for _ in 0..<2 { app.swipeDown(velocity: 3000) }
        tap(app, "Insights"); pages(app, "b01c-collection-insights", 1)
        for _ in 0..<2 { app.swipeDown(velocity: 3000) }
        seek(app, app.buttons["open-stats"].firstMatch).tap(); pages(app, "b02-stats", 4)
        tab(app, "binders"); shot(app, "b03-binders", wait: 0.9)
        app.buttons["open-binder"].firstMatch.tap(); shot(app, "b04-binder", wait: 0.9)
        let pocket = app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH ', Owned' OR label ENDSWITH ', Need'")).firstMatch
        if pocket.exists { pocket.tap(); shot(app, "b05-binder-picked", wait: 0.9) }
        app.navigationBars.buttons.firstMatch.tap()
        app.buttons["new-binder"].tap(); pages(app, "b06-new-binder", 1); app.buttons["Cancel"].firstMatch.tap()
        tab(app, "profile"); tab(app, "profile"); pages(app, "b09-profile", 1)   // twice: back to the tab's first page
        for _ in 0..<2 { app.swipeDown(velocity: 3000) }
        tap(app, "open-lists"); shot(app, "b07-lists", wait: 0.9)
        app.buttons["open-wishlist"].tap(); shot(app, "b08-wishlist", wait: 0.9)
        tab(app, "profile")
        tap(app, "open-settings"); pages(app, "b10-settings", 2)
        for _ in 0..<3 { app.swipeDown(velocity: 3000) }
        tap(app, "open-data-status"); pages(app, "b11-data", 1)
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
            seek(app, app.buttons["explore-\(id)"]).tap(); pages(app, "c1\(i)-\(id)", 1)
            back(app)
        }
    }

    func testDarkAndLargeText() {
        var app = launch(["-appearance", "dark"])
        pages(app, "d01-dark-home", 3)
        openCollection(app); shot(app, "d02-dark-collection", wait: 0.9)
        tab(app, "binders"); shot(app, "d03-dark-binders", wait: 0.9); app.buttons["open-binder"].firstMatch.tap(); shot(app, "d04-dark-binder", wait: 0.9)
        tab(app, "profile"); tab(app, "profile"); shot(app, "d05-dark-profile", wait: 0.9)
        tab(app, "artists"); shot(app, "d05b-dark-artists", wait: 0.9)
        app = launch(["-appearance", "dark", "-openCard", "english/scarlet-violet-151/199"]); pages(app, "d06-dark-card", 2)
        app = launch(["-palette", "slate", "-openSet", "english/base-set"]); shot(app, "d07-water-set", wait: 0.9)
        app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        pages(app, "d08-xl-home", 3)
        tab(app, "profile"); pages(app, "d08b-xl-profile", 1)
        for _ in 0..<2 { app.swipeDown(velocity: 3000) }
        openCollection(app); shot(app, "d09-xl-collection", wait: 0.9)
        app = launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL", "-openCard", "english/base-set/4"]); pages(app, "d10-xl-card", 2)
    }

    /// The pages and sheets one step further in: editors, comparison, printing and single museum, artist and list pages.
    func testDetailScreens() {
        var app = launch(["-openCard", "english/base-set/4"])
        tap(app, "add-to-collection"); shot(app, "e01-add-copy", wait: 0.9); app.buttons["Cancel"].firstMatch.tap()
        press(app.buttons["More"].firstMatch); press(app.buttons["Compare printings"].firstMatch); shot(app, "e02-compare", wait: 0.9)

        app = launch()
        openCollection(app)
        let asList = app.buttons["Show as a list"]
        for _ in 0..<6 where !asList.isHittable { app.swipeUp(velocity: 900) }
        if asList.isHittable {
            asList.tap(); shot(app, "e03-collection-list", wait: 0.9)
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'NM' OR label CONTAINS 'PSA'")).firstMatch
            if row.exists { row.tap(); pages(app, "e04-copy", 1) }
        } else { XCTFail("the list switch can't be reached") }
        app = launch()
        openCollection(app)
        let find = app.searchFields.firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: 5)); find.tap(); find.typeText("eevee")
        dismissKeyboardTip(app)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Matches'")).firstMatch.waitForExistence(timeout: 5), "matches show right under the search field")
        shot(app, "e04b-collection-search", wait: 0.9)
        app = launch()
        tab(app, "profile"); tap(app, "open-lists")
        tap(app, "create-list"); shot(app, "e05-new-list", wait: 0.9); app.buttons["Cancel"].firstMatch.tap()
        let list = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Every Pikachu' AND NOT label BEGINSWITH 'Options'")).firstMatch
        if list.waitForExistence(timeout: 5) { list.tap(); shot(app, "e06-list", wait: 0.9); app.navigationBars.buttons.firstMatch.tap() }
        tap(app, "open-wishlist"); Thread.sleep(forTimeInterval: 1)
        let wish = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Scarlet & Violet 151'")).firstMatch
        if wish.waitForExistence(timeout: 5) { wish.tap(); shot(app, "e07-wish", wait: 0.9) }
        tab(app, "binders")
        tap(app, "open-binder")
        let menu = app.buttons["binder-menu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: 8)); Thread.sleep(forTimeInterval: 1)
        // By position: XCTest can't bring a toolbar menu "into view". The lists are open behind this tab, so this also proves nothing covers the button.
        menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let printing = app.buttons["Print / PDF…"].firstMatch
        XCTAssertTrue(printing.waitForExistence(timeout: 5), "the binder's menu opens"); shot(app, "e08-binder-menu", wait: 0.9)
        printing.tap(); shot(app, "e09-print", wait: 0.9)

        for (n, route) in ["artist:ken-sugimori", "cameos:16", "distribution:base-set-cosmos-holo-test-print", "connecting:demo-a", "imageHealth", "dataStatus"].enumerated() {
            app = launch(["-openRoute", route]); shot(app, "e1\(n)-\(route.prefix { $0 != ":" })", wait: 1.2)
        }
    }
}
