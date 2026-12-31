import XCTest
@testable import PocketArchive

/// Lists that must have everything they are named after, on the bundled fixture catalog.
final class WholeListTests: XCTestCase {
    private var store: CatalogStore!
    override func setUpWithError() throws {
        store = try CatalogStore(root: XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite")).deletingLastPathComponent())
    }

    func testAFinishHasEveryCardOfItNewestFirst() {
        let sets = store.sets(language: .en) + store.sets(language: .ja), all = sets.flatMap { store.cards(inSet: $0.id) }
        let released = Dictionary(uniqueKeysWithValues: sets.map { ($0.id, $0.released) })
        for (finish, most) in [("reverse_holo", 254), ("cosmos_holo", 28), ("crosshatch_holo", 2)] {
            let found = store.cards(finish: finish, scope: .both)
            XCTAssertEqual(found.count, most, "\(finish), also the cards without a picture")
            XCTAssertEqual(Set(found.map(\.id)), Set(all.filter { store.variants(card: $0.id).contains { $0.finish == finish } }.map(\.id)))
            let days = found.map { released[$0.setID] ?? "" }
            XCTAssertEqual(days, days.sorted(by: >), finish)
        }
        XCTAssertEqual(store.cards(finish: "holo", scope: .en).count + store.cards(finish: "holo", scope: .ja).count, store.cards(finish: "holo", scope: .both).count)
        XCTAssertEqual(store.examples(finish: "holo", scope: .both), [], "the fixture has no pictures, and examples are there to be looked at")
        XCTAssertEqual(store.cards(finish: "no such foil", scope: .both), [])
    }

    func testReleasesAreAllThereAndSayOnlyWhatIsKnown() throws {
        let all = store.distributions()
        XCTAssertEqual(all.count, 42); XCTAssertEqual(Set(all.map(\.id)).count, 42)
        for c in store.distributionCategories() { XCTAssertEqual(store.distributions(category: c.id).count, c.count, c.label) }
        for d in all {
            XCTAssertEqual(store.distribution(d.id), d)
            XCTAssertEqual(store.distributionCards(d.id).count, d.cardCount, d.name)
        }
        let days = all.map { $0.lastCard ?? "" }
        XCTAssertEqual(days, days.sorted(by: >), "the ones with the newest cards first")
        XCTAssertEqual(store.distribution("base-set-cosmos-holo-test-print")?.years, "1999")
        XCTAssertNil(store.distribution("nothing"))
        XCTAssertEqual(Distribution(id: "a", name: "Battle Road Summer 2004", category: "event", seriesID: nil, description: nil, firstCard: "2003-12-31.20 a", lastCard: "2004-07-18.00 b", cardCount: 3).years, "2003–2004", "its cards' years, not a year of its own")
        XCTAssertNil(Distribution(id: "a", name: "A", category: "event", seriesID: nil, description: nil, firstCard: nil, lastCard: nil, cardCount: 0).years)
    }

    func testACardNamesEveryReleaseItWasPartOf() {
        let all = store.distributions()
        for id in ["english/base-set/4", "english/scarlet-violet-151/205", "english/scarlet-violet-151/006", "english/base-set/70"] {
            let its = store.distributions(ofCard: id)
            XCTAssertEqual(Set(its.map(\.id)), Set(all.filter { d in store.distributionCards(d.id).contains { $0.id == id } }.map(\.id)), id)
            XCTAssertEqual(its.count, Set(its.map(\.id)).count)
        }
        XCTAssertFalse(store.distributions(ofCard: "english/base-set/4").isEmpty)
    }

    func testAReleaseIsFoundByTheWordsOfItsName() {
        let tins = store.distributions(words: "tins mini")
        XCTAssertEqual(tins.map(\.name), ["151 4 Mini Tins + 4 Promo Cards Bundle"], "in any order")
        XCTAssertEqual(store.distributions(words: " pokemon  TOGETHER ").map(\.name), ["Pokémon Together"], "without the accent, in any case")
        XCTAssertEqual(store.distributions(category: "event", words: "pokemon together"), [], "it is a campaign")
        XCTAssertEqual(store.distributions(words: "zzz"), []); XCTAssertEqual(store.distributions(words: "  ").count, 42)
    }

    func testWhatWasPaidCountsEveryCopyWithAPrice() {
        func copy(_ price: Double?, _ n: Int, _ day: Double?) -> Holding {
            let h = Holding(cardID: "english/base-set/4", variantID: nil, quantity: n)
            h.purchasePrice = price; h.purchaseDate = day.map { Date(timeIntervalSince1970: $0 * 86_400) }
            return h
        }
        let s = Spending([copy(10, 2, 5), copy(3, 1, nil), copy(1.5, 1, 1)])
        XCTAssertEqual(s.total, 24.5, accuracy: 0.001, "also the one without a date")
        XCTAssertEqual(s.points.map(\.total), [1.5, 21.5], "in the order they were bought, only those with a day")
        XCTAssertEqual(Spending([]).total, 0); XCTAssertTrue(Spending([copy(3, 1, nil)]).points.isEmpty)
    }
}
