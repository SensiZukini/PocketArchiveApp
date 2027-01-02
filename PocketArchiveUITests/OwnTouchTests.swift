import XCTest

/// What makes the app one's own: a cover, a memory, master sets and the weekly backup.
final class OwnTouchTests: DemoCase {
    func testMasterSetsOfEveryPokemon() {
        let app = launch()
        tab(app, "pokedex"); tap(app, "open-master-sets")
        XCTAssertTrue(app.navigationBars["Master sets"].waitForExistence(timeout: patience)); shot(app, "o03-master-sets", wait: 1)
        tap(app, "Started"); shot(app, "o04-started", wait: 0.8)
        press(app.buttons["master-menu"]); press(app.buttons["Make binders for the ones I've started…"])
        let make = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Make ' AND label CONTAINS 'binder' AND NOT label CONTAINS 'started'")).firstMatch
        XCTAssertTrue(make.waitForExistence(timeout: patience)); shot(app, "o05-ask", wait: 0.6); make.tap()
        XCTAssertTrue(contains(app, "Made ").waitForExistence(timeout: patience)); shot(app, "o06-made")
        XCTAssertTrue(wait { !app.buttons["master-menu"].exists }, "nothing is left to make")
        tab(app, "binders"); XCTAssertTrue(contains(app, "master set").waitForExistence(timeout: patience)); shot(app, "o07-shelf", wait: 1)
    }

    /// One of a card's versions is yours and another isn't: the card is among both, the missing one is found, added and gone from there,
    /// and a kind that is left out isn't asked for.
    func testEveryVersionCounts() {
        let app = launch(["-patient", "-openRoute", "species:25"]), card = "english/scarlet-violet-151/025", missing = "reverse-holo"
        func tile(_ version: String? = nil) -> XCUIElement { app.buttons["card-\(card)" + (version.map { "#\($0)" } ?? "")].firstMatch }
        func numbers(_ id: String) -> [Int] { any(app, id).label.split { !$0.isNumber }.compactMap { Int($0) } }
        XCTAssertTrue(any(app, "collected").waitForExistence(timeout: patience)); settle()
        let before = numbers("collected"); XCTAssertGreaterThan(before.count, 1, any(app, "collected").label)
        seek(app, tile()); XCTAssertTrue(tile().label.contains("of 4 versions, missing"), tile().label); shot(app, "n01-all", wait: 1)

        tap(app, "Need"); settle(); XCTAssertEqual(numbers("cards-summary").first, before[1] - before[0], "each missing version is there: \(any(app, "cards-summary").label)")
        seek(app, tile(missing)); XCTAssertTrue(tile(missing).label.contains("Not in collection"), tile(missing).label); XCTAssertFalse(tile().exists); shot(app, "n02-need", wait: 1)
        tile(missing).tap(); let chosen = app.buttons["version-\(missing)"]
        XCTAssertTrue(chosen.waitForExistence(timeout: patience)); XCTAssertTrue(wait { chosen.isSelected && chosen.frame.minX >= 0 && chosen.frame.maxX <= app.frame.maxX }, "the page begins with that version, and its chip is in view"); shot(app, "n03-that-version", wait: 1)
        XCTAssertEqual(app.buttons["add-to-collection"].label, "Add to collection", "of this version there is none yet")
        tap(app, "add-to-collection"); tap(app, "confirm-add"); XCTAssertTrue(wait { app.buttons["add-to-collection"].label.contains("1 in your collection") }, app.buttons["add-to-collection"].label)
        back(app); XCTAssertTrue(wait { !tile(missing).exists }, "it isn't needed any more"); XCTAssertTrue(wait { numbers("cards-summary").first == before[1] - before[0] - 1 }, any(app, "cards-summary").label)
        seek(app, any(app, "collected"), down: false); XCTAssertEqual(Array(numbers("collected").prefix(2)), [before[0] + 1, before[1]]); shot(app, "n04-one-less", wait: 1)

        tap(app, "Have"); seek(app, tile()); XCTAssertTrue(tile().label.contains("2 of 4 versions, missing"), tile().label); XCTAssertFalse(tile().label.contains("copies"), "one of each are no doubles: \(tile().label)"); shot(app, "n05-have", wait: 1)
        seek(app, app.buttons["Doubles"].firstMatch, down: false); tap(app, "Doubles"); shot(app, "n06-doubles", wait: 1)

        tap(app, "All"); tap(app, "what-counts"); XCTAssertTrue(app.navigationBars["What counts"].waitForExistence(timeout: patience)); shot(app, "n07-what-counts", wait: 1)
        let reverse = app.switches["counts-reverseHolo"].firstMatch; seek(app, reverse).coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap(); XCTAssertTrue(wait { reverse.value as? String == "0" })
        back(app); seek(app, any(app, "collected"), down: false); XCTAssertTrue(wait { (numbers("collected").dropFirst().first ?? .max) < before[1] }, any(app, "collected").label)
        XCTAssertTrue(any(app, "cards-summary").label.contains("left out"), any(app, "cards-summary").label); tap(app, "Need"); settle(); shot(app, "n08-without-reverse-holos", wait: 1)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-' AND identifier ENDSWITH '#reverse-holo'")).firstMatch.exists)
    }

    /// The marks on light and dark pages, in every size of the grid, and with large text.
    func testVersionMarksInEveryGrid() {
        for (n, args) in [["-density", "compact"], ["-density", "large", "-appearance", "dark"], ["-density", "regular", "-appearance", "dark"], ["-density", "regular", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]].enumerated() {
            let app = launch(["-openSet", "english/base-set"] + args)
            let many = app.buttons["card-english/base-set/58"].firstMatch
            XCTAssertTrue(app.buttons["Need"].firstMatch.waitForExistence(timeout: patience)); shot(app, "n1\(n)-set", wait: 1.2)
            seek(app, many, most: 30); shot(app, "n1\(n)-many", wait: 1); seek(app, app.buttons["Need"].firstMatch, down: false, most: 30); tap(app, "Need"); shot(app, "n1\(n)-need", wait: 1)
        }
    }

    func testACoverOfYourOwn() {
        let app = launch()
        tab(app, "binders")
        press(seek(app, app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Options for '")).firstMatch))
        press(app.buttons["Cover and sticker…"]); XCTAssertTrue(app.buttons["cover-done"].waitForExistence(timeout: patience))
        tap(app, "Dragon"); let star = app.buttons["Star"].firstMatch; reach(app, star).tap()
        XCTAssertTrue(wait { star.isSelected }); shot(app, "o08-cover", wait: 0.6)
        tap(app, "cover-done"); shot(app, "o09-on-the-shelf", wait: 1)
    }

    func testAMemoryOfACopy() {
        let app = launch(["-openCard", "english/base-set/2"])
        let copy = app.buttons.matching(identifier: "copy-row").firstMatch
        seek(app, copy).tap()
        let line = any(app, "copy-memory")
        startTyping(app, in: seek(app, line)); dismissKeyboardTip(app); line.typeText("Traded at the market"); shot(app, "o10-memory", wait: 0.6)
        back(app)
        let note = any(app, "memory-note")
        XCTAssertTrue(wait { note.exists }, "it's on the card's page"); XCTAssertTrue(note.label.contains("Traded at the market"), note.label); shot(app, "o11-note", wait: 0.8)
    }

    func testAWeeklyBackup() {
        let app = launch()
        tab(app, "profile"); tap(app, "open-settings"); seek(app, app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Backup and restore'")).firstMatch).tap()
        let on = app.switches["weekly-backup"].firstMatch
        seek(app, on); on.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["weekly-folder"].waitForExistence(timeout: patience)); XCTAssertTrue(contains(app, "Last one:").waitForExistence(timeout: patience)); shot(app, "o12-weekly", wait: 0.6)
        // Closed without a folder, for which iOS also is a reason on a sideloaded app: the page says so.
        // Inside a folder Apple's picker has no button to close it, so it is pulled down.
        tap(app, "weekly-folder"); XCTAssertTrue(app.buttons["Open"].firstMatch.waitForExistence(timeout: patience), "the picker is there"); shot(app, "o13-folder", wait: 1)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.095)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        XCTAssertTrue(contains(app, "No folder came back").waitForExistence(timeout: patience)); shot(app, "o14-no-folder", wait: 0.6)
        on.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
    }
}
