import SQLite3
import XCTest
@testable import PocketArchive

/// A collection is counted in versions: a card of which one version is missing is not complete, wherever it is asked about.
/// The cards are made up for these tests, apart from one that is as the owner of the app found it: Absol from EX Dragon, 1/97.
@MainActor
final class CollectedTests: XCTestCase {
    private var folder: URL!
    private var store: CatalogStore!
    private let set = "english/ex-dragon", absol = "english/ex-dragon/1", artist = "test-artist"

    /// Versions as the catalog has them: id, name, role, finish, edition, stamp, where they come from.
    private typealias V = (id: String, name: String, role: String, finish: String?, edition: String?, stamp: String, from: String?)
    private func v(_ id: String, _ name: String, _ finish: String?, role: String = "standard", edition: String? = nil, stamp: String = "", from: String? = nil) -> V { (id, name, role, finish, edition, stamp, from) }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("versions-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let fixture = try XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite")), file = folder.appendingPathComponent("catalog.sqlite")
        try FileManager.default.copyItem(at: fixture, to: file)
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(file.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        func run(_ sql: String) { XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK, sql + ": " + String(cString: sqlite3_errmsg(db))) }
        func add(_ id: String, _ name: String, in set: String, dex: Int, _ versions: [V]) {
            let n = id.split(separator: "/").last ?? "", first = versions.first.map { "'\($0.id)'" } ?? "NULL"
            run("INSERT INTO cards VALUES('\(id)', '\(set)', '\(n)', 'en', '\(name)', '\(name)', '\(n)/97', '\(n)', 'Holo Rare', 'pokemon', 'Test Artist', NULL, \(first), '2003-11-24.00 \(id)', NULL, \(first), 0, \(n))")
            run("INSERT INTO card_species VALUES('\(id)', \(dex))"); run("INSERT INTO card_artists VALUES('\(id)', '\(artist)')")
            for (i, v) in versions.enumerated() {
                func text(_ s: String?) -> String { s.map { "'\($0)'" } ?? "NULL" }
                run("INSERT INTO variants VALUES('\(id)', '\(v.id)', '\(v.name)', '\(v.role)', \(text(v.finish)), \(text(v.edition)), '\(v.stamp)', \(text(v.from)), NULL, NULL, 0, \(i))")
                if let from = v.from { run("INSERT INTO variant_distributions VALUES('\(id)', '\(v.id)', '\(from)')") }
            }
        }
        run("INSERT INTO artists VALUES('\(artist)', 'Test Artist')")
        run("INSERT INTO distributions(id, name, category) VALUES('a-box', 'A box', 'product_promotion'), ('a-league', 'A league', 'event')")
        func newSet(_ id: String, _ name: String, _ type: String) { run("INSERT INTO sets VALUES('\(id)', 'english', 'en', '\(name)', '\(name)', NULL, NULL, '\(type)', 97, 5, '2003-11-24', NULL, NULL, NULL, 90)") }
        newSet(set, "EX Dragon", "expansion"); newSet("english/worlds", "2004 World Championships Deck: Test", "deck")
        add(absol, "Absol", in: set, dex: 359, [v("standard-holo", "Standard holo", "holo"), v("reverse-holo", "Reverse holo", "reverse_holo", role: "parallel")])
        add("\(set)/2", "Single", in: set, dex: 359, [v("regular", "Regular", "non_holo")])
        add("\(set)/3", "Five", in: set, dex: 359, [
            v("regular", "Regular", "non_holo", edition: "unlimited"), v("first", "1st Edition", "non_holo", role: "print_run", edition: "first_edition"),
            v("reverse", "Reverse holo", "reverse_holo", role: "parallel"), v("box", "Cosmos holo", "cosmos_holo", role: "special", from: "a-box"),
            v("league", "League stamp", "non_holo", role: "special", stamp: "league", from: "a-league")])
        add("\(set)/4", "Many", in: set, dex: 151, (1...23).map { v("v\($0)", "Version \($0)", "holo", role: "special") })
        add("\(set)/5", "Undocumented", in: set, dex: 151, [])
        add("english/worlds/1", "Champion", in: "english/worlds", dex: 151, [v("regular", "Regular", "non_holo")])
        store = try CatalogStore(root: folder)
    }
    override func tearDown() async throws { store = nil; try? FileManager.default.removeItem(at: folder) }

    private func mine(_ copies: [(String, String?, Int)], without: VersionKind...) -> Collected {
        var counting = Counting()
        for k in without { counting[k] = false }
        return Collected(owned: Owned(copies.map { Holding(cardID: $0.0, variantID: $0.1, quantity: $0.2) }, catalog: store), counting: counting, catalog: store)
    }
    private func ids(_ c: Collected, _ cards: [Card], _ f: OwnershipFilter) -> [String] { c.look(at: cards, for: f).entries.map(\.id) }
    private var five: String { "\(set)/3" }

    // MARK: The card this began with

    func testAbsolFromEXDragon() throws {
        let card = try XCTUnwrap(store.card(absol)), have = mine([(absol, "standard-holo", 1)])
        let s = have.standing(absol)
        XCTAssertEqual(s.marks, [.owned, .missing], "two marks, in the order of the version picker"); XCTAssertEqual(s.versions.map(\.variantID), store.variants(card: absol).map(\.variantID))
        XCTAssertEqual(s.note, "Missing Reverse holo"); XCTAssertEqual(s.words, "In collection, 1 of 2 versions, missing Reverse holo")
        XCTAssertEqual(ids(have, [card], .all), [absol], "one tile"); XCTAssertEqual(ids(have, [card], .have), [absol])
        let need = have.look(at: [card], for: .need).entries
        XCTAssertEqual(need.map(\.version?.variantID), ["reverse-holo"]); XCTAssertEqual(need.map(\.label), ["Reverse holo"])
        XCTAssertTrue(ids(have, [card], .dupes).isEmpty)
        let t = have.tally([card])
        XCTAssertEqual([t.have, t.total], [1, 2]); XCTAssertFalse(t.isComplete); XCTAssertEqual(t.percent, 0.5.formatted(.percent.precision(.fractionLength(0...1))))

        let all = mine([(absol, "standard-holo", 1), (absol, "reverse-holo", 1)])
        XCTAssertEqual(all.standing(absol).marks, [.owned, .owned]); XCTAssertNil(all.standing(absol).note); XCTAssertEqual(all.standing(absol).words, "In collection, all 2 versions")
        XCTAssertTrue(all.tally([card]).isComplete); XCTAssertTrue(ids(all, [card], .need).isEmpty); XCTAssertEqual(ids(all, [card], .have), [absol])
        XCTAssertTrue(ids(all, [card], .dupes).isEmpty, "one copy each of two versions is no double")

        let other = mine([(absol, "reverse-holo", 1)])
        XCTAssertEqual(other.standing(absol).marks, [.missing, .owned], "what you have doesn't change the order"); XCTAssertEqual(ids(other, [card], .need), [Holding.key(absol, "standard-holo")])
        XCTAssertEqual(mine([]).standing(absol).marks, [.missing, .missing]); XCTAssertEqual(ids(mine([]), [card], .need).count, 2); XCTAssertTrue(ids(mine([]), [card], .have).isEmpty)
    }

    // MARK: Every case of the table

    func testACardWithOneVersion() {
        let id = "\(set)/2", cards = store.cards(ids: [id])
        XCTAssertEqual(mine([]).standing(id).marks, [.missing]); XCTAssertEqual(mine([(id, "regular", 1)]).standing(id).marks, [.owned])
        XCTAssertEqual(mine([(id, "regular", 1)]).standing(id).words, "In collection"); XCTAssertEqual(mine([]).standing(id).words, "Not in collection")
        XCTAssertEqual(ids(mine([]), cards, .need), [Holding.key(id, "regular")]); XCTAssertTrue(mine([(id, "regular", 1)]).tally(cards).isComplete)
    }

    func testACardWithFiveVersions() {
        let cards = store.cards(ids: [five]), have = mine([(five, "league", 2), (five, "first", 1)])
        XCTAssertEqual(have.standing(five).marks, [.missing, .owned, .missing, .missing, .owned])
        XCTAssertEqual(ids(have, cards, .need), ["regular", "reverse", "box"].map { Holding.key(five, $0) }); XCTAssertEqual(ids(have, cards, .have), [five])
        XCTAssertEqual(have.standing(five).note, "Missing 3 of 5"); XCTAssertEqual(ids(have, cards, .dupes), [Holding.key(five, "league")], "the one there are two of, and no other")
        XCTAssertEqual(ids(mine([]), cards, .need).count, 5)
        XCTAssertEqual(mine([]).standing(five).words, "Not in collection"); XCTAssertEqual(mine([(five, "box", 1)]).standing(five).words, "In collection, 1 of 5 versions, missing Regular, 1st Edition, Reverse holo and 1 more")
    }

    func testAddingAndRemovingOneVersionLeavesTheOthersAlone() {
        let cards = store.cards(ids: [absol, five])
        let before = Set(ids(mine([(absol, "standard-holo", 1)]), cards, .need)), after = Set(ids(mine([(absol, "standard-holo", 1), (five, "box", 1)]), cards, .need))
        XCTAssertEqual(before.subtracting(after), [Holding.key(five, "box")]); XCTAssertTrue(after.isSubset(of: before))
        XCTAssertEqual(Set(ids(mine([(five, "box", 1)]), cards, .need)).subtracting(after), [Holding.key(absol, "standard-holo")], "taking it out brings back just that one")
    }

    func testOneMissingVersionIsNotComplete() throws {
        let cards = store.cards(inSet: set), all = cards.flatMap { c in store.variants(card: c.id).map { (c.id, Optional($0.variantID), 1) } }
        XCTAssertEqual(all.count, 31); XCTAssertEqual(cards.count, 5)
        let bare = "\(set)/5"   // no version of it is documented, so the card itself is what one collects
        XCTAssertEqual(mine([]).tally(cards).total, 32); XCTAssertEqual(mine([]).standing(bare).marks, [.missing]); XCTAssertEqual(mine([(bare, nil, 1)]).standing(bare).marks, [.owned])
        let full = mine(all + [(bare, nil, 1)])
        XCTAssertTrue(full.tally(cards).isComplete); XCTAssertEqual(full.tally(cards).percent, 1.0.formatted(.percent.precision(.fractionLength(0...1)))); XCTAssertTrue(ids(full, cards, .need).isEmpty)
        for i in all.indices {
            var some = all; let gone = some.remove(at: i)
            let t = mine(some + [(bare, nil, 1)]), n = t.tally(cards)
            XCTAssertEqual(n.have, 31); XCTAssertFalse(n.isComplete); XCTAssertNotEqual(n.percent, full.tally(cards).percent); XCTAssertEqual(ids(t, cards, .need), [Holding.key(gone.0, gone.1)])
        }
        XCTAssertEqual(Tally(have: 47, total: 48, cards: 48).percent, 0.979.formatted(.percent.precision(.fractionLength(0...1))))
        XCTAssertEqual(Tally(have: 9999, total: 10_000).percent, 0.999.formatted(.percent.precision(.fractionLength(0...1))), "never 100% while one is missing")
        XCTAssertEqual(Tally(have: 1, total: 10_000).percent, 0.001.formatted(.percent.precision(.fractionLength(0...1))), "and never 0% once there is one")
        XCTAssertFalse(Tally().isComplete, "nothing at all isn't complete")
        XCTAssertEqual(mine([(absol, "standard-holo", 40)]).tally(store.cards(ids: [absol])).have, 1, "more copies don't count again")
    }

    func testEveryMarkOfManyVersionsIsThere() {
        let id = "\(set)/4", have = mine([(id, "v7", 1), (id, "v23", 3)]).standing(id)
        XCTAssertEqual(have.marks.count, 23); XCTAssertEqual(have.marks.indices.filter { have.marks[$0] == .owned }, [6, 22])
        for width in [70.0, 82, 112, 169, 354] {
            for n in 1...60 {
                let p = BubblePlan(count: n, width: width), drawn = (0..<p.rows).flatMap { Array(p.row($0, of: n)) }
                XCTAssertEqual(drawn, Array(0..<n), "each once and in order, \(n) at \(width)")
                XCTAssertLessThanOrEqual(p.width, width + 0.001); XCTAssertLessThanOrEqual(p.height, width * 88 / 63 * 0.3 + 0.001, "\(n) at \(width)"); XCTAssertGreaterThan(p.size, 3)
                if n <= 12 && width > 100 { XCTAssertGreaterThanOrEqual(p.size, 12, "\(n) at \(width)") }
            }
            XCTAssertEqual(BubblePlan(count: 1, width: width).size, 22, "one is as large as it always was"); XCTAssertEqual(BubblePlan(count: 2, width: width).rows, 1)
        }
    }

    // MARK: What doesn't count

    func testAKindThatIsLeftOutCountsNowhere() throws {
        let cards = store.cards(inSet: set), all = mine([(absol, "standard-holo", 1)]), less = mine([(absol, "standard-holo", 1)], without: .reverseHolo)
        XCTAssertEqual(less.standing(absol).marks, [.owned]); XCTAssertEqual(less.tally(store.cards(ids: [absol])).percent, 1.0.formatted(.percent.precision(.fractionLength(0...1))))
        XCTAssertFalse(ids(less, cards, .need).contains { $0.contains("reverse") })
        XCTAssertEqual(all.tally(cards).total - less.tally(cards).total, 2); XCTAssertEqual(less.tally(cards).leftOut, 2)
        XCTAssertEqual(less.owned, all.owned, "what you have recorded stays as it is")
        let set = try XCTUnwrap(store.progress(less.owned, less.counting).first); XCTAssertEqual(set.total, less.tally(cards).total)
        XCTAssertEqual(try XCTUnwrap(store.progress(all.owned, all.counting).first).total, all.tally(cards).total, "back again")
        let owned = mine([(absol, "reverse-holo", 1)], without: .reverseHolo)
        XCTAssertEqual(owned.standing(absol).marks, [.missing]); XCTAssertEqual(owned.standing(absol).words, "In collection, as a version you don't count"); XCTAssertEqual(owned.tally(store.cards(ids: [absol])).have, 0)
        let none = mine([(absol, "reverse-holo", 1)], without: .reverseHolo, .holo)
        XCTAssertTrue(none.standing(absol).marks.isEmpty); XCTAssertEqual(none.look(at: store.cards(ids: [absol]), for: .all).entries, []); XCTAssertFalse(none.tally(store.cards(ids: [absol])).isComplete)
    }

    func testKindsComeFromWhatTheCatalogRecords() {
        let kinds = Dictionary(store.versions(five).map { ($0.variantID, $0.kinds) }, uniquingKeysWith: { a, _ in a })
        XCTAssertEqual(kinds, ["regular": .init(.nonHolo, .unlimited), "first": .init(.nonHolo, .firstEdition), "reverse": .init(.reverseHolo), "box": .init(.pattern, .product), "league": .init(.nonHolo, .stamped, .promo)])
        XCTAssertEqual(store.versions("english/worlds/1").map(\.kinds), [.init(.nonHolo, .championship)], "a championship deck is no product like others")
        func k(role: String = "standard", finish: String? = nil, edition: String? = nil, type: String = "expansion") -> VersionKinds {
            VersionKinds(role: role, finish: finish, edition: edition, stamped: false, origin: nil, setType: type, setName: "A set")
        }
        XCTAssertEqual(k(), []); XCTAssertEqual(k(role: "oversized"), .init(.oversized)); XCTAssertEqual(k(role: "error"), .init(.misprint)); XCTAssertEqual(k(role: "test"), .init(.test))
        XCTAssertEqual(k(finish: "reverse_cosmos_holo"), .init(.reverseHolo)); XCTAssertEqual(k(finish: "master_ball"), .init(.pattern))
        XCTAssertEqual(k(edition: "shadowless"), .init(.otherRun)); XCTAssertEqual(k(edition: "first_edition_shadowed"), .init(.firstEdition)); XCTAssertEqual(k(type: "promo"), .init(.promo)); XCTAssertEqual(k(type: "deck"), .init(.product))
        XCTAssertEqual(Set(VersionKind.groups.flatMap(\.kinds)).count, VersionKind.allCases.count, "each can be switched off"); XCTAssertEqual(VersionKind.groups.flatMap(\.kinds).count, VersionKind.allCases.count)
    }

    func testBindersLeaveOutWhatDoesNotCount() {
        let b = Binder(name: "Test", mode: .printing), cards = store.cards(inSet: set)
        func refs(_ c: Counting) -> [PocketRef] { BinderTargets.refs(cards: cards, mode: .printing, binder: b, catalog: store, owned: Owned(), counting: c) }
        var less = Counting(); less[.reverseHolo] = false
        XCTAssertEqual(refs(Counting()).count - refs(less).count, 2); XCTAssertFalse(refs(less).contains { $0.cardID == absol && $0.variantID == "reverse-holo" })
        XCTAssertTrue(BinderTargets.refs(cards: store.cards(inSet: "english/worlds"), mode: .printing, binder: b, catalog: store, owned: Owned()).isEmpty, "championship decks only where they are asked for")
    }

    // MARK: Copies nobody has chosen a version for

    func testACopyWithoutAVersionIsNotGuessed() {
        let have = mine([(absol, nil, 2)]), cards = store.cards(ids: [absol])
        XCTAssertEqual(have.standing(absol).marks, [.unclear, .unclear]); XCTAssertEqual(have.standing(absol).note, "Version not chosen"); XCTAssertEqual(have.standing(absol).words, "In collection, version not chosen")
        XCTAssertEqual(ids(have, cards, .have), [absol], "the card is yours"); XCTAssertEqual(ids(have, cards, .need).count, 2, "but neither version is known to be"); XCTAssertTrue(ids(have, cards, .dupes).isEmpty)
        let t = have.tally(cards); XCTAssertEqual([t.have, t.total, t.loose, t.started], [0, 2, 2, 1])
        let unknown = mine([(absol, "no-such-version", 1)]); XCTAssertEqual(unknown.standing(absol).loose, 1); XCTAssertEqual(unknown.tally(cards).have, 0)
        let some = mine([(absol, nil, 1), (absol, "reverse-holo", 1)]); XCTAssertEqual(some.standing(absol).marks, [.unclear, .owned]); XCTAssertEqual(some.standing(absol).loose, 1)
        XCTAssertEqual(have.owned.unsorted, 2, "Quality Center still asks")
    }

    func testACopyWithoutAVersionBelongsToTheOnlyOneThereIs() {
        let id = "\(set)/2", have = mine([(id, nil, 2)]), cards = store.cards(ids: [id])
        XCTAssertEqual(have.standing(id).marks, [.owned]); XCTAssertEqual(have.standing(id).loose, 0); XCTAssertTrue(have.tally(cards).isComplete); XCTAssertEqual(ids(have, cards, .dupes), [Holding.key(id, "regular")])
        XCTAssertEqual(have.owned.printings, 0, "the record itself still has no version")
    }

    // MARK: One answer everywhere

    func testEveryPageGivesTheSameFigures() throws {
        let have = mine([(absol, "standard-holo", 1), (five, "box", 2), ("\(set)/4", "v3", 1), ("english/worlds/1", "regular", 1), ("english/base-set/4", nil, 1)]), cards = store.cards(inSet: set)
        for counting in [Counting(), Counting(leftOut: .init(.pattern)), Counting(leftOut: .init(.championship, .reverseHolo))] {
            let c = Collected(owned: have.owned, counting: counting, catalog: store), t = c.tally(cards), progress = store.progress(c.owned, counting)
            let s = try XCTUnwrap(progress.first { $0.id == set }); XCTAssertEqual([s.have, s.total, s.cards], [t.have, t.total, 3])
            XCTAssertEqual(store.versionTotals(sets: [set], counting), [set: t.total])
            let shelf = try XCTUnwrap(store.shelves(store.cards(ids: c.owned.cards), by: .set, c).first { $0.key == set }); XCTAssertEqual([shelf.tally?.have, shelf.tally?.total], [t.have, t.total])
            for p in progress { let all = c.tally(store.cards(inSet: p.id)); XCTAssertEqual([p.have, p.total], [all.have, all.total], p.id) }
            for s in store.masterSets(c.owned, counting, scope: .en) { let all = c.tally(store.cards(species: s.id, scope: .en)); XCTAssertEqual([s.have, s.total], [all.have, all.total], s.species.nameEN) }
        }
    }

    /// The same copy is counted on the page of its Pokémon, its illustrator and its set.
    func testOneCopyCountsOnEveryPageItBelongsTo() {
        let pages = [store.cards(species: 359, scope: .en), store.cards(artist: artist, scope: .en), store.cards(inSet: set)]
        for (i, cards) in pages.enumerated() {
            XCTAssertTrue(cards.contains { $0.id == absol }, "page \(i)")
            let before = mine([(absol, "standard-holo", 1)]), after = mine([(absol, "standard-holo", 1), (absol, "reverse-holo", 1)])
            XCTAssertEqual(after.tally(cards).have - before.tally(cards).have, 1); XCTAssertEqual(after.tally(cards).total, before.tally(cards).total)
            XCTAssertEqual(Set(ids(before, cards, .need)).subtracting(ids(after, cards, .need)), [Holding.key(absol, "reverse-holo")])
        }
    }

    func testEveryCardOfTheFixtureAddsUp() {
        let cards = LanguageScope.both.languages.flatMap { l in store.sets(language: l).flatMap { store.cards(inSet: $0.id) } }
        let none = mine([]), t = none.tally(cards), need = ids(none, cards, .need)
        XCTAssertGreaterThan(cards.count, 700); XCTAssertEqual(need.count, t.total); XCTAssertEqual(Set(need).count, need.count, "each has an id of its own")
        XCTAssertEqual(t.total, cards.reduce(0) { $0 + max(1, store.variants(card: $1.id).count) })
        XCTAssertEqual(store.versionTotals(sets: Array(Set(cards.map(\.setID))), Counting()).values.reduce(0, +), t.total)
        for c in cards.prefix(60) { XCTAssertEqual(store.versions(c.id).map(\.variantID), store.variants(card: c.id).map(\.variantID), "in the picker's order") }
    }

    func testWhatThePageSaysAboutItself() {
        let cards = store.cards(inSet: set), have = mine([(absol, "standard-holo", 2), ("\(set)/2", "regular", 1)])
        func line(_ f: OwnershipFilter) -> String { let l = have.look(at: cards, for: f); return Collected.summary(f, l.entries, l.tally) }
        XCTAssertEqual(line(.all), "32 versions of 5 cards"); XCTAssertEqual(line(.have), "2 cards, 1 with versions missing"); XCTAssertEqual(line(.need), "30 versions to find, of 4 cards"); XCTAssertEqual(line(.dupes), "1 version more than once")
        let one = store.cards(ids: ["\(set)/2"]), l = have.look(at: one, for: .all); XCTAssertEqual(Collected.summary(.all, l.entries, l.tally), "1 card")
    }

    // MARK: The way there

    func testALinkToAVersion() {
        XCTAssertEqual(Route.parse("version:\(absol)#reverse-holo"), .version(absol, "reverse-holo")); XCTAssertNil(Route.parse("version:\(absol)"))
        XCTAssertFalse(Route.version(absol, "reverse-holo").allowed(.closed))
    }
}
