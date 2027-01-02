import XCTest

/// Whole tasks with artwork from beginning to end, on drawn cards: choosing it blind, browsing by scene and color, reading one card,
/// and finding everything again after the app was closed. Then the same pages dark and with very large text.
final class ArtworkFlowTests: DemoCase {
    private let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]

    // MARK: Choosing blind

    func testBlindGallery() {
        let app = launch(["-patient"])
        seek(app, app.buttons["explore-blind"]).tap()
        let art = any(app, "blind-artwork")
        XCTAssertTrue(art.waitForExistence(timeout: patience), "an artwork comes up")
        var words = Set<String>()   // everything that could be read while choosing
        func at(_ n: Int) {
            XCTAssertTrue(wait { art.exists && (art.label == "Artwork \(n)" || art.label.hasPrefix("Artwork \(n),")) }, "artwork \(n) is up: \(art.exists ? art.label : "none")")
            settle(); words.insert(art.label); for t in app.staticTexts.allElementsBoundByIndex { words.insert(t.label) }
        }
        at(1); shot(app, "k01-first", wait: 1)
        XCTAssertTrue(any(app, "blind-source").label.contains(" · "), "its set and number stand under it: \(any(app, "blind-source").label)")
        app.buttons["blind-save"].tap(); at(2); shot(app, "k02-second")
        app.buttons["blind-skip"].tap(); at(3)
        app.buttons["blind-undo"].tap(); at(2)
        app.buttons["blind-save"].tap(); at(3)
        tap(app, "open-picks"); XCTAssertTrue(app.navigationBars["Art picks"].waitForExistence(timeout: patience)); back(app); at(3)
        XCTAssertTrue(app.buttons["blind-undo"].isEnabled, "it is still the same round")
        art.swipeLeft(); at(4)
        art.swipeRight(); at(5); shot(app, "k03-fifth")
        for n in 5...10 { app.buttons[n % 2 == 0 ? "blind-skip" : "blind-save"].tap(); if n < 10 { at(n + 1) } }
        XCTAssertTrue(contains(app, "You saved 6 of 10").waitForExistence(timeout: patience), "the round ends with what was saved")
        shot(app, "k04-round-over", wait: 1)
        app.buttons["secret-artwork"].firstMatch.tap(); shot(app, "k05-one-revealed", wait: 1.2)
        seek(app, app.buttons["reveal-all"]).tap(); shot(app, "k06-revealed", wait: 1.5)
        let names = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-'")).allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty }
        XCTAssertFalse(names.isEmpty, "the cards show")
        for n in names { XCTAssertFalse(words.contains { $0.contains(n) }, "\(n) was given away while choosing") }
        XCTAssertFalse(words.contains { $0.contains("$") || $0.contains("€") }, "no price while choosing")
        shot(app, "k07-revealed-end")
        let one = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-'")).allElementsBoundByIndex.first { $0.isHittable }
        guard let one else { return XCTFail("no revealed card on the screen") }
        let id = one.identifier
        one.tap(); XCTAssertTrue(app.buttons["open-viewer"].waitForExistence(timeout: patience)); back(app)
        XCTAssertTrue(wait { app.buttons[id].firstMatch.isHittable }, "back from the card, the same round is still there"); XCTAssertTrue(contains(app, "You saved 6 of 10").exists)
        seek(app, app.buttons["blind-all-picks"]).tap()
        XCTAssertTrue(app.navigationBars["Art picks"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.buttons["Saved (20)"].waitForExistence(timeout: patience), "14 from before and 6 new ones"); XCTAssertTrue(app.buttons["Skipped (5)"].exists)
        pages(app, "k08-picks", 1)
        app.swipeDown(velocity: 2500)
        press(app.buttons["Skipped (5)"]); shot(app, "k09-skipped", wait: 1)
        press(app.buttons["Saved (20)"]); settle()
        press(app.buttons["picks-menu"]); press(app.buttons["Make a list"])
        XCTAssertTrue(app.buttons["open-made-list"].waitForExistence(timeout: patience)); shot(app, "k10-list-made")
        app.buttons["open-made-list"].tap()
        XCTAssertTrue(app.buttons["list-menu"].waitForExistence(timeout: patience), "straight to the new list"); shot(app, "k11-the-list", wait: 1)
    }

    // MARK: Finding artwork

    func testArtworkExplorer() {
        let app = launch()
        seek(app, app.buttons["explore-artwork"]).tap()
        XCTAssertTrue(app.navigationBars["By scene"].waitForExistence(timeout: patience)); pages(app, "o01-scenes", 1)
        for _ in 0..<2 { app.swipeDown(velocity: 2500) }
        seek(app, app.buttons["tag-night"]).tap()
        let count = any(app, "gallery-count")
        XCTAssertTrue(wait(patience) { count.exists && count.label.contains("artwork") }); pages(app, "o02-night", 1)
        for _ in 0..<2 { app.swipeDown(velocity: 2500) }
        press(app.buttons["gallery-filter"]); shot(app, "o03-filter", wait: 0.8)
        press(app.buttons["Color"]); shot(app, "o04-filter-color", wait: 0.8)
        let all = count.label
        press(app.buttons["Purple"]); XCTAssertTrue(wait { count.label != all }, "two conditions leave fewer: \(count.label)"); shot(app, "o05-night-purple", wait: 1)
        press(app.buttons["gallery-menu"]); shot(app, "o06-gallery-menu", wait: 0.8); press(app.buttons["Whole cards"]); shot(app, "o07-whole-cards", wait: 1.5)
        back(app)
        press(app.buttons["Colors"].firstMatch); shot(app, "o08-colors", wait: 1.5)
        tap(app, "color-pink"); shot(app, "o09-pink", wait: 1.5)
        let pink = count.label
        tap(app, "color-combine"); tap(app, "color-orange"); XCTAssertTrue(wait { count.label != pink }, "both colors have to be there: \(count.label)"); shot(app, "o10-pink-orange", wait: 1.5)
        tap(app, "color-combine"); XCTAssertTrue(wait { count.label == pink }, "back to the one: \(count.label)")
        press(app.buttons["gallery-menu"]); press(app.buttons["Artwork only"]); shot(app, "o11-artwork-only", wait: 1)
    }

    // MARK: One card

    func testCardPage() {
        var app = launch(["-openCard", "english/scarlet-violet-151/199"])
        XCTAssertTrue(app.buttons["open-viewer"].waitForExistence(timeout: patience)); pages(app, "p01-value", 2)
        for (n, part) in ["Artwork", "Card text", "Details"].enumerated() {
            let t = app.buttons[part].firstMatch
            guard t.waitForExistence(timeout: patience) else { XCTFail("no tab \(part)"); continue }
            t.tap(); pages(app, "p0\(n + 2)-\(part.lowercased().replacingOccurrences(of: " ", with: "-"))", n == 0 ? 2 : 1)
        }
        app = launch(["-openCard", "english/base-set/4"])
        XCTAssertTrue(app.buttons["open-viewer"].waitForExistence(timeout: patience))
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
        XCTAssertTrue(art.waitForExistence(timeout: patience))
        for (n, choice) in ["blind-save", "blind-save", "blind-skip"].enumerated() { app.buttons[choice].tap(); XCTAssertTrue(wait { art.label.hasPrefix("Artwork \(n + 2)") }, art.label); settle() }
        openBinder(app, "Charizard"); tap(app, "Next page"); settle(); reach(app, app.buttons["compose-spread"]).tap()
        let a = any(app, "pocket-0-0"), b = any(app, "pocket-0-1")
        XCTAssertTrue(a.waitForExistence(timeout: patience)); settle(); a.tap(); b.tap(); settle()
        let moved = a.label
        app.terminate()

        app = launch(["-keepData"])
        tab(app, "profile"); tap(app, "open-picks")
        XCTAssertTrue(app.buttons["Saved (16)"].waitForExistence(timeout: patience), "14 from before and the 2 new ones"); XCTAssertTrue(app.buttons["Skipped (2)"].exists); shot(app, "r01-picks-again", wait: 1)
        tab(app, "binders"); XCTAssertTrue(app.buttons["resume-spread"].waitForExistence(timeout: patience), "the spread is still there"); shot(app, "r02-unfinished", wait: 0.8)
        tap(app, "resume-spread"); XCTAssertTrue(a.waitForExistence(timeout: patience)); XCTAssertTrue(wait { a.label == moved }, "with its last change: \(a.label), not \(moved)")
    }

    // MARK: Connecting cards

    func testConnectingCards() {
        let app = launch(["-openRoute", "page:connecting", "-patient"])
        XCTAssertTrue(app.navigationBars["Connecting cards"].waitForExistence(timeout: patience)); let count = any(app, "connecting-count")
        XCTAssertTrue(count.waitForExistence(timeout: patience)); shot(app, "s01-overview", wait: 1.2); pages(app, "s02-overview", 2)
        for _ in 0..<4 { app.swipeDown(velocity: 3000) }
        tap(app, "connecting-panorama"); XCTAssertTrue(app.navigationBars["Panoramas and pairs"].waitForExistence(timeout: patience)); shot(app, "s03-panoramas", wait: 1); back(app)
        let field = searchField(app); startTyping(app, in: field); dismissKeyboardTip(app); field.typeText("demo story\n")
        let story = app.buttons["connection-D5"].firstMatch
        XCTAssertTrue(story.waitForExistence(timeout: patience)); shot(app, "s04-found", wait: 0.8); story.tap()
        XCTAssertTrue(app.navigationBars["Demo story"].waitForExistence(timeout: patience) || contains(app, "Demo story").exists); pages(app, "s05-story", 1)
        for _ in 0..<2 { app.swipeDown(velocity: 3000) }
        press(seek(app, app.buttons["connecting-binder"])); press(app.buttons["New binder"].firstMatch)
        XCTAssertTrue(app.buttons["open-made-binder"].waitForExistence(timeout: patience)); app.buttons["open-made-binder"].tap()
        XCTAssertTrue(app.navigationBars["Demo story"].waitForExistence(timeout: patience)); shot(app, "s06-binder", wait: 1)
    }

    // MARK: Dark, and very large text

    func testDark() { look("q1", ["-appearance", "dark"]) }
    func testLargeText() { look("q2", large) }
    private func look(_ n: String, _ args: [String]) {
        for (i, route) in ["blind", "picks", "page:artwork", "page:palette", "gallery:night", "page:eras", "page:connecting", "connecting:D1"].enumerated() {
            let app = launch(args + ["-openRoute", route]); shot(app, "\(n)\(i)-\(route.replacingOccurrences(of: ":", with: "-"))", wait: 2.5)
        }
        let app = launch(args)
        tab(app, "binders"); shot(app, "\(n)8a-portfolios", wait: 1)
        openBinder(app, "Charizard"); tap(app, "Next page"); settle(); reach(app, app.buttons["compose-spread"]).tap()
        XCTAssertTrue(any(app, "pocket-0-0").waitForExistence(timeout: patience)); shot(app, "\(n)7-composer", wait: 2)
        tap(app, "Suggestions"); shot(app, "\(n)8-suggestions", wait: 1); tap(app, "spread-close"); settle()
        press(app.buttons["binder-menu"]); press(app.buttons["Print / PDF…"]); shot(app, "\(n)9-print", wait: 2.5)
    }
}
