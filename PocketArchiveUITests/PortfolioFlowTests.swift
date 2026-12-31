import XCTest

/// Portfolios of one's own: making one, filling it, putting it into a binder, and removing many cards without losing any for good.
final class PortfolioFlowTests: DemoCase {
    private func figure(_ app: XCUIApplication, _ place: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'card' AND label ENDSWITH %@", "in \(place)")).firstMatch }
    private func chip(_ app: XCUIApplication, _ name: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "identifier == 'portfolio' AND label == %@", name)).firstMatch }
    private func number(_ e: XCUIElement) -> Int { Int(e.label.filter(\.isNumber)) ?? -1 }
    /// An entry of the menu or dialog that is open. The chip of a portfolio has the same name, and so may things on the page behind it.
    private func pick(_ app: XCUIApplication, _ name: String) {
        let all = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != 'portfolio'", name))
        XCTAssertTrue(all.firstMatch.waitForExistence(timeout: patience), "\(name) can be chosen"); settle()
        press(all.count > 1 ? all.allElementsBoundByIndex.last { $0.isHittable } ?? all.firstMatch : all.firstMatch)
    }
    private func menu(_ app: XCUIApplication, _ item: String) { press(app.buttons["collection-menu"]); pick(app, item) }
    /// The first cards in view, by name, so that each stays the same one while others change.
    private func cards(_ app: XCUIApplication, _ n: Int) -> [XCUIElement] {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-'")).allElementsBoundByIndex.filter(\.isHittable).prefix(n).map { app.buttons.matching(identifier: $0.identifier).allElementsBoundByIndex.first(where: \.isHittable) ?? $0 }
    }
    /// "12 cards", as the page says it.
    private func words(_ e: XCUIElement) -> String { e.label.components(separatedBy: " in ").first ?? "" }
    private func open() -> XCUIApplication {
        let app = launch(["-openRoute", "collection", "-patient"])
        XCTAssertTrue(app.navigationBars["All cards"].waitForExistence(timeout: patience)); showCards(app); XCTAssertTrue(figure(app, "your collection").waitForExistence(timeout: patience)); settle()
        if app.buttons["Show as pictures"].exists { app.buttons["Show as pictures"].tap(); settle() }   // as another test may have left it
        return app
    }
    private func make(_ app: XCUIApplication, _ name: String) {
        menu(app, "New portfolio")
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: patience)); XCTAssertTrue(awaitKeyboard(app)); dismissKeyboardTip(app); field.typeText(name); shot(app, "u02-naming", wait: 0.6); app.alerts.buttons["Create"].tap()
        XCTAssertTrue(chip(app, name).waitForExistence(timeout: patience), "\(name) is there"); XCTAssertTrue(wait { self.chip(app, name).isSelected }, "and is shown")
    }

    func testMakingOneAndPuttingItIntoABinder() {
        let app = open(), all = number(figure(app, "your collection"))
        shot(app, "u01-collection", wait: 0.8)
        chip(app, "Vintage").tap(); let vintage = figure(app, "“Vintage”")
        XCTAssertTrue(vintage.waitForExistence(timeout: patience)); XCTAssertLessThan(number(vintage), all); XCTAssertGreaterThan(number(vintage), 0); shot(app, "u01b-vintage", wait: 0.8)

        // A new one starts empty and is filled from the cards one has.
        make(app, "Trades"); XCTAssertTrue(app.buttons["Choose from my cards"].waitForExistence(timeout: patience)); shot(app, "u03-empty", wait: 0.6); app.buttons["Choose from my cards"].tap()
        let add = app.buttons["select-add"]
        XCTAssertTrue(add.waitForExistence(timeout: patience)); XCTAssertFalse(add.isEnabled); settle()
        let three = cards(app, 3); XCTAssertEqual(three.count, 3); guard three.count == 3 else { return }
        for c in three { c.tap() }
        XCTAssertTrue(wait { add.isEnabled }); let most = add.label; three[2].tap(); XCTAssertTrue(wait { add.label != most }, "a second tap takes it back"); shot(app, "u04-choosing", wait: 0.6)
        let n = Int(add.label.prefix { $0 != "“" }.filter(\.isNumber)) ?? 0; XCTAssertGreaterThanOrEqual(n, 2, add.label); add.tap()
        let trades = figure(app, "“Trades”")
        XCTAssertTrue(trades.waitForExistence(timeout: patience)); XCTAssertEqual(number(trades), n); shot(app, "u05-filled", wait: 0.4)

        // Into a new binder, and then the cards of another portfolio into the same one.
        press(app.buttons["collection-menu"]); shot(app, "u06-menu", wait: 0.6); pick(app, "Put into a binder"); shot(app, "u06b-binders", wait: 0.6); pick(app, "New binder")
        let made = app.buttons["open-made-binder"]
        XCTAssertTrue(made.waitForExistence(timeout: patience)); XCTAssertTrue(made.label.contains("Trades"), made.label); made.tap()
        XCTAssertTrue(app.navigationBars["Trades"].waitForExistence(timeout: patience)); shot(app, "u07-binder", wait: 0.8)
        press(app.buttons["binder-menu"]); pick(app, "Add cards I own"); shot(app, "u08-from-where", wait: 0.6); pick(app, "From Japan")
        XCTAssertTrue(contains(app, "from “From Japan”").waitForExistence(timeout: patience)); shot(app, "u09-more-cards", wait: 0.6)
        press(app.buttons["binder-menu"]); pick(app, "Add cards I own"); pick(app, "From Japan")
        XCTAssertTrue(contains(app, "in this binder already").waitForExistence(timeout: patience), "none is added twice")

        // The sheet for a new binder knows them too.
        back(app); let new = app.buttons["new-binder"]; seek(app, new); new.tap(); tap(app, "template-portfolio"); XCTAssertTrue(contains(app, "pockets will be filled").waitForExistence(timeout: patience)); shot(app, "u10-new-binder", wait: 0.6)
        press(any(app, "binder-portfolio")); shot(app, "u10b-which", wait: 0.6); pick(app, "Trades"); XCTAssertTrue(contains(app, "\(2) pockets will be filled").waitForExistence(timeout: patience)); app.buttons["Cancel"].firstMatch.tap()
    }

    func testMovingRenamingAndDeleting() {
        let app = open(), all = number(figure(app, "your collection")), one = "“Vintage”"
        chip(app, "Vintage").tap(); XCTAssertTrue(figure(app, one).waitForExistence(timeout: patience)); let vintage = number(figure(app, one))
        menu(app, "Select cards"); let count = any(app, "select-count"); XCTAssertTrue(count.waitForExistence(timeout: patience)); app.buttons["select-all"].tap()
        XCTAssertTrue(wait { count.label.filter(\.isNumber) == "\(vintage)" }, count.label); shot(app, "u11-all-selected", wait: 0.6)
        press(app.buttons["select-move"]); shot(app, "u12-where-to", wait: 0.6); pick(app, "From Japan")
        let undo = app.buttons["undo-made"]
        XCTAssertTrue(undo.waitForExistence(timeout: patience)); XCTAssertTrue(undo.label.contains("Moved \(vintage)"), undo.label); XCTAssertTrue(app.buttons["Choose from my cards"].exists, "nothing is left in it"); shot(app, "u13-moved")
        undo.tap(); XCTAssertTrue(wait { self.number(self.figure(app, one)) == vintage }, "taken back")

        menu(app, "Rename portfolio"); let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: patience)); XCTAssertTrue(awaitKeyboard(app)); dismissKeyboardTip(app); field.typeText(" cards"); app.alerts.buttons["Save"].tap(); XCTAssertTrue(chip(app, "Vintage cards").waitForExistence(timeout: patience))
        menu(app, "Delete portfolio"); shot(app, "u14-delete", wait: 0.6); pick(app, "Delete it, keep the cards")
        let asked = Date()   // a slow Mac without a graphics chip once took nine seconds; how long an optimised app takes is in the walk's log
        XCTAssertTrue(wait(patience) { !self.chip(app, "Vintage cards").exists }, "it is gone from the bar"); print("PORTFOLIO gone after \(Int(Date().timeIntervalSince(asked))) s"); XCTAssertTrue(wait { self.number(self.figure(app, "your collection")) == all }, "its cards are still in the collection"); shot(app, "u15-deleted", wait: 0.6)
        undo.tap(); XCTAssertTrue(chip(app, "Vintage cards").waitForExistence(timeout: patience)); chip(app, "Vintage cards").tap(); XCTAssertTrue(wait { self.number(self.figure(app, "“Vintage cards”")) == vintage }, "with its cards")

        // What they are worth, one beside the other.
        chip(app, "Vintage cards").tap(); app.buttons["portfolio-all"].tap(); tap(app, "Insights"); XCTAssertTrue(app.buttons["portfolio-row"].firstMatch.waitForExistence(timeout: patience)); shot(app, "u16-insights", wait: 1.2)
        // One copy, on its own page.
        tap(app, "Cards"); tap(app, "Show as a list"); let copy = app.buttons.matching(identifier: "open-copy").firstMatch; XCTAssertTrue(copy.waitForExistence(timeout: patience)); shot(app, "u17-list", wait: 0.6); copy.tap()
        let place = any(app, "copy-portfolio"); XCTAssertTrue(place.waitForExistence(timeout: patience)); shot(app, "u18-copy", wait: 0.6); back(app); tap(app, "Show as pictures")
        // Adding a card asks where it goes, and remembers it.
        addAnother(app); shot(app, "u19-adding", wait: 0.8); press(any(app, "add-to-portfolio")); pick(app, "From Japan"); tap(app, "confirm-add")
        XCTAssertTrue(contains(app, "From Japan").waitForExistence(timeout: patience), "the card's page says where the copy is")
    }
    private func addAnother(_ app: XCUIApplication) {
        cards(app, 1).first?.tap(); tap(app, "add-to-collection"); XCTAssertTrue(app.buttons["confirm-add"].waitForExistence(timeout: patience))
    }

    /// The page with all portfolios, and looking through the cards of one.
    func testLookingThroughYourCards() {
        let app = launch()
        tab(app, "binders"); XCTAssertTrue(app.navigationBars["Portfolios"].waitForExistence(timeout: patience)); shot(app, "u30-portfolios", wait: 1)
        XCTAssertFalse(contains(app, "Sets in progress").exists)
        let vintage = app.buttons.matching(NSPredicate(format: "identifier == 'open-portfolio' AND label CONTAINS 'Vintage'")).firstMatch
        seek(app, vintage).tap(); XCTAssertTrue(app.navigationBars["Vintage"].waitForExistence(timeout: patience)); back(app)
        seek(app, app.buttons["open-all-cards"], down: false).tap(); XCTAssertTrue(app.navigationBars["All cards"].waitForExistence(timeout: patience)); shot(app, "u31-stage", wait: 1.2)

        let front = any(app, "stage-caption")
        XCTAssertTrue(front.waitForExistence(timeout: patience)); let first = front.label
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.62)), card = app.buttons.matching(identifier: "stage-card").firstMatch
        if card.exists { card.swipeLeft() } else { from.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.62))) }
        XCTAssertTrue(wait { front.label != first }, "the next card comes to the front"); shot(app, "u32-next", wait: 1)
        let second = front.label; tap(app, "stage-surprise"); XCTAssertTrue(wait { front.label != second }, "and any other"); shot(app, "u33-surprise", wait: 1.2)

        let shelf = app.buttons.matching(identifier: "open-shelf").firstMatch
        seek(app, shelf); shot(app, "u34-shelves", wait: 1)
        for kind in ["pokemon", "artist", "type", "year"] { let chip = app.buttons["shelves-\(kind)"].firstMatch; seek(app, chip, down: false).tap(); XCTAssertTrue(shelf.waitForExistence(timeout: patience), kind); shot(app, "u35-by-\(kind)", wait: 1) }
        seek(app, shelf).tap(); XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-'")).firstMatch.waitForExistence(timeout: patience)); shot(app, "u36-one-shelf", wait: 1)
    }

    /// Everything can be removed in one go, and comes back: at once, or later from the backup the app saved.
    func testRemovingAllCards() {
        let app = open(), all = number(figure(app, "your collection")), every = words(figure(app, "your collection")), undo = app.buttons["undo-made"]
        chip(app, "From Japan").tap(); XCTAssertTrue(figure(app, "“From Japan”").waitForExistence(timeout: patience)); let some = number(figure(app, "“From Japan”")), those = words(figure(app, "“From Japan”"))
        menu(app, "Remove its cards"); shot(app, "u20-remove-its-cards", wait: 0.6); pick(app, "Remove \(those)")
        XCTAssertTrue(undo.waitForExistence(timeout: patience)); XCTAssertTrue(app.buttons["Choose from my cards"].exists); shot(app, "u21-removed", wait: 0.4); undo.tap()
        XCTAssertTrue(wait(patience) { self.number(self.figure(app, "“From Japan”")) == some }, "all of them are back")

        app.buttons["portfolio-all"].tap(); XCTAssertTrue(wait { self.number(self.figure(app, "your collection")) == all })
        tab(app, "profile"); tap(app, "open-settings"); let remove = app.buttons["remove-all"]
        seek(app, remove); shot(app, "u22-settings", wait: 0.6); remove.tap(); shot(app, "u23-sure", wait: 0.6); pick(app, "Remove \(every)")
        XCTAssertTrue(undo.waitForExistence(timeout: patience)); XCTAssertTrue(wait { !remove.exists }, "nothing is left to remove"); shot(app, "u24-all-removed", wait: 0.4)

        // Not taken back at once, but from the file the app saved before.
        seek(app, app.buttons["open-backup"], down: false).tap(); let file = app.buttons["saved-backup"].firstMatch
        seek(app, file); XCTAssertTrue(file.label.contains("Before cards were removed"), file.label); shot(app, "u25-backups", wait: 0.6); file.tap()
        XCTAssertTrue(contains(app, "came back").waitForExistence(timeout: patience)); shot(app, "u26-restored", wait: 0.6)
        back(app); back(app); openCollection(app); showCards(app); XCTAssertTrue(wait { self.number(self.figure(app, "your collection")) == all }, "every card is back: \(figure(app, "your collection").label)")
        chip(app, "From Japan").tap(); XCTAssertTrue(wait { self.number(self.figure(app, "“From Japan”")) == some }, "in its portfolio")
    }
}
