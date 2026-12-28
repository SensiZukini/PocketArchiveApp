import XCTest

/// What makes the app one's own: the shelf on Home, a cover, a memory, master sets and the weekly backup.
final class OwnTouchTests: DemoCase {
    func testHomeBeginsWithWhatIsYours() {
        let app = launch()
        XCTAssertTrue(any(app, "home-latest").waitForExistence(timeout: 10)); shot(app, "o01-home", wait: 1)
        any(app, "home-latest").tap(); XCTAssertTrue(app.navigationBars.buttons["BackButton"].waitForExistence(timeout: 8)); shot(app, "o02-latest", wait: 1)
    }

    func testMasterSetsOfEveryPokemon() {
        let app = launch()
        tab(app, "pokedex"); tap(app, "open-master-sets")
        XCTAssertTrue(app.navigationBars["Master sets"].waitForExistence(timeout: 8)); shot(app, "o03-master-sets", wait: 1)
        tap(app, "Started"); shot(app, "o04-started", wait: 0.8)
        press(app.buttons["master-menu"]); press(app.buttons["Make binders for the ones I've started…"])
        let make = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Make ' AND label CONTAINS 'binder' AND NOT label CONTAINS 'started'")).firstMatch
        XCTAssertTrue(make.waitForExistence(timeout: 8)); shot(app, "o05-ask", wait: 0.6); make.tap()
        XCTAssertTrue(contains(app, "Made ").waitForExistence(timeout: 20)); shot(app, "o06-made")
        XCTAssertTrue(wait { !app.buttons["master-menu"].exists }, "nothing is left to make")
        tab(app, "binders"); XCTAssertTrue(contains(app, "master set").waitForExistence(timeout: 10)); shot(app, "o07-shelf", wait: 1)
    }

    func testACoverOfYourOwn() {
        let app = launch()
        tab(app, "binders")
        press(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Options for '")).firstMatch, timeout: 10)
        press(app.buttons["Cover and sticker…"]); XCTAssertTrue(app.buttons["cover-done"].waitForExistence(timeout: 8))
        tap(app, "Dragon"); let star = app.buttons["Star"].firstMatch; reach(app, star).tap()
        XCTAssertTrue(wait { star.isSelected }); shot(app, "o08-cover", wait: 0.6)
        tap(app, "cover-done"); shot(app, "o09-on-the-shelf", wait: 1)
    }

    func testAMemoryOfACopy() {
        let app = launch()
        any(app, "home-latest").tap(); settle()
        let copy = app.buttons.matching(identifier: "copy-row").firstMatch
        seek(app, copy).tap()
        let line = any(app, "copy-memory")
        seek(app, line).tap(); dismissKeyboardTip(app); line.typeText("Traded at the market"); shot(app, "o10-memory", wait: 0.6)
        back(app)
        let note = any(app, "memory-note")
        XCTAssertTrue(wait { note.exists }, "it's on the card's page"); XCTAssertTrue(note.label.contains("Traded at the market"), note.label); shot(app, "o11-note", wait: 0.8)
    }

    func testAWeeklyBackup() {
        let app = launch()
        tab(app, "profile"); tap(app, "open-settings"); seek(app, app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Backup and restore'")).firstMatch).tap()
        let on = app.switches["weekly-backup"].firstMatch
        seek(app, on); on.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["weekly-folder"].waitForExistence(timeout: 8)); XCTAssertTrue(contains(app, "Last one:").waitForExistence(timeout: 10)); shot(app, "o12-weekly", wait: 0.6)
        // Closed without a folder, for which iOS also is a reason on a sideloaded app: the page says so.
        tap(app, "weekly-folder"); let cancel = app.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 20)); shot(app, "o13-folder", wait: 1); cancel.tap()
        XCTAssertTrue(contains(app, "No folder came back").waitForExistence(timeout: 10)); shot(app, "o14-no-folder", wait: 0.6)
        on.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }
}
