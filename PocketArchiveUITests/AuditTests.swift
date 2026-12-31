import XCTest

/// Apple's own accessibility audit, on the pages one spends time on, at the usual text size and at a very large one: words that are
/// cut, controls that are too small to hit or have no name, letters that are hard to read. What it finds is printed for a person to judge; texts that pass under a bar are
/// among it. On a page with many texts Apple's tool may run out of time, which is printed too.
final class AuditTests: DemoCase {
    private static let places: [(name: String, way: [String])] = [
        ("Home", []), ("Eras", ["-openRoute", "page:eras"]), ("Set", ["-openSet", "english/scarlet-violet-151"]), ("Card", ["-openCard", "english/scarlet-violet-151/199"]),
        ("Old card", ["-openCard", "english/base-set/4"]), ("Search", ["-openRoute", "search"]), ("Scenes and colors", ["-openRoute", "page:artwork"]), ("Blind gallery", ["-openRoute", "blind:"]),
        ("Species", ["-openRoute", "species:25"]), ("Artists", ["-openRoute", "page:artists"]), ("Collection", ["-openRoute", "collection"]), ("Lists", ["-openRoute", "lists"]),
        ("Wishlist", ["-openRoute", "wishlist"]), ("Portfolios", ["-openRoute", "binders"]), ("Connecting cards", ["-openRoute", "page:connecting"]), ("Panorama", ["-openRoute", "connecting:D1"]), ("Museum", ["-openRoute", "page:museum"]), ("Data status", ["-openRoute", "dataStatus"]), ("Card pictures", ["-openRoute", "settings:pictures"]), ("Privacy and data", ["-openRoute", "settings:privacy"]), ("Licenses", ["-openRoute", "settings:licenses"]),
        ("May it load", ["-demoAsk"]), ("Import", ["-demoImport", DemoCase.export])]

    func testUsualText() { audit([]) }
    func testVeryLargeText() { audit(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]) }

    private func audit(_ size: [String]) {
        for p in Self.places {
            let app = launch(size + p.way)
            Thread.sleep(forTimeInterval: 1.5)
            if let route = p.way.last, route.hasPrefix("settings:") { XCTAssertTrue(app.navigationBars[p.name].waitForExistence(timeout: patience), "\(p.name) is what is looked at") }
            look(app, [.textClipped, .hitRegion, .sufficientElementDescription], size, "\(p.name), top")
            if size.isEmpty { look(app, .contrast, size, "\(p.name), contrast") }
            app.swipeUp(velocity: 900); settle()
            look(app, [.textClipped, .hitRegion, .sufficientElementDescription], size, "\(p.name), further down")
        }
    }

    private func look(_ app: XCUIApplication, _ kinds: XCUIAccessibilityAuditType, _ size: [String], _ place: String) {
        let from = Date(), start = "AUDIT \(size.isEmpty ? "usual" : "large") | \(place)"
        var n = 0, end = ""
        do {
            try app.performAccessibilityAudit(for: kinds) { issue in
                let e = issue.element
                print("\(start) | \(issue.compactDescription) | \(e?.label.prefix(90) ?? "-") | \(e?.identifier ?? "-") | \(e.map { "\($0.frame.integral)" } ?? "-")")
                n += 1
                return true
            }
        } catch { end = ", then it stopped: \(error.localizedDescription)" }
        print("\(start): \(n) found in \(Int(Date().timeIntervalSince(from))) s\(end)"); fflush(stdout)
    }
}
