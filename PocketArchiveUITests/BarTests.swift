import XCTest

/// The bar with the back button stays below the clock, however one leaves a page. `BarKeeperTests` pushes it up on purpose.
final class BarTests: DemoCase {
    /// Where the bars of all tabs stand, read in one go.
    private func look(_ app: XCUIApplication, _ what: String) {
        func go(_ e: XCUIElementSnapshot) {
            if e.elementType == .navigationBar, e.frame.minY < 30 { shot(app, "bar-high-\(what)"); XCTFail("\(what): the bar “\(e.identifier)” stands at \(e.frame.minY)") }
            e.children.forEach(go)
        }
        if let s = try? app.snapshot() { go(s) }
    }
    private func drag(_ app: XCUIApplication, to x: Double, _ v: XCUIGestureVelocity, hold: Double = 0) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5)).press(forDuration: 0.02, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)), withVelocity: v, thenHoldForDuration: hold)
    }

    func testTheBarStaysBelowTheClock() {
        let app = launch(["-openRoute", "species:25", "-patient"])
        XCTAssertTrue(app.buttons["create-binder-of-these"].waitForExistence(timeout: patience)); settle()
        press(app.buttons["create-binder-of-these"]); press(app.buttons["Master set"])
        XCTAssertTrue(app.buttons["open-made-list"].waitForExistence(timeout: patience)); app.buttons["open-made-list"].tap()
        XCTAssertTrue(app.buttons["list-menu"].waitForExistence(timeout: patience)); settle(); look(app, "a new list")
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-'"))
        let ways: [(String, () -> Void)] = [("button", { self.back(app) }), ("edge, a flick", { self.drag(app, to: 0.4, 3000) }),
                                            ("held half way", { self.drag(app, to: 0.3, .slow, hold: 0.6); self.look(app, "let go half way"); self.back(app) }),
                                            ("another app in between", { XCUIDevice.shared.press(.home); sleep(2); app.activate(); self.settle(); self.look(app, "the app again"); self.back(app) })]
        for (what, leave) in ways {
            guard let c = card.allElementsBoundByIndex.first(where: { $0.isHittable }) else { XCTFail("no card for \(what)"); break }
            c.tap(); XCTAssertTrue(app.buttons["open-viewer"].firstMatch.waitForExistence(timeout: patience)); settle(); look(app, "a card"); leave(); settle(); settle(); look(app, what)
            if app.buttons["open-viewer"].firstMatch.isHittable { back(app) }
        }
        for t in ["explore", "profile", "pokedex", "profile"] { tab(app, t) }
        settle(); look(app, "tabs in haste")
    }
}
