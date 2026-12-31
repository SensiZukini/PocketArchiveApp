import XCTest

/// Whole tasks with binders from beginning to end, on drawn cards: designing two facing pages, printing them, scanning into a binder.
final class BinderFlowTests: DemoCase {
    private func title(_ label: String) -> String { label.components(separatedBy: ", yours")[0].components(separatedBy: ", already")[0] }

    // MARK: Two facing pages

    func testNewSpread() {
        let app = launch()
        tab(app, "profile"); tap(app, "open-picks")
        press(app.buttons["picks-menu"]); press(app.buttons["Design a spread"])
        XCTAssertTrue(app.buttons["spread-start"].waitForExistence(timeout: patience)); shot(app, "l01-where", wait: 1)
        tap(app, "spread-start")
        let middle = any(app, "pocket-0-4")
        XCTAssertTrue(middle.waitForExistence(timeout: patience)); shot(app, "l02-empty", wait: 2)
        // By hand: a pocket, then a card for it.
        middle.tap(); shot(app, "l03-pocket", wait: 1)
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'spread-card-'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: patience))
        let name = title(card.label)
        card.tap(); XCTAssertTrue(wait { middle.label.contains(name) }, "\(name) is in the middle: \(middle.label)"); shot(app, "l04-placed", wait: 1)
        middle.tap(); press(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Look at '")).firstMatch); shot(app, "l04b-look", wait: 1); tap(app, "Done"); settle()
        tap(app, "Pin in place"); XCTAssertTrue(wait { middle.label.contains("pinned") }, middle.label); shot(app, "l05-pinned")
        tap(app, "Done with this pocket")
        // Suggestions work around it.
        tap(app, "Suggestions"); shot(app, "l06-suggestions", wait: 1)
        for (n, idea) in ["flow", "mirror"].enumerated() {
            tap(app, "idea-\(idea)")
            XCTAssertTrue(any(app, "spread-reasons").waitForExistence(timeout: patience), "\(idea) says why"); shot(app, "l0\(n + 7)-\(idea)", wait: 1)
            XCTAssertTrue(middle.label.contains(name) && middle.label.contains("pinned"), "the pinned card stays: \(middle.label)")
        }
        let before = any(app, "pocket-1-0").label
        tap(app, "idea-again"); settle(); shot(app, "l09-again", wait: 1)
        tap(app, "spread-undo"); XCTAssertTrue(wait { self.any(app, "pocket-1-0").label == before }, "undo brings the other arrangement back")
        // A closer look.
        tap(app, "Right page large"); shot(app, "l10-right-page", wait: 1); tap(app, "Both pages")
        tap(app, "spread-inspect"); XCTAssertTrue(app.buttons["inspect-close"].waitForExistence(timeout: patience)); shot(app, "l11-large", wait: 2)
        press(app.buttons["Today"]); shot(app, "l12-large-today", wait: 1); press(app.buttons["inspect-close"])
        // Other cards: the whole catalog by color and scene.
        tap(app, "spread-source"); XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: patience)); shot(app, "l13-source", wait: 1)
        seek(app, app.buttons["color-blue"]).tap(); XCTAssertTrue(app.buttons["source-use"].waitForExistence(timeout: patience)); shot(app, "l14-source-color", wait: 0.6)
        tap(app, "source-use"); shot(app, "l15-blue", wait: 2)
        tap(app, "spread-review"); XCTAssertTrue(app.buttons["spread-save"].waitForExistence(timeout: patience)); pages(app, "l16-review", 1)
        tap(app, "spread-save"); XCTAssertTrue(app.buttons["spread-open-binder"].waitForExistence(timeout: patience)); shot(app, "l17-saved", wait: 1)
        tap(app, "spread-open-binder"); XCTAssertTrue(app.buttons["binder-menu"].waitForExistence(timeout: patience)); shot(app, "l18-binder", wait: 1.5)
        XCTAssertTrue(contains(app, "of 12 collected").exists, "all twelve picks are in the binder"); XCTAssertTrue(contains(app, "Page 2 of 3").exists, "it opens on the pages just designed")
    }

    /// Pages that are already full: moved about, kept for later, taken up again, saved and taken back.
    func testSpreadOfABinder() {
        let app = launch()
        openBinder(app, "Charizard")
        tap(app, "Next page"); settle(); shot(app, "l20-binder-page", wait: 0.8)
        XCTAssertLessThan(app.buttons["compose-spread"].frame.maxY, app.buttons["tab-explore"].frame.minY, "what can be done with a page isn't covered by the bottom bar")
        reach(app, app.buttons["compose-spread"]).tap()
        let a = any(app, "pocket-0-0"), b = any(app, "pocket-0-1")
        XCTAssertTrue(a.waitForExistence(timeout: patience)); XCTAssertTrue(wait { !a.label.contains("card,") }, a.label); shot(app, "l21-full-pages", wait: 1.5)
        func who(_ e: XCUIElement) -> String { e.label.components(separatedBy: ", ").dropFirst(3).joined(separator: ", ") }
        let first = who(a), second = who(b)
        XCTAssertFalse(app.buttons["spread-review"].isEnabled, "nothing to review yet")
        // With every pocket taken and none chosen, a card from the search has nowhere to go, and that is said. With one chosen it goes there.
        func find() {
            tap(app, "Find a card")
            let field = app.textFields["Name, set or number"]
            XCTAssertTrue(field.waitForExistence(timeout: patience)); startTyping(app, in: field); dismissKeyboardTip(app); field.typeText("eevee\n")
            settle(); tap(app, "pick-english/legendary-treasures/rc14")
        }
        find(); XCTAssertTrue(app.alerts["Every pocket is taken"].waitForExistence(timeout: patience)); app.alerts.buttons["OK"].tap(); settle()
        XCTAssertTrue(who(a) == first && who(b) == second, "nothing was replaced")
        a.tap(); find(); XCTAssertTrue(wait { a.label.contains("Eevee") }, "the found card is in the chosen pocket: \(a.label)"); shot(app, "l21b-found", wait: 0.6)
        tap(app, "Done with this pocket"); tap(app, "spread-undo"); XCTAssertTrue(wait { who(a) == first }, "and out of it again: \(who(a))")
        a.tap(); b.tap(); XCTAssertTrue(wait { who(a) == second && who(b) == first }, "the two change places: \(who(a)), \(who(b))")
        tap(app, "spread-review"); shot(app, "l22-what-changes", wait: 1); tap(app, "Back"); settle()
        tap(app, "spread-close"); shot(app, "l23-close", wait: 0.8); tap(app, "Keep it for later"); settle()
        back(app); XCTAssertTrue(app.buttons["resume-spread"].waitForExistence(timeout: patience), "the binders page offers it"); seek(app, app.buttons["resume-spread"], down: false); shot(app, "l24-unfinished", wait: 0.8)
        tap(app, "resume-spread"); XCTAssertTrue(a.waitForExistence(timeout: patience)); XCTAssertTrue(wait { who(a) == second }, "it goes on where it was: \(who(a))")
        tap(app, "Suggestions"); tap(app, "spread-source")
        tap(app, "These pages, Rearrange the cards already on them"); shot(app, "l25-rearrange", wait: 1.5)
        tap(app, "idea-flow"); XCTAssertTrue(any(app, "spread-reasons").waitForExistence(timeout: patience)); shot(app, "l26-rearranged", wait: 1)
        let arranged = who(a)
        let wish = app.switches["spread-wish"].firstMatch
        tap(app, "spread-review"); XCTAssertTrue(wish.waitForExistence(timeout: patience)); settle(); wish.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
        XCTAssertTrue(wait { wish.value as? String == "1" }, "what is still to find goes on the wishlist too")
        tap(app, "spread-save"); XCTAssertTrue(app.buttons["spread-take-back"].waitForExistence(timeout: patience)); settle()
        reach(app, app.buttons["spread-take-back"]).tap(); XCTAssertTrue(contains(app, "Taken back").waitForExistence(timeout: patience)); shot(app, "l27-taken-back", wait: 0.6)
        XCTAssertTrue(contains(app, "and your wishlist are as they were before").exists)
        tap(app, "spread-again"); XCTAssertTrue(a.waitForExistence(timeout: patience)); XCTAssertTrue(wait { who(a) == arranged }, "the design isn't lost: \(who(a)), not \(arranged)")
        tap(app, "spread-review"); XCTAssertTrue(wish.waitForExistence(timeout: patience), "the cards aren't on the wishlist any more, so they are offered again"); settle(); tap(app, "Back"); settle()
        tap(app, "spread-close"); tap(app, "Keep it for later"); XCTAssertTrue(app.buttons["resume-spread"].waitForExistence(timeout: patience), "it is unfinished again")
        tap(app, "Options for this spread"); tap(app, "Discard…"); tap(app, "Discard"); XCTAssertTrue(wait { !app.buttons["resume-spread"].exists }, "nothing is unfinished any more")
        openBinder(app, "Charizard"); tap(app, "Next page"); settle(); reach(app, app.buttons["compose-spread"]).tap()
        XCTAssertTrue(a.waitForExistence(timeout: patience)); XCTAssertTrue(wait { who(a) == first && who(b) == second }, "the binder is as it was: \(who(a)), \(who(b))")
    }

    // MARK: One card, and the tray

    func testACardIntoABinder() {
        let app = launch(["-openCard", "english/base-set/4"])
        tap(app, "Add to binder"); XCTAssertTrue(app.navigationBars["Add to binder"].waitForExistence(timeout: patience)); shot(app, "j01-which-binder", wait: 1)
        func binder(_ name: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "identifier == 'add-to-binder' AND label CONTAINS %@", name)).firstMatch }
        let into = binder("Eevee and friends")
        XCTAssertTrue(seek(app, binder("Charizard")).label.contains("Has it already"), binder("Charizard").label)
        seek(app, into).tap(); XCTAssertTrue(app.buttons["binder-added"].waitForExistence(timeout: patience)); shot(app, "j02-it-is-in", wait: 1)
        tap(app, "binder-added-undo"); XCTAssertTrue(into.waitForExistence(timeout: patience)); XCTAssertFalse(into.label.contains("Has it already"), "taken back: \(into.label)")
        seek(app, into).tap(); tap(app, "binder-added-open")
        XCTAssertTrue(app.buttons["binder-menu"].waitForExistence(timeout: patience)); XCTAssertTrue(app.navigationBars["Eevee and friends"].exists, "it opens where the card went"); shot(app, "j03-binder", wait: 1.2)
        // Its page goes and the cards on it lie in the tray. From there they go back into pockets, or out of the binder.
        let menu = app.buttons["tray-menu"]
        press(app.buttons["binder-menu"]); press(app.buttons["Page"]); press(app.buttons["Delete page (cards go to tray)"])
        reach(app, menu); shot(app, "j04-tray", wait: 0.8); let lying = contains(app, "Tray (").label
        press(menu); press(app.buttons["Take them out of the binder"]); XCTAssertTrue(wait { !menu.exists }, "the tray is empty")
        for _ in 0..<3 { app.swipeDown(velocity: 2500) }
        settle(); app.buttons["Undo"].firstMatch.tap(); reach(app, menu); XCTAssertEqual(contains(app, "Tray (").label, lying, "undone")
        press(menu); press(app.buttons["Put them into free pockets"]); XCTAssertTrue(wait { !menu.exists }, "they are on pages again")
        // The rule it follows is a step like any other.
        for _ in 0..<3 { app.swipeDown(velocity: 2500) }
        settle(); press(app.buttons["binder-menu"]); press(app.buttons["Change mode…"]); tap(app, "Card I pick"); shot(app, "j05-mode", wait: 0.8); tap(app, "Apply"); settle()
        XCTAssertTrue(wait { contains(app, "Arranged by you").exists }, "the binder follows another rule now")
        for _ in 0..<3 { app.swipeDown(velocity: 2500) }
        settle(); app.buttons["Undo"].firstMatch.tap(); XCTAssertTrue(wait { contains(app, "One pocket per printing").exists }, "the rule is back too")
    }

    // MARK: Printing

    func testPrinting() {
        let app = launch()
        openBinder(app, "Pikachu wall")
        press(app.buttons["binder-menu"]); press(app.buttons["Print / PDF…"])
        XCTAssertTrue(app.buttons["create-pdf"].waitForExistence(timeout: patience)); shot(app, "m01-pages", wait: 2)
        XCTAssertTrue(app.buttons["fit-split"].exists, "four cards across don't fit, and the page says so"); tap(app, "fit-split"); shot(app, "m02-split", wait: 1.2)
        tap(app, "Paper"); XCTAssertTrue(app.buttons["fit-line"].waitForExistence(timeout: patience), "still said where the paper is chosen"); shot(app, "m03-paper", wait: 1.2)
        reach(app, app.buttons["paper-tabloid"]).tap(); XCTAssertTrue(wait { !app.buttons["fit-line"].exists }, "on Tabloid everything stays whole"); shot(app, "m04-tabloid", wait: 1)
        tap(app, "paper-a4"); XCTAssertTrue(app.buttons["fit-line"].waitForExistence(timeout: patience)); tap(app, "fit-line")
        XCTAssertTrue(app.buttons["fit-split"].waitForExistence(timeout: patience), "the ways to print it are one tap away"); shot(app, "m05-a4", wait: 1)
        tap(app, "Look"); XCTAssertTrue(app.buttons["style-inserts"].waitForExistence(timeout: patience)); XCTAssertTrue(app.buttons["style-inserts"].isSelected); shot(app, "m06-look", wait: 1.2)
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'style-'")).count, 2, "words only: inserts or a checklist")
        app.buttons.matching(NSPredicate(format: "identifier == 'print-sheet' AND label CONTAINS 'actual size'")).firstMatch.tap(); shot(app, "m08-close-up", wait: 2); app.buttons["Close"].firstMatch.tap(); settle()
        tap(app, "create-pdf"); XCTAssertTrue(app.buttons["open-pdf"].waitForExistence(timeout: 60), "the PDF is written"); shot(app, "m09-ready")
        tap(app, "open-pdf"); XCTAssertTrue(wait(40) { drawn(app) }, "the PDF shows its pages"); shot(app, "m10-pdf", wait: 1)

        let second = launch()
        openBinder(second, "Base Set holos")
        press(second.buttons["binder-menu"]); press(second.buttons["Print / PDF…"])
        XCTAssertTrue(second.buttons["create-pdf"].waitForExistence(timeout: patience)); XCTAssertFalse(second.buttons["fit-split"].exists, "three across fit"); shot(second, "m11-three-by-three", wait: 1.5)
        second.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Missing '")).firstMatch.tap(); shot(second, "m12-missing", wait: 1.5)
        let pack = second.switches["print-packed"].firstMatch
        XCTAssertTrue(pack.waitForExistence(timeout: patience), "the three missing cards of two pages fit on one sheet")
        // Only what lies below the sheets scrolls.
        second.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76)).press(forDuration: 0.05, thenDragTo: second.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))); settle()
        pack.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap(); XCTAssertTrue(wait { pack.value as? String == "1" }, "packed together"); shot(second, "m13-packed", wait: 1.5)
        tap(second, "Look"); seek(second, second.buttons["style-checklist"]).tap(); shot(second, "m14-checklist", wait: 1.5)
    }

    // MARK: Scanning into a binder

    func testScanIntoABinder() {
        let app = launch(["-demoScan"])
        openCollection(app)
        let total = contains(app, "cards in your collection")
        XCTAssertTrue(total.waitForExistence(timeout: patience)); let owned = total.label
        openBinder(app, "Base Set holos")
        reach(app, app.buttons["binder-scan"]).tap()
        let into = app.buttons["scan-destination"]
        XCTAssertTrue(into.waitForExistence(timeout: patience)); XCTAssertTrue(into.label.contains("Base Set holos"), into.label); shot(app, "n01-into", wait: 1)
        XCTAssertTrue(any(app, "scan-latest").waitForExistence(timeout: patience)); shot(app, "n02-first", wait: 0.8)
        let review = app.buttons["scan-review"], enough = NSPredicate(format: "label MATCHES 'Review ([6-9]|[1-9][0-9]+) cards.*'")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: enough, object: review)], timeout: 60), .completed, review.label); shot(app, "n03-page", wait: 1)
        review.tap(); XCTAssertTrue(app.buttons["scan-place"].waitForExistence(timeout: patience)); pages(app, "n04-review", 2)
        for _ in 0..<3 { app.swipeDown(velocity: 2500) }
        // Another pocket for one of them.
        let pocket = app.buttons["scan-pocket"].firstMatch
        seek(app, pocket).tap(); XCTAssertTrue(app.navigationBars["Base Set holos"].waitForExistence(timeout: patience)); shot(app, "n05-which-pocket", wait: 1.2)
        tap(app, "Close"); settle()
        let record = app.switches["scan-record"].firstMatch
        if record.exists { XCTAssertEqual(record.value as? String, "0", "the collection is left alone unless asked") }
        func place() {
            tap(app, "scan-place")
            let anyway = app.buttons["Place all anyway"]
            if anyway.waitForExistence(timeout: 3) { shot(app, "n06-still-unsure"); anyway.tap() }
            XCTAssertTrue(any(app, "scan-placed").waitForExistence(timeout: patience)); XCTAssertTrue(any(app, "scan-placed").label.contains("Your collection hasn't changed"), any(app, "scan-placed").label)
        }
        place(); shot(app, "n07-placed", wait: 2.5)
        seek(app, app.buttons["scan-undo"]).tap(); XCTAssertTrue(app.buttons["scan-place"].waitForExistence(timeout: patience), "undo brings the scans back"); settle()
        place(); seek(app, app.buttons["scan-open-binder"]).tap()
        XCTAssertTrue(app.buttons["binder-menu"].waitForExistence(timeout: patience)); shot(app, "n08-binder", wait: 1.2)
        openCollection(app); XCTAssertTrue(total.waitForExistence(timeout: patience)); XCTAssertEqual(total.label, owned, "placing cards isn't owning them")
    }

    /// Whether there is anything but paper in the middle of the screen.
    private func drawn(_ app: XCUIApplication) -> Bool {
        guard let whole = app.screenshot().image.cgImage, let middle = whole.cropping(to: CGRect(x: whole.width / 5, y: whole.height / 4, width: whole.width * 3 / 5, height: whole.height / 2)) else { return false }
        var dots = [UInt8](repeating: 0, count: 40 * 40)
        dots.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 40, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)?
                .draw(middle, in: CGRect(x: 0, y: 0, width: 40, height: 40))
        }
        return Int(dots.max() ?? 0) - Int(dots.min() ?? 0) > 40
    }

    /// From the scanner itself: a binder for what comes, and the scans of each place kept apart.
    func testScannerDestination() {
        let app = launch(["-demoScan"])
        tap(app, "scan-cards")
        XCTAssertTrue(any(app, "scan-latest").waitForExistence(timeout: patience))
        tap(app, "scan-destination"); XCTAssertTrue(app.buttons["scan-new-binder"].waitForExistence(timeout: patience) || app.navigationBars["Where scans go"].exists); shot(app, "n20-destination", wait: 1)
        app.buttons.matching(NSPredicate(format: "identifier == 'scan-into' AND label CONTAINS '151 illustration rares'")).firstMatch.tap()
        let take = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Yes, put '")).firstMatch
        XCTAssertTrue(take.waitForExistence(timeout: patience), "what is scanned already can come along"); shot(app, "n21-take-along"); take.tap(); settle()
        XCTAssertTrue(app.buttons["scan-first-page"].waitForExistence(timeout: patience), "how the chosen binder is filled opens under it"); shot(app, "n22-binder-chosen", wait: 1.5)
        tap(app, "scan-destination-done"); XCTAssertTrue(wait { app.buttons["scan-destination"].label.contains("151 illustration rares") }); shot(app, "n23-scanning-on", wait: 0.8)
        // A binder made on the spot. The cards scanned so far may stay with the other one.
        tap(app, "scan-destination"); tap(app, "scan-new-binder"); tap(app, "create-binder")
        let stay = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'No, '")).firstMatch
        XCTAssertTrue(stay.waitForExistence(timeout: patience), "it asks about them again"); stay.tap(); settle()
        tap(app, "scan-destination-done"); XCTAssertTrue(wait { app.buttons["scan-destination"].label.contains("My binder") }, app.buttons["scan-destination"].label)
    }
}
