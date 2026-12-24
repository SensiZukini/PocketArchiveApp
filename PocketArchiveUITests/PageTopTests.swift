import XCTest

/// A page's top stays where it is while what's under it changes.
final class PageTopTests: DemoCase {
    private func show(_ app: XCUIApplication, _ what: String) { press(app.buttons["gallery-menu"]); press(app.buttons[what]); Thread.sleep(forTimeInterval: 2) }
    private func first(_ app: XCUIApplication) -> String {
        let bar = app.navigationBars.firstMatch.frame.maxY
        let seen = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'card-'")).allElementsBoundByIndex.prefix(40).filter { $0.frame.maxY > bar + 40 }
        return seen.first.map { "\($0.identifier) at \(Int($0.frame.minY))" } ?? "-"
    }

    func testTrial() {
        for v in 0...4 {
            var out = ["TRIAL \(v)"]
            let a = launch(["-openRoute", "gallery:night", "-trial", "\(v)"])
            let title = a.staticTexts["Night"].firstMatch, count = any(a, "gallery-count")
            func log(_ app: XCUIApplication, _ what: String, _ e: XCUIElement) { out.append("\(what) \((Double(e.frame.minY - app.navigationBars.firstMatch.frame.maxY) * 10).rounded() / 10)") }
            XCTAssertTrue(wait(20) { count.exists && count.label.contains("artwork") }); Thread.sleep(forTimeInterval: 2)
            log(a, "opened", title)
            show(a, "Whole cards"); log(a, "cards", title)
            show(a, "Artwork only"); log(a, "artwork", title)
            show(a, "Every printing"); log(a, "printings", title)
            show(a, "Artwork only"); log(a, "artwork", title); shot(a, "t\(v)-top")
            for _ in 0..<3 { a.swipeUp(velocity: 1200) }
            Thread.sleep(forTimeInterval: 1.5); out.append("| down: \(first(a))")
            show(a, "Whole cards"); out.append("cards: \(first(a))"); shot(a, "t\(v)-down-cards")
            show(a, "Artwork only"); out.append("artwork: \(first(a))")
            a.terminate()
            let b = launch(["-openRoute", "page:palette", "-trial", "\(v)"])
            let ways = b.buttons["Scenes"].firstMatch, n = any(b, "gallery-count")
            XCTAssertTrue(wait(20) { n.exists && n.label.contains("artwork") }); Thread.sleep(forTimeInterval: 2)
            log(b, "| colors opened", ways)
            tap(b, "color-pink"); Thread.sleep(forTimeInterval: 1.5); log(b, "pink", ways)
            show(b, "Whole cards"); log(b, "cards", ways)
            show(b, "Artwork only"); log(b, "artwork", ways); shot(b, "t\(v)-colors")
            b.terminate()
            print(out.joined(separator: "  "))
        }
    }
}
