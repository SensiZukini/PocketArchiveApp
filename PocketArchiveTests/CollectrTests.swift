import SwiftData
import XCTest
@testable import PocketArchive

/// Bringing a collection over from Collectr: reading its file, finding the cards, and adding only what isn't here yet.
/// Every line here is made up.
final class CollectrTests: XCTestCase {
    private var store: CatalogStore!
    private let head = "Portfolio Name,Category,Set,Product Name,Card Number,Rarity,Variance,Grade,Card Condition,Average Cost Paid,Quantity,Market Price (As of 2026-01-31),Price Override,Watchlist,Date Added,Notes\n"

    override func setUpWithError() throws {
        store = try CatalogStore(root: XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite")).deletingLastPathComponent())
    }

    private func line(_ portfolio: String = "Main", set: String, _ name: String, _ number: String, _ variance: String, count: Int = 1, paid: String = "0", override own: String = "0",
                      grade: String = "Ungraded", condition: String = "Near Mint", added: String = "2026-01-05", notes: String = "", category: String = "Pokemon") -> String {
        "\(portfolio),\(category),\(set),\"\(name)\",\(number),Common,\(variance),\(grade),\(condition),\(paid),\(count),1.23,\(own),false,\(added),\(notes)\n"
    }
    private func rows(_ lines: String...) throws -> [CollectrRow] { try CollectrFile.rows(Data((head + lines.joined()).utf8)) }
    private func plan(_ lines: String...) throws -> CollectrPlan { CollectrPlan(try CollectrFile.rows(Data((head + lines.joined()).utf8)), catalog: store) }

    // MARK: The file

    func testReadsWhatCollectrWrites() throws {
        let text = "\u{FEFF}" + head.replacingOccurrences(of: "\n", with: "\r\n")
            + "My \"\"best\"\",Pokemon,Base Set,\"Alakazam, the \"\"first\"\"\",001/102,Holo Rare,Holofoil,PSA 8.5 NM,Lightly Played,\"$1,250.50\",2,9.99,50,false,2026-01-05,\"bought\nat a fair\"\r\n"
            + "\r\nWants,Pokemon,Base Set,Blastoise,002/102,Holo Rare,Holofoil,Ungraded,Near Mint,0,1,9.99,0,true,not a day,;\r\n"
        let r = try CollectrFile.rows(Data(text.utf8))
        XCTAssertEqual(r.count, 2)
        XCTAssertEqual(r[0].name, "Alakazam, the \"first\""); XCTAssertEqual(r[0].number, "001/102"); XCTAssertEqual(r[0].quantity, 2)
        XCTAssertEqual(r[0].paid, 1250.5); XCTAssertEqual(r[0].ownPrice, 50); XCTAssertEqual(r[0].conditionHere, .lp)
        XCTAssertEqual(r[0].graded?.company, "PSA"); XCTAssertEqual(r[0].graded?.grade, "8.5"); XCTAssertEqual(r[0].notes, "bought\nat a fair")
        XCTAssertEqual(r[0].added, DateComponents(year: 2026, month: 1, day: 5))
        XCTAssertNil(r[1].paid, "a price of nothing is no price"); XCTAssertNil(r[1].added); XCTAssertNil(r[1].graded); XCTAssertTrue(r[1].isWatched); XCTAssertEqual(r[1].notes, "")
    }

    func testOtherSeparatorsAndOlderLetters() throws {
        let semicolons = "Product Name;Set;Card Number;Quantity\nPikachu;Base Set;58/102;3\n"
        XCTAssertEqual(try CollectrFile.rows(Data(semicolons.utf8)).first?.quantity, 3)
        let old = try XCTUnwrap("Product Name,Set\nPok\u{E9} Ball,Base\u{A0}Set\n".data(using: .windowsCP1252))
        XCTAssertEqual(try CollectrFile.rows(old).first?.name, "Pok\u{E9} Ball"); XCTAssertEqual(try CollectrFile.rows(old).first?.set, "Base Set")
    }

    func testAnotherFileIsTurnedAway() {
        for text in ["", "a,b,c\n1,2,3\n", "just words", head] { XCTAssertThrowsError(try CollectrFile.rows(Data(text.utf8)), "“\(text.prefix(20))”") }
        XCTAssertThrowsError(try CollectrFile.rows(Data([0xFF, 0xD8, 0xFF, 0x00, 0x81, 0x8D])))
    }

    // MARK: Finding the cards

    func testFindsCardsAndVersions() throws {
        let p = try plan(line(set: "Scarlet & Violet 151", "Bulbasaur - 001/165", "001/165", "Reverse Holofoil"),
                         line(set: "SV: Scarlet & Violet 151", "Bulbasaur", "001/165", "Normal"),
                         line(set: "Base Set", "Charizard", "004/102", "Holofoil"),
                         line(set: "Base Set (Shadowless)", "Charizard", "004/102", "Holofoil"),
                         line(set: "Base Set (Shadowless)", "Charizard", "004/102", "1st Edition Holofoil"),
                         line(set: "Pokemon 151", "Bulbasaur (Master Ball Pattern) (JP)", "001/165", "Holofoil"))
        XCTAssertEqual(p.items.map(\.cardID), ["english/scarlet-violet-151/001", "english/scarlet-violet-151/001", "english/base-set/4", "english/base-set/4", "english/base-set/4", "japanese/pokemon-card-151/001"])
        let kinds = p.items.map { i in store.variants(card: i.cardID ?? "").first { $0.variantID == i.variantID } }
        XCTAssertEqual(kinds.map { $0?.finish }, ["reverse_holo", "non_holo", "holo", "holo", "holo", "master_ball"])
        XCTAssertEqual(kinds.map { $0?.edition }, [nil, nil, "unlimited", "shadowless", "first_edition", nil])
        XCTAssertTrue(p.items.allSatisfy { $0.state == .known })
    }

    func testDoesNotGuess() throws {
        let p = try plan(line(set: "Base Set", "Not a Card at All", "", "Normal"),
                         line(set: "Some Other Game", "Dark Magician", "001", "Normal", category: "YuGiOh"),
                         line(set: "Chinese Set", "Pikachu (CN)", "001/100", "Normal", category: "Pokemon"))
        XCTAssertNotEqual(p.items[0].state, .known); XCTAssertNil(p.items[0].cardID)
        XCTAssertEqual(p.items[1].state, .missing); XCTAssertTrue(p.items[1].foreign)
        XCTAssertNil(p.items[2].cardID)
    }

    func testYouHaveTheLastWord() throws {
        var p = try plan(line(set: "Base Set", "Not a Card at All", "", "Holofoil"))
        let id = p.items[0].id
        p.choose("english/base-set/4", for: id, catalog: store)
        XCTAssertEqual(p.items[0].state, .known); XCTAssertEqual(p.items[0].variantID, "unlimited-holo", "the version is still read from the file")
        p.choose("english/base-set/4", version: "shadowless-holo", for: id, catalog: store); XCTAssertEqual(p.items[0].variantID, "shadowless-holo")
        p.leaveOut(true, id); XCTAssertEqual(p.items[0].state, .leftOut); XCTAssertTrue(p.change(have: []).new.isEmpty)
        p.leaveOut(false, id); XCTAssertEqual(p.change(have: []).new, [id: 1])
    }

    // MARK: What is new

    func testWherePortfoliosGo() throws {
        let p = try plan(line("Small", set: "Base Set", "Pikachu", "058/102", "Normal"), line("Big", set: "Base Set", "Charizard", "004/102", "Holofoil", count: 5),
                         line("My Wishlist!", set: "Base Set", "Blastoise", "002/102", "Holofoil", count: 9))
        XCTAssertEqual(p.groups.map(\.goal), [.own, .own, .wishlist]); XCTAssertEqual(p.groups.map(\.count), [1, 5, 9])
        XCTAssertEqual(try plan(line("", set: "Base Set", "Pikachu", "058/102", "Normal")).groups.map(\.goal), [.collection], "cards in no portfolio stay in none")
    }

    func testOnlyWhatIsMissing() throws {
        var p = try plan(line(set: "Scarlet & Violet 151", "Bulbasaur", "001/165", "Reverse Holofoil", count: 3), line(set: "Scarlet & Violet 151", "Bulbasaur", "001/165", "Normal"))
        let ids = p.items.map(\.id), card = "english/scarlet-violet-151/001", reverse = try XCTUnwrap(p.items[0].variantID), plain = try XCTUnwrap(p.items[1].variantID)
        func new(_ have: (String?, Int)...) -> [Int] { let n = p.change(have: have.map { .init(card: card, version: $0.0, count: $0.1) }).new; return ids.map { n[$0] ?? 0 } }
        XCTAssertEqual(new(), [3, 1])
        XCTAssertEqual(new((reverse, 1)), [2, 1]); XCTAssertEqual(new((reverse, 9)), [0, 1], "a reverse holo is no plain card")
        XCTAssertEqual(new((nil, 1)), [2, 1], "a copy whose version isn't known may be any of them")
        XCTAssertEqual(new((nil, 1), (reverse, 3)), [0, 0]); XCTAssertEqual(new((plain, 1), (reverse, 3)), [0, 0])
        p.setVersion(nil, for: ids[0]); XCTAssertEqual(new((plain, 2)), [2, 0], "nor is one of the file, once the known ones are taken")
        p.onlyMissing = false; XCTAssertEqual(new((plain, 9), (reverse, 9)), [3, 1])
    }

    // MARK: Saving

    @MainActor private func context() throws -> ModelContext {
        let schema = Schema(UserSchema.models)
        return ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)]))
    }
    @MainActor private func all<T: PersistentModel>(_ type: T.Type, _ c: ModelContext) throws -> [T] { try c.fetch(FetchDescriptor<T>()) }

    @MainActor func testSavesEverythingAndNothingTwice() throws {
        let c = try context(), now = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 2, day: 1, hour: 9)))
        var p = try plan(line("Main", set: "Base Set", "Charizard", "004/102", "Holofoil", count: 2, paid: "120.5", override: "300", grade: "PSA 9.0 MINT", notes: "from a friend"),
                         line("Main", set: "Base Set", "Blastoise", "002/102", "Holofoil", condition: "Heavily Played", added: "2026-02-01"),
                         line("Trades", set: "Base Set", "Pikachu", "058/102", "Normal"),
                         line("Wishlist", set: "Base Set", "Venusaur", "015/102", "Holofoil"))
        p.groups[0].goal = .collection
        let s = try p.save(in: c, catalog: store, now: now)
        XCTAssertEqual(s.copies, 4); XCTAssertEqual(s.wishes, 1); XCTAssertEqual(s.portfolios.map(\.name), ["Trades"]); XCTAssertEqual(s.unsorted, 0); XCTAssertEqual(s.sorted, 0)

        let h = try all(Holding.self, c), charizard = try XCTUnwrap(h.first { $0.cardID == "english/base-set/4" }), blastoise = try XCTUnwrap(h.first { $0.cardID == "english/base-set/2" })
        XCTAssertEqual(h.count, 3); XCTAssertEqual(charizard.quantity, 2); XCTAssertEqual(charizard.variantID, "unlimited-holo")
        XCTAssertEqual(charizard.purchasePrice, 120.5); XCTAssertEqual(charizard.gradingCompany, "PSA"); XCTAssertEqual(charizard.grade, "9")
        XCTAssertEqual(charizard.notes, "from a friend\nYour price in Collectr: 300")
        XCTAssertEqual(Calendar.current.dateComponents([.year, .month, .day], from: charizard.createdAt), DateComponents(year: 2026, month: 1, day: 5))
        XCTAssertEqual(blastoise.condition, .hp); XCTAssertNil(blastoise.purchasePrice); XCTAssertNil(blastoise.purchaseDate)
        XCTAssertLessThanOrEqual(blastoise.createdAt, now, "nothing is added in the future"); XCTAssertEqual(Set(h.map(\.createdAt)).count, 3)
        let trades = try XCTUnwrap(try all(Portfolio.self, c).first)
        XCTAssertEqual(h.map { "\($0.cardID) \($0.portfolioID == trades.id)" }.sorted(), ["english/base-set/2 false", "english/base-set/4 false", "english/base-set/58 true"])
        XCTAssertEqual(try all(UserList.self, c).count, 0); XCTAssertEqual(try all(WishlistEntry.self, c).map(\.cardID), ["english/base-set/15"])
        XCTAssertEqual(try all(ActivityEvent.self, c).count, 1)

        let again = try p.save(in: c, catalog: store, now: now)
        XCTAssertEqual(again.copies + again.wishes + again.sorted + again.portfolios.count + again.records.count, 0, "the same file a second time adds nothing")
        XCTAssertEqual(try all(Holding.self, c).count, 3); XCTAssertEqual(try all(Portfolio.self, c).count, 1)
    }

    @MainActor func testTakenBack() throws {
        let c = try context()
        let mine = Holding(cardID: "english/base-set/4", variantID: "unlimited-holo", condition: .nm, quantity: 1); c.insert(mine)
        let old = Portfolio(name: "Trades"); c.insert(old); try c.save()
        let p = try plan(line("Trades", set: "Base Set", "Charizard", "004/102", "Holofoil", count: 3), line("Trades", set: "Base Set", "Pikachu", "058/102", "Normal"), line("Wishlist", set: "Base Set", "Venusaur", "015/102", "Holofoil"))
        let s = try p.save(in: c, catalog: store)
        XCTAssertEqual(s.copies, 3); XCTAssertEqual(s.sorted, 1, "the one that was here goes in with the others"); XCTAssertEqual(mine.portfolioID, old.id, "into the portfolio of that name")
        XCTAssertEqual(try all(Portfolio.self, c).count, 1); XCTAssertEqual(try all(Holding.self, c).filter { $0.portfolioID == old.id }.reduce(0) { $0 + $1.quantity }, 4)
        s.unsort(); for r in s.records { c.delete(r) }; try c.save()
        XCTAssertNil(mine.portfolioID)
        XCTAssertEqual(try all(Holding.self, c).map(\.quantity), [1]); XCTAssertEqual(try all(WishlistEntry.self, c).count, 0); XCTAssertEqual(try all(ActivityEvent.self, c).count, 0)
        XCTAssertEqual(try all(Portfolio.self, c).map(\.name), ["Trades"])
    }

    /// Cards that came over before there were portfolios, or that have been moved since: each is found again, wherever it is.
    @MainActor func testCopiesThatAreHereFindTheirPortfolio() throws {
        let c = try context(), zard = "english/base-set/4", pika = "english/base-set/58"
        let three = Holding(cardID: zard, variantID: "unlimited-holo", quantity: 3); three.purchasePrice = 80; three.notes = "from a friend"
        let moved = Holding(cardID: pika, variantID: "unlimited-non-holo", quantity: 1), mine = Portfolio(name: "Slabs"); moved.portfolioID = mine.id
        for m in [three, moved, mine] as [any PersistentModel] { c.insert(m) }; try c.save()
        let p = try plan(line("Main", set: "Base Set", "Charizard", "004/102", "Holofoil", count: 1), line("Fire", set: "Base Set", "Charizard", "004/102", "Holofoil", count: 1),
                         line("Fire", set: "Base Set", "Pikachu", "058/102", "Normal"), line("Fire", set: "Base Set", "Blastoise", "002/102", "Holofoil"))
        func inside() throws -> [String: [String]] {
            let names = Dictionary(uniqueKeysWithValues: try all(Portfolio.self, c).map { ($0.id, $0.name) })
            return Dictionary(grouping: try all(Holding.self, c), by: { $0.portfolioID.map { names[$0] ?? "?" } ?? "none" }).mapValues { $0.map { "\($0.cardID.split(separator: "/").last ?? "") ×\($0.quantity)" }.sorted() }
        }
        let before = try inside()
        XCTAssertEqual(try XCTUnwrap(before["none"]), ["4 ×3"]); XCTAssertEqual(before["Slabs"], ["58 ×1"])
        let s = try p.save(in: c, catalog: store)
        XCTAssertEqual(s.copies, 1, "only the Blastoise is new"); XCTAssertEqual(s.sorted, 2); XCTAssertEqual(s.portfolios.map(\.name), ["Main", "Fire"])
        XCTAssertEqual(try inside(), ["none": ["4 ×1"], "Main": ["4 ×1"], "Fire": ["2 ×1", "4 ×1"], "Slabs": ["58 ×1"]], "what you have put elsewhere stays there")
        XCTAssertEqual(Set(try all(Holding.self, c).filter { $0.cardID == zard }.map { "\($0.purchasePrice ?? 0) \($0.notes)" }), ["80.0 from a friend"], "what is known about a copy goes with it")
        XCTAssertEqual(try all(Portfolio.self, c).sorted { $0.createdAt < $1.createdAt }.map(\.name).suffix(2), ["Main", "Fire"], "in the order of the file")
        XCTAssertEqual(Set(try all(Holding.self, c).map(\.id)).count, 5, "each part is a record of its own")

        let again = try p.save(in: c, catalog: store); XCTAssertEqual(again.copies + again.sorted + again.records.count, 0)
        s.unsort(); for r in s.records { c.delete(r) }; try c.save()
        XCTAssertEqual(try inside(), before, "taken back, everything is as it was")
    }

    /// Two portfolios can share one here, and one that is wished away is asked for nothing.
    @MainActor func testWhereYouSendThem() throws {
        let c = try context(), all = Portfolio(name: "Everything"); c.insert(all); try c.save()
        var p = try plan(line("A", set: "Base Set", "Charizard", "004/102", "Holofoil"), line("B", set: "Base Set", "Blastoise", "002/102", "Holofoil"),
                         line("C", set: "Base Set", "Pikachu", "058/102", "Normal"), line("D", set: "Base Set", "Venusaur", "015/102", "Holofoil"))
        p.groups[0].goal = .into(all.id); p.groups[1].goal = .into(all.id); p.groups[2].goal = .collection; p.groups[3].goal = .nowhere
        let s = try p.save(in: c, catalog: store)
        XCTAssertEqual(s.copies, 3); XCTAssertEqual(s.portfolios.map(\.name), ["Everything"]); XCTAssertEqual(try self.all(Portfolio.self, c).count, 1)
        XCTAssertEqual(try self.all(Holding.self, c).map { "\($0.cardID) \($0.portfolioID == all.id)" }.sorted(), ["english/base-set/2 true", "english/base-set/4 true", "english/base-set/58 false"])
    }

    /// Files in the app's own folder: only the kind asked for, whatever the case of its ending.
    @MainActor func testFilesHere() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); defer { try? FileManager.default.removeItem(at: folder) }
        for n in ["export 10.csv", "export 2.CSV", "backup.json", "pack.papack"] { try Data().write(to: folder.appendingPathComponent(n)) }
        XCTAssertEqual(FilesHere.find("csv", in: folder).map(\.lastPathComponent), ["export 2.CSV", "export 10.csv"])
        XCTAssertEqual(FilesHere.find("json", in: folder).map(\.lastPathComponent), ["backup.json"])
        XCTAssertEqual(FilesHere.find("csv", in: folder.appendingPathComponent("none")), [])
    }
}
