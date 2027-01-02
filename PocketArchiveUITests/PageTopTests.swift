import XCTest

/// A page opens at its top, stays there while the rows on it change, and is where it was left when you come back to it.
final class PageTopTests: DemoCase {
    /// `mark` is something near the top of the page. Where it is after a pull on the page is where it has to be all the time.
    private func staysAtTop(_ app: XCUIApplication, _ page: String, _ mark: XCUIElement, _ changes: [(String, () -> Void)]) {
        XCTAssertTrue(mark.waitForExistence(timeout: patience), page); Thread.sleep(forTimeInterval: 2)
        let opened = mark.frame.minY
        app.swipeDown(velocity: 1500); Thread.sleep(forTimeInterval: 1.5)
        let top = mark.frame.minY
        var seen = ["TOP \(page): \(top), opened at \(opened)"]
        XCTAssertEqual(opened, top, accuracy: 1, "\(page) opens at its top")
        for (what, change) in changes {
            change(); Thread.sleep(forTimeInterval: 1.8)
            seen.append("\(what) \(mark.frame.minY)")
            XCTAssertEqual(mark.frame.minY, top, accuracy: 1, "\(page) stays at its top: \(what)")
        }
        print(seen.joined(separator: ", "))
    }
    private func show(_ app: XCUIApplication, _ what: String) { press(app.buttons["gallery-menu"]); press(app.buttons[what]) }

    func testGalleries() {
        let night = launch(["-openRoute", "gallery:night"])
        staysAtTop(night, "Night", any(night, "gallery-count"), ["Whole cards", "Artwork only", "Every printing", "Artwork only"].map { what in (what, { self.show(night, what) }) })
        for _ in 0..<3 { night.swipeUp(velocity: 1200) }
        settle(); show(night, "Whole cards"); settle()
        XCTAssertFalse(any(night, "gallery-count").isHittable, "further down, the page isn't thrown back to its top")
        show(night, "Artwork only")

        let colors = launch(["-openRoute", "page:palette"])
        staysAtTop(colors, "Colors", colors.buttons["Scenes"].firstMatch, [
            ("pink", { self.tap(colors, "color-pink") }), ("whole cards", { self.show(colors, "Whole cards") }), ("artwork", { self.show(colors, "Artwork only") }),
            ("scenes", { colors.buttons["Scenes"].firstMatch.tap() }), ("colors", { colors.buttons["Colors"].firstMatch.tap() })])
        shot(colors, "t01-colors")
    }

    func testCardsAndPokemon() {
        let mine = launch(["-openRoute", "collection"]); showCards(mine)
        staysAtTop(mine, "Collection", mine.buttons["Insights"].firstMatch, [
            ("by name", { self.press(mine.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Order:'")).firstMatch); self.press(mine.buttons["Name"]) }),
            ("as a list", { self.tap(mine, "Show as a list") }), ("as pictures", { self.tap(mine, "Show as pictures") }),
            ("browse", { mine.buttons["Browse"].firstMatch.tap() }), ("cards", { mine.buttons["Cards"].firstMatch.tap() })])

        let one = launch(["-openRoute", "species:25"])
        staysAtTop(one, "Pikachu", one.buttons["Have"].firstMatch, [("have", { self.tap(one, "Have") }), ("need", { self.tap(one, "Need") }), ("all", { self.tap(one, "All") })])

        tab(one, "pokedex")
        staysAtTop(one, "Pokédex", one.buttons["All regions"].firstMatch, [("Johto", { self.tap(one, "Johto") }), ("all", { self.tap(one, "All regions") })])
    }

    // MARK: Coming back

    /// The buttons in the middle of the screen, all read in one go.
    private func middle(_ app: XCUIApplication, _ id: String) -> [(id: String, label: String, frame: CGRect)] {
        guard let page = try? app.snapshot() else { return [] }
        var out: [(id: String, label: String, frame: CGRect)] = [], open: [XCUIElementSnapshot] = [page]
        let screen = page.frame
        while let e = open.popLast() {
            if e.elementType == .button && e.identifier.hasPrefix(id) && e.frame.midY > 200 && e.frame.midY < 640 && e.frame.minX >= 0 && e.frame.maxX <= screen.maxX { out.append((e.identifier, e.label, e.frame)) }
            open += e.children
        }
        return out.sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
    }

    /// Far down a page: something there is opened and left again, then another tab. Each time what was in the middle of the
    /// screen has to be where it was.
    private func comesBack(_ app: XCUIApplication, _ page: String, _ id: String, tab home: String, swipes: Int = 3) {
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", id)).firstMatch.waitForExistence(timeout: patience), page)
        for _ in 0..<swipes { app.swipeUp(velocity: 1200) }
        Thread.sleep(forTimeInterval: 2)
        let before = middle(app, id)
        guard let one = before.first(where: { $0.frame.midY > 300 && $0.frame.midY < 560 }) else { return XCTFail("\(page): nothing in the middle of the screen, but \(before.map(\.frame))") }
        var seen = ["TOP back to \(page): \(one.frame.minY)"]
        func stays(_ what: String) {
            Thread.sleep(forTimeInterval: 1.5)
            let now = middle(app, id).filter { $0.id == one.id && $0.label == one.label && $0.frame.minX == one.frame.minX }
            let nearest = now.min { abs($0.frame.minY - one.frame.minY) < abs($1.frame.minY - one.frame.minY) }
            seen.append("\(what) \(nearest.map { "\($0.frame.minY)" } ?? "gone")")
            XCTAssertEqual(nearest?.frame.minY ?? -999, one.frame.minY, accuracy: 1, "\(page), \(what)")
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0)).withOffset(CGVector(dx: one.frame.midX, dy: one.frame.midY)).tap()
        settle(); settle(); XCTAssertFalse(middle(app, id).contains { $0.id == one.id && $0.label == one.label && $0.frame == one.frame }, "\(page): something opens")
        back(app); stays("back from it")
        let other = home == "pokedex" ? "artists" : "pokedex"
        tab(app, other); settle(); tab(app, home); stays("back from another tab")
        print(seen.joined(separator: ", ")); fflush(stdout)
    }

    func testComingBackToPictures() {
        comesBack(launch(["-openRoute", "gallery:night"]), "Night", "card-", tab: "explore")
        comesBack(launch(["-openSet", "english/base-set"]), "Base Set", "card-", tab: "explore")
        comesBack(launch(["-openRoute", "species:25"]), "Pikachu", "card-", tab: "pokedex", swipes: 2)
        let mine = launch(["-openRoute", "collection"]); showCards(mine)
        comesBack(mine, "Collection", "card-", tab: "binders", swipes: 5)
        for _ in 0..<8 { mine.swipeDown(velocity: 2500) }
        tap(mine, "Show as a list"); comesBack(mine, "Collection as a list", "open-copy", tab: "binders", swipes: 5)
        startsOver(mine, "Collection", "pikachu", mine.buttons.matching(NSPredicate(format: "identifier == 'open-copy' AND label CONTAINS 'Pikachu'")).firstMatch); shot(mine, "t04-found-in-collection")
    }

    /// Other words are typed far down a page: what fits them best is in sight, not somewhere above.
    private func startsOver(_ app: XCUIApplication, _ page: String, _ words: String, _ best: XCUIElement) {
        let field = searchField(app)
        XCTAssertTrue(field.isHittable, "\(page): the search field stays in reach"); startTyping(app, in: field); dismissKeyboardTip(app)
        if let old = field.value as? String, old != field.placeholderValue { field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count)) }
        field.typeText(words)
        XCTAssertTrue(wait { best.exists && best.isHittable && best.frame.minY < 400 }, "\(page), \(words): \(best.exists ? "\(best.frame)" : "not there")")
    }

    /// What someone searched for, after one of the cards was opened: the same place, the same words, and no keyboard over it.
    func testComingBackToSearch() {
        let app = launch()
        tap(app, "explore-search")
        let field = searchField(app)
        XCTAssertTrue(field.waitForExistence(timeout: patience)); startTyping(app, in: field); dismissKeyboardTip(app); field.typeText("151\n")
        comesBack(app, "Search", "card-", tab: "explore", swipes: 4)
        shot(app, "t02-back-to-search")
        XCTAssertEqual(app.keyboards.count, 0, "the keyboard stays away"); XCTAssertEqual(field.value as? String, "151")

        // A search that led to a card is there next time, also when the search key was never pressed.
        startsOver(app, "Search", "farfetchd", app.buttons["card-english/base-set/27"])
        tap(app, "card-english/base-set/27"); settle(); back(app)
        startTyping(app, in: field); field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 12))
        XCTAssertTrue(app.buttons["farfetchd"].waitForExistence(timeout: patience) && app.buttons["151"].exists, "both are among the recent searches"); shot(app, "t03-recent-searches", wait: 0.6)
    }

    func testComingBackToPlaces() {
        let app = launch()
        tab(app, "pokedex"); comesBack(app, "Pokédex", "species-", tab: "pokedex", swipes: 5)
        tab(app, "artists"); comesBack(app, "Artists", "artist-", tab: "artists", swipes: 4)
        tab(app, "explore"); seek(app, app.buttons["all-sets"]).tap(); XCTAssertTrue(app.navigationBars.matching(NSPredicate(format: "identifier BEGINSWITH 'All '")).firstMatch.waitForExistence(timeout: patience)); settle()
        comesBack(app, "All sets", "set-", tab: "explore", swipes: 5)
        startsOver(app, "All sets", "151", app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'set-' AND identifier ENDSWITH '151'")).firstMatch); shot(app, "t05-found-set")
    }
}
