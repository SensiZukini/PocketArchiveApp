import XCTest

/// A page opens at its top, stays there while the rows on it change, and is where it was left when you come back to it.
final class PageTopTests: DemoCase {
    /// `mark` is something near the top of the page. Where it is after a pull on the page is where it has to be all the time.
    private func staysAtTop(_ app: XCUIApplication, _ page: String, _ mark: XCUIElement, _ changes: [(String, () -> Void)]) {
        XCTAssertTrue(mark.waitForExistence(timeout: 20), page); Thread.sleep(forTimeInterval: 2)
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
        let mine = launch(["-openRoute", "collection"])
        staysAtTop(mine, "Collection", mine.buttons["Insights"].firstMatch, [
            ("by name", { self.press(mine.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Order:'")).firstMatch); self.press(mine.buttons["Name"]) }),
            ("as a list", { self.tap(mine, "Show as a list") }), ("as pictures", { self.tap(mine, "Show as pictures") }),
            ("sets", { mine.buttons["Sets"].firstMatch.tap() }), ("cards", { mine.buttons["Cards"].firstMatch.tap() })])

        let one = launch(["-openRoute", "species:25"])
        staysAtTop(one, "Pikachu", one.buttons["Have"].firstMatch, [("have", { self.tap(one, "Have") }), ("need", { self.tap(one, "Need") }), ("all", { self.tap(one, "All") })])

        tab(one, "pokedex")
        staysAtTop(one, "Pokédex", one.buttons["All regions"].firstMatch, [("Johto", { self.tap(one, "Johto") }), ("all", { self.tap(one, "All regions") })])
    }

    /// From a place further down a page to a card and back, and to another tab and back.
    func testComingBack() {
        let app = launch(["-openRoute", "gallery:night"])
        XCTAssertTrue(wait(20) { any(app, "gallery-count").exists && any(app, "gallery-count").label.contains("artwork") })
        for _ in 0..<3 { app.swipeUp(velocity: 1200) }
        Thread.sleep(forTimeInterval: 1.5)
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-'")).allElementsBoundByIndex
        guard let one = cards.first(where: { $0.isHittable && $0.frame.midY > 250 && $0.frame.midY < 600 }) else { return XCTFail("no card in the middle of the screen") }
        let id = one.identifier, card = app.buttons[id].firstMatch, y = card.frame.minY
        card.tap(); XCTAssertTrue(app.buttons["open-viewer"].waitForExistence(timeout: 10)); back(app)
        XCTAssertTrue(wait { card.isHittable }, "\(id) is still in sight"); XCTAssertEqual(card.frame.minY, y, accuracy: 1, "back from the card")
        tab(app, "pokedex"); settle(); tab(app, "explore"); settle()
        XCTAssertTrue(card.isHittable); XCTAssertEqual(card.frame.minY, y, accuracy: 1, "back from another tab")
    }
}
