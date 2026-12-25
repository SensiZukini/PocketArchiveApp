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

    func testJapaneseNamesAndLanguages() {
        XCTAssertTrue(store.search("リザードン", scope: .ja).allSatisfy { $0.language == .ja }); XCTAssertFalse(ids("リザードン", .ja).isEmpty)
        XCTAssertFalse(ids("リザ", .ja).isEmpty, "two letters are enough")
        XCTAssertFalse(ids("リザードン 151", .ja).isEmpty)
        XCTAssertEqual(Set(ids("charizard", .both)), Set(ids("charizard", .en) + ids("charizard", .ja)))
    }
}
