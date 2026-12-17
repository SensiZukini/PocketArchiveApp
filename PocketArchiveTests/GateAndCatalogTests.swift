import XCTest
import CryptoKit
@testable import PocketArchive

final class GateTests: XCTestCase {
    func gate(_ s: String, _ on: Bool) -> Gate { Gate(section: s, enabled: on, reason: "", evidence: "") }

    func testDefaultGatesAreClosedAndRemoveEveryCatalogEntryPoint() {
        let g = FeatureGates.closed
        for f in Feature.allCases { XCTAssertFalse(g.isOpen(f), "\(f) must default closed") }
        XCTAssertEqual(AppTab.visible(g), [.explore, .collection, .binders, .lists, .profile])
        XCTAssertEqual(ExploreEntry.visible(g), [.finishGuide, .about])
        XCTAssertEqual(BinderTemplate.visible(g), [.blank, .wishlist])
        XCTAssertFalse(Route.card("x").allowed(g))
        XCTAssertFalse(Route.species(6).allowed(g))
        XCTAssertTrue(Route.binders.allowed(g))
    }

    func testClosedScannerAndArtistsRemoveTabs() {
        let g = FeatureGates(catalogGates: [gate("catalog", true)])
        XCTAssertFalse(AppTab.visible(g).contains(.scan))
        XCTAssertFalse(AppTab.visible(g).contains(.artists))
        XCTAssertFalse(Route.artist("ken-sugimori").allowed(g))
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
        XCTAssertFalse(preview.isOpen(.scanner))
        XCTAssertFalse(preview.isOpen(.cameos))
    }

    func testRouteParsing() {
        XCTAssertEqual(Route.parse("species:6"), .species(6))
        XCTAssertEqual(Route.parse("cameos:133"), .cameos(133))
        XCTAssertEqual(Route.parse("artist:Ken Sugimori"), .artist("Ken Sugimori"))
        XCTAssertEqual(Route.parse("binders"), .binders)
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
        XCTAssertEqual(CollectorLevel.uniqueTargets([a, b]), 1)
        XCTAssertEqual(CollectorLevel.uniqueTargets([Holding(cardID: "c1", variantID: nil)]), 0, "unchosen variant doesn't count")
    }
}

final class ArtworkOwnershipTests: XCTestCase {
    func testAnyPrintingOfThePaintingOwnsTheArtworkPocket() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite"))
        let store = try CatalogStore(root: url.deletingLastPathComponent())
        let cards = store.cards(painting: "abra-bvpl")
        XCTAssertGreaterThanOrEqual(cards.count, 2)
        let r = PocketStatusResolver(holdings: [Holding(cardID: cards[1].id, variantID: nil)], wishes: [], catalog: store)
        XCTAssertTrue(r.isOwned(PocketRef(kind: .artwork, cardID: cards[0].id, paintingID: "abra-bvpl")), "sibling printing counts")
        XCTAssertFalse(r.isOwned(PocketRef(kind: .printing, cardID: cards[0].id, variantID: "normal")), "printing mode stays exact")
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
