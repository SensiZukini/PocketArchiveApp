import XCTest
@testable import PocketArchive

/// What you own and what a pocket says about it, as every page asks for it.
@MainActor
final class OwnedTests: XCTestCase {
    private func store() throws -> CatalogStore { try CatalogStore(root: XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite")).deletingLastPathComponent()) }
    private func copy(_ card: String, _ version: String?, _ n: Int = 1) -> Holding { Holding(cardID: card, variantID: version, quantity: n) }

    func testCopiesCardsAndPrintings() throws {
        let o = Owned([copy("b", "holo", 2), copy("a", "normal"), copy("b", "holo"), copy("b", "normal"), copy("a", nil, 3)], catalog: nil)
        XCTAssertEqual(o.cards, ["b", "a"], "each card once, the one changed last first")
        XCTAssertEqual(o.count, 8)
        XCTAssertEqual(o.copies, ["b": 4, "a": 4])
        XCTAssertEqual(o.versions, ["b#holo": 3, "b#normal": 1, "a#normal": 1, "a#?": 3])
        XCTAssertEqual(o.printings, 3, "a copy whose version isn't chosen counts for no printing")
        XCTAssertEqual(o.unsorted, 3)
        XCTAssertEqual(Owned([], catalog: try store()), Owned())
    }

    /// Pages are drawn again only when this says that something is different, so it may not miss anything.
    func testAnyDifferenceIsNoticed() {
        let base = Owned([copy("b", "holo", 2), copy("a", "normal")], catalog: nil), last = LastOwned()
        XCTAssertEqual(base, base)
        XCTAssertEqual(base, Owned([copy("b", "holo", 2), copy("a", "normal")], catalog: nil), "worked out twice from the same copies")
        XCTAssertEqual(last.or(base), base)
        for (what, other) in [
            ("one more copy", [copy("b", "holo", 3), copy("a", "normal")]),
            ("another card", [copy("b", "holo", 2), copy("c", "normal")]),
            ("another version", [copy("b", "holo", 2), copy("a", "holo")]),
            ("the version not chosen", [copy("b", "holo", 2), copy("a", nil)]),
            ("the other one changed last", [copy("a", "normal"), copy("b", "holo", 2)]),
            ("as many copies in all, shared out differently", [copy("b", "holo"), copy("a", "normal", 2)]),
            ("nothing left", []),
        ] {
            let now = Owned(other, catalog: nil)
            XCTAssertNotEqual(base, now, what)
            XCTAssertEqual(last.or(now), now, what)
            XCTAssertEqual(last.or(base), base, what)
        }
    }

    /// Worked out in one go, and still the same as asking every copy.
    func testALargeCollectionSaysTheSameAsItsCopies() throws {
        let store = try store(), cards = (store.sets(language: .en) + store.sets(language: .ja)).flatMap { store.cards(inSet: $0.id) }
        XCTAssertEqual(cards.count, 761)
        var copies: [Holding] = []
        for n in 0..<3000 {
            let c = cards[n * 7919 % 500], versions = store.variants(card: c.id)
            copies.append(copy(c.id, n % 5 == 0 || versions.isEmpty ? nil : versions[n % versions.count].variantID, n % 4 + 1))
        }
        let o = Owned(copies, catalog: store)
        XCTAssertEqual(Set(o.cards), Set(copies.map(\.cardID))); XCTAssertEqual(o.cards.count, 500)
        XCTAssertEqual(o.count, copies.reduce(0) { $0 + $1.quantity })
        // A copy whose version isn't chosen is the only version its card has. With several it stays open, whichever they are.
        let only = Dictionary(uniqueKeysWithValues: cards.compactMap { c in let all = store.variants(card: c.id); return all.count == 1 ? (c.id, all[0].variantID) : nil })
        XCTAssertEqual(o.versions, Dictionary(copies.map { (Holding.key($0.cardID, $0.variantID ?? only[$0.cardID]), $0.quantity) }, uniquingKeysWith: +))
        XCTAssertTrue(copies.contains { $0.variantID == nil && only[$0.cardID] != nil }); XCTAssertTrue(copies.contains { $0.variantID == nil && only[$0.cardID] == nil })
        XCTAssertEqual(o.printings, Set(copies.filter { $0.variantID != nil }.map(\.targetKey)).count)
        XCTAssertEqual(o.unsorted, copies.filter { $0.variantID == nil }.reduce(0) { $0 + $1.quantity })
        XCTAssertEqual(o.artworks, Set(cards.filter { o.copies[$0.id] != nil }.compactMap(\.paintingID)))

        let s = PocketStatusResolver(owned: o)
        for c in cards {
            let painted = c.paintingID.map { p in cards.contains { $0.paintingID == p && o.copies[$0.id] != nil } } == true
            XCTAssertEqual(s.isOwned(PocketRef(kind: .artwork, cardID: c.id, paintingID: c.paintingID)), painted || o.copies[c.id] != nil, c.id)
            XCTAssertEqual(s.isOwned(PocketRef(kind: .printing, cardID: c.id, variantID: nil)), o.copies[c.id] != nil, c.id)
            for v in store.variants(card: c.id) {
                XCTAssertEqual(s.isOwned(PocketRef(kind: .printing, cardID: c.id, variantID: v.variantID)), copies.contains { $0.cardID == c.id && ($0.variantID ?? only[c.id]) == v.variantID }, v.id)
            }
        }
    }

    func testWhatAPocketSays() {
        func slot(_ card: String?, _ version: String? = nil, locked: Bool = false) -> PocketSlot {
            var s = PocketSlot(); s.ref = card.map { PocketRef(kind: .printing, cardID: $0, variantID: version) }; s.locked = locked
            return s
        }
        let s = PocketStatusResolver(owned: Owned([copy("a", "holo")], catalog: nil), wanted: Wanted([WishlistEntry(printing: "b", variantID: nil, name: "B"), WishlistEntry(printing: "a", variantID: "normal", name: "A")]))
        XCTAssertEqual(s.status(slot("a", "holo")), .owned)
        XCTAssertEqual(s.status(slot("a")), .owned, "any version will do")
        XCTAssertEqual(s.status(slot("a", "normal")), .wanted)
        XCTAssertEqual(s.status(slot("b", "holo")), .wanted)
        XCTAssertEqual(s.status(slot("c", "holo")), .need)
        XCTAssertEqual(s.status(slot(nil)), .empty)
        XCTAssertEqual(s.status(slot(nil, locked: true)), .locked)
        XCTAssertEqual(s.status(slot("a", "holo", locked: true)), .owned, "a locked pocket still says whether you have its card")
        XCTAssertEqual(PocketStatusResolver().status(slot("a")), .need)
    }
}
