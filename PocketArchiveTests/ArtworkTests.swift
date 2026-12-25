import XCTest
import SQLite3
@testable import PocketArchive

private func art(_ id: Int, dex: Int = 0, look: Int = 0, credit: String? = nil, set: String = "s", kind: ArtQuery.Kind = .pokemon, cut: Bool = true, sure: Bool = true) -> Art {
    var a = Art(id: id, key: "p\(id)", card: Card(id: "english/\(set)/\(id)", setID: "english/\(set)", language: .en, name: "Card \(dex == 0 ? id : dex)", englishName: "Card \(dex == 0 ? id : dex)", number: "\(id)", rarity: nil, cardType: nil,
                                                 credit: credit, paintingID: "p\(id)", defaultVariant: nil, imageID: "i\(id)", imageVariant: nil, imageExact: true),
                look: look, dex: dex, light: 0.6, vivid: 0.4, printings: 1, kind: kind, crop: cut ? Crop(x: 0.1, y: 0.1, w: 0.8, h: 0.4) : nil)
    a.sure = sure
    return a
}

/// Which illustrations the blind gallery shows, and in what order the others come.
final class BlindRoundTests: XCTestCase {
    func testNothingDecidedComesUpAgain() {
        let all = [art(1), art(2, look: 7), art(3, look: 7), art(4, cut: false), art(5, kind: .items), art(6, kind: .people)]
        XCTAssertEqual(BlindRound.pool(all, kind: .all, decided: []).map(\.id), [1, 2, 3, 6], "only what can be shown without its name, and no plain items unless asked for")
        XCTAssertEqual(BlindRound.pool(all, kind: .all, decided: ["p2"]).map(\.id), [1, 6], "nor one that looks nearly the same")
        XCTAssertEqual(BlindRound.pool(all.filter { $0.kind == .items }, kind: .items, decided: []).map(\.id), [5])
        XCTAssertEqual(BlindRound.pool(all, kind: .all, decided: Set(all.map(\.key))), [])
    }

    func testARoundIsVaried() {
        let all = (0..<400).map { art($0, dex: $0 % 40 + 1, look: $0 % 7 == 0 ? $0 % 21 + 1 : 0, credit: "Artist \($0 % 60)") }
        for seed in 0..<50 {
            var rng = SeededGenerator(seed)
            let r = BlindRound.draw(all, using: &rng)
            XCTAssertEqual(r.count, 10); XCTAssertEqual(Set(r.map(\.id)).count, 10); XCTAssertEqual(Set(r.map(\.dex)).count, 10, "no Pokémon twice"); XCTAssertEqual(Set(r.map(\.card.credit)).count, 10, "no artist twice")
            XCTAssertLessThanOrEqual(Dictionary(grouping: r.filter { $0.look != 0 }, by: \.look).values.map(\.count).max() ?? 0, 1)
        }
    }

    func testEveryIllustrationIsAsLikelyAsAnyOther() {
        var seen = [Int](repeating: 0, count: 50), rng = SeededGenerator(3)
        let all = (0..<50).map { art($0) }
        for _ in 0..<4000 { for a in BlindRound.draw(all, using: &rng) { seen[a.id] += 1 } }
        XCTAssertEqual(seen.reduce(0, +), 40_000); XCTAssertGreaterThan(seen.min()!, 680); XCTAssertLessThan(seen.max()!, 920)
    }

    func testASmallChoiceMayRepeatAPokemonButNeverAPicture() {
        var rng = SeededGenerator(1)
        XCTAssertEqual(Set(BlindRound.draw((0..<6).map { art($0, dex: 25) }, using: &rng).map(\.id)), Set(0..<6))
        XCTAssertEqual(BlindRound.draw((0..<6).map { art($0, look: 4) }, using: &rng).count, 1, "six near-copies are one picture")
        XCTAssertEqual(BlindRound.draw([], using: &rng), [])
    }

    func testAVariedOrderHasEverythingOnceAndNoRuns() {
        // Thirty Pikachu in a row, then others: what a plain sort by match would give.
        let arts = (0..<30).map { art($0, dex: 25, credit: "A", set: "x") } + (30..<200).map { art($0, dex: $0, credit: "B\($0 % 9)", set: "y\($0 % 5)") }
        let v = Variety.order(arts)
        XCTAssertEqual(v.map(\.id).sorted(), Array(0..<200)); XCTAssertEqual(v, Variety.order(arts), "the same when you come back")
        let first = v.prefix(24); XCTAssertLessThanOrEqual(first.filter { $0.dex == 25 }.count, 4)
        XCTAssertFalse(zip(v.prefix(150), v.prefix(150).dropFirst()).contains { $0.dex == $1.dex })
        let copies = Variety.order((0..<40).map { art($0, dex: $0 + 1, look: $0 < 5 ? 9 : 0) })
        XCTAssertEqual(copies.prefix(30).filter { $0.look == 9 }.count, 1, "near-copies wait at the back")
        let things = Variety.order((0..<60).map { art($0, dex: $0 % 3 == 0 ? 0 : $0, kind: $0 % 3 == 0 ? .items : .pokemon) })
        XCTAssertLessThanOrEqual(things.prefix(30).filter { $0.kind == .items }.count, 4, "drawings of items are spread out")
        let mixed = Variety.sorted((0..<20).map { art($0, dex: $0 + 1, sure: $0 % 2 == 0) }, by: .varied) { _ in "" }
        XCTAssertEqual(mixed.map(\.sure), Array(repeating: true, count: 10) + Array(repeating: false, count: 10), "less certain ones never come first")
    }

    /// As many as the whole catalog has.
    func testAVariedOrderOfEverythingIsQuick() {
        let arts = (0..<20_000).map { art($0, dex: $0 % 1025 + 1, credit: "A\($0 % 300)", set: "\($0 % 200)") }, start = Date()
        XCTAssertEqual(Variety.order(arts).count, 20_000)
        print("SAY varied order of 20,000: \(Int(Date().timeIntervalSince(start) * 1000)) ms")
    }
}

/// Searching by what an illustration shows, on a small catalog made for it.
final class ArtStoreTests: XCTestCase {
    private var folder: URL!
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("arts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    /// The tables as pipeline/artwork_tables.py writes them.
    private static let artwork = """
        CREATE TABLE arts(id INTEGER PRIMARY KEY, key TEXT NOT NULL, look INTEGER NOT NULL, dex INTEGER NOT NULL, light INTEGER NOT NULL, vivid INTEGER NOT NULL, printings INTEGER NOT NULL, kind TEXT NOT NULL, en TEXT, ja TEXT, palette TEXT, near TEXT);
        CREATE TABLE art_crops(card TEXT PRIMARY KEY, x INTEGER NOT NULL, y INTEGER NOT NULL, w INTEGER NOT NULL, h INTEGER NOT NULL) WITHOUT ROWID;
        CREATE TABLE art_tags(tag TEXT NOT NULL, art INTEGER NOT NULL, score REAL NOT NULL, sure INTEGER NOT NULL, PRIMARY KEY(tag, art)) WITHOUT ROWID;
        CREATE TABLE art_colors(color TEXT NOT NULL, art INTEGER NOT NULL, share REAL NOT NULL, main INTEGER NOT NULL, PRIMARY KEY(color, art)) WITHOUT ROWID;
        CREATE TABLE art_color_info(color TEXT PRIMARY KEY, cover_en TEXT, cover_ja TEXT) WITHOUT ROWID;
        CREATE TABLE art_scenes(tag TEXT PRIMARY KEY, grp TEXT NOT NULL, label TEXT NOT NULL, precision REAL, cover_en TEXT, cover_ja TEXT, sort INTEGER NOT NULL) WITHOUT ROWID;
        INSERT INTO arts VALUES(1,'surf',0,25,80,30,3,'pokemon','english/a/1','japanese/a/1','6FBDF2:60 F1E3C2:40','3 2 5');
        INSERT INTO arts VALUES(2,'dive',0,7,40,55,1,'pokemon','english/a/2',NULL,'2E66D9:90 1B1B20:10','1');
        INSERT INTO arts VALUES(3,'shore',0,8,60,30,1,'pokemon',NULL,'japanese/a/3','6FBDF2:50 2E66D9:50','1 2');
        INSERT INTO arts VALUES(4,'water',0,0,60,60,1,'energy','english/a/4',NULL,'2E66D9:100',NULL);
        INSERT INTO arts VALUES(5,'c:english/a/5',0,0,75,20,1,'items','english/a/5',NULL,'F1E3C2:100','1');
        INSERT INTO art_crops VALUES('english/a/1',100,120,800,400),('japanese/a/1',90,110,820,420),('english/a/2',0,0,1000,1000);
        INSERT INTO art_tags VALUES('beach',1,0.9,1),('beach',3,0.95,1),('beach',2,0.99,0),('sea',2,0.9,1),('sea',1,0.7,1);
        INSERT INTO art_colors VALUES('sky',1,0.6,1),('cream',1,0.4,1),('blue',2,0.9,1),('black',2,0.1,0),('sky',3,0.5,1),('blue',3,0.5,1),('blue',4,1,1),('cream',5,1,1);
        INSERT INTO art_color_info VALUES('sky','english/a/1','japanese/a/3'),('blue','english/a/2',NULL);
        INSERT INTO art_scenes VALUES('beach','place','Beach',0.95,'english/a/1','japanese/a/3',1),('sea','place','Open sea',0.92,'english/a/2',NULL,2),('moon','sky','Moon',0.9,NULL,NULL,3);
        """
    private static let catalog = """
        CREATE TABLE meta(key TEXT, value TEXT);
        CREATE TABLE sets(id TEXT PRIMARY KEY, language TEXT, name TEXT, english_name TEXT, era_id TEXT, era_name TEXT, type TEXT, printed_total INTEGER, card_count INTEGER, released TEXT, code TEXT, sort INTEGER);
        CREATE TABLE cards(id TEXT PRIMARY KEY, set_id TEXT, language TEXT, name TEXT, english_name TEXT, number TEXT, rarity TEXT, card_type TEXT, credit TEXT, painting_id TEXT, default_variant TEXT, released_sort TEXT, image_id TEXT, image_variant TEXT, image_exact INTEGER, sort INTEGER);
        CREATE TABLE species(dex INTEGER PRIMARY KEY, name_en TEXT, name_ja TEXT, generation INTEGER, category TEXT, types TEXT, family_id TEXT, evolves_from INTEGER, height_dm INTEGER, weight_hg INTEGER, artwork TEXT);
        CREATE TABLE pieces(card_id TEXT, format TEXT, position INTEGER, group_key TEXT);
        CREATE TABLE card_colors(card_id TEXT, color TEXT, weight REAL);
        CREATE TABLE palettes(card_id TEXT, rank INTEGER, rgb TEXT, weight REAL);
        INSERT INTO sets VALUES('english/a','en','A','A',NULL,NULL,NULL,5,5,'2020-01-01',NULL,1),('japanese/a','ja','A','A',NULL,NULL,NULL,3,3,'2019-01-01',NULL,2);
        INSERT INTO species VALUES(25,'Pikachu','',1,'','electric','pichu',172,4,60,NULL),(172,'Pichu','',2,'','electric','pichu',NULL,3,20,NULL),(7,'Squirtle','',1,'','water','squirtle',NULL,5,90,NULL),(8,'Wartortle','',1,'','water','squirtle',7,10,225,NULL);
        INSERT INTO pieces VALUES('english/a/2','legend',1,'sea'),('japanese/a/3','legend',2,'sea');
        INSERT INTO card_colors VALUES('english/a/1','pink',0.9);
        INSERT INTO palettes VALUES('english/a/1',0,'FF00AA',0.9);
        """ + [("english/a/1", "surf"), ("english/a/2", "dive"), ("english/a/4", "water"), ("english/a/5", nil), ("english/a/6", "surf"), ("japanese/a/1", "surf"), ("japanese/a/3", "shore")].map { id, painting in
            "INSERT INTO cards VALUES('\(id)','\(id.dropLast(2))','\(id.hasPrefix("e") ? "en" : "ja")','N\(id.last!)','N\(id.last!)','\(id.last!)','Common','pokemon','Artist',\(painting.map { "'\($0)'" } ?? "NULL"),'normal','2020','img-\(id)','normal',1,\(id.last!));"
        }.joined()

    private func file(_ name: String, _ sql: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK); defer { sqlite3_close(db) }
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK, String(cString: sqlite3_errmsg(db)))
        return url
    }
    private func store() throws -> CatalogStore { _ = try file("catalog.sqlite", Self.catalog + Self.artwork); return try CatalogStore(root: folder, artwork: nil) }

    func testOneEntryForAnArtworkHoweverOftenItWasPrinted() throws {
        let s = try store()
        XCTAssertEqual(s.arts(ArtQuery(names: ["beach"]), scope: .both).map(\.card.id), ["japanese/a/3", "english/a/1"], "strongest first; three printings of one picture are one entry")
        XCTAssertEqual(s.arts(ArtQuery(names: ["beach"]), scope: .en).map(\.card.id), ["english/a/1"])
        XCTAssertEqual(s.arts(ArtQuery(names: ["beach"]), scope: .ja).map(\.card.id), ["japanese/a/3", "japanese/a/1"], "shown on a card of the language asked for")
        let surf = try XCTUnwrap(s.art(key: "surf"))
        XCTAssertEqual(surf.printings, 3); XCTAssertEqual(s.printings(of: [surf], scope: .both).map(\.id).sorted(), ["english/a/1", "english/a/6", "japanese/a/1"]); XCTAssertEqual(s.printings(of: [surf], scope: .ja).map(\.id), ["japanese/a/1"])
        XCTAssertEqual(s.printings(of: [try XCTUnwrap(s.art(key: "c:english/a/5"))], scope: .both).map(\.id), ["english/a/5"], "a card whose painting has no name stands for itself")
    }

    func testLessCertainOnesOnlyWhenAskedForAndAlwaysAfterTheOthers() throws {
        let s = try store(), wider = s.arts(ArtQuery(names: ["beach"]), scope: .both, wider: true)
        XCTAssertEqual(wider.map(\.id), [3, 1, 2]); XCTAssertEqual(wider.map(\.sure), [true, true, false])
        XCTAssertEqual(s.artScenes(.both).map(\.id), ["beach", "sea"], "a scene without artwork isn't offered"); XCTAssertEqual(s.artScenes(.both).map(\.count), [2, 2]); XCTAssertEqual(s.artScenes(.ja).map(\.count), [2, 1])
        XCTAssertEqual(s.artScenes(.ja).first?.cover, "japanese/a/3")
        XCTAssertEqual(s.artScenes(of: try XCTUnwrap(s.card("english/a/2"))).map(\.label), ["Open sea"], "what is uncertain isn't said about a card")
    }

    func testColorsAndScenesNarrowTogether() throws {
        let s = try store()
        XCTAssertEqual(s.arts(ArtQuery(names: ["sky"]), scope: .both).map(\.id), [1, 3])
        XCTAssertEqual(s.arts(ArtQuery(names: ["black"]), scope: .both), [], "a color alone has to carry the picture")
        XCTAssertEqual(s.arts(ArtQuery(names: ["blue", "black"]), scope: .both).map(\.id), [2], "two together each have to be there")
        XCTAssertEqual(s.arts(ArtQuery(names: ["beach", "blue"]), scope: .both).map(\.id), [3])
        XCTAssertEqual(s.arts(ArtQuery(scenes: ["sea"], tone: .pastel), scope: .both).map(\.id), [1]); XCTAssertEqual(s.arts(ArtQuery(scenes: ["sea"], tone: .dark), scope: .both).map(\.id), [2]); XCTAssertEqual(s.arts(ArtQuery(scenes: ["sea"], tone: .vivid), scope: .both).map(\.id), [2])
    }

    func testEnergyCardsHaveTheirOwnPlace() throws {
        let s = try store()
        XCTAssertFalse(s.arts(ArtQuery(names: ["blue"]), scope: .both).contains { $0.kind == .energy })
        XCTAssertEqual(s.arts(ArtQuery(colors: ["blue"], kind: .energy), scope: .both).map(\.card.id), ["english/a/4"])
        XCTAssertEqual(s.arts(ArtQuery(kind: .items), scope: .en).map(\.id), [5]); XCTAssertEqual(s.artCount(.both).all, 4); XCTAssertEqual(s.artCount(.en).clean, 2)
    }

    func testTheNumberOnATileIsWhatItsPageShows() throws {
        let s = try store()
        for scope in LanguageScope.allCases {
            for x in s.artScenes(scope) { XCTAssertEqual(x.count, s.arts(ArtQuery(scenes: [x.id]), scope: scope).count, "\(x.id), \(scope)") }
            for x in s.artColors(scope) { XCTAssertEqual(x.count, s.arts(ArtQuery(colors: [x.color.rawValue]), scope: scope).count, "\(x.color), \(scope)") }
            for q in [ArtQuery(), ArtQuery(names: ["beach"]), ArtQuery(names: ["blue", "black"]), ArtQuery(scenes: ["sea"], tone: .dark), ArtQuery(colors: ["blue"], kind: .energy)] {
                for wider in [false, true] { XCTAssertEqual(s.count(q, scope: scope, wider: wider), s.arts(q, scope: scope, wider: wider).count, "\(q), \(scope), \(wider)") }
            }
            let covers = s.artCovers(scope), there = Set(s.artScenes(scope).compactMap(\.cover))
            XCTAssertTrue(there.isSubset(of: covers.scenes.map(\.card)), "Home shows the same covers")
        }
    }

    func testACardsOwnPicture() throws {
        let s = try store(), pikachu = try XCTUnwrap(s.card("english/a/6"))
        XCTAssertEqual(s.colors(of: pikachu).map(\.hex), ["6FBDF2", "F1E3C2"], "another printing of the same artwork has the same colors"); XCTAssertEqual(s.mainColors(of: pikachu), [.sky, .cream])
        XCTAssertNil(s.crop(pikachu), "never the place of the picture on another card")
        XCTAssertEqual(s.crop(try XCTUnwrap(s.card("japanese/a/1")))?.x, 0.09)
        XCTAssertEqual(s.lookalikes(of: pikachu).map(\.id), [3, 2, 5]); XCTAssertEqual(s.lookalikes(of: pikachu, scope: .en, limit: 1).map(\.id), [2])
        XCTAssertEqual(s.arts(keys: ["dive", "nothing", "surf"]).map(\.id), [2, 1])
    }

    func testWhatTheComposerKnows() throws {
        let s = try store(), refs = ["english/a/2", "japanese/a/3", "english/a/1"].map { PocketRef(kind: .printing, cardID: $0, variantID: "normal") }
        let c = s.spreadCards(refs) { $0.cardID == "english/a/1" }
        XCTAssertEqual(c.map(\.ref), refs); XCTAssertEqual(c.map(\.owned), [false, false, true]); XCTAssertEqual(c.map(\.family), ["squirtle", "squirtle", "pichu"]); XCTAssertEqual(c.map(\.before), [[], [7], [172]], "what each evolves from")
        XCTAssertEqual(c.map { $0.piece?.position }, [1, 2, nil]); XCTAssertEqual(c[0].piece?.count, 2); XCTAssertEqual(c[0].fullArt, true); XCTAssertEqual(c[2].fullArt, false)
        XCTAssertEqual(c[0].tones.map(\.share), [0.9, 0.1]); XCTAssertEqual(SpreadPlanner.blocks(c).count, 1); XCTAssertEqual(SpreadPlanner.lines(c).count, 0, "the parts of one picture stay a picture")
    }

    /// Packs already on the phone know nothing about illustrations; the file that comes with the app does.
    func testArtworkComesFromTheAppWhenThePackHasNone() throws {
        _ = try file("catalog.sqlite", Self.catalog)
        let without = try CatalogStore(root: folder, artwork: nil), card = try XCTUnwrap(without.card("english/a/1"))
        XCTAssertFalse(without.knowsArtwork); XCTAssertEqual(without.arts(ArtQuery(names: ["beach"]), scope: .both), []); XCTAssertNil(without.crop(card)); XCTAssertEqual(without.artCount(.both).all, 0)
        XCTAssertEqual(without.mainColors(of: card), [.pink], "the pack's own colors, as before"); XCTAssertEqual(without.colors(of: card).map(\.hex), ["FF00AA"])
        let with = try CatalogStore(root: folder, artwork: try file("artwork.sqlite", Self.artwork))
        XCTAssertTrue(with.knowsArtwork); XCTAssertEqual(with.arts(ArtQuery(names: ["beach"]), scope: .en).map(\.card.id), ["english/a/1"]); XCTAssertEqual(with.mainColors(of: card), [.sky, .cream])
        XCTAssertEqual(with.spreadCards([PocketRef(kind: .printing, cardID: card.id)]) { _ in false }.first?.tones.count, 2)
    }

    func testAPackThatKnowsItsArtworkWinsOverTheApp() throws {
        _ = try file("catalog.sqlite", Self.catalog + Self.artwork.replacingOccurrences(of: "'beach'", with: "'coast'"))
        let s = try CatalogStore(root: folder, artwork: try file("artwork.sqlite", Self.artwork))
        XCTAssertEqual(s.artScenes(.both).map(\.id), ["coast", "sea"])
    }

    func testAnArtworkWhoseCardIsNotInThePackIsLeftOut() throws {
        _ = try file("catalog.sqlite", Self.catalog + "DELETE FROM cards WHERE id='japanese/a/3';")
        let s = try CatalogStore(root: folder, artwork: try file("artwork.sqlite", Self.artwork))
        XCTAssertEqual(s.arts(ArtQuery(names: ["beach"]), scope: .both).map(\.id), [1])
    }

    /// A page with a whole collection on it asks for the same cards every time it is drawn.
    func testSetsByReleaseAndCardsAsOnTheSetsPage() throws {
        let s = try store(), ids = ["english/a/6", "english/a/2", "japanese/a/3", "english/a/1", "nobody/knows/1", "japanese/a/1"]
        let places = s.shelfPlaces(ids)
        XCTAssertNil(places["nobody/knows/1"]); XCTAssertEqual(places.count, 5)
        XCTAssertEqual(places.keys.sorted { places[$0]! < places[$1]! }, s.cards(inSet: "japanese/a").map(\.id) + s.cards(inSet: "english/a").map(\.id).filter(ids.contains), "the Japanese set came out first")
    }

    func testCardsComeOnceAndInTheOrderAskedForAlsoWhenTheyAreRemembered() throws {
        let s = try store(), ids = ["japanese/a/1", "gone", "english/a/5", "japanese/a/1", "english/a/1"], first = s.cards(ids: ids)
        XCTAssertEqual(first.map(\.id), ["japanese/a/1", "english/a/5", "english/a/1"])
        XCTAssertEqual(s.cards(ids: ids), first)
        XCTAssertEqual(s.cards(ids: ["english/a/2"] + ids).map(\.id), ["english/a/2"] + first.map(\.id), "known and new ones together")
        XCTAssertEqual(s.card("english/a/1"), first.last); XCTAssertNil(s.card("gone")); XCTAssertEqual(s.cards(ids: []), [])
        XCTAssertEqual(s.cards(inSet: "english/a").first { $0.id == "english/a/1" }, first.last)
    }

    /// Drawing a page has its own way into the catalog.
    func testALongQuestionInTheBackgroundHoldsUpNoPage() throws {
        let s = try store(), begun = DispatchSemaphore(value: 0), go = DispatchSemaphore(value: 0), over = expectation(description: "the long question is over")
        DispatchQueue.global().async {
            _ = try? s.db.query("SELECT 1") { _ in begun.signal(); XCTAssertEqual(go.wait(timeout: .now() + 10), .success, "the page waited for it") }
            over.fulfill()
        }
        begun.wait()
        XCTAssertTrue(Thread.isMainThread); XCTAssertEqual(s.card("english/a/1")?.id, "english/a/1")
        go.signal(); wait(for: [over], timeout: 20)
    }

    func testAFanShowsDifferentPictures() {
        func card(_ n: Int, _ painting: String?, picture: Bool = true, type: String = "pokemon") -> Card {
            Card(id: "english/a/\(n)", setID: "english/a", language: .en, name: "\(n)", englishName: "\(n)", number: "\(n)", rarity: nil, cardType: type, credit: nil, paintingID: painting,
                 defaultVariant: nil, imageID: "\(n)", imageVariant: nil, imageExact: picture)
        }
        func numbers(_ c: [Card]) -> [Int] { c.compactMap { Int($0.name) } }
        XCTAssertEqual(numbers([card(1, "p"), card(2, "p"), card(3, "q"), card(4, "e", type: "energy"), card(5, nil, picture: false), card(6, nil), card(7, "r")].faces()), [1, 3, 6], "one printing of each artwork")
        XCTAssertEqual(numbers([card(1, "p", picture: false), card(2, "e", type: "energy"), card(3, "p"), card(4, "e", type: "energy")].faces()), [3, 2], "no artwork twice, and an Energy card only for want of others")
        XCTAssertEqual(numbers([card(1, nil, picture: false), card(2, nil, picture: false)].faces()), [1, 2]); XCTAssertEqual([Card]().faces(), [])
    }

    func testNamesOfWhatWasAskedFor() {
        XCTAssertEqual(ArtQuery(names: ["beach", "sky", "moon"]), ArtQuery(scenes: ["beach", "moon"], colors: ["sky"]))
        XCTAssertEqual(ArtQuery(scenes: ["beach"], colors: ["blue"], tone: .vivid).title { _ in "Beach" }, "Beach, blue, vivid"); XCTAssertEqual(ArtQuery().title { _ in nil }, "All artwork")
    }
}
