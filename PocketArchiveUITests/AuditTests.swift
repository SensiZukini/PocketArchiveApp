import XCTest

/// Apple's own accessibility audit, on the pages one spends time on, at the usual text size and at a very large one: words that are
/// cut, controls that are too small to hit or have no name, letters that are hard to read.
final class AuditTests: DemoCase {
    private static let places: [(name: String, way: [String])] = [
        ("Home", []), ("Eras", ["-openRoute", "page:eras"]), ("Set", ["-openSet", "english/scarlet-violet-151"]), ("Card", ["-openCard", "english/scarlet-violet-151/199"]),
        ("Old card", ["-openCard", "english/base-set/4"]), ("Search", ["-openRoute", "search"]), ("Scenes and colors", ["-openRoute", "page:artwork"]), ("Blind gallery", ["-openRoute", "blind:"]),
        ("Pokédex", ["-openRoute", "species:25"]), ("Artists", ["-openRoute", "page:artists"]), ("Collection", ["-openRoute", "collection"]), ("Lists", ["-openRoute", "lists"]),
        ("Wishlist", ["-openRoute", "wishlist"]), ("Binders", ["-openRoute", "binders"]), ("Museum", ["-openRoute", "page:museum"]), ("Data status", ["-openRoute", "dataStatus"])]

    func testUsualText() throws { try audit([]) }
    func testVeryLargeText() throws { try audit(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"]) }

    private func audit(_ size: [String]) throws {
        for p in Self.places {
            let app = launch(size + p.way)
            Thread.sleep(forTimeInterval: 1.5)
            for part in ["top", "further down"] {
                let from = Date()
                var n = 0
                try app.performAccessibilityAudit(for: [.textClipped, .hitRegion, .sufficientElementDescription, .contrast]) { issue in
                    let e = issue.element
                    print("AUDIT \(size.isEmpty ? "usual" : "large") | \(p.name), \(part) | \(issue.compactDescription) | \(e?.label.prefix(90) ?? "-") | \(e?.identifier ?? "-") | \(e.map { "\($0.frame.integral)" } ?? "-")")
                    n += 1
                    return true
                }
                print("AUDIT \(size.isEmpty ? "usual" : "large") | \(p.name), \(part): \(n) found in \(Int(Date().timeIntervalSince(from))) s"); fflush(stdout)
                if part == "top" { app.swipeUp(velocity: 900); settle() }
            }
        }
    }
}
