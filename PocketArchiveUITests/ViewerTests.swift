import XCTest

/// The close-up viewer on the demo catalog's drawn cards: as close as it goes, again and again, over several cards, closed and
/// opened, and with the screen being recorded. At every stop the card has to be on screen, not just its buttons.
final class ViewerTests: XCTestCase {
    private var folder = ""
    override func setUpWithError() throws {
        continueAfterFailure = true
        guard let f = ProcessInfo.processInfo.environment["DEMO_CATALOG"], !f.isEmpty else { throw XCTSkip("DEMO_CATALOG is not set") }
        folder = f
    }

    private func open(_ card: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demoCatalog", folder, "-demoCollection", "-openCard", card]
        app.launch()
        XCTAssertTrue(app.buttons["open-viewer"].waitForExistence(timeout: patience))
        look(app)
        return app
    }
    private func look(_ app: XCUIApplication) {
        app.buttons["open-viewer"].tap()
        XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: patience)); usleep(900_000)
    }
    private func picture(_ app: XCUIApplication) -> XCUIElement { app.descendants(matching: .any)["zoom-picture"].firstMatch }
    private func percent(_ app: XCUIApplication) -> Int { Int((picture(app).value as? String ?? "").filter(\.isNumber)) ?? 0 }
    private func shot(_ name: String) { let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = name; a.lifetime = .keepAlways; add(a) }

    /// The bright share of the middle of the screen. The room is nearly black, so without the card it is 0; the chosen drawn cards
    /// reach 0.6 anywhere at six times the size.
    private func light() -> Double {
        guard let cg = XCUIScreen.main.screenshot().image.cgImage else { return 0 }
        let w = 60, h = 120
        var px = [UInt8](repeating: 0, count: w * h * 4)
        guard let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return 0 }
        c.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        var bright = 0, all = 0
        for y in 30..<90 { for x in 15..<45 { let i = (y * w + x) * 4; all += 1; if max(px[i], px[i + 1], px[i + 2]) > 90 { bright += 1 } } }
        return Double(bright) / Double(all)
    }
    private func closest(_ app: XCUIApplication) { for _ in 0..<4 { if percent(app) >= 590 { break }; app.pinch(withScale: 5, velocity: 6) }; usleep(700_000) }

    func testCloseUpAndBack() {
        let app = open("english/scarlet-violet-151/199")
        shot("v01-rest"); XCTAssertGreaterThan(light(), 0.5); XCTAssertEqual(percent(app), 100)
        let said = app.descendants(matching: .any)["viewer-card"].firstMatch
        XCTAssertTrue(said.label.contains("199/165"), "which card it is: \(said.label)"); XCTAssertGreaterThanOrEqual(said.frame.minY, picture(app).frame.maxY, "below the card, not on it")
        closest(app)
        XCTAssertEqual(percent(app), 600, "all the way in"); XCTAssertGreaterThan(light(), 0.5, "the card is still there"); shot("v02-closest")
        XCTAssertTrue(said.isHittable, "close up it still says which card it is")
        let swipes: [() -> Void] = [{ app.swipeLeft() }, { app.swipeUp() }, { app.swipeRight() }, { app.swipeDown() }]
        for (i, swipe) in swipes.enumerated() { swipe(); usleep(500_000); XCTAssertGreaterThan(light(), 0.5, "after moving \(i)"); shot("v03-moved-\(i)") }
        XCTAssertEqual(percent(app), 600, "moving doesn't change the size")
        app.doubleTap(); usleep(900_000); XCTAssertEqual(percent(app), 100, "two taps step back"); XCTAssertGreaterThan(light(), 0.5)
        app.doubleTap(); usleep(900_000); XCTAssertEqual(percent(app), 260, "two taps come closer"); shot("v04-two-taps")
        app.pinch(withScale: 0.2, velocity: -4); usleep(900_000); XCTAssertEqual(percent(app), 100, "pinching in stops at the normal size"); shot("v05-back")
    }

    /// The mean color of the middle of a card this wide, 12% of its width, in steps of 0 to 255.
    private func color(_ app: XCUIApplication, at f: CGRect) -> [Double] {
        let side = f.width * 0.12
        guard side > 1, let cg = XCUIScreen.main.screenshot().image.cgImage else { XCTFail("no picture"); return [] }
        let s = CGFloat(cg.width) / app.frame.width
        guard let part = cg.cropping(to: CGRect(x: (f.midX - side / 2) * s, y: (f.midY - side / 2) * s, width: side * s, height: side * s)) else { XCTFail("not on screen"); return [] }
        let n = 64; var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let c = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return [] }
        c.draw(part, in: CGRect(x: 0, y: 0, width: n, height: n))
        return (0..<3).map { k in Double(stride(from: k, to: px.count, by: 4).reduce(0) { $0 + Int(px[$1]) }) / Double(n * n) }
    }

    /// On its page, in the dark room and close up a card has the same colors. A film of light once lay over it until one came closer:
    /// the same spot was up to 35 steps paler.
    func testNothingLiesOverTheColors() {
        for card in ["english/scarlet-violet-151/199", "english/base-set/4"] {
            let app = open(card), f = picture(app).frame, rest = color(app, at: f); shot("v20-rest-\(card.suffix(3).replacingOccurrences(of: "/", with: "-"))")
            app.doubleTap(); usleep(900_000); XCTAssertEqual(percent(app), 260)
            let near = color(app, at: f.insetBy(dx: f.width * -0.8, dy: f.height * -0.8)); shot("v21-near-\(card.suffix(3).replacingOccurrences(of: "/", with: "-"))")
            app.buttons["Close"].firstMatch.tap(); XCTAssertTrue(app.buttons["open-viewer"].waitForExistence(timeout: patience)); usleep(900_000)
            let page = color(app, at: app.buttons["open-viewer"].frame)
            for (a, b) in zip(rest, near) { XCTAssertEqual(a, b, accuracy: 9, "\(card) at rest \(rest), close up \(near)") }
            for (a, b) in zip(page, near) { XCTAssertEqual(a, b, accuracy: 9, "\(card) on its page \(page), close up \(near)") }
        }
    }

    func testAgainAndAgain() {
        let app = open("english/scarlet-violet-151/199")
        for round in 0..<10 {
            app.pinch(withScale: 6, velocity: 12); app.swipeLeft(velocity: .fast); app.pinch(withScale: 0.1, velocity: -8)
            XCTAssertEqual(app.state, .runningForeground, "round \(round)"); XCTAssertGreaterThan(light(), 0.5, "round \(round)")
        }
        for round in 0..<8 {
            closest(app)
            app.buttons["Close"].firstMatch.tap()
            XCTAssertTrue(app.buttons["open-viewer"].waitForExistence(timeout: patience), "closed, round \(round)"); look(app)
            XCTAssertEqual(percent(app), 100, "opens at its normal size"); XCTAssertGreaterThan(light(), 0.5, "opened again, round \(round)")
        }
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testOtherCards() {
        for card in ["english/scarlet-violet-151/199", "english/base-set/4", "japanese/pokemon-card-151/006", "english/scarlet-violet-151/200"] {
            let app = open(card); closest(app)
            XCTAssertEqual(percent(app), 600, card); shot("v10-\(card.replacingOccurrences(of: "/", with: "-"))")
        }
    }
}
