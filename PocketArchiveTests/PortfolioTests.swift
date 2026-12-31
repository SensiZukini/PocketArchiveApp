import XCTest
@testable import PocketArchive

/// The rules for portfolios and for putting them into binders.
final class PortfolioTests: XCTestCase {
    func testOnePocketForEachCardAndVersion() {
        let refs = OwnedPockets.refs([("b/2", "holo"), ("a/1", nil), ("b/2", "holo"), ("b/2", "reverse"), ("x/9", nil), ("a/10", nil)], places: ["a/1": "1999 1", "a/10": "1999 10", "b/2": "2001 2"])
        XCTAssertEqual(refs.map { $0.cardID + " " + ($0.variantID ?? "–") }, ["a/1 –", "a/10 –", "b/2 holo", "b/2 reverse", "x/9 –"], "by set and number, each once; a card the catalog doesn't know goes last")
    }

    func testOnlyWhatTheBinderHasNoPocketFor() {
        func ref(_ card: String, _ version: String? = nil) -> PocketRef { PocketRef(kind: .printing, cardID: card, variantID: version) }
        var l = BinderEngine.build(refs: [ref("a", "holo"), ref("b"), PocketRef(kind: .artwork, cardID: "c", paintingID: "p1")], columns: 2, rows: 2)
        l.tray = [ref("d", "holo")]
        func missing(_ r: PocketRef...) -> [String] { OwnedPockets.missing(r, in: l) { $0 == "c2" ? "p1" : nil }.map(\.key) }
        XCTAssertEqual(missing(ref("a", "holo"), ref("a", "reverse")), [ref("a", "reverse").key], "another version is another card")
        XCTAssertEqual(missing(ref("a")), [], "one whose version isn't known has a pocket as soon as the card has one")
        XCTAssertEqual(missing(ref("b", "holo")), [], "a pocket for any version takes this one")
        XCTAssertEqual(missing(ref("c", "holo"), ref("c2")), [], "and one for an artwork takes every card with it")
        XCTAssertEqual(missing(ref("d", "holo"), ref("e")), [ref("e").key], "what waits in the tray is in the binder too")
    }

    func testChoosing() {
        let a = PortfolioName(id: UUID(), name: "A"), b = PortfolioName(id: UUID(), name: "B"), both = [a, b]
        XCTAssertEqual(both.chosen(b.id.uuidString), b); XCTAssertNil(both.chosen("")); XCTAssertNil([a].chosen(b.id.uuidString), "one that was deleted is no longer chosen")
        XCTAssertEqual(both[a.id], a); XCTAssertNil(both[nil as UUID?]); XCTAssertEqual(both.choices.map(\.name), ["None", "A", "B"])
    }
}
