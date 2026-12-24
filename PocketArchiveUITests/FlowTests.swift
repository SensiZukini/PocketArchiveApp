import XCTest

/// Whole tasks from beginning to end, on drawn cards: choosing artwork blind, designing two facing pages, printing them,
/// scanning into a binder, and finding everything again after the app was closed.
final class FlowTests: DemoCase {
    private let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]

    private func openBinder(_ app: XCUIApplication, _ name: String) {
        tab(app, "binders")
        let b = app.buttons.matching(NSPredicate(format: "identifier == 'open-binder' AND label CONTAINS %@", name)).firstMatch
        seek(app, b).tap()
        XCTAssertTrue(app.buttons["binder-menu"].waitForExistence(timeout: 10), "\(name) opens"); settle()
    }
    private func title(_ label: String) -> String { label.components(separatedBy: ", yours")[0].components(separatedBy: ", already")[0] }

    // MARK: Choosing blind

    func testBlindGallery() {
        let app = launch()
        seek(app, app.buttons["explore-blind"]).tap()
        let art = any(app, "blind-artwork")
        XCTAssertTrue(art.waitForExistence(timeout: 20), "an artwork comes up")
        var words = Set<String>()   // everything that could be read while choosing
        func at(_ n: Int) {
            XCTAssertTrue(wait { art.exists && (art.label == "Artwork \(n)" || art.label.hasPrefix("Artwork \(n),")) }, "artwork \(n) is up: \(art.exists ? art.label : "none")")
            settle(); words.insert(art.label); for t in app.staticTexts.allElementsBoundByIndex { words.insert(t.label) }
        }
        at(1); shot(app, "k01-first", wait: 1)
        app.buttons["blind-save"].tap(); at(2); shot(app, "k02-second")
        app.buttons["blind-skip"].tap(); at(3)
        app.buttons["blind-undo"].tap(); at(2)
        app.buttons["blind-save"].tap(); at(3)
        art.swipeLeft(); at(4)
        art.swipeRight(); at(5); shot(app, "k03-fifth")
        for n in 5...10 { app.buttons[n % 2 == 0 ? "blind-skip" : "blind-save"].tap(); if n < 10 { at(n + 1) } }
        XCTAssertTrue(contains(app, "You saved 6 of 10").waitForExistence(timeout: 8), "the round ends with what was saved")
        shot(app, "k04-round-over", wait: 1)
        app.buttons["secret-artwork"].firstMatch.tap(); shot(app, "k05-one-revealed", wait: 1.2)
        seek(app, app.buttons["reveal-all"]).tap(); shot(app, "k06-revealed", wait: 1.5)
        let names = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-'")).allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty }
        XCTAssertFalse(names.isEmpty, "the cards show")
        for n in names { XCTAssertFalse(words.contains { $0.contains(n) }, "\(n) was given away while choosing") }
        XCTAssertFalse(words.contains { $0.contains("$") || $0.contains("€") }, "no price while choosing")
        shot(app, "k07-revealed-end")
        seek(app, app.buttons["blind-all-picks"]).tap()
        XCTAssertTrue(app.navigationBars["Art picks"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["Saved (20)"].waitForExistence(timeout: 5), "14 from before and 6 new ones"); XCTAssertTrue(app.buttons["Skipped (5)"].exists)
        pages(app, "k08-picks", 1)
        app.swipeDown(velocity: 2500)
        press(app.buttons["Skipped (5)"]); shot(app, "k09-skipped", wait: 1)
        press(app.buttons["Saved (20)"]); settle()
        press(app.buttons["picks-menu"]); press(app.buttons["Make a list"])
        XCTAssertTrue(contains(app, "Created “Art picks” in Lists").waitForExistence(timeout: 5)); shot(app, "k10-list-made")
    }

    // MARK: Two facing pages

    func testNewSpread() {
        let app = launch()
        tab(app, "profile"); tap(app, "open-picks")
        press(app.buttons["picks-menu"]); press(app.buttons["Design a spread"])
        XCTAssertTrue(app.buttons["spread-start"].waitForExistence(timeout: 10)); shot(app, "l01-where", wait: 1)
        tap(app, "spread-start")
        let middle = any(app, "pocket-0-4")
        XCTAssertTrue(middle.waitForExistence(timeout: 10)); shot(app, "l02-empty", wait: 2)
        // By hand: a pocket, then a card for it.
        middle.tap(); shot(app, "l03-pocket", wait: 1)
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'spread-card-'")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        let name = title(card.label)
        card.tap(); XCTAssertTrue(wait { middle.label.contains(name) }, "\(name) is in the middle: \(middle.label)"); shot(app, "l04-placed")
        middle.tap(); tap(app, "Pin in place"); XCTAssertTrue(wait { middle.label.contains("pinned") }, middle.label); shot(app, "l05-pinned")
        tap(app, "Done with this pocket")
        // Suggestions work around it.
        tap(app, "Suggestions"); shot(app, "l06-suggestions", wait: 1)
        for (n, idea) in ["flow", "mirror"].enumerated() {
            tap(app, "idea-\(idea)")
            XCTAssertTrue(any(app, "spread-reasons").waitForExistence(timeout: 20), "\(idea) says why"); shot(app, "l0\(n + 7)-\(idea)", wait: 1)
            XCTAssertTrue(middle.label.contains(name) && middle.label.contains("pinned"), "the pinned card stays: \(middle.label)")
        }
        let before = any(app, "pocket-1-0").label
        tap(app, "idea-again"); settle(); shot(app, "l09-again", wait: 1)
        tap(app, "spread-undo"); XCTAssertTrue(wait { self.any(app, "pocket-1-0").label == before }, "undo brings the other arrangement back")
        // A closer look.
        tap(app, "Right page large"); shot(app, "l10-right-page", wait: 1); tap(app, "Both pages")
        tap(app, "spread-inspect"); XCTAssertTrue(app.buttons["inspect-close"].waitForExistence(timeout: 8)); shot(app, "l11-large", wait: 2)
        press(app.buttons["Today"]); shot(app, "l12-large-today", wait: 1); press(app.buttons["inspect-close"])
        // Other cards: the whole catalog by colour and scene.
        tap(app, "spread-source"); XCTAssertTrue(app.buttons["Cancel"].waitForExistence(timeout: 5)); shot(app, "l13-source", wait: 1)
        seek(app, app.buttons["color-blue"]).tap(); XCTAssertTrue(app.buttons["source-use"].waitForExistence(timeout: 5)); shot(app, "l14-source-colour", wait: 0.6)
        tap(app, "source-use"); shot(app, "l15-blue", wait: 2)
        tap(app, "spread-review"); XCTAssertTrue(app.buttons["spread-save"].waitForExistence(timeout: 5)); pages(app, "l16-review", 1)
        tap(app, "spread-save"); XCTAssertTrue(app.buttons["spread-open-binder"].waitForExistence(timeout: 8)); shot(app, "l17-saved", wait: 1)
        tap(app, "spread-open-binder"); XCTAssertTrue(app.buttons["binder-menu"].waitForExistence(timeout: 8)); shot(app, "l18-binder", wait: 1.5)
        XCTAssertTrue(contains(app, "of 18 collected").exists, "both pages are in the binder")
    }

    /// Pages that are already full: moved about, kept for later, taken up again, saved and taken back.
    func testSpreadOfABinder() {
        let app = launch()
        openBinder(app, "Charizard")
        tap(app, "Next page"); settle(); shot(app, "l20-binder-page", wait: 0.8)
        reach(app, app.buttons["compose-spread"]).tap()
        let a = any(app, "pocket-0-0"), b = any(app, "pocket-0-1")
        XCTAssertTrue(a.waitForExistence(timeout: 10)); XCTAssertTrue(wait { !a.label.contains("card,") }, a.label); shot(app, "l21-full-pages", wait: 1.5)
        func who(_ e: XCUIElement) -> String { e.label.components(separatedBy: ", ").dropFirst(3).joined(separator: ", ") }
        let first = who(a), second = who(b)
        XCTAssertFalse(app.buttons["spread-review"].isEnabled, "nothing to review yet")
        a.tap(); b.tap(); XCTAssertTrue(wait { who(a) == second && who(b) == first }, "the two change places: \(who(a)), \(who(b))")
        tap(app, "spread-review"); shot(app, "l22-what-changes", wait: 1); tap(app, "Go on designing"); settle()
        tap(app, "spread-close"); shot(app, "l23-close", wait: 0.8); tap(app, "Keep it for later"); settle()
        back(app); XCTAssertTrue(app.buttons["resume-spread"].waitForExistence(timeout: 8), "the binders page offers it"); shot(app, "l24-unfinished", wait: 0.6)
        tap(app, "resume-spread"); XCTAssertTrue(a.waitForExistence(timeout: 10)); XCTAssertTrue(wait { who(a) == second }, "it goes on where it was: \(who(a))")
        tap(app, "Suggestions"); tap(app, "spread-source")
        tap(app, "These pages, Rearrange the cards already on them"); shot(app, "l25-rearrange", wait: 1.5)
        tap(app, "idea-flow"); XCTAssertTrue(any(app, "spread-reasons").waitForExistence(timeout: 20)); shot(app, "l26-rearranged", wait: 1)
        tap(app, "spread-review"); tap(app, "spread-save"); XCTAssertTrue(app.buttons["spread-take-back"].waitForExistence(timeout: 8)); settle()
        reach(app, app.buttons["spread-take-back"]).tap(); XCTAssertTrue(contains(app, "Taken back").waitForExistence(timeout: 5)); shot(app, "l27-taken-back", wait: 0.6)
        tap(app, "spread-done"); settle()
        XCTAssertFalse(app.buttons["resume-spread"].exists, "nothing is unfinished any more")
        openBinder(app, "Charizard"); tap(app, "Next page"); settle(); reach(app, app.buttons["compose-spread"]).tap()
        XCTAssertTrue(a.waitForExistence(timeout: 10)); XCTAssertTrue(wait { who(a) == first && who(b) == second }, "the binder is as it was: \(who(a)), \(who(b))")
    }

    // MARK: Printing

    func testPrinting() {
        let app = launch()
        openBinder(app, "Pikachu wall")
        press(app.buttons["binder-menu"]); press(app.buttons["Print / PDF…"])
        XCTAssertTrue(app.buttons["create-pdf"].waitForExistence(timeout: 15)); shot(app, "m01-pages", wait: 2)
        XCTAssertTrue(app.buttons["fit-split"].exists, "four cards across don't fit, and the page says so"); tap(app, "fit-split"); shot(app, "m02-split", wait: 1.2)
        tap(app, "Paper"); shot(app, "m03-paper", wait: 1.2)
        seek(app, app.buttons["paper-tabloid"]).tap(); settle(); XCTAssertTrue(wait { !app.buttons["fit-split"].exists }, "on Tabloid everything stays whole"); shot(app, "m04-tabloid", wait: 1)
        tap(app, "paper-a4"); XCTAssertTrue(app.buttons["fit-overview"].waitForExistence(timeout: 5)); shot(app, "m05-a4", wait: 1)
        tap(app, "Look"); shot(app, "m06-look", wait: 1.2)
        seek(app, app.buttons["style-textOnly"]).tap(); shot(app, "m07-text-only", wait: 1.2)
        app.buttons["print-sheet"].firstMatch.tap(); shot(app, "m08-close-up", wait: 2); app.buttons["Close"].firstMatch.tap(); settle()
        tap(app, "create-pdf"); XCTAssertTrue(app.buttons["open-pdf"].waitForExistence(timeout: 60), "the PDF is written"); shot(app, "m09-ready")
        tap(app, "open-pdf"); shot(app, "m10-pdf", wait: 3)

        let second = launch()
        openBinder(second, "Charizard")
        press(second.buttons["binder-menu"]); press(second.buttons["Print / PDF…"])
        XCTAssertTrue(second.buttons["create-pdf"].waitForExistence(timeout: 15)); XCTAssertFalse(second.buttons["fit-split"].exists, "three across fit"); shot(second, "m11-three-by-three", wait: 1.5)
        second.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Missing '")).firstMatch.tap(); shot(second, "m12-missing", wait: 1.5)
        let pack = second.switches["print-packed"].firstMatch
        if pack.waitForExistence(timeout: 3) { reach(second, pack); pack.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap(); shot(second, "m13-packed", wait: 1.5) }
        tap(second, "Look"); seek(second, second.buttons["style-checklist"]).tap(); shot(second, "m14-checklist", wait: 1.5)
    }

    // MARK: Scanning into a binder

    func testScanIntoABinder() {
        let app = launch(["-demoScan"])
        openCollection(app)
        let total = contains(app, "cards in your collection")
        XCTAssertTrue(total.waitForExistence(timeout: 8)); let owned = total.label
        openBinder(app, "Base Set holos")
        reach(app, app.buttons["binder-scan"]).tap()
        let into = app.buttons["scan-destination"]
        XCTAssertTrue(into.waitForExistence(timeout: 15)); XCTAssertTrue(into.label.contains("Base Set holos"), into.label); shot(app, "n01-into", wait: 1)
        XCTAssertTrue(any(app, "scan-latest").waitForExistence(timeout: 30)); shot(app, "n02-first", wait: 0.8)
        let review = app.buttons["scan-review"], enough = NSPredicate(format: "label MATCHES 'Review ([6-9]|[1-9][0-9]+) cards.*'")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: enough, object: review)], timeout: 60), .completed, review.label); shot(app, "n03-page", wait: 1)
        review.tap(); XCTAssertTrue(app.buttons["scan-place"].waitForExistence(timeout: 10)); pages(app, "n04-review", 2)
        for _ in 0..<3 { app.swipeDown(velocity: 2500) }
        // Another pocket for one of them.
        let pocket = app.buttons["scan-pocket"].firstMatch
        seek(app, pocket).tap(); XCTAssertTrue(app.navigationBars["Base Set holos"].waitForExistence(timeout: 8)); shot(app, "n05-which-pocket", wait: 1.2)
        tap(app, "Close"); settle()
        let record = app.switches["scan-record"].firstMatch
        if record.exists { XCTAssertEqual(record.value as? String, "0", "the collection is left alone unless asked") }
        func place() {
            tap(app, "scan-place")
            let anyway = app.buttons["Place all anyway"]
            if anyway.waitForExistence(timeout: 3) { shot(app, "n06-still-unsure"); anyway.tap() }
            XCTAssertTrue(any(app, "scan-placed").waitForExistence(timeout: 8)); XCTAssertTrue(any(app, "scan-placed").label.contains("Your collection hasn't changed"), any(app, "scan-placed").label)
        }
        place(); shot(app, "n07-placed", wait: 1)
        seek(app, app.buttons["scan-undo"]).tap(); XCTAssertTrue(app.buttons["scan-place"].waitForExistence(timeout: 8), "undo brings the scans back"); settle()
        place(); seek(app, app.buttons["scan-open-binder"]).tap()
        XCTAssertTrue(app.buttons["binder-menu"].waitForExistence(timeout: 10)); shot(app, "n08-binder", wait: 1.2)
        openCollection(app); XCTAssertTrue(total.waitForExistence(timeout: 8)); XCTAssertEqual(total.label, owned, "placing cards isn't owning them")
    }

    /// From the scanner itself: a binder for what comes, and the scans of each place kept apart.
    func testScannerDestination() {
        let app = launch(["-demoScan"])
        tap(app, "scan-cards")
        XCTAssertTrue(any(app, "scan-latest").waitForExistence(timeout: 30))
        tap(app, "scan-destination"); XCTAssertTrue(app.buttons["scan-new-binder"].waitForExistence(timeout: 8) || app.navigationBars["Where scans go"].exists); shot(app, "n20-destination", wait: 1)
        app.buttons.matching(NSPredicate(format: "identifier == 'scan-into' AND label CONTAINS '151 illustration rares'")).firstMatch.tap()
        let take = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Yes, put them into'")).firstMatch
        XCTAssertTrue(take.waitForExistence(timeout: 5), "what is scanned already can come along"); shot(app, "n21-take-along"); take.tap(); settle()
        shot(app, "n22-binder-chosen", wait: 0.8)
        tap(app, "scan-destination-done"); XCTAssertTrue(wait { app.buttons["scan-destination"].label.contains("151 illustration rares") }); shot(app, "n23-scanning-on", wait: 0.8)
    }

    // MARK: Finding artwork

    func testArtworkExplorer() {
        let app = launch()
        seek(app, app.buttons["explore-artwork"]).tap()
        XCTAssertTrue(app.navigationBars["By scene"].waitForExistence(timeout: 8)); pages(app, "o01-scenes", 1)
        for _ in 0..<2 { app.swipeDown(velocity: 2500) }
        seek(app, app.buttons["tag-night"]).tap()
        let count = any(app, "gallery-count")
        XCTAssertTrue(wait(12) { count.exists && count.label.contains("artwork") }); pages(app, "o02-night", 1)
        for _ in 0..<2 { app.swipeDown(velocity: 2500) }
        press(app.buttons["gallery-filter"]); shot(app, "o03-filter", wait: 0.8)
        press(app.buttons["Colour"]); shot(app, "o04-filter-colour", wait: 0.8)
        let all = count.label
        press(app.buttons["Purple"]); XCTAssertTrue(wait { count.label != all }, "two conditions leave fewer: \(count.label)"); shot(app, "o05-night-purple", wait: 1)
        press(app.buttons["gallery-menu"]); shot(app, "o06-gallery-menu", wait: 0.8); press(app.buttons["Whole cards"]); shot(app, "o07-whole-cards", wait: 1.5)
        back(app)
        press(app.buttons["Colours"].firstMatch); shot(app, "o08-colours", wait: 1.5)
        tap(app, "color-pink"); shot(app, "o09-pink", wait: 1.5); tap(app, "color-sky"); shot(app, "o10-pink-sky", wait: 1.5)
        press(app.buttons["gallery-menu"]); press(app.buttons["Artwork only"]); shot(app, "o11-artwork-only", wait: 1)
    }

    // MARK: One card

    func testCardPage() {
        var app = launch(["-openCard", "english/scarlet-violet-151/199"])
        XCTAssertTrue(app.buttons["open-viewer"].waitForExistence(timeout: 20)); pages(app, "p01-value", 2)
        for (n, part) in ["Artwork", "Card text", "Details"].enumerated() {
            let t = app.buttons[part].firstMatch
            guard t.waitForExistence(timeout: 5) else { XCTFail("no tab \(part)"); continue }
            t.tap(); pages(app, "p0\(n + 2)-\(part.lowercased().replacingOccurrences(of: " ", with: "-"))", n == 0 ? 2 : 1)
        }
        app = launch(["-openCard", "english/base-set/4"])
        XCTAssertTrue(app.buttons["open-viewer"].waitForExistence(timeout: 20))
        let versions = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'version-'"))
        XCTAssertGreaterThan(versions.count, 1); versions.element(boundBy: 1).tap(); pages(app, "p10-another-version", 1)
        app.swipeDown(velocity: 2500)
        press(app.buttons["wishlist-menu"]); shot(app, "p11-wishlist-menu", wait: 0.8)
    }

    // MARK: After the app was closed

    /// Killed without a warning: every choice, the unfinished spread and the binder are there again.
    func testEverythingIsThereAgain() {
        var app = launch(["-keepData", "-resetData"])
        seek(app, app.buttons["explore-blind"]).tap()
        let art = any(app, "blind-artwork")
        XCTAssertTrue(art.waitForExistence(timeout: 20))
        for (n, choice) in ["blind-save", "blind-save", "blind-skip"].enumerated() { app.buttons[choice].tap(); XCTAssertTrue(wait { art.label.hasPrefix("Artwork \(n + 2)") }, art.label); settle() }
        openBinder(app, "Charizard"); tap(app, "Next page"); settle(); reach(app, app.buttons["compose-spread"]).tap()
        let a = any(app, "pocket-0-0"), b = any(app, "pocket-0-1")
        XCTAssertTrue(a.waitForExistence(timeout: 10)); settle(); a.tap(); b.tap(); settle()
        let moved = a.label
        app.terminate()

        app = launch(["-keepData"])
        tab(app, "profile"); tap(app, "open-picks")
        XCTAssertTrue(app.buttons["Saved (16)"].waitForExistence(timeout: 8), "14 from before and the 2 new ones"); XCTAssertTrue(app.buttons["Skipped (2)"].exists); shot(app, "r01-picks-again", wait: 1)
        tab(app, "binders"); XCTAssertTrue(app.buttons["resume-spread"].waitForExistence(timeout: 8), "the spread is still there"); shot(app, "r02-unfinished", wait: 0.8)
        tap(app, "resume-spread"); XCTAssertTrue(a.waitForExistence(timeout: 10)); XCTAssertTrue(wait { a.label == moved }, "with its last change: \(a.label), not \(moved)")
    }

    // MARK: Dark, and very large text

    func testDark() { look("q1", ["-appearance", "dark"]) }
    func testLargeText() { look("q2", large) }
    private func look(_ n: String, _ args: [String]) {
        for (i, route) in ["blind", "picks", "page:artwork", "page:palette", "gallery:night", "page:eras"].enumerated() {
            let app = launch(args + ["-openRoute", route]); shot(app, "\(n)\(i)-\(route.replacingOccurrences(of: ":", with: "-"))", wait: 2.5)
        }
        let app = launch(args)
        tab(app, "binders"); shot(app, "\(n)6-binders", wait: 1)
        openBinder(app, "Charizard"); tap(app, "Next page"); settle(); reach(app, app.buttons["compose-spread"]).tap()
        XCTAssertTrue(any(app, "pocket-0-0").waitForExistence(timeout: 10)); shot(app, "\(n)7-composer", wait: 2)
        tap(app, "Suggestions"); shot(app, "\(n)8-suggestions", wait: 1); tap(app, "spread-close"); settle()
        press(app.buttons["binder-menu"]); press(app.buttons["Print / PDF…"]); shot(app, "\(n)9-print", wait: 2.5)
    }
}
