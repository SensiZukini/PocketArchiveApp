import XCTest

/// Lists and the wishlist from the first tap to the result, on the demo catalog.
final class ListFlowTests: DemoCase {
    /// The rows of the card picker.
    private func found(_ app: XCUIApplication) -> XCUIElementQuery { app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'pick-' AND identifier != 'pick-done'")) }
    private func look(_ app: XCUIApplication, for name: String) {
        XCTAssertTrue(app.buttons["pick-done"].waitForExistence(timeout: patience), "the picker opens")
        let field = app.textFields["Name, set or number"]
        XCTAssertTrue(field.waitForExistence(timeout: patience))
        // A simulator that stood still has lost its keyboard here, from one picture to the next and with the cursor still in the field. An
        // app that puts it away while one types does so every time.
        for once in [true, false] {
            startTyping(app, in: field); field.typeText(name); dismissKeyboardTip(app)
            XCTAssertTrue(wait { field.value as? String == name }, "every letter arrived: \(field.value ?? "")")
            if awaitKeyboard(app, 5) { field.typeText("\n"); break }
            print("KEYBOARD gone after typing \(name)"); XCTAssertTrue(once, "the keyboard stays while the answers come")
            tap(app, "Clear")
        }
        XCTAssertTrue(found(app).firstMatch.waitForExistence(timeout: patience), "\(name) is found"); settle()   // the answer to the whole word, not to its beginning
    }
    private func openLists(_ app: XCUIApplication) { tab(app, "profile"); tap(app, "open-lists"); XCTAssertTrue(app.navigationBars["Lists"].waitForExistence(timeout: patience)); settle() }

    // MARK: A list

    func testAList() {
        let app = launch(["-patient"])
        openLists(app)
        tap(app, "create-list")
        let name = app.textFields["Trades, favorites, …"]
        XCTAssertTrue(name.waitForExistence(timeout: patience)); startTyping(app, in: name); name.typeText("Sunday trades"); dismissKeyboardTip(app)
        tap(app, "Create")
        XCTAssertTrue(app.buttons["list-menu"].waitForExistence(timeout: patience), "a new list opens"); shot(app, "s01-new-list", wait: 0.8)

        // Many cards in one go.
        tap(app, "Add cards"); look(app, for: "pikachu")
        let ids = (0..<4).map { found(app).element(boundBy: $0).identifier }
        for id in ids.prefix(3) { app.buttons[id].tap() }
        XCTAssertTrue(wait { ids.prefix(3).allSatisfy { app.buttons[$0].isSelected } }, "each shows that it's on the list")
        app.buttons[ids[1]].tap(); XCTAssertTrue(wait { !app.buttons[ids[1]].isSelected }, "a second tap takes it off")
        app.buttons[ids[1]].tap(); app.buttons[ids[3]].tap(); shot(app, "s02-picking", wait: 0.6)
        tap(app, "pick-done")
        func onPage() -> [String] {
            app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-'")).allElementsBoundByIndex.filter(\.isHittable)
                .sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }.map { String($0.identifier.dropFirst(5)) }
        }
        let first = [ids[0], ids[2], ids[1], ids[3]].map { String($0.dropFirst(5)) }
        XCTAssertTrue(wait { onPage() == first }, "in the order they were added: \(onPage()), not \(first)"); shot(app, "s03-four-cards", wait: 0.6)

        // Their order, and one of them off the list.
        press(app.buttons["list-menu"]); shot(app, "s04-menu", wait: 0.6); press(app.buttons["Edit list"])
        XCTAssertTrue(app.buttons["list-save"].waitForExistence(timeout: patience)); shot(app, "s05-edit", wait: 0.8)
        func rows() -> [XCUIElement] { app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'list-row-'")).allElementsBoundByIndex.sorted { $0.frame.minY < $1.frame.minY } }
        func order() -> [String] { rows().map { String($0.identifier.dropFirst(9)) } }
        XCTAssertEqual(order(), first)
        let r = rows(), edge = app.frame.maxX - 42
        func at(_ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0)).withOffset(CGVector(dx: edge, dy: y)) }
        if r.count == 4 {
            // Lets go once the card is there, as a finger does. Without the pause a slow Mac drops it while the other rows still move.
            // Now and then such a Mac hands the app the whole touch only when it is over. Then nothing moves, or Apple's list goes on
            // showing a card as held. One cancels and drags again, as one would by hand.
            var tries = 0
            while tries < 3, order().first != first[1] {
                if tries > 0 {
                    app.buttons["Cancel"].firstMatch.tap(); XCTAssertTrue(app.buttons["list-save"].waitForNonExistence(timeout: patience))
                    press(app.buttons["list-menu"]); press(app.buttons["Edit list"]); XCTAssertTrue(app.buttons["list-save"].waitForExistence(timeout: patience)); settle()
                    XCTAssertEqual(order(), first, "Cancel leaves the list as it was")
                }
                tries += 1
                at(r[0].frame.midY).press(forDuration: 1.2, thenDragTo: at(r[2].frame.maxY - 6), withVelocity: .slow, thenHoldForDuration: 1); settle()
                _ = wait(8) { order().first == first[1] }
            }
            print("TOP the card moved at try \(tries)")
            XCTAssertEqual(order().first, first[1], "the first card was dragged down: \(order())")
        }
        let dragged = order()
        press(app.buttons["list-sort"]); shot(app, "s06-sort", wait: 0.6); press(app.buttons["The other way round"])
        XCTAssertTrue(wait { order() == dragged.reversed() }, "\(order())")
        let title = app.textFields["list-name"]; startTyping(app, in: title); title.typeText(" 2")
        tap(app, "list-save"); XCTAssertTrue(wait { onPage() == dragged.reversed() }, "the page follows: \(onPage())")
        XCTAssertTrue(contains(app, "Sunday trades 2").exists, "so does its name")

        // A binder from it.
        press(app.buttons["list-menu"]); press(app.buttons["Make a binder"])
        let made = app.buttons["open-made-binder"]
        XCTAssertTrue(made.waitForExistence(timeout: patience)); shot(app, "s07-binder-made", wait: 0.6); made.tap()
        XCTAssertTrue(app.buttons["binder-menu"].waitForExistence(timeout: patience)); XCTAssertTrue(app.navigationBars["Sunday trades 2"].exists); shot(app, "s08-binder", wait: 1)

        // The list goes, the binder stays.
        tab(app, "profile"); press(app.buttons["list-menu"]); press(app.buttons["Delete list…"]); press(app.buttons["Delete list"])
        XCTAssertTrue(app.navigationBars["Lists"].waitForExistence(timeout: patience), "back at the lists")
        XCTAssertTrue(wait { !self.contains(app, "Options for Sunday trades").exists }, "it's gone"); shot(app, "s09-lists", wait: 0.6)
        tab(app, "binders"); XCTAssertTrue(app.buttons["binder-menu"].waitForExistence(timeout: patience) || contains(app, "Sunday trades").exists)
    }

    // MARK: The wishlist

    func testTheWishlist() {
        let app = launch(["-patient"])
        openLists(app); tap(app, "open-wishlist")
        // One wish came true long ago. Nothing happens to it before you say so.
        let yes = app.buttons["wish-found"]
        XCTAssertTrue(yes.waitForExistence(timeout: patience)); shot(app, "t01-came-true", wait: 0.8)
        yes.tap(); XCTAssertTrue(wait { !yes.exists })
        press(app.buttons["Found"]); shot(app, "t02-found", wait: 0.8); press(app.buttons["Wanted"]); settle()

        tap(app, "wish-add"); look(app, for: "151")
        for _ in 0..<3 { app.swipeUp(velocity: 1200) }
        tap(app, "Clear"); look(app, for: "eevee")
        XCTAssertLessThan(found(app).firstMatch.frame.minY, 420, "other words begin with their best answer, wherever the list stood")
        let ids = (0..<2).map { found(app).element(boundBy: $0).identifier }
        for id in ids { app.buttons[id].tap() }
        XCTAssertTrue(wait { ids.allSatisfy { app.buttons[$0].isSelected } })
        app.buttons[ids[0]].tap(); XCTAssertTrue(wait { !app.buttons[ids[0]].isSelected }); shot(app, "t03-wishing", wait: 0.6)
        tap(app, "pick-done")
        let row = app.buttons.matching(NSPredicate(format: "identifier == 'wish-row' AND label CONTAINS 'Eevee'"))
        XCTAssertTrue(wait { row.count == 1 }, "one new wish: \(row.count)")

        // What can be made of it.
        press(app.buttons["wish-menu"]); shot(app, "t04-menu", wait: 0.6); press(app.buttons["Make a binder"])
        let made = app.buttons["open-made-binder"]
        XCTAssertTrue(made.waitForExistence(timeout: patience)); made.tap()
        XCTAssertTrue(app.buttons["binder-menu"].waitForExistence(timeout: patience)); XCTAssertTrue(app.navigationBars["Wishlist"].exists); shot(app, "t05-binder", wait: 1)
        tab(app, "profile"); press(app.buttons["wish-menu"])
        XCTAssertTrue(app.buttons["Open “Wishlist”"].waitForExistence(timeout: patience), "no second binder is offered"); XCTAssertFalse(app.buttons["Make a binder"].exists)
        tap(app, "Card-show mode"); XCTAssertTrue(app.navigationBars["Card-show mode"].waitForExistence(timeout: patience)); shot(app, "t06-card-show", wait: 0.8)
        back(app)

        // A copy of a card that is wished for: one question, and no answer changes nothing.
        seek(app, row.firstMatch).tap(); tap(app, "Open card"); tap(app, "add-to-collection"); tap(app, "confirm-add")
        XCTAssertTrue(app.alerts["Mark as found?"].waitForExistence(timeout: patience)); shot(app, "t07-found-it"); answer(app, "Not now"); settle()
        back(app); back(app); XCTAssertTrue(wait { row.count == 1 }, "still wished for")

        // The most one would pay counts as it is typed, even when one leaves straight from the keyboard.
        seek(app, row.firstMatch).tap()
        let limit = app.textFields["wish-price"]
        startTyping(app, in: seek(app, limit)); dismissKeyboardTip(app); limit.typeText("25"); shot(app, "t08-top-price", wait: 0.6); back(app)
        XCTAssertTrue(wait { row.firstMatch.label.contains("$25") }, "the top price is on its row: \(row.firstMatch.label)")

        // A wish taken back on its own page.
        seek(app, row.firstMatch).tap()
        let remove = app.buttons["Remove from wishlist"]
        seek(app, remove).tap(); press(app.buttons["Remove"])
        XCTAssertTrue(app.buttons["wish-menu"].waitForExistence(timeout: patience), "back on the wishlist"); XCTAssertTrue(wait { row.count == 0 }, "and it's gone")

        // Wished for once more, and found with the next copy.
        tap(app, "wish-add"); look(app, for: "eevee"); app.buttons[ids[1]].tap(); XCTAssertTrue(wait { app.buttons[ids[1]].isSelected }); tap(app, "pick-done")
        XCTAssertTrue(wait { row.count == 1 }, "wished for again")
        seek(app, row.firstMatch).tap(); tap(app, "Open card"); tap(app, "add-to-collection"); tap(app, "confirm-add")
        XCTAssertTrue(app.alerts["Mark as found?"].waitForExistence(timeout: patience)); answer(app, "Mark as found"); settle()
        back(app); back(app); XCTAssertTrue(wait { row.count == 0 }, "no longer wanted")
    }

    // MARK: From Collectr

    /// A made-up export: what is recognized, the one card that has to be chosen, adding it all, and taking it back.
    func testAnImportFromCollectr() {
        let app = launch(["-demoImport", Self.export])
        let found = any(app, "collectr-found"), add = app.buttons["collectr-add"]
        XCTAssertTrue(found.waitForExistence(timeout: patience)); XCTAssertTrue(found.label.contains("5 of 7"), found.label)
        XCTAssertEqual(add.label, "Add 4 cards and 1 wish", "the Mewtwo is in the collection already"); shot(app, "t12-import", wait: 0.8)

        // One of them has no number: it is asked about, not guessed.
        press(add); press(app.buttons["Look first"].firstMatch)
        let option = app.buttons["collectr-option"].firstMatch, confirm = app.buttons["collectr-confirm"]
        XCTAssertTrue(option.waitForExistence(timeout: patience)); XCTAssertFalse(confirm.exists, "nothing is chosen for you"); shot(app, "t13-which-card", wait: 0.8)
        option.tap(); XCTAssertTrue(confirm.waitForExistence(timeout: patience)); shot(app, "t14-chosen", wait: 0.8)
        confirm.tap(); XCTAssertTrue(wait { !option.exists && found.label.contains("6 of 7") }, found.label); XCTAssertEqual(add.label, "Add 5 cards and 1 wish"); settle()
        for i in 1...3 { app.swipeUp(velocity: 700); shot(app, "t15-import-\(i)", wait: 0.6) }

        press(add); XCTAssertTrue(any(app, "collectr-done").waitForExistence(timeout: patience)); shot(app, "t16-import-done", wait: 0.8)
        tap(app, "collectr-undo"); XCTAssertTrue(add.waitForExistence(timeout: patience)); XCTAssertTrue(wait { add.label == "Add 5 cards and 1 wish" }, "all of it was taken back: \(add.label)"); settle()
        press(add); tap(app, "See my collection"); XCTAssertTrue(app.navigationBars["All cards"].waitForExistence(timeout: patience)); shot(app, "t17-imported", wait: 0.8)

        // Collectr's portfolios are portfolios here.
        for name in ["My cards", "Trades"] {
            let chip = app.buttons.matching(NSPredicate(format: "identifier == 'portfolio' AND label == %@", name)).firstMatch
            if !chip.waitForExistence(timeout: 5) { app.buttons.matching(identifier: "portfolio").allElementsBoundByIndex.last { $0.isHittable }?.swipeLeft() }   // past the edge
            XCTAssertTrue(chip.waitForExistence(timeout: patience), "\(name) is a portfolio now")
        }
    }

    /// The two ways to hand over a file inside the app: the app's own folder, which needs no picker, and the Files app's picker.
    func testChoosingTheExport() {
        let app = launch(["-demoFile", Self.export])
        let found = any(app, "collectr-found"), choose = app.buttons["pick-file"]
        tab(app, "profile"); tap(app, "open-settings"); seek(app, app.buttons["open-collectr"]).tap()
        XCTAssertTrue(choose.waitForExistence(timeout: patience)); let here = app.buttons["file-here"]
        XCTAssertTrue(here.waitForExistence(timeout: patience)); XCTAssertTrue(here.label.contains("collectr-export.csv"), here.label); shot(app, "t18-file-here", wait: 0.6)
        press(here); XCTAssertTrue(found.waitForExistence(timeout: patience)); XCTAssertTrue(found.label.contains("5 of 7"), found.label)

        back(app); seek(app, app.buttons["open-collectr"]).tap(); XCTAssertTrue(choose.waitForExistence(timeout: patience)); reach(app, choose).tap()
        // Closed without a file, the page says so. The picker is Apple's: its cross has no name that can be relied on, only its place.
        let file = app.cells.matching(NSPredicate(format: "label BEGINSWITH 'collectr-export'")).firstMatch
        XCTAssertTrue(file.waitForExistence(timeout: patience), "the picker shows the file"); settle()
        print("PICKER \(app.debugDescription.split(separator: "\n").filter { $0.contains("Button") }.joined(separator: " / "))")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.77, dy: 0.126)).tap()
        let told = any(app, "collectr-problem")
        XCTAssertTrue(told.waitForExistence(timeout: patience), "the page says that no file came"); shot(app, "t18b-no-file", wait: 0.8); reach(app, choose).tap()
        let listed = file.waitForExistence(timeout: patience); shot(app, "t19-picker", wait: 1); XCTAssertTrue(listed, "the picker shows the file")
        press(file); XCTAssertTrue(found.waitForExistence(timeout: patience), "the picked file is read"); XCTAssertTrue(found.label.contains("5 of 7"), found.label); shot(app, "t20-picked", wait: 0.8)
    }

    /// The way for a phone on which the picker hands no file over: the button goes to the app's own folder in the Files app.
    func testTheFolderOpens() {
        let app = launch(), files = XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp"), open = app.buttons["open-folder"]
        tab(app, "profile"); tap(app, "open-settings"); seek(app, app.buttons["open-collectr"]).tap()
        XCTAssertTrue(open.waitForExistence(timeout: patience)); settle(); shot(app, "t18c-steps"); open.tap()
        let came = files.wait(for: .runningForeground, timeout: patience); settle(); settle(); shot(files, "t18d-folder")
        XCTAssertTrue(came, "the Files app opens")
        // Someone puts the file there and comes back: it is on the page by itself.
        app.activate(); XCTAssertTrue(open.waitForExistence(timeout: patience)); XCTAssertFalse(contains(app, "Open the Files app yourself").exists)
    }

    // MARK: Taken out behind its own page

    /// From a wish or a copy one can go to its card, and take it out there. The page left behind must not outlive its record.
    func testAPageClosesWithItsRecord() {
        var app = launch(["-openRoute", "wishlist"])
        let wishes = app.buttons.matching(identifier: "wish-row")
        XCTAssertTrue(wishes.firstMatch.waitForExistence(timeout: patience)); settle()
        let first = wishes.firstMatch.label
        wishes.firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Wishlist target"].waitForExistence(timeout: patience)); tap(app, "Open card")
        XCTAssertTrue(app.buttons["open-viewer"].waitForExistence(timeout: patience)); settle()
        press(app.buttons["wishlist-menu"]); press(app.buttons["Remove this card"]); settle(); settle()
        XCTAssertTrue(app.buttons["open-viewer"].exists, "the card's page stays")
        back(app)
        XCTAssertTrue(app.navigationBars["Wishlist"].waitForExistence(timeout: patience), "past the wish, which is gone, to the wishlist")
        XCTAssertTrue(wait { wishes.matching(NSPredicate(format: "label == %@", first)).count == 0 }, "\(first) is gone"); shot(app, "t10-wish-gone", wait: 0.6)

        app = launch(["-openCard", "english/base-set/1"])
        let copy = app.buttons["copy-row"], page = app.navigationBars["Copy"]
        seek(app, copy).tap(); XCTAssertTrue(page.waitForExistence(timeout: patience)); tap(app, "Open card")
        XCTAssertTrue(app.buttons["open-viewer"].waitForExistence(timeout: patience)); settle()
        seek(app, copy).tap(); XCTAssertTrue(page.waitForExistence(timeout: patience))
        seek(app, app.buttons["Remove from collection"]).tap(); press(app.buttons["Remove"])
        XCTAssertTrue(wait { !page.exists }, "back on the card"); sleep(2)
        XCTAssertFalse(copy.exists, "no copy left")
        back(app); sleep(2)
        XCTAssertEqual(app.state, .runningForeground); XCTAssertFalse(page.exists, "the page of the copy closed too"); shot(app, "t11-copy-gone", wait: 0.6)
    }
}
