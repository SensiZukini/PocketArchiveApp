import SQLite3
import XCTest
import CryptoKit
@testable import PocketArchive

final class GateTests: XCTestCase {
    func gate(_ s: String, _ on: Bool) -> Gate { Gate(section: s, enabled: on, reason: "", evidence: "") }

    func testDefaultGatesAreClosedAndRemoveEveryCatalogEntryPoint() {
        let g = FeatureGates.closed
        for f in Feature.allCases { XCTAssertFalse(g.isOpen(f), "\(f) must default closed") }
        XCTAssertEqual(AppTab.visible(g), [.explore, .binders, .profile])
        XCTAssertEqual(ExploreEntry.visible(g), [.finishGuide, .about])
        XCTAssertEqual(BinderTemplate.visible(g), [.blank, .portfolio, .wishlist])
        XCTAssertFalse(Route.card("x").allowed(g))
        XCTAssertFalse(Route.species(6).allowed(g))
        XCTAssertFalse(Route.era("english/xy").allowed(g))
        XCTAssertTrue(Route.binders.allowed(g))
        XCTAssertTrue(Route.collection.allowed(g), "your own records open without a catalog")
        XCTAssertTrue(Route.lists.allowed(g))
    }

    func testBottomBarWithAFullCatalog() {
        let g = FeatureGates(catalogGates: ["catalog", "pokedex", "artists"].map { gate($0, true) })
        XCTAssertEqual(AppTab.visible(g), [.explore, .pokedex, .artists, .binders, .profile])
        XCTAssertEqual(AppTab.visible(g).map(\.title), ["Home", "Pokédex", "Artists", "Portfolios", "Profile"])
    }

    func testClosedScannerAndArtistsRemoveEntryPoints() {
        let g = FeatureGates(catalogGates: [gate("catalog", true)])
        XCTAssertFalse(g.isOpen(.scanner), "no camera button on Home or in the collection")
        XCTAssertTrue(AppTab.visible(g).contains(.binders), "Binder Studio always keeps its tab")
        XCTAssertFalse(AppTab.visible(g).contains(.artists))
        XCTAssertFalse(AppTab.visible(g).contains(.pokedex))
        XCTAssertTrue(ExploreEntry.visible(g).contains(.eras))
        XCTAssertFalse(Route.artist("ken-sugimori").allowed(g))
        XCTAssertFalse(Route.page(.artists).allowed(g))
        for e in [ExploreEntry.museum, .palette, .artwork, .discover] { XCTAssertFalse(ExploreEntry.visible(g).contains(e)) }
        XCTAssertFalse(Route.familyTree("x").allowed(g))
        XCTAssertFalse(Route.distribution("x").allowed(g))
        XCTAssertTrue(Route.page(.stats).allowed(g))
    }

    func testOpenGatesShowTheirSections() {
        let g = FeatureGates(catalogGates: ["catalog", "artists", "cameos", "history_museum", "palette_search", "visual_similarity", "family_tree"].map { gate($0, true) })
        for e in [ExploreEntry.cameos, .museum, .palette, .discover] { XCTAssertTrue(ExploreEntry.visible(g).contains(e), "\(e)") }
        XCTAssertFalse(ExploreEntry.visible(g).contains(.artwork))
        XCTAssertTrue(Route.familyTree("x").allowed(g))
        XCTAssertTrue(BinderTemplate.visible(g).contains(.artist))
    }

    func testClosedCameoAndConnectingRemoveEntriesAndRoutes() {
        let g = FeatureGates(catalogGates: [gate("catalog", true), gate("pokedex", true)])
        XCTAssertFalse(ExploreEntry.visible(g).contains(.connectingArt))
        XCTAssertFalse(BinderTemplate.visible(g).contains(.cameo))
        XCTAssertFalse(BinderTemplate.visible(g).contains(.connecting))
        XCTAssertFalse(Route.cameos(133).allowed(g))
        XCTAssertFalse(Route.connecting("x").allowed(g))
        XCTAssertTrue(Route.species(133).allowed(g))
    }

    func testDependentGatesNeverOpenWithoutCatalog() {
        let g = FeatureGates(catalogGates: [gate("pokedex", true), gate("scanner", true), gate("artists", true)])
        XCTAssertTrue(g.open.isEmpty)
    }

    func testFixtureNeverOpensReleaseGates() {
        let g = FeatureGates(catalogGates: [gate("catalog", true), gate("scanner", true)], isFixture: true, uiTestingFixturePreview: false)
        XCTAssertTrue(g.open.isEmpty, "a fixture catalog is never a release catalog")
        let preview = FeatureGates(catalogGates: [], isFixture: true, uiTestingFixturePreview: true)
        XCTAssertFalse(preview.isOpen(.scanner), "no scanner model ships with the fixture")
        XCTAssertTrue(preview.isOpen(.cameos), "UI tests preview built sections on the fixture")
    }

    func testRouteParsing() {
        XCTAssertEqual(Route.parse("species:6"), .species(6))
        XCTAssertEqual(Route.parse("cameos:133"), .cameos(133))
        XCTAssertEqual(Route.parse("artist:Ken Sugimori"), .artist("Ken Sugimori"))
        XCTAssertEqual(Route.parse("binders"), .binders)
        XCTAssertEqual(Route.parse("page:museum"), .page(.museum))
        XCTAssertEqual(Route.parse("familyTree:english/base-set/4"), .familyTree("english/base-set/4"))
        XCTAssertEqual(Route.parse("era:japanese/xy"), .era("japanese/xy"))
        XCTAssertEqual(Route.parse("collection"), .collection)
        XCTAssertEqual(Route.parse("lists"), .lists)
        XCTAssertNil(Route.parse("era"))
        XCTAssertNil(Route.parse("page:nope"))
        XCTAssertNil(Route.parse("nonsense"))
    }
}

final class FixtureCatalogTests: XCTestCase {
    var store: CatalogStore!

    override func setUpWithError() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite"), "fixture bundled in app")
        store = try CatalogStore(root: url.deletingLastPathComponent())
    }

    func testFixtureIsFlaggedAndHasNoImages() {
        XCTAssertTrue(store.isFixture)
        XCTAssertNil(store.imageURL("anything"))
        XCTAssertTrue(store.gates().allSatisfy { !$0.enabled }, "fixture gates are all closed")
    }

    func testMasterSetsCountWhatTheirPagesShow() throws {
        let owned = Owned([Holding(cardID: "english/base-set/4", variantID: "unlimited-holo"), Holding(cardID: "japanese/expansion-pack-base-set/no-006", variantID: nil), Holding(cardID: "not/a/card", variantID: nil)], catalog: store)
        let mine = Collected(owned: owned, catalog: store)
        for scope in LanguageScope.allCases {
            let all = store.masterSets(owned, Counting(), scope: scope)
            XCTAssertFalse(all.isEmpty)
            XCTAssertEqual(all.map(\.id), all.map(\.id).sorted(), "in the order of their numbers")
            for s in all {
                let page = mine.tally(store.cards(species: s.id, scope: scope))
                XCTAssertEqual(s.total, page.total, s.species.nameEN); XCTAssertEqual(s.have, page.have, s.species.nameEN)
            }
        }
    }

    func testCanonicalIdentityAndEnglishFirstNames() throws {
        let c = try XCTUnwrap(store.card("english/base-set/4"))
        XCTAssertEqual(c.englishName, "Charizard")
        let ja = try XCTUnwrap(store.card("japanese/expansion-pack-base-set/no-006"))
        XCTAssertEqual(ja.title, "Charizard", "English name first")
        XCTAssertEqual(ja.subtitle, "リザードン", "Japanese printed name beneath")
    }

    func testSearchEnglishJapaneseAndNumber() {
        XCTAssertTrue(store.search("Charizard", scope: .en).contains { $0.id == "english/base-set/4" })
        XCTAssertTrue(store.search("リザードン", scope: .ja).contains { $0.language == .ja })
        XCTAssertTrue(store.search("リザ", scope: .ja).contains { $0.language == .ja }, "short Japanese query falls back to substring")
        XCTAssertFalse(store.search("Charizard", scope: .ja).contains { $0.language == .en }, "scope filters language")
    }

    func testVariantsAreDocumentedNotCrossProduct() {
        let vs = store.variants(card: "english/base-set/4").map(\.variantID)
        XCTAssertTrue(vs.contains("unlimited-holo"))
        XCTAssertTrue(vs.contains("first-edition-holo"))
        XCTAssertFalse(vs.contains { $0.contains("reverse") }, "Base Set Charizard has no reverse holo variant")
    }

    func testSpeciesAndArtwork() {
        XCTAssertEqual(store.allSpecies().count, 1025)
        XCTAssertFalse(store.cards(species: 6, scope: .both).isEmpty)
    }

    /// Four names the owner doesn't want among the illustrators. Their cards stay.
    func testSomeCreditsAreNoIllustrators() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("credits-\(UUID().uuidString)"), file = folder.appendingPathComponent("catalog.sqlite")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.copyItem(at: store.rootURL.appendingPathComponent("catalog.sqlite"), to: file)
        let all = store.artistDirectory(scope: .both), out = try XCTUnwrap(all.last), cards = store.cards(artist: out.id, scope: .both).map(\.id)
        XCTAssertFalse(cards.isEmpty)
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(file.path, &db), SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db, "UPDATE artists SET name='nijimaarc' WHERE id='\(out.id)'; UPDATE cards SET credit='nijimaarc' WHERE id='\(cards[0])'", nil, nil, nil), SQLITE_OK)
        sqlite3_close(db)
        let changed = try CatalogStore(root: folder)
        XCTAssertEqual(changed.artistDirectory(scope: .both).map(\.id).sorted(), all.map(\.id).filter { $0 != out.id }.sorted())
        XCTAssertFalse(changed.artists(scope: .both).contains { $0.id == out.id })
        XCTAssertFalse(changed.artists(ofCard: cards[0]).contains { $0.id == out.id })
        let card = try XCTUnwrap(changed.card(cards[0]))
        XCTAssertNil(card.credit); XCTAssertFalse(card.title.isEmpty)
        XCTAssertEqual(["11_natto", "konoha_miqo", "nijimaarc", "yuta2924", "Ken Sugimori", nil].map(CatalogStore.credit), [nil, nil, nil, nil, "Ken Sugimori", nil])
    }

    func testSetProgressFollowsTheCollection() throws {
        let base = store.cards(inSet: "english/base-set").map(\.id)
        func progress(_ cards: [String]) -> [SetProgress] {
            store.progress(Owned(cards.map { Holding(cardID: $0, variantID: store.variants(card: $0).first?.variantID) }, catalog: store), Counting())
        }
        let one = try XCTUnwrap(progress([base[0]]).first)
        XCTAssertEqual(one.have, 1); XCTAssertEqual(one.cards, 1)
        XCTAssertEqual(one.total, base.reduce(0) { $0 + store.variants(card: $1).count })
        XCTAssertEqual(progress([base[0], base[1]]).first?.have, 2, "a kept answer must not outlive the collection it was for")
        XCTAssertEqual(progress([base[0]]).first?.have, 1)
        XCTAssertTrue(progress([]).isEmpty)
    }

    func testKeptAnswersStaySeparatePerScope() {
        XCTAssertTrue(store.featured(scope: .en, day: 1).allSatisfy { $0.language == .en })
        XCTAssertTrue(store.featured(scope: .ja, day: 1).allSatisfy { $0.language == .ja })
        XCTAssertNotEqual(store.artistDirectory(scope: .en).map(\.cardCount), store.artistDirectory(scope: .both).map(\.cardCount))
        XCTAssertEqual(store.allSpecies().map(\.dex), Array(1...1025))
    }

    /// Language → era → set: nothing may fall out on the way.
    func testErasHoldEverySetOfTheirLanguageOnce() throws {
        for lang in CatalogLanguage.allCases {
            let eras = store.eras(lang)
            XCTAssertFalse(eras.isEmpty)
            let listed = eras.flatMap { store.sets(era: $0.id) }
            XCTAssertEqual(listed.map(\.id).sorted(), store.sets(language: lang).map(\.id).sorted())
            XCTAssertTrue(listed.allSatisfy { $0.language == lang })
            for e in eras {
                XCTAssertEqual(store.sets(era: e.id).count, e.setCount)
                XCTAssertEqual(store.era(e.id), e)
                let grouped = SetGroup.allCases.flatMap { g in store.sets(era: e.id).filter { SetGroup(type: $0.type) == g } }
                XCTAssertEqual(grouped.count, e.setCount, "every set has a group on the era's page")
            }
        }
        XCTAssertNil(store.era("english/no-such-era"))
        XCTAssertEqual(SetGroup(type: nil), .more)
        XCTAssertEqual(SetGroup(type: "something new"), .more)
    }

    func testErasFollowTheirOwnLanguage() throws {
        XCTAssertEqual(store.eras(.en).map(\.title), ["Original Series", "Black & White", "Scarlet & Violet"])
        let sv = try XCTUnwrap(store.eras(.ja).last)
        XCTAssertEqual(sv.title, "Scarlet & Violet")
        XCTAssertEqual(sv.subtitle, "スカーレット＆バイオレット")
        XCTAssertEqual(sv.years, "2023")
        XCTAssertNil(store.eraLogoURLs(sv.id).first, "the fixture asks for no logos")
        XCTAssertNotNil(store.eraCard(sv.id))
        // A logo is only ever borrowed from a set of the same language.
        for (era, sets) in EraBook.logoSets {
            XCTAssertTrue((1...2).contains(sets.count), era)
            for s in sets { XCTAssertEqual(era.split(separator: "/").first, s.split(separator: "/").first, era) }
        }
        XCTAssertEqual(EraBook.logoSets.count, 31, "15 English and 16 Japanese eras")
        for lang in CatalogLanguage.allCases { for e in store.eras(lang) { XCTAssertNotNil(EraBook.logoSets[e.id], e.id) } }
    }

    /// The source has these two pictures the wrong way round; a corrected source must not be swapped again.
    func testMisfiledLogosGoToTheRightSet() {
        let brave = "japanese/mega-brave", symphonia = "japanese/mega-symphonia"
        XCTAssertEqual(EraBook.logoHolder(of: brave, file: "2a60f1bfdc8eee93b42109f3c700bb52"), symphonia)
        XCTAssertEqual(EraBook.logoHolder(of: symphonia, file: "c1daa5c9a8f0d211a8cc78d2546042b4"), brave)
        XCTAssertEqual(EraBook.logoHolder(of: brave, file: "another"), brave)
        XCTAssertEqual(EraBook.logoHolder(of: "english/base-set", file: "2a60f1bfdc8eee93b42109f3c700bb52"), "english/base-set")
    }

    @MainActor func testEraRowsShowEveryEra() {
        let all = (1...16).map { Era(id: "e\($0)", name: "", language: .en, setCount: 1, cardCount: 1, firstRelease: nil, lastRelease: nil) }
        for n in 0...16 {
            let rows = ErasView.rows(Array(all.prefix(n)), single: false)
            XCTAssertEqual(rows.flatMap { $0 }, Array(all.prefix(n)))
            XCTAssertTrue(rows.allSatisfy { (1...2).contains($0.count) })
            XCTAssertEqual(ErasView.rows(Array(all.prefix(n)), single: true).count, n)
        }
    }

    func testDiscoveryQueries() throws {
        XCTAssertFalse(store.cameoSpecies(scope: .both).isEmpty)
        let cameo = try XCTUnwrap(store.cameoSpecies(scope: .both).first)
        XCTAssertEqual(store.cameoCards(dex: cameo.dex, scope: .both).count, cameo.cardCount)
        XCTAssertFalse(store.cameos(onCard: "english/base-set/70").isEmpty)
        XCTAssertFalse(store.links(card: "english/base-set/1").isEmpty)
        XCTAssertFalse(store.artistDirectory(scope: .en).isEmpty)
        XCTAssertFalse(store.distributions().isEmpty)
        XCTAssertEqual(store.distributionCards("base-set-cosmos-holo-test-print").count, 15)
        XCTAssertFalse(store.errorCards(scope: .en).isEmpty)
        XCTAssertFalse(store.curatedCollections().isEmpty)
        XCTAssertFalse(store.timeline(scope: .both).isEmpty)
        XCTAssertFalse(store.vocabulary("finish").isEmpty)
        XCTAssertNil(store.setLogoURL("english/base-set"), "the fixture asks for no logos")
        XCTAssertTrue(store.similar(to: "english/base-set/4").isEmpty, "similarity is not in the fixture")
    }

    /// What stands under a picture, on a printed insert and on the stand-in for a missing picture.
    func testEveryCardSaysItsSetAndNumber() throws {
        XCTAssertEqual(store.setMark("english/base-set"), "BS"); XCTAssertEqual(store.setMark("japanese/expansion-pack-base-set"), "Expansion Pack (Base Set)", "no code: its name")
        let charizard = try XCTUnwrap(store.card("english/base-set/4"))
        XCTAssertEqual(store.place(charizard), "BS · 4/102"); XCTAssertEqual(store.place(charizard, secret: true), "BS · 4/102")
        XCTAssertNil(store.hp(charizard), "the fixture has no printed text, and none is made up")
        for s in store.sets(language: .en) + store.sets(language: .ja) {
            XCTAssertFalse(store.setMark(s.id)?.isEmpty ?? true, s.id)
            for c in store.cards(inSet: s.id) where c.title.count > 3 { XCTAssertFalse(store.place(c, secret: true).contains(c.title), "\(c.id) is told before it is turned over") }
        }
    }

    func testNoDigitalSets() {
        let all = store.sets(language: .en) + store.sets(language: .ja)
        XCTAssertFalse(all.contains { ["digital", "pocket", "tcg_pocket", "online"].contains($0.type ?? "") })
    }
}

final class PackFormatTests: XCTestCase {
    func testUnsafePathsRejected() {
        XCTAssertFalse(PackImporter.isSafe("../etc/passwd"))
        XCTAssertFalse(PackImporter.isSafe("/abs"))
        XCTAssertFalse(PackImporter.isSafe("images/../../x"))
        XCTAssertTrue(PackImporter.isSafe("images/ab/abcdef.avif"))
    }

    func testManifestRoundTripAndBadMagic() throws {
        let manifest = #"{"format":1,"pack_version":"t","created":"t","fixture":true,"catalog_sha256":"x","total_bytes":0,"entries":[]}"#
        var d = Data("PAPACK01".utf8)
        var len = UInt64(manifest.utf8.count).littleEndian
        d.append(Data(bytes: &len, count: 8)); d.append(Data(manifest.utf8))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("t.papack")
        try d.write(to: url)
        let (m, start) = try PackImporter.readManifest(try FileHandle(forReadingFrom: url))
        XCTAssertTrue(m.fixture); XCTAssertEqual(start, UInt64(d.count))
        try Data("NOTAPACK".utf8).write(to: url)
        XCTAssertThrowsError(try PackImporter.readManifest(try FileHandle(forReadingFrom: url)))
    }
}

final class CollectorLevelTests: XCTestCase {
    func testLevelCannotBeFarmedByReAdding() {
        let a = Holding(cardID: "c1", variantID: "holo"), b = Holding(cardID: "c1", variantID: "holo")
        XCTAssertEqual(Owned([a, b], catalog: nil).printings, 1)
        XCTAssertEqual(Owned([Holding(cardID: "c1", variantID: nil)], catalog: nil).printings, 0, "unchosen variant doesn't count")
    }
}

final class ArtworkOwnershipTests: XCTestCase {
    func testAnAnswerIsKeptUntilTheQuestionChanges() {
        let last = LastAnswer<String, Int>(); var worked = 0
        for q in ["a", "a", "bb", "bb", "a"] { XCTAssertEqual(last.to(q) { worked += 1; return q.count }, q.count) }
        XCTAssertEqual(worked, 3)
    }

    func testAnyPrintingOfThePaintingOwnsTheArtworkPocket() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite"))
        let store = try CatalogStore(root: url.deletingLastPathComponent())
        let cards = store.cards(painting: "abra-bvpl")
        XCTAssertGreaterThanOrEqual(cards.count, 2)
        let r = PocketStatusResolver(owned: Owned([Holding(cardID: cards[1].id, variantID: nil)], catalog: store))
        XCTAssertTrue(r.isOwned(PocketRef(kind: .artwork, cardID: cards[0].id, paintingID: "abra-bvpl")), "sibling printing counts")
        XCTAssertFalse(r.isOwned(PocketRef(kind: .printing, cardID: cards[0].id, variantID: "normal")), "printing mode stays exact")
        XCTAssertTrue(r.isOwned(PocketRef(kind: .printing, cardID: cards[1].id, variantID: nil)), "a pocket for any version takes any copy")
        XCTAssertFalse(r.isOwned(PocketRef(kind: .printing, cardID: cards[0].id, variantID: nil)), "but only of that card")
    }

    @MainActor func testAListOfALanguageHasYourCardsOfItTheLatestFirst() throws {
        let store = try CatalogStore(root: XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite")).deletingLastPathComponent())
        let ja = store.cards(inSet: "japanese/pokemon-card-151").prefix(3).map(\.id), en = store.cards(inSet: "english/base-set").prefix(2).map(\.id)
        let owned = Owned([ja[2], en[1], ja[0], ja[2], en[0], ja[1]].map { Holding(cardID: $0, variantID: nil) }, catalog: store)
        let list = UserList(name: "Japanese", kind: .language, parameter: "ja")
        XCTAssertEqual(list.cards(in: store, scope: .both, owned: owned).map(\.id), [ja[2], ja[0], ja[1]])
    }
}

/// End-to-end: build a real .papack from the bundled fixture, import it, check activation and rejection of damage.
final class PackImporterEndToEndTests: XCTestCase {
    override func tearDown() { try? FileManager.default.removeItem(at: CatalogLocation.base) }

    func makePack(corruptImage: Bool = false) throws -> URL {
        let catURL = try XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite"))
        let cat = try Data(contentsOf: catURL), img = Data("not-really-an-image".utf8)
        func sha(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
        let entries: [[String: Any]] = [["path": "catalog.sqlite", "size": cat.count, "sha256": sha(cat)],
                                        ["path": "images/ab/ab12.avif", "size": img.count, "sha256": sha(img)]]
        let manifest = try JSONSerialization.data(withJSONObject: [
            "format": 1, "pack_version": "test", "created": "test", "fixture": true, "catalog_sha256": sha(cat),
            "total_bytes": cat.count + img.count, "entries": entries])
        var d = Data("PAPACK01".utf8)
        var len = UInt64(manifest.count).littleEndian
        d.append(Data(bytes: &len, count: 8)); d.append(manifest); d.append(cat)
        d.append(corruptImage ? Data("NOT-really-an-image".utf8) : img)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".papack")
        try d.write(to: url)
        return url
    }

    func testImportVerifiesAndActivates() async throws {
        let m = try await PackImporter().importPack(from: makePack(), allowFixture: true) { _ in }
        XCTAssertEqual(m.entries.count, 2)
        XCTAssertTrue(CatalogLocation.hasActive)
        XCTAssertTrue(FileManager.default.fileExists(atPath: CatalogLocation.active.appendingPathComponent("images/ab/ab12.avif").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: CatalogLocation.staging.path), "staging swapped in")
    }

    func testDamagedEntryIsRejectedAndActiveCatalogKept() async throws {
        _ = try await PackImporter().importPack(from: makePack(), allowFixture: true) { _ in }
        do {
            _ = try await PackImporter().importPack(from: makePack(corruptImage: true), allowFixture: true) { _ in }
            XCTFail("checksum mismatch must throw")
        } catch PackError.checksum(let p) { XCTAssertEqual(p, "images/ab/ab12.avif") }
        XCTAssertTrue(CatalogLocation.hasActive, "previous catalog untouched")
    }

    func testFixturePackRefusedInProduction() async throws {
        do { _ = try await PackImporter().importPack(from: makePack()) { _ in }; XCTFail("fixture must be refused") }
        catch PackError.fixturePack {}
    }
}

final class PriceParsingTests: XCTestCase {
    func testLatestPricesParseAndSkipEmpty() throws {
        let json = #"{"set":"english/base-set","day":"2026-12-16","tcgplayer":{"day":"2026-12-16","currency":"USD"},"cardmarket":{"day":"2026-12-17","currency":"EUR"},"cards":{"4":{"unlimited-holo":{"tcgplayer":{"price":72.92,"low":45.7,"high":1499.99},"cardmarket":{"price":45.76}},"first-edition-holo":{"tcgplayer":{}}}}}"#
        let p = try XCTUnwrap(PriceService.parseSet(Data(json.utf8)))
        let v = try XCTUnwrap(p.cards["4"]?["unlimited-holo"])
        XCTAssertEqual(v.map(\.market), ["cardmarket", "tcgplayer"])
        XCTAssertEqual(v.first { $0.market == "tcgplayer" }?.price, 72.92)
        XCTAssertEqual(v.first { $0.market == "cardmarket" }?.currency, "EUR")
        XCTAssertEqual(v.first { $0.market == "cardmarket" }?.day, "2026-12-17")
        XCTAssertEqual(p.cards["4"]?["first-edition-holo"], [], "an empty quote is no price, never zero")
    }

    func testHistorySkipsGapsAndSplitsIDs() throws {
        let json = #"{"days":["2026-01-01","2026-01-02","2026-01-03"],"currency":{"tcgplayer":"USD"},"copies":{"holo":{"tcgplayer":[1.5,null,2]}},"change30d":{"holo":{"tcgplayer":-0.25}}}"#
        let h = try XCTUnwrap(PriceService.parseHistory(Data(json.utf8)))
        XCTAssertEqual(h.points["holo"]?.map(\.price), [1.5, 2])
        XCTAssertEqual(h.change30d["holo"]?["tcgplayer"], -0.25)
        XCTAssertEqual(PriceService.split("japanese/sv2a/no-006")?.set, "japanese/sv2a")
        XCTAssertEqual(PriceService.split("japanese/sv2a/no-006")?.local, "no-006")
    }

    func testPriceURLsEncodeOddIDs() throws {
        XCTAssertEqual(PriceService.url("english/base-set.json")?.absoluteString, "https://prices.cardcorpus.com/english/base-set.json")
        let odd = try XCTUnwrap(PriceService.url("history/english/promo/unown ?.json"), "spaces and ? must not drop the request")
        XCTAssertEqual(odd.absoluteString, "https://prices.cardcorpus.com/history/english/promo/unown%20%3F.json")
    }

    func testFailedPriceRequestsBackOff() {
        XCTAssertEqual(PriceService.retryDelay(status: 404), 3600, "no prices published: don't ask again for an hour")
        XCTAssertEqual(PriceService.retryDelay(status: nil), 60, "offline or timed out: retry soon")
        XCTAssertEqual(PriceService.retryDelay(status: 503), 60)
    }
}
