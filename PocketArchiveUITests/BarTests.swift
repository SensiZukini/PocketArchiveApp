import XCTest

/// The bar with the back button stays below the clock, however one leaves a page.
final class BarTests: DemoCase {
    private var log = ""
    private var high: [String] = []

    private func start(_ name: String, _ more: [String]) -> XCUIApplication {
        log = "/tmp/bar-\(name).log"; try? FileManager.default.removeItem(atPath: log)
        return launch(["-barLog", log] + more)
    }
    private func finish(_ name: String) {
        let t = (try? String(contentsOfFile: log, encoding: .utf8)) ?? "no log"
        for l in t.split(separator: "\n") { print("BARLOG \(name) |\(l)") }
        print("BAR \(name): \(high.count) times too high: \(high)"); fflush(stdout); high = []
    }

    /// Where the bars of all tabs stand, read in one go.
    private func look(_ app: XCUIApplication, _ what: String) {
        var tops: [String] = [], bad = false
        func go(_ e: XCUIElementSnapshot) {
            if e.elementType == .navigationBar { tops.append("\(e.identifier) \(Int(e.frame.minY))"); if e.frame.minY < 30 { bad = true } }
            e.children.forEach(go)
        }
        if let s = try? app.snapshot() { go(s) }
        print("BAR \(what): \(tops.joined(separator: ", "))")
        if bad { high.append(what); shot(app, "bar-\(high.count) \(what)") }
    }
    private func drag(_ app: XCUIApplication, _ a: (Double, Double), _ b: (Double, Double), _ v: XCUIGestureVelocity, hold: Double = 0, press: Double = 0.02) {
        app.coordinate(withNormalizedOffset: CGVector(dx: a.0, dy: a.1)).press(forDuration: press, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: b.0, dy: b.1)), withVelocity: v, thenHoldForDuration: hold)
    }
    private func card(_ app: XCUIApplication) -> XCUIElement? {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-'")).allElementsBoundByIndex.first { $0.isHittable }
    }

    func testAsItIs() { walk("leave", ["-barLeave"]) }
    func testKept() { walk("kept", []) }
    func testHasteAsItIs() { haste("haste-leave", ["-barLeave"]) }
    func testHasteKept() { haste("haste-kept", []) }

    private func haste(_ name: String, _ mode: [String]) {
        let app = start(name, mode + ["-barTour"])
        _ = wait(240) { ((try? String(contentsOfFile: self.log, encoding: .utf8)) ?? "").contains(" done\n") }
        look(app, "\(name), at the end"); finish(name)
    }

    private func walk(_ name: String, _ mode: [String]) {
        let app = start(name, mode + ["-openRoute", "species:25"])
        XCTAssertTrue(app.buttons["create-binder-of-these"].waitForExistence(timeout: 20)); settle()
        press(app.buttons["create-binder-of-these"]); press(app.buttons["Master set"])
        XCTAssertTrue(app.buttons["open-made-list"].waitForExistence(timeout: 5)); app.buttons["open-made-list"].tap()
        XCTAssertTrue(app.buttons["list-menu"].waitForExistence(timeout: 8)); settle(); look(app, "a new list"); shot(app, "bar-new-list-\(name)")

        let ways: [(String, () -> Void)] = [
            ("button", { self.back(app) }),
            ("edge, slowly", { self.drag(app, (0.005, 0.5), (0.9, 0.5), .slow) }),
            ("edge, fast", { self.drag(app, (0.005, 0.5), (0.9, 0.5), .fast) }),
            ("edge, a flick", { self.drag(app, (0.005, 0.5), (0.35, 0.52), 3000) }),
            ("middle, a flick to the right", { self.drag(app, (0.3, 0.6), (0.95, 0.62), 3000) }),
            ("pulled down", { self.drag(app, (0.5, 0.25), (0.5, 0.85), .default) }),
            ("pulled down, a flick", { self.drag(app, (0.5, 0.25), (0.52, 0.6), 3500) }),
            ("held half way, let go, then the button", { self.drag(app, (0.005, 0.5), (0.3, 0.5), .slow, hold: 0.6); self.look(app, "  let go half way"); self.back(app) }),
            ("pulled down a little, let go, then the edge", { self.drag(app, (0.5, 0.25), (0.5, 0.33), .slow, hold: 0.6); self.look(app, "  let go again"); self.drag(app, (0.005, 0.5), (0.9, 0.5), .default) }),
            ("the big picture first", {
                self.tap(app, "open-viewer"); XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: 10)); self.settle()
                app.buttons["Close"].firstMatch.tap(); self.settle(); self.look(app, "  the picture closed"); self.drag(app, (0.005, 0.5), (0.9, 0.5), .fast)
            }),
            ("another app in between", { XCUIDevice.shared.press(.home); sleep(2); app.activate(); self.settle(); self.look(app, "  the app again"); self.drag(app, (0.005, 0.5), (0.9, 0.5), .fast) })]
        func round(_ place: String) {
            for (what, leave) in ways {
                guard let c = card(app) else { print("BAR no card for \(what)"); continue }
                c.tap(); settle(); look(app, " \(place), a card"); leave(); settle(); settle(); look(app, "\(place), \(what)")
                if app.buttons["open-viewer"].firstMatch.isHittable { print("BAR still on the card after \(what)"); back(app) }
                if !app.buttons["list-menu"].firstMatch.isHittable, app.navigationBars["Lists"].exists {
                    print("BAR back at the lists after \(what)")
                    app.buttons.matching(NSPredicate(format: "label CONTAINS 'master set'")).allElementsBoundByIndex.first { $0.isHittable }?.tap(); settle(); settle()
                }
            }
        }
        round("top of the list")
        app.swipeUp(velocity: 900); settle(); look(app, "scrolled"); round("further down")

        // The list's own bar: its sheets, its menus, and a page left half way.
        app.swipeDown(velocity: 3000); settle()
        tap(app, "list-add"); let f = app.textFields["Name, set or number"]
        if f.waitForExistence(timeout: 8) { f.tap(); f.typeText("mew"); dismissKeyboardTip(app); f.typeText("\n"); settle() }
        app.swipeDown(velocity: 3000); settle(); if app.buttons["pick-done"].exists { app.buttons["pick-done"].tap() }; settle(); look(app, "cards added")
        press(app.buttons["list-menu"]); press(app.buttons["Rename"].exists ? app.buttons["Rename"] : app.buttons["Edit list"]); settle()
        if app.buttons["Cancel"].firstMatch.waitForExistence(timeout: 5) { app.buttons["Cancel"].firstMatch.tap() }; settle(); look(app, "its name")
        drag(app, (0.005, 0.5), (0.3, 0.5), .slow, hold: 0.6); settle(); look(app, "the list held half way")
        XCUIDevice.shared.press(.home); sleep(3); app.activate(); settle(); look(app, "another app")
        for t in ["explore", "profile", "pokedex", "profile", "artists", "binders", "profile"] { tab(app, t); settle(); look(app, "tab \(t)") }
        drag(app, (0.005, 0.5), (0.9, 0.5), .fast); settle(); settle(); look(app, "to the lists")
        shot(app, "bar-end-\(name)"); finish(name)
    }
}
