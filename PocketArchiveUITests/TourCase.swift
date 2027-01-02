import XCTest

/// How long a test waits for something that has to come. A brand-new simulator on a busy Mac stands still now and then, app and all: a
/// tap has taken 32 seconds to reach the page, and the first keyboard longer. How fast the app is, SpeedTour measures. A wait ends
/// the moment the thing is there, so this costs time only where a test fails.
let patience: TimeInterval = 60

/// What every tour through the app needs: finding things the way a person does, and photographs.
class TourCase: XCTestCase {
    func shot(_ app: XCUIApplication, _ name: String, wait: TimeInterval = 0) {
        if wait > 0 { Thread.sleep(forTimeInterval: wait) }
        let a = XCTAttachment(screenshot: app.screenshot()); a.name = name; a.lifetime = .keepAlways
        add(a)
    }

    /// Lets a push animation finish so the screenshot isn't caught mid-slide.
    func settle() { usleep(600_000) }

    func tab(_ app: XCUIApplication, _ id: String) {
        let b = app.buttons["tab-\(id)"]
        XCTAssertTrue(b.waitForExistence(timeout: patience), "tab \(id) exists")
        // A slow test Mac draws the first page seconds before it answers to taps.
        let end = Date().addingTimeInterval(patience)
        while !b.isHittable && Date() < end { settle() }
        b.tap()
    }

    /// Scrolls until something can be tapped where it is, clear of the bottom bar.
    @discardableResult func reach(_ app: XCUIApplication, _ e: XCUIElement, down: Bool = true) -> XCUIElement {
        XCTAssertTrue(e.waitForExistence(timeout: patience), "\(e) exists")
        let bar = app.buttons["tab-explore"], floor = bar.exists ? bar.frame.minY - 20 : app.frame.maxY
        // Leaves at the first yes: on a slow Mac every look at a page takes seconds.
        for _ in 0..<14 {
            if e.isHittable && e.frame.midY <= floor { break }
            if down { app.swipeUp(velocity: 700) } else { app.swipeDown(velocity: 700) }; settle()
        }
        return e
    }

    /// Scrolls until something exists at all: a long page only makes what is near.
    @discardableResult func seek(_ app: XCUIApplication, _ e: XCUIElement, down: Bool = true, most: Int = 14) -> XCUIElement {
        for _ in 0..<most {
            if e.exists { break }
            if down { app.swipeUp(velocity: 1200) } else { app.swipeDown(velocity: 1200) }; settle()
        }
        return reach(app, e, down: down)
    }

    func tap(_ app: XCUIApplication, _ id: String, timeout: TimeInterval = patience) {
        let all = app.buttons.matching(NSPredicate(format: "identifier == %@ OR label == %@", id, id))
        XCTAssertTrue(all.firstMatch.waitForExistence(timeout: timeout), "\(id) is on screen")
        // The pages of the other tabs stay in the tree, and some places can be reached from more than one of them.
        (all.count > 1 ? all.allElementsBoundByIndex.first { $0.isHittable } ?? all.firstMatch : all.firstMatch).tap()
    }
    /// By position: XCTest can't bring a menu in the navigation bar "into view".
    func press(_ e: XCUIElement, timeout: TimeInterval = patience) {
        XCTAssertTrue(e.waitForExistence(timeout: timeout), "\(e) is on screen")
        e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// Answers a question once it has come up all the way. While it still moves, XCTest takes it for something in the way of its own
    /// button, answers it by itself, and then finds nothing to tap.
    func answer(_ app: XCUIApplication, _ button: String) {
        let b = app.alerts.buttons[button]
        XCTAssertTrue(wait { b.exists && b.isHittable }, "\(button) can be tapped"); settle(); b.tap()
    }

    /// The first button of the bar in view. The bars of the other tabs are in the tree too.
    func back(_ app: XCUIApplication) {
        let all = app.navigationBars.buttons
        (app.navigationBars.count > 1 ? all.allElementsBoundByIndex.first { $0.isHittable } ?? all.firstMatch : all.firstMatch).tap(); settle(); settle()
    }

    func contains(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }
    func any(_ app: XCUIApplication, _ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }

    /// The search field in view; those of the other tabs are in the tree too.
    func searchField(_ app: XCUIApplication) -> XCUIElement {
        let all = app.searchFields
        return all.count > 1 ? all.allElementsBoundByIndex.first { $0.isHittable } ?? all.firstMatch : all.firstMatch
    }

    @discardableResult func wait(_ seconds: TimeInterval = patience, until done: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !done() { if Date() > end { return false }; usleep(200_000) }
        return true
    }

    /// Whether a keyboard writes somewhere. The first one of a freshly started simulator can come long after the cursor
    /// is blinking already.
    func awaitKeyboard(_ app: XCUIApplication, _ seconds: TimeInterval = patience) -> Bool {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch.waitForExistence(timeout: seconds)
    }
    func startTyping(_ app: XCUIApplication, in field: XCUIElement) {
        field.tap(); if awaitKeyboard(app) { return }
        field.tap(); XCTAssertTrue(awaitKeyboard(app), "the keyboard writes in \(field)")
    }

    /// The simulator's own first-keyboard tip.
    func dismissKeyboardTip(_ app: XCUIApplication) { let tip = app.buttons["Continue"]; if tip.waitForExistence(timeout: 2) { tip.tap() } }

    func openCollection(_ app: XCUIApplication) {
        tab(app, "binders")
        if !app.buttons["collection-menu"].exists {   // a tab keeps the page it was left on
            let all = app.buttons["open-all-cards"]
            if !all.waitForExistence(timeout: 3) { tab(app, "binders") }   // the tab you are on goes back to its first page
            XCTAssertTrue(all.waitForExistence(timeout: patience)); seek(app, all, down: false).tap()
        }
        XCTAssertTrue(app.buttons["collection-menu"].waitForExistence(timeout: patience)); settle()
    }
    /// All your cards as a grid or list, beside the pages to look through them.
    func showCards(_ app: XCUIApplication) { tap(app, "Cards"); settle() }
}

/// The app on generated card pictures with a made-up collection (scripts/make_demo_pack.py). Runs only where DEMO_CATALOG
/// names that folder; the regular tour covers behaviour on the bundled fixture.
class DemoCase: TourCase {
    private(set) var folder = ""

    /// A made-up collection as the Collectr app writes it: two portfolios and a wishlist. The demo collection has the Mewtwo.
    /// It is a file, because a text loses its line breaks on its way into the app's launch arguments.
    static let export: String = {
        func line(_ portfolio: String, _ set: String, _ name: String, _ number: String, _ variance: String, _ count: Int = 1) -> String {
            "\(portfolio),Pokemon,\(set),\(name),\(number),,\(variance),Ungraded,Near Mint,0,\(count),1,0,false,2026-01-05,"
        }
        let text = ["Portfolio Name,Category,Set,Product Name,Card Number,Rarity,Variance,Grade,Card Condition,Average Cost Paid,Quantity,Market Price (As of 2026-01-31),Price Override,Watchlist,Date Added,Notes",
                line("My cards", "SV: 151", "Bulbasaur", "001/165", "Reverse Holofoil", 2), line("My cards", "Pokemon 151", "Bulbasaur (JP)", "001/165", "Normal"),
                line("My cards", "Base Set", "Mewtwo", "010/102", "Holofoil"), line("My cards", "Some promos", "Charizard", "", "Holofoil"),
                line("My cards", "Gem Pack", "Pikachu (CN)", "01/15", "Holofoil"), line("Trades", "Base Set", "Weedle", "069/102", "Normal"),
                line("Wishlist", "Base Set", "Blastoise", "002/102", "Holofoil")].joined(separator: "\n")
        let file = "/tmp/collectr-export.csv"
        do { try text.write(toFile: file, atomically: true, encoding: .utf8) } catch { XCTFail("The export wasn't written: \(error)") }
        return file
    }()

    override func setUpWithError() throws {
        continueAfterFailure = true
        guard let f = ProcessInfo.processInfo.environment["DEMO_CATALOG"], !f.isEmpty else { throw XCTSkip("DEMO_CATALOG is not set") }
        folder = f
    }

    func launch(_ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demoCatalog", folder, "-demoCollection"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["tab-explore"].waitForExistence(timeout: patience))
        return app
    }

    func openBinder(_ app: XCUIApplication, _ name: String) {
        tab(app, "binders")
        let b = app.buttons.matching(NSPredicate(format: "identifier == 'open-binder' AND label CONTAINS %@", name)).firstMatch
        seek(app, b).tap()
        XCTAssertTrue(app.buttons["binder-menu"].waitForExistence(timeout: patience), "\(name) opens"); settle()
    }

    /// The page, then the same page scrolled `more` times.
    func pages(_ app: XCUIApplication, _ name: String, _ more: Int) {
        shot(app, name, wait: 0.9)
        for i in 0..<more { app.swipeUp(velocity: 900); shot(app, "\(name)-\(i + 1)", wait: 0.9) }
    }
}
