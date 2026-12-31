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
        tap(app, "Card text"); XCTAssertTrue(any(app, "card-text").waitForExistence(timeout: patience), "the demo pack carries card text"); pages(app, "a05b-card-text", 1)
        app = launch(["-openCard", "japanese/expansion-pack-base-set/no-006"]); pages(app, "a10-card-japanese", 1)
        app = launch(["-appearance", "dark", "-openCard", "english/scarlet-violet-151/199"]); pages(app, "a11-card-dark", 2)
        app = launch(["-openRoute", "species:6"]); pages(app, "a06-species", 2)
        app = launch(["-openRoute", "familyTree:english/base-set/4"]); shot(app, "a07-family", wait: 0.9)
        app = launch()
        app.buttons["explore-search"].tap(); shot(app, "a08-search", wait: 0.9)
        let field = app.searchFields.firstMatch
        if field.waitForExistence(timeout: 5) {
            startTyping(app, in: field); field.typeText("char")
            dismissKeyboardTip(app)
            shot(app, "a09-search-results", wait: 0.9)
            func search(_ text: String) { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 24) + text) }
            search("farfetchd"); XCTAssertTrue(any(app, "card-english/base-set/27").waitForExistence(timeout: patience), "Farfetch'd without its apostrophe")
            XCTAssertTrue(any(app, "place-83").exists, "and its page"); shot(app, "a09b-search-spelling", wait: 0.6)
            search("MEW 6"); XCTAssertTrue(any(app, "card-english/scarlet-violet-151/006").waitForExistence(timeout: patience), "the code and number in the corner of Charizard ex"); shot(app, "a09c-search-code", wait: 0.6)
            search("zzzz"); XCTAssertTrue(app.staticTexts["No matches"].waitForExistence(timeout: patience)); shot(app, "a09d-search-nothing")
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
        tap(app, "shelves-pokemon"); pages(app, "b01b-by-pokemon", 1)
        for _ in 0..<2 { app.swipeDown(velocity: 3000) }
        showCards(app); pages(app, "b01d-collection-cards", 1)
        for _ in 0..<2 { app.swipeDown(velocity: 3000) }
        tap(app, "Insights"); pages(app, "b01c-collection-insights", 1)
        for _ in 0..<2 { app.swipeDown(velocity: 3000) }
        seek(app, app.buttons["open-stats"].firstMatch).tap(); pages(app, "b02-stats", 4)
        tab(app, "binders"); tab(app, "binders"); pages(app, "b03-portfolios", 2)
        seek(app, app.buttons["open-binder"].firstMatch).tap(); shot(app, "b04-binder", wait: 0.9)
        let pocket = app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH ', Owned' OR label ENDSWITH ', Need'")).firstMatch
        if pocket.exists { pocket.tap(); shot(app, "b05-binder-picked", wait: 0.9) }
        app.navigationBars.buttons.firstMatch.tap()
        seek(app, app.buttons["new-binder"], down: false).tap(); pages(app, "b06-new-binder", 1); app.buttons["Cancel"].firstMatch.tap()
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
        tab(app, "binders"); shot(app, "d03-dark-portfolios", wait: 0.9); seek(app, app.buttons["open-binder"].firstMatch).tap(); shot(app, "d04-dark-binder", wait: 0.9)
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

    /// One copy that lacks what the tools of the collection look for. Each of them names it, and lets go of it once it's put right.
    func testCollectionTools() {
        let app = launch(["-openCard", "english/base-set/2"])
        let copy = app.navigationBars["Copy"], blastoise = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Blastoise' AND label CONTAINS 'MP'")).firstMatch
        /// The value stands at the end of its row, and its menu opens from there.
        func choose(_ id: String, _ value: String) {
            let row = any(app, id)
            XCTAssertTrue(row.waitForExistence(timeout: patience), id); row.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap(); settle(); tap(app, value); settle()
        }
        seek(app, app.buttons["copy-row"]).tap(); XCTAssertTrue(copy.waitForExistence(timeout: patience))
        choose("copy-condition", "Moderately played"); choose("copy-version", "Not chosen"); shot(app, "g01-copy", wait: 0.6)
        let price = any(app, "copy-price")
        startTyping(app, in: seek(app, price)); dismissKeyboardTip(app); price.typeText("12"); shot(app, "g02-price", wait: 0.6)
        back(app)   // straight from the keyboard: what was typed counts

        openCollection(app); shot(app, "g03-something-to-do", wait: 0.9)
        tap(app, "Insights")
        func open(_ id: String, _ title: String) { seek(app, app.buttons[id].firstMatch).tap(); XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: patience), title); settle() }
        open("open-paid", "What you paid"); shot(app, "g04-paid", wait: 0.6)
        seek(app, blastoise).tap(); XCTAssertTrue(copy.waitForExistence(timeout: patience), "a price without a day is listed")
        seek(app, app.buttons["Add purchase date"]).tap(); back(app)
        XCTAssertTrue(app.navigationBars["What you paid"].waitForExistence(timeout: patience)); XCTAssertTrue(wait { !blastoise.exists }, "and has one now"); shot(app, "g05-paid-dated", wait: 0.6); back(app)
        open("open-upgrades", "Worth upgrading"); seek(app, blastoise); shot(app, "g06-worth-upgrading", wait: 0.6); back(app)
        open("open-activity", "Activity"); XCTAssertTrue(contains(app, "Added ").exists); shot(app, "g07-activity", wait: 0.6); back(app)
        open("open-quality", "Quality Center"); shot(app, "g08-quality", wait: 0.6)
        blastoise.tap(); XCTAssertTrue(copy.waitForExistence(timeout: patience)); choose("copy-version", "Unlimited"); back(app)
        XCTAssertTrue(contains(app, "All in order").waitForExistence(timeout: patience)); shot(app, "g09-all-in-order", wait: 0.6)
    }

    /// From a card's page onto a list, and into the reports of wrong pictures. Then the profile and a backup.
    func testListsReportsAndBackup() {
        let app = launch(["-openCard", "english/base-set/4"])
        tap(app, "Add to list")
        func list(_ name: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch }
        let trades = list("Up for trade")
        XCTAssertTrue(trades.waitForExistence(timeout: patience)); let before = trades.label
        trades.tap(); XCTAssertTrue(wait { trades.isSelected && trades.label != before }, "one card more: \(trades.label), \(before)"); shot(app, "g10-lists", wait: 0.6)
        tap(app, "New list with this card")
        let name = app.alerts.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: patience)); startTyping(app, in: name); dismissKeyboardTip(app); name.typeText("Dragons"); app.alerts.buttons["Create"].tap()
        XCTAssertTrue(list("Dragons").waitForExistence(timeout: patience)); XCTAssertTrue(list("Dragons").isSelected); shot(app, "g11-new-list", wait: 0.6); tap(app, "Done"); settle()
        press(app.buttons["More"].firstMatch); press(app.buttons["Report wrong image"].firstMatch)
        XCTAssertTrue(app.navigationBars["Report wrong image"].waitForExistence(timeout: patience)); settle(); press(contains(app, "Wrong set or number")); shot(app, "g12-report", wait: 0.6); tap(app, "Save"); settle()

        tab(app, "profile"); tap(app, "Edit profile"); XCTAssertTrue(app.navigationBars["Edit profile"].waitForExistence(timeout: patience)); shot(app, "g13-edit-profile", wait: 0.6)
        let me = app.textFields["profile-name"]
        me.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.5)).tap(); XCTAssertTrue(awaitKeyboard(app)); dismissKeyboardTip(app); me.typeText("son"); back(app)
        XCTAssertTrue(contains(app, "Robinson").waitForExistence(timeout: patience), "the new name is on the profile")
        tap(app, "open-settings"); seek(app, app.buttons["open-image-review"]).tap()
        XCTAssertTrue(contains(app, "Wrong set or number").waitForExistence(timeout: patience)); shot(app, "g14-image-review", wait: 0.6)
        tap(app, "Delete report"); XCTAssertTrue(contains(app, "No reports").waitForExistence(timeout: patience)); shot(app, "g15-no-reports", wait: 0.6); back(app)
        seek(app, app.buttons["open-backup"], down: false).tap(); shot(app, "g16-backup", wait: 0.6)
        tap(app, "Create backup file"); XCTAssertTrue(app.buttons["Save or share backup"].waitForExistence(timeout: patience)); shot(app, "g17-backup-written", wait: 0.6)
        tab(app, "pokedex"); tab(app, "profile"); XCTAssertTrue(app.buttons["Create backup file"].waitForExistence(timeout: patience), "a file made earlier isn't offered as if it were new")
        back(app); seek(app, app.buttons["open-collectr"]).tap(); XCTAssertTrue(app.buttons["open-folder"].waitForExistence(timeout: patience)); shot(app, "g18-collectr", wait: 0.6)
    }

    /// A year of the museum, its releases by name, the printings of one artwork and all cards of one finish.
    func testReferencePages() {
        let app = launch(["-openRoute", "page:museum"])
        seek(app, app.buttons["year-2023"]).tap(); XCTAssertTrue(app.staticTexts["2023"].firstMatch.waitForExistence(timeout: patience)); shot(app, "g20-year", wait: 0.9)
        seek(app, any(app, "set-english/scarlet-violet-151")); back(app)
        for _ in 0..<3 { app.swipeDown(velocity: 2500) }
        tap(app, "Releases")
        let field = app.textFields["Find a release"], found = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'release-'"))
        XCTAssertTrue(field.waitForExistence(timeout: patience)); shot(app, "g21-releases", wait: 0.6); startTyping(app, in: field); dismissKeyboardTip(app); field.typeText("tin mini\n")
        XCTAssertTrue(wait { found.count == 2 }, "both boxes with these words in their name: \(found.count)"); shot(app, "g22-found", wait: 0.6)
        found.firstMatch.tap(); XCTAssertTrue(contains(app, "4 cards from 2023").waitForExistence(timeout: patience), "it says from when its cards are"); shot(app, "g23-release", wait: 0.6)
        tab(app, "explore"); settle()
        seek(app, app.buttons["explore-printingExplorer"]).tap()
        let art = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'printings-'")).firstMatch
        XCTAssertTrue(art.waitForExistence(timeout: patience)); art.tap(); XCTAssertTrue(contains(app, "with this artwork").waitForExistence(timeout: patience)); pages(app, "g24-printings", 1)
        back(app); back(app)
        seek(app, app.buttons["explore-finishGuide"]).tap(); seek(app, app.buttons["finish-holo"]).tap()
        XCTAssertTrue(contains(app, "cards, newest first").waitForExistence(timeout: patience)); pages(app, "g25-finish", 1)
    }

    /// The pages and sheets one step further in: editors, comparison, printing and single museum, artist and list pages.
    func testDetailScreens() {
        var app = launch(["-openCard", "english/base-set/4"])
        tap(app, "add-to-collection"); shot(app, "e01-add-copy", wait: 0.9); app.buttons["Cancel"].firstMatch.tap()
        press(app.buttons["More"].firstMatch); press(app.buttons["Compare printings"].firstMatch); shot(app, "e02-compare", wait: 0.9)

        app = launch()
        openCollection(app); showCards(app)
        let asList = app.buttons["Show as a list"]
        for _ in 0..<6 { if asList.isHittable { break }; app.swipeUp(velocity: 900) }
        if asList.isHittable {
            asList.tap(); shot(app, "e03-collection-list", wait: 0.9)
            let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'NM' OR label CONTAINS 'PSA'")).firstMatch
            if row.exists { row.tap(); pages(app, "e04-copy", 1) }
        } else { XCTFail("the list switch can't be reached") }
        app = launch()
        openCollection(app)
        let find = app.searchFields.firstMatch
        XCTAssertTrue(find.waitForExistence(timeout: patience)); startTyping(app, in: find); find.typeText("eevee")
        dismissKeyboardTip(app)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Matches'")).firstMatch.waitForExistence(timeout: patience), "matches show right under the search field")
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
        seek(app, app.buttons["open-binder"].firstMatch).tap()
        let menu = app.buttons["binder-menu"].firstMatch
        XCTAssertTrue(menu.waitForExistence(timeout: patience)); Thread.sleep(forTimeInterval: 1)
        // By position: XCTest can't bring a toolbar menu "into view". The lists are open behind this tab, so this also proves nothing covers the button.
        menu.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let printing = app.buttons["Print / PDF…"].firstMatch
        XCTAssertTrue(printing.waitForExistence(timeout: patience), "the binder's menu opens"); shot(app, "e08-binder-menu", wait: 0.9)
        printing.tap(); shot(app, "e09-print", wait: 0.9)

        for (n, route) in ["artist:ken-sugimori", "cameos:16", "distribution:base-set-cosmos-holo-test-print", "connecting:demo-a", "imageHealth", "dataStatus", "connecting:D1", "connecting:D3", "connecting:D5", "connecting:demo-b"].enumerated() {
            app = launch(["-openRoute", route]); shot(app, "e1\(n)-\(route.replacingOccurrences(of: ":", with: "-"))", wait: 1.2)
        }
    }
}
