import XCTest
@testable import PocketArchive

/// Finding cards by words, on the bundled fixture catalog.
final class SearchTests: XCTestCase {
    private var store: CatalogStore!
    override func setUpWithError() throws {
        store = try CatalogStore(root: XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite")).deletingLastPathComponent())
    }
    private func ids(_ q: String, _ scope: LanguageScope = .en) -> [String] { store.search(q, scope: scope).map(\.id) }

    func testEveryWordMustFitWhereverItStands() {
        XCTAssertEqual(ids("charizard 4/102"), ["english/base-set/4"]); XCTAssertEqual(ids(" 4/102   Charizard "), ["english/base-set/4"])
        XCTAssertEqual(ids("charizard 4"), ["english/base-set/4"], "a short number is the whole number")
        let one = ids("charizard 151"), every = ids("charizard")
        XCTAssertFalse(one.isEmpty); XCTAssertLessThan(one.count, every.count, "only those of one set")
        XCTAssertTrue(one.allSatisfy { every.contains($0) && $0.hasPrefix("english/scarlet-violet-151/") }, "\(one)")
        XCTAssertEqual(ids("charizard zzz"), []); XCTAssertEqual(ids("   "), [])
        XCTAssertEqual(ids("charizard \"4/102"), [], "a stray quote is harmless")
        for q in ["charizard", "charizard 4", "4/102", "ch"] { XCTAssertEqual(store.matching(q, scope: .en), Set(store.search(q, scope: .en, limit: .max).map(\.id)), q) }
        XCTAssertEqual(store.matching(" ", scope: .both), [])
    }

    func testTheBestAnswersComeFirst() {
        XCTAssertEqual(ids("potion").prefix(2), ["english/base-set/94", "english/base-set/90"], "Potion, then Super Potion, which stands before it in the set")
        XCTAssertEqual(ids("base set 4").first, "english/base-set/4")
        XCTAssertTrue(ids("4/102").first == "english/base-set/4", "before 14/102")
        XCTAssertEqual(store.search("char", scope: .en, limit: 2).count, 2)
    }

    /// People leave out accents and apostrophes, and an iPhone writes the curved one.
    func testSpellingAsOnePleases() {
        for (typed, card) in ["farfetchd": "27", "Farfetch’d": "27", "farfetch'd": "27", "pokedex": "87", "Pokédex": "87", "POKEMON BREEDER": "76", "pokémon trader": "77", "pokemon center": "85"] {
            XCTAssertEqual(ids(typed).first, "english/base-set/" + card, typed)
        }
        XCTAssertEqual(ids("erikas invitation"), ids("Erika's Invitation")); XCTAssertEqual(ids("Erika’s invitation").count, 3)
        XCTAssertEqual(ids("scarlet & violet, charizard"), ids("charizard scarlet violet"), "signs between words don't count"); XCTAssertEqual(ids("scarlet & violet charizard").count, 3)
        XCTAssertFalse(ids("&").contains("english/base-set/4"), "a sign alone is what one looks for")
        let mew = ["english/legendary-treasures/rc24", "english/scarlet-violet-151/151", "english/scarlet-violet-151/193", "english/scarlet-violet-151/205"]
        XCTAssertEqual(ids("mew-ex"), mew, "Mew-EX and Mew ex: newer cards have a space where older ones have a hyphen"); XCTAssertEqual(Array(ids("mew ex").prefix(4)), mew, "then Mewtwo ex")
    }

    func testNumbersAndCodesAsPrinted() {
        XCTAssertEqual(ids("charizard 6"), ["english/scarlet-violet-151/006"], "printed 006/165"); XCTAssertEqual(ids("charizard #4"), ["english/base-set/4"])
        XCTAssertEqual(ids("6/165").first, "english/scarlet-violet-151/006"); XCTAssertEqual(ids("#4/102").first, "english/base-set/4")
        XCTAssertEqual(ids("リザードン 6", .ja), ["japanese/expansion-pack-base-set/no-006", "japanese/pokemon-card-151/006"], "the oldest Japanese cards have the number of the Pokémon: No. 006")
        XCTAssertEqual(ids("base set 4", .both), ["english/base-set/4", "japanese/expansion-pack-base-set/no-004"], "but 4/102 is rather a 4")
        XCTAssertEqual(ids("bs 4"), ["english/base-set/4"]); XCTAssertEqual(ids("BS 4/102"), ["english/base-set/4"]); XCTAssertEqual(ids("MEW EN 006/165"), ["english/scarlet-violet-151/006"], "as it stands in the corner")
        XCTAssertEqual(ids("mewtwo mew 150"), ["english/scarlet-violet-151/150"]); XCTAssertEqual(ids("mew ex 205 mew"), ["english/scarlet-violet-151/205"]); XCTAssertEqual(ids("sv2a 6", .both), ["japanese/pokemon-card-151/006"])
        XCTAssertEqual(store.search("sv2a", scope: .ja, limit: .max).count, 210, "a code alone is its set"); XCTAssertEqual(ids("ltr charizard"), ["english/legendary-treasures/19"])
        XCTAssertTrue(store.search("ltr", scope: .en).allSatisfy { $0.title.lowercased().contains("ltr") }, "unless a name has these letters, such as Moltres")
        XCTAssertEqual(ids("mew 151"), ["151", "193", "205", "150"].map { "english/scarlet-violet-151/" + $0 }, "the code of 151 is MEW, but Mew is what one looks for, then Mewtwo")
        XCTAssertFalse(ids("mew").contains("english/scarlet-violet-151/001"))
        XCTAssertEqual("007/165".cardNumbers.prefix(3), ["7/165", "07/165", "007/165"]); XCTAssertEqual("25".cardNumbers, ["25", "025", "0025", "No. 025"])
        for no in ["", "0", "2011", "25th", "ex", "sv2a", "#"] { XCTAssertEqual(no.cardNumbers, [], no) }
        for q in ["bs 4", "mew en 6", "mew 151", "sv2a", "ltr charizard", "charizard 6", "farfetchd"] { XCTAssertEqual(store.matching(q, scope: .both), Set(store.search(q, scope: .both, limit: .max).map(\.id)), q) }
    }

    func testTheNameCountsBeforeTheRest() {
        XCTAssertEqual(ids("charizard 6 151"), ["english/scarlet-violet-151/006"])
        XCTAssertEqual(store.search("charizard", scope: .en).prefix(2).map(\.title), ["Charizard", "Charizard"], "Charizard, then Charizard ex")
        XCTAssertEqual(store.search("リザードン ex", scope: .ja).first?.name, "リザードンex", "written together there")
    }

    func testNamesInOtherLists() {
        let sets = store.sets(language: .en) + store.sets(language: .ja)
        func found(_ q: String) -> Set<String> { let t = Typed(q); return Set(sets.filter { t.fits($0.englishName, $0.name, $0.code ?? "") }.map(\.id)) }
        XCTAssertEqual(found("violet scarlet"), ["english/scarlet-violet-151"]); XCTAssertEqual(found("Scarlet & Violet"), found("violet scarlet")); XCTAssertEqual(found("pokemon card"), ["japanese/pokemon-card-151"])
        XCTAssertEqual(found("拡張パック"), ["japanese/expansion-pack-base-set"]); XCTAssertEqual(found("sv2A"), ["japanese/pokemon-card-151"]); XCTAssertEqual(found("  ").count, 5); XCTAssertEqual(found("scarlet base"), [])
        XCTAssertEqual(found("151"), ["english/scarlet-violet-151", "japanese/pokemon-card-151"]); XCTAssertEqual(found("15"), found("151")); XCTAssertEqual(found("51"), [], "in the middle of a number"); XCTAssertEqual(found("2a"), ["japanese/pokemon-card-151"], "after a letter")
        XCTAssertFalse(Typed("6").fits("2006 World Championships Deck: Mewtrick")); XCTAssertTrue(Typed("20 mew").fits("2006 World Championships Deck: Mewtrick")); XCTAssertTrue(Typed("6").fits("Series 16, 26 and 6"))
        let species = store.allSpecies()
        func pokemon(_ q: String) -> [Int] { let t = Typed(q); return species.filter { t.fits($0.nameEN, $0.nameJA) }.map(\.dex) }
        XCTAssertEqual(pokemon("farfetchd"), pokemon("Farfetch’d")); XCTAssertEqual(pokemon("farfetchd").first, 83); XCTAssertEqual(pokemon("flabebe"), [669]); XCTAssertEqual(pokemon("ポリゴン2"), [233], "written ポリゴン２")
        XCTAssertEqual("Pokémon’s ÉTÉ".plain, "pokemons ete"); XCTAssertEqual("ガブリアス".plain, "ガブリアス", "no accent"); XCTAssertEqual("★ δ ♀".plain, "★ δ ♀")
    }

    func testJapaneseNamesAndLanguages() {
        XCTAssertTrue(store.search("リザードン", scope: .ja).allSatisfy { $0.language == .ja }); XCTAssertFalse(ids("リザードン", .ja).isEmpty)
        XCTAssertFalse(ids("リザ", .ja).isEmpty, "two letters are enough")
        XCTAssertFalse(ids("リザードン 151", .ja).isEmpty)
        XCTAssertEqual(Set(ids("charizard", .both)), Set(ids("charizard", .en) + ids("charizard", .ja)))
    }
}
