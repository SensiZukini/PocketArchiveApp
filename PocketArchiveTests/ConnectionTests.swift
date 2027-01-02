import SwiftData
import UIKit
import XCTest
@testable import PocketArchive

/// Cards whose pictures belong together: the list in the app, and what the pages make of it.
final class ConnectionTests: XCTestCase {
    private func store() throws -> CatalogStore {
        try CatalogStore(root: try XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite")).deletingLastPathComponent())
    }

    func testTheListIsWhole() {
        let all = Connections.all
        XCTAssertGreaterThan(all.count, 390); XCTAssertEqual(Set(all.map(\.id)).count, all.count, "each once")
        for s in Connection.Section.allCases { XCTAssertTrue(all.contains { $0.section == s }, s.title) }
        for g in all {
            XCTAssertFalse(g.title.isEmpty || g.text.isEmpty, g.id); XCTAssertFalse(g.choices(.both).isEmpty, g.id)
            for rows in g.choices(.both) { XCTAssertGreaterThan(rows.joined().count, 1, g.id); XCTAssertFalse(rows.contains(where: \.isEmpty), g.id) }
            if g.section == .legend { XCTAssertEqual(g.en?.map(\.count), [2], g.id) }
            if g.section == .vunion { XCTAssertEqual(g.en?.map(\.count), [2, 2], g.id) }
        }
    }

    func testOnlyGroupsTheCatalogHasInTheLanguage() throws {
        let s = try store(), en = s.connections(.en), ja = s.connections(.ja)
        XCTAssertTrue(en.contains { $0.id == "N142" }); XCTAssertTrue(ja.contains { $0.id == "N142" })
        XCTAssertTrue(en.allSatisfy { $0.cards.allSatisfy { $0.language == .en } }); XCTAssertTrue(ja.allSatisfy { $0.cards.allSatisfy { $0.language == .ja } })
        XCTAssertFalse(en.contains { $0.id == "L005" }, "the test catalog doesn't have its cards")
        let story = try XCTUnwrap(s.connection("N140A", .en))
        XCTAssertEqual(story.cards.map(\.number).compactMap { $0?.prefix(3) }.map(String.init), ["166", "167", "198"], "in the order of the story")
        XCTAssertNil(s.connection("nothing"))
    }

    /// The pictures of two buttons on Home stayed away: an answer that wasn't there yet was taken for "no card".
    func testAnAnswerThatMayBeNothingIsLookedUp() throws {
        let s = try store(); var asked = 0
        for _ in 0..<2 { let card: Card? = s.once("test card") { asked += 1; return s.card("english/base-set/4") }; XCTAssertEqual(card?.id, "english/base-set/4") }
        XCTAssertEqual(asked, 1, "and kept")
        for _ in 0..<2 { let none: Card? = s.once("test none") { asked += 1; return nil }; XCTAssertNil(none) }
        XCTAssertEqual(asked, 2)
    }

    func testACardKnowsItsGroups() throws {
        let s = try store()
        XCTAssertEqual(s.connections(with: try XCTUnwrap(s.card("english/scarlet-violet-151/104"))).map(\.id), ["N142"])
        let ja = s.connections(with: try XCTUnwrap(s.card("japanese/pokemon-card-151/104")))
        XCTAssertEqual(ja.map(\.id), ["N142"]); XCTAssertEqual(ja.first?.cards.first?.language, .ja, "with the cards of its own language")
        XCTAssertEqual(s.connections(with: try XCTUnwrap(s.card("english/base-set/4"))), [])
    }

    func testSearchAndFilters() throws {
        let s = try store(), all = s.connections(.en), one = try XCTUnwrap(all.first { $0.id == "N142" })
        XCTAssertTrue(Typed("marowak").fits(one.words)); XCTAssertFalse(Typed("pikachu").fits(one.words))
        var f = ConnectionFilter(); XCTAssertTrue(f.fits(one, Owned())); XCTAssertFalse(f.isOn)
        f.size = .three; XCTAssertFalse(f.fits(one, Owned())); f.size = .two; XCTAssertTrue(f.fits(one, Owned()))
        f.have = .none; XCTAssertTrue(f.fits(one, Owned()))
        // The Japanese printing of the same artwork counts too.
        let other = Owned([Holding(cardID: "japanese/pokemon-card-151/104", variantID: nil)], catalog: s)
        XCTAssertEqual(one.have(other), 1); XCTAssertFalse(f.fits(one, other)); f.have = .started; XCTAssertTrue(f.fits(one, other))
        f.artist = "Nobody"; XCTAssertFalse(f.fits(one, other))
    }

    func testBinderPagesKeepThePlaces() throws {
        let s = try store(), cards = Array(s.cards(inSet: "english/scarlet-violet-151").prefix(6)), ids = cards.map(\.id)
        func group(_ rows: [[Int]], _ marks: [Connection.Mark]?) -> ConnectedCards {
            ConnectedCards(group: Connection(id: "x", section: .mosaic, title: "X", text: "x", marks: marks, en: rows.map { $0.map { ids[$0] } }), rows: rows.map { $0.map { cards[$0] } }, eras: [], words: [])
        }
        let laid = group([[0, 1], [2, 3]], [.joined]).binderLayout()
        XCTAssertEqual(laid.pages.count, 1); XCTAssertEqual(laid.pages[0].slots.map { $0.ref?.cardID }, [ids[0], ids[1], nil, ids[2], ids[3], nil, nil, nil, nil])
        let free = group([[0, 1], [2, 3]], nil).binderLayout()
        XCTAssertEqual(free.pages[0].slots.prefix(5).map { $0.ref?.cardID }, [ids[0], ids[1], ids[2], ids[3], nil], "one after another")
    }

    func testPicturesMeet() {
        let two = LaidPlan(shapes: [[63.0 / 88, 63.0 / 88]]), at = two.frames(width: 200)[0]
        XCTAssertEqual(at[0].size.width, at[1].size.width, accuracy: 0.01); XCTAssertEqual(at[0].size.height, at[1].size.height, accuracy: 0.01)
        XCTAssertEqual(at[0].maxX, at[1].minX, accuracy: 0.01, "no gap"); XCTAssertEqual(at[1].maxX, 200, accuracy: 0.01, "and they fill the width")
        XCTAssertEqual(at[0].height, 200 / two.shape, accuracy: 0.01)
        // A last row with one card doesn't make that one larger.
        let three = LaidPlan(shapes: [[1, 1], [1]], gap: 0.1).frames(width: 100)
        XCTAssertEqual(three[1][0].width, three[0][0].width, accuracy: 0.01); XCTAssertEqual(three[1][0].midX, 50, accuracy: 0.01)
    }

    /// Red is the left end of the picture, blue its right end. Turned a quarter to the left, red is at the bottom.
    func testAPictureLyingOnItsSideStandsUp() throws {
        func picture(_ w: Int, _ h: Int) throws -> CGImage {
            let f = UIGraphicsImageRendererFormat(); f.scale = 1
            return try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: f).image { c in
                UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: w / 2, height: h)); UIColor.blue.setFill(); c.fill(CGRect(x: w / 2, y: 0, width: w - w / 2, height: h))
            }.cgImage)
        }
        let up = try XCTUnwrap(ImageLoader.upright(picture(88, 63)))
        XCTAssertEqual([up.width, up.height], [63, 88])
        func color(_ x: Int, _ y: Int) throws -> [UInt8] {
            var px = [UInt8](repeating: 0, count: 4)
            let c = try XCTUnwrap(CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            c.draw(try XCTUnwrap(up.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))), in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return px
        }
        let top = try color(30, 5), bottom = try color(30, 82)
        XCTAssertGreaterThan(top[2], 200); XCTAssertLessThan(top[0], 60); XCTAssertGreaterThan(bottom[0], 200); XCTAssertLessThan(bottom[2], 60)
        let straight = try picture(63, 88); XCTAssertEqual(try XCTUnwrap(ImageLoader.upright(straight)).width, 63, "an upright one stays as it is")
    }
}

/// Your cards on shelves, and which ones stand for a portfolio.
final class CollectionBrowserTests: XCTestCase {
    private func holding(_ card: String, _ version: String? = "holo", _ n: Int = 1) -> Holding { Holding(cardID: card, variantID: version, quantity: n) }
    private func usd(_ x: Double) -> Appraisal.Price { .init(amount: x, currency: "USD", day: "2026-12-01") }

    func testTheMostExpensiveCards() {
        let mine = [holding("a"), holding("b", nil), holding("c", "holo", 3), holding("d"), holding("a", "reverse"), holding("e")]
        let prices = Appraisal(["a#x": nil, mine[0].targetKey: usd(5), mine[1].targetKey: nil, mine[2].targetKey: usd(2), mine[3].targetKey: usd(40), mine[4].targetKey: usd(90)])
        XCTAssertEqual(prices.dearest(mine, 3), ["a", "d", "c"], "each card once, by its best copy; not how many there are")
        XCTAssertEqual(prices.dearest(mine, 1), ["a"]); XCTAssertEqual(prices.dearest([mine[1]], 3), [], "one without a price isn't among them")
        let v = prices.value(mine)
        XCTAssertEqual(v.totals["USD"] ?? 0, 141, accuracy: 0.001); XCTAssertEqual(v.priced, 6); XCTAssertEqual(v.unpriced, 1, "e isn't looked up yet, so it isn't counted as without a price")
    }

    func testShelves() throws {
        let s = try CatalogStore(root: try XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite")).deletingLastPathComponent())
        let cards = s.cards(ids: ["english/scarlet-violet-151/025", "english/base-set/58", "english/base-set/4", "english/base-set/2", "japanese/pokemon-card-151/025"])
        XCTAssertEqual(cards.count, 5)
        let mine = Collected(owned: Owned(cards.map { Holding(cardID: $0.id, variantID: s.variants(card: $0.id).first?.variantID) }, catalog: s), catalog: s)
        let sets = s.shelves(cards, by: .set, mine)
        XCTAssertEqual(sets.first?.key, "english/base-set", "the fullest first"); XCTAssertEqual(sets.first?.cards.map(\.id), ["english/base-set/58", "english/base-set/4", "english/base-set/2"], "in the order they came")
        XCTAssertEqual(sets.first?.detail, "3 of \(s.cards(inSet: "english/base-set").reduce(0) { $0 + s.variants(card: $1.id).count })", "in versions")
        let pokemon = s.shelves(cards, by: .pokemon, mine)
        XCTAssertEqual(pokemon.first?.title, "Pikachu"); XCTAssertEqual(pokemon.first?.cards.count, 3)
        XCTAssertEqual(s.shelves(cards, by: .year, mine).map(\.key), s.shelves(cards, by: .year, mine).map(\.key).sorted(by: >), "latest first")
        XCTAssertEqual(s.shelves(cards, by: .type, mine).first?.title, "Electric")
        for k in ShelfKind.allCases { XCTAssertEqual(Set(s.shelves(cards, by: k, mine).flatMap(\.cards)).count, 5, "\(k.title): none is lost"); XCTAssertEqual(s.shelves([], by: k, mine), []) }
    }
}
