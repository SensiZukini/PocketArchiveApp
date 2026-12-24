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

    private func open(_ card: String, _ extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demoCatalog", folder, "-demoCollection", "-openCard", card] + extra
        app.launch()
        XCTAssertTrue(app.buttons["open-viewer"].waitForExistence(timeout: 30))
        look(app)
        return app
    }
    private func look(_ app: XCUIApplication) {
        app.buttons["open-viewer"].tap()
        XCTAssertTrue(app.buttons["Close"].firstMatch.waitForExistence(timeout: 10)); usleep(900_000)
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
    private func closest(_ app: XCUIApplication) { for _ in 0..<4 where percent(app) < 590 { app.pinch(withScale: 5, velocity: 6) }; usleep(700_000) }

    func testCloseUpAndBack() {
        let app = open("english/scarlet-violet-151/199")
        shot("v01-rest"); XCTAssertGreaterThan(light(), 0.5); XCTAssertEqual(percent(app), 100)
        closest(app)
        XCTAssertEqual(percent(app), 600, "all the way in"); XCTAssertGreaterThan(light(), 0.5, "the card is still there"); shot("v02-closest")
        let swipes: [() -> Void] = [{ app.swipeLeft() }, { app.swipeUp() }, { app.swipeRight() }, { app.swipeDown() }]
        for (i, swipe) in swipes.enumerated() { swipe(); usleep(500_000); XCTAssertGreaterThan(light(), 0.5, "after moving \(i)"); shot("v03-moved-\(i)") }
        XCTAssertEqual(percent(app), 600, "moving doesn't change the size")
        app.doubleTap(); usleep(900_000); XCTAssertEqual(percent(app), 100, "two taps step back"); XCTAssertGreaterThan(light(), 0.5)
        app.doubleTap(); usleep(900_000); XCTAssertEqual(percent(app), 260, "two taps come closer"); shot("v04-two-taps")
        app.pinch(withScale: 0.2, velocity: -4); usleep(900_000); XCTAssertEqual(percent(app), 100, "pinching in stops at the normal size"); shot("v05-back")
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
            XCTAssertTrue(app.buttons["open-viewer"].waitForExistence(timeout: 8), "closed, round \(round)"); look(app)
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

    // TEMPORARY: both viewers under the watch of tools/viewer-check/watch.py
    private func phase(_ name: String, _ seconds: Double) {
        try? Data(name.utf8).write(to: URL(fileURLWithPath: "/tmp/viewer/phase")); Thread.sleep(forTimeInterval: seconds)
        print("VIEWER \(name) light \(String(format: "%.2f", light()))"); shot("m-\(name)")
    }
    func testMeasure() throws {
        guard ProcessInfo.processInfo.environment["VIEWER_MEASURE"] == "1" else { throw XCTSkip("only when measuring") }
        for old in [false, true] {
            let n = old ? "old" : "new"
            let app = open("english/scarlet-violet-151/199", old ? ["-oldViewer"] : [])
            phase("\(n)-1-rest", 4)
            app.doubleTap(); phase("\(n)-2-two-taps", 4)
            for _ in 0..<4 { app.pinch(withScale: 5, velocity: 6) }
            phase("\(n)-3-closest", 6)
            app.swipeLeft(); app.swipeUp(); app.swipeRight(); app.swipeDown(); phase("\(n)-4-moving", 1)
            phase("\(n)-5-rec-closest", 4)
            app.swipeLeft(); app.swipeUp(); app.swipeRight(); app.swipeDown(); phase("\(n)-6-rec-moving", 1)
            phase("\(n)-7-end", 1)
            XCTAssertEqual(app.state, .runningForeground)
            app.terminate(); phase("\(n)-8-closed", 3)
        }
    }
}
