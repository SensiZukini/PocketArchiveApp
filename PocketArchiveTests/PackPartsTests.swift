import XCTest
import CryptoKit
import SQLite3
@testable import PocketArchive

/// A catalog pack that comes in numbered parts: any order, reused pictures, damage, and never losing the installed catalog.
final class PackPartsTests: XCTestCase {
    override func setUp() { try? FileManager.default.removeItem(at: CatalogLocation.base) }
    override func tearDown() { try? FileManager.default.removeItem(at: CatalogLocation.base) }

    struct Picture { let name: String, body: String, part: Int; init(_ n: String, _ b: String, _ p: Int = 0) { name = n; body = b; part = p } }
    struct File { let path: String, data: Data; init(_ p: String, _ d: Data) { path = p; data = d }
        init(_ p: Picture) { path = "images/\(p.name).avif"; data = Data(p.body.utf8) } }
    private func sha(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }

    /// The fixture catalog, listing the given pictures.
    private func catalog(_ pictures: [Picture], inParts: Bool, others: [(file: File, part: Int)] = []) throws -> Data {
        let fixture = try XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite"))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".sqlite")
        try FileManager.default.copyItem(at: fixture, to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(url.path, &db), SQLITE_OK)
        var sql = inParts ? "ALTER TABLE images ADD COLUMN part INTEGER NOT NULL DEFAULT 1;" : ""
        for p in pictures {
            let d = Data(p.body.utf8)
            sql += "INSERT INTO images(image_id,file,source,sha256,bytes\(inParts ? ",part" : "")) VALUES('\(p.name)','images/\(p.name).avif','test','\(sha(d))',\(d.count)\(inParts ? ",\(p.part)" : ""));"
        }
        if !others.isEmpty { sql += "CREATE TABLE pack_files (file TEXT PRIMARY KEY, sha256 TEXT NOT NULL, bytes INTEGER NOT NULL, part INTEGER NOT NULL);" }
        for (f, part) in others { sql += "INSERT INTO pack_files VALUES('\(f.path)','\(sha(f.data))',\(f.data.count),\(part));" }
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK, String(cString: sqlite3_errmsg(db)))
        sqlite3_close(db)
        return try Data(contentsOf: url)
    }

    private func file(_ files: [File], catalogSHA: String, part: Int? = nil, parts: Int? = nil, made: String = "2026-12-24T05:26:17+00:00") throws -> URL {
        var m: [String: Any] = ["format": part == nil ? 1 : 3, "pack_version": "test", "created": made, "fixture": true, "catalog_sha256": catalogSHA,
                                "total_bytes": files.reduce(0) { $0 + $1.data.count },
                                "entries": files.map { ["path": $0.path, "size": $0.data.count, "sha256": sha($0.data)] as [String: Any] }]
        m["part"] = part; m["parts"] = parts
        let manifest = try JSONSerialization.data(withJSONObject: m)
        var d = Data("PAPACK01".utf8), len = UInt64(manifest.count).littleEndian
        d.append(Data(bytes: &len, count: 8)); d.append(manifest)
        for f in files { d.append(f.data) }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".papack")
        try d.write(to: url)
        return url
    }

    private func whole(_ pictures: [Picture]) throws -> URL {
        let cat = try catalog(pictures, inParts: false)
        return try file([File("catalog.sqlite", cat)] + pictures.map { File($0) }, catalogSHA: sha(cat))
    }
    private func split(_ pictures: [Picture], made: String = "2026-12-24T05:26:17+00:00") throws -> [Int: URL] {
        let cat = try catalog(pictures, inParts: true), n = pictures.map { $0.part }.max() ?? 1
        var out: [Int: URL] = [:]
        for part in 1...n {
            let first = part == 1 ? [File("catalog.sqlite", cat)] : []
            out[part] = try file(first + pictures.filter { $0.part == part }.map { File($0) }, catalogSHA: sha(cat), part: part, parts: n, made: made)
        }
        return out
    }
    private func damaged(_ url: URL?) throws -> URL {
        var d = try Data(contentsOf: XCTUnwrap(url)); d[d.count - 1] ^= 0xFF
        let bad = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".papack")
        try d.write(to: bad)
        return bad
    }
    @discardableResult private func add(_ url: URL?) async throws -> PackManifest { try await PackImporter().importPack(from: XCTUnwrap(url), allowFixture: true) { _ in } }
    private func installed(_ name: String) -> String? { try? String(contentsOf: CatalogLocation.active.appendingPathComponent("images/\(name).avif"), encoding: .utf8) }

    private let new: [Picture] = [Picture("a", "large a", 1), Picture("b", "large b", 2), Picture("c", "large c", 3), Picture("d", "same d", 4)]

    func testPartsGoInInAnyOrderOnANewPhone() async throws {
        let parts = try split(new)
        try await add(parts[3])
        XCTAssertEqual(PackImporter.unfinished()?.needed, [1, 2, 4], "without part 1 every other part is asked for")
        XCTAssertFalse(CatalogLocation.hasActive)
        try await add(parts[1]); try await add(parts[4])
        XCTAssertEqual(PackImporter.unfinished()?.needed, [2])
        try await add(parts[4])   // again: nothing to do
        XCTAssertFalse(CatalogLocation.hasActive, "nothing is installed while a part is missing")
        try await add(parts[2])
        XCTAssertNil(PackImporter.unfinished())
        XCTAssertEqual(["a", "b", "c", "d"].map(installed), ["large a", "large b", "large c", "same d"])
        XCTAssertNoThrow(try CatalogStore(root: CatalogLocation.active))
    }

    func testPicturesAlreadyOnThePhoneAreReused() async throws {
        try await add(whole([Picture("a", "small a"), Picture("b", "small b"), Picture("d", "same d")]))
        let parts = try split(new)
        try await add(parts[1])
        XCTAssertEqual(PackImporter.unfinished()?.needed, [2, 3], "part 4 holds only a picture the phone has")
        XCTAssertEqual(installed("a"), "small a", "the installed catalog is untouched until the pack is complete")
        try await add(parts[4])
        XCTAssertEqual(PackImporter.unfinished()?.done, [1], "a part that isn't needed isn't copied")
        try await add(parts[2]); try await add(parts[3])
        XCTAssertNil(PackImporter.unfinished())
        XCTAssertEqual(["a", "b", "c", "d"].map(installed), ["large a", "large b", "large c", "same d"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: CatalogLocation.staging.path))
    }

    func testAChangedPictureIsNeverTakenFromTheOldPack() async throws {
        try await add(whole([Picture("d", "SAME D")]))   // same name and size, other bytes
        try await add(split(new)[1])
        XCTAssertEqual(PackImporter.unfinished()?.needed, [2, 3, 4])
    }

    /// Artwork the phone already has isn't asked for, though the packs before format 3 don't list it; the new scanner is.
    func testFilesThatAreNotPicturesAreReusedToo() async throws {
        let art = File("species/0001.png", Data("art".utf8)), old = File("species/0002.png", Data("old".utf8)), now = File("species/0002.png", Data("new".utf8))
        let model = File("scanner/a.mlpackage/Data/weight.bin", Data("weights".utf8))
        let before = try catalog([Picture("a", "a")], inParts: false)
        try await add(file([File("catalog.sqlite", before), File(Picture("a", "a")), art, old], catalogSHA: sha(before)))
        let others = [(file: model, part: 2), (file: art, part: 3), (file: now, part: 4)]
        let cat = try catalog([Picture("a", "a", 3)], inParts: true, others: others)
        func part(_ n: Int) throws -> URL {
            try file((n == 1 ? [File("catalog.sqlite", cat)] : []) + others.filter { $0.part == n }.map(\.file) + (n == 3 ? [File(Picture("a", "a"))] : []),
                     catalogSHA: sha(cat), part: n, parts: 4)
        }
        try await add(part(1))
        XCTAssertEqual(PackImporter.unfinished()?.needed, [2, 4], "part 3 holds only what the phone has; the file in part 4 has changed")
        try await add(part(2)); try await add(part(4))
        XCTAssertNil(PackImporter.unfinished())
        for f in [art, now, model] { XCTAssertEqual(try Data(contentsOf: CatalogLocation.active.appendingPathComponent(f.path)), f.data, f.path) }
    }

    func testDamagedPartIsRefusedAndTheOthersAreKept() async throws {
        let parts = try split(new)
        try await add(parts[1])
        do { try await add(damaged(parts[2])); XCTFail("checksum mismatch must throw") } catch PackError.checksum(let p) { XCTAssertEqual(p, "images/b.avif") }
        XCTAssertEqual(PackImporter.unfinished()?.done, [1])
        try await add(parts[3]); try await add(parts[4]); try await add(parts[2])
        XCTAssertEqual(installed("b"), "large b")
    }

    func testAnotherPackNeverDropsTheParts() async throws {
        let parts = try split(new)
        try await add(parts[1])
        do { try await add(whole([Picture("z", "z")])); XCTFail("must ask first") } catch PackError.otherPackUnfinished {}
        XCTAssertEqual(PackImporter.unfinished()?.done, [1])
        PackImporter.discardUnfinished()
        XCTAssertNil(PackImporter.unfinished())
        try await add(whole([Picture("z", "z")]))
        XCTAssertEqual(installed("z"), "z")
    }

    func testAPartOfTheInstalledPackDoesNotStartItAgain() async throws {
        let parts = try split(new)
        for n in 1...4 { try await add(parts[n]) }
        do { try await add(parts[2]); XCTFail("already installed") } catch PackError.alreadyInstalled {}
        XCTAssertNil(PackImporter.unfinished())
        XCTAssertEqual(installed("b"), "large b")
        // A later pack still replaces it.
        let later = try split([Picture("a", "newer a", 1), Picture("b", "large b", 2)])
        try await add(later[1])
        XCTAssertNil(PackImporter.unfinished(), "part 2 holds only what the phone has")
        XCTAssertEqual([installed("a"), installed("b"), installed("c")], ["newer a", "large b", nil])
    }

    // MARK: Without its pictures

    /// Part 1 has the catalog, part 2 the scanner and a picture, 3 and 4 only pictures.
    private func mixed() throws -> (parts: [Int: URL], model: File) {
        let model = File("scanner/a.bin", Data("weights".utf8)), pictures = [Picture("a", "large a", 1), Picture("b", "large b", 2), Picture("c", "large c", 3), Picture("d", "large d", 4)]
        let cat = try catalog(pictures, inParts: true, others: [(file: model, part: 2)])
        var out: [Int: URL] = [:]
        for n in 1...4 {
            out[n] = try file((n == 1 ? [File("catalog.sqlite", cat)] : n == 2 ? [model] : []) + pictures.filter { $0.part == n }.map { File($0) }, catalogSHA: sha(cat), part: n, parts: 4)
        }
        return (out, model)
    }
    private func note() -> [Int]? { PackImporter.installed()?.needed }

    func testAPackIsUsableOnceOnlyPicturesAreMissing() async throws {
        let (parts, model) = try mixed()
        try await add(parts[1])
        XCTAssertEqual(PackImporter.unfinished()?.essential, [2]); XCTAssertEqual(PackImporter.unfinished()?.isUsable, false)
        XCTAssertNil(try PackImporter.finishWithoutPictures(allowFixture: true), "the scanner is still missing")
        XCTAssertFalse(CatalogLocation.hasActive); XCTAssertNotNil(PackImporter.unfinished())
        try await add(parts[2])
        XCTAssertEqual(PackImporter.unfinished()?.isUsable, true)
        XCTAssertEqual(try PackImporter.finishWithoutPictures(allowFixture: true), "test")
        XCTAssertTrue(CatalogLocation.hasActive); XCTAssertNil(PackImporter.unfinished()); XCTAssertEqual(note(), [3, 4])
        XCTAssertEqual(["a", "b", "c", "d"].map(installed), ["large a", "large b", nil, nil])

        // The others can come later, one by one, and nothing that is there is lost.
        try await add(parts[4])
        XCTAssertEqual(PackImporter.unfinished()?.needed, [3]); XCTAssertEqual(installed("a"), "large a")
        XCTAssertEqual(try PackImporter.finishWithoutPictures(allowFixture: true), "test"); XCTAssertEqual(note(), [3])
        XCTAssertEqual(["a", "b", "c", "d"].map(installed), ["large a", "large b", nil, "large d"])
        try await add(parts[1])   // not needed: nothing is copied, and the installed one stays
        XCTAssertNil(PackImporter.unfinished()); XCTAssertEqual(note(), [3]); XCTAssertEqual(installed("d"), "large d")
        try await add(parts[3])
        XCTAssertNil(PackImporter.unfinished()); XCTAssertEqual(note(), [])
        XCTAssertEqual(["a", "b", "c", "d"].map(installed), ["large a", "large b", "large c", "large d"])
        XCTAssertEqual(try Data(contentsOf: CatalogLocation.active.appendingPathComponent(model.path)), model.data)
        do { try await add(parts[3]); XCTFail("complete now") } catch PackError.alreadyInstalled {}
    }

    func testPicturesCanBeTakenOffAndPutBack() async throws {
        let (parts, model) = try mixed()
        for n in 1...4 { try await add(parts[n]) }
        try PackImporter.removePictures(except: ["b"])
        XCTAssertEqual(["a", "b", "c", "d"].map(installed), [nil, "large b", nil, nil]); XCTAssertEqual(note(), [1, 3, 4])
        XCTAssertEqual(try Data(contentsOf: CatalogLocation.active.appendingPathComponent(model.path)), model.data, "only pictures go")
        XCTAssertNoThrow(try CatalogStore(root: CatalogLocation.active))
        try PackImporter.removePictures(except: ["b"]); XCTAssertEqual(note(), [1, 3, 4], "a second time changes nothing")
        try await add(parts[3]); try await add(parts[4])
        XCTAssertEqual(PackImporter.unfinished()?.needed, [1]); XCTAssertEqual(PackImporter.unfinished()?.isUsable, true, "it lacks only the picture in part 1")
        try await add(parts[1])
        XCTAssertNil(PackImporter.unfinished()); XCTAssertEqual(note(), [])
        XCTAssertEqual(["a", "b", "c", "d"].map(installed), ["large a", "large b", "large c", "large d"])
        // A pack in one file has no note, and can always be added again.
        try await add(whole([Picture("z", "z")])); try PackImporter.removePictures(except: [])
        XCTAssertNil(installed("z")); try await add(whole([Picture("z", "z")])); XCTAssertEqual(installed("z"), "z")
    }

    /// An update for a phone that has no pictures: the new catalog and scanner are enough.
    func testAnUpdateGoesOnWithoutPictures() async throws {
        let (parts, model) = try mixed()
        for n in 1...4 { try await add(parts[n]) }
        try PackImporter.removePictures(except: ["b"])
        let pictures = [Picture("a", "newer a", 1), Picture("b", "large b", 2), Picture("c", "large c", 2)]
        let cat = try catalog(pictures, inParts: true, others: [(file: model, part: 2)])
        try await add(file([File("catalog.sqlite", cat), File(pictures[0])], catalogSHA: sha(cat), part: 1, parts: 2))
        XCTAssertEqual(PackImporter.unfinished()?.needed, [2]); XCTAssertEqual(PackImporter.unfinished()?.isUsable, true, "the scanner is on the phone already")
        XCTAssertNotNil(try PackImporter.finishWithoutPictures(allowFixture: true))
        XCTAssertEqual(["a", "b", "c"].map(installed), ["newer a", "large b", nil])
        XCTAssertEqual(try Data(contentsOf: CatalogLocation.active.appendingPathComponent(model.path)), model.data)
    }

    /// A pack made before the installed one is only taking up space, whichever way the app gets to know when that one was made.
    @MainActor func testPacksOlderThanTheInstalledOneAreKnown() async throws {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        var copies: [URL] = []
        defer { for c in copies { try? FileManager.default.removeItem(at: c) } }
        func put(_ parts: [Int: URL], _ name: String) throws -> String {
            for (n, url) in parts { let to = docs.appendingPathComponent("\(name)-\(n).papack"); try? FileManager.default.removeItem(at: to); try FileManager.default.copyItem(at: url, to: to); copies.append(to) }
            return try PackImporter.readManifest(FileHandle(forReadingFrom: XCTUnwrap(parts[1]))).0.catalog_sha256
        }
        let before = try split([Picture("a", "older a", 1), Picture("b", "older b", 2)], made: "2026-12-24T05:26:17+00:00")
        let mine = try split([Picture("a", "a", 1), Picture("b", "b", 2)], made: "2026-12-24T10:08:42+00:00")
        let after = try split([Picture("a", "newer a", 1), Picture("b", "newer b", 2)], made: "2026-12-25T08:00:00+00:00")
        let old = try put(before, "before"), now = try put(mine, "mine"), new = try put(after, "after")
        try await add(mine[1]); try await add(mine[2])
        let installer = PackInstaller()
        func older(_ built: String? = nil) -> Set<String> { Set(installer.localPacks.filter { installer.isOlder($0, than: built) }.map(\.sha)) }
        await installer.look()
        XCTAssertEqual(Set(installer.localPacks.map(\.sha)), [old, now, new]); XCTAssertEqual(older(), [old])

        // As build 47 left it: without the time. The pack's own file tells, and once known it stays known without the file.
        let note = CatalogLocation.active.appendingPathComponent(".pack.json")
        var left = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: note)) as? [String: Any]); left["created"] = nil
        try JSONSerialization.data(withJSONObject: left).write(to: note)
        await installer.look(); XCTAssertEqual(older(), [old])
        for n in 1...2 { try FileManager.default.removeItem(at: docs.appendingPathComponent("mine-\(n).papack")) }
        await installer.look(); XCTAssertEqual(older(), [old]); XCTAssertEqual(installer.localPacks.count, 2)

        // Neither: then the time the catalog was built decides, and without any time nothing is called old.
        try FileManager.default.removeItem(at: note)
        await installer.look()
        XCTAssertEqual(older("2026-12-24T09:50:00+00:00"), [old]); XCTAssertEqual(older("2026-12-24T05:05:56+00:00"), []); XCTAssertEqual(older(), [])

        // What was begun can be finished.
        try await add(before[1]); await installer.look()
        XCTAssertEqual(older("2026-12-24T09:50:00+00:00"), [])
    }

    func testPartNumbersAreChecked() throws {
        for (part, parts) in [(0, 3), (4, 3), (1, 1), (1, 100)] {
            let url = try file([File("catalog.sqlite", Data())], catalogSHA: "x", part: part, parts: parts)
            XCTAssertThrowsError(try PackImporter.readManifest(try FileHandle(forReadingFrom: url)), "\(part) of \(parts)")
        }
    }

    func testLocalPacksGroupTheirParts() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let parts = try split(new)
        for n in [1, 2, 4] { try FileManager.default.copyItem(at: XCTUnwrap(parts[n]), to: folder.appendingPathComponent("p-\(n).papack")) }
        try FileManager.default.copyItem(at: whole([]), to: folder.appendingPathComponent("a.papack"))
        try Data("no pack".utf8).write(to: folder.appendingPathComponent("x.papack"))
        let found = LocalPack.find(in: [folder, folder.appendingPathComponent("missing")])
        XCTAssertEqual(found.map { $0.files.map { $0.part } }, [[nil], [1, 2, 4]])
        XCTAssertEqual(partList([1, 2, 4]), "1, 2 and 4"); XCTAssertEqual(partList([9, 3, 4, 5]), "3 to 5 and 9"); XCTAssertEqual(partList([7]), "7")
    }
}

final class PackInstallerTests: XCTestCase {
    /// Files handed over while an install runs wait for their turn instead of starting beside it.
    @MainActor func testASecondStartWaits() async throws {
        let bad = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".papack")
        try Data("not a pack at all".utf8).write(to: bad)
        let i = PackInstaller()
        i.start([bad]); XCTAssertTrue(i.busy)
        i.start([bad, bad]); i.discard(); XCTAssertTrue(i.busy)
        for _ in 0..<200 where i.busy { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertFalse(i.busy)
        XCTAssertEqual(i.message, PackError.badMagic.localizedDescription)
    }
}

final class CardTextTests: XCTestCase {
    func testEnergySignsAreCutOutOfTheWords() {
        XCTAssertEqual(CardTextPiece.pieces("Attach a {Fire} Energy."), [.words("Attach a "), .energy(.fire), .words(" Energy.")])
        XCTAssertEqual(CardTextPiece.pieces("{Lightning}{N}"), [.energy(.electric), .energy(.dragon)])
        XCTAssertEqual(CardTextPiece.pieces("{Rainbow} and { open"), [.words("Rainbow and { open")])
        XCTAssertEqual(CardTextPiece.pieces(""), [])
    }

    func testBodyDecodesAsThePackWritesIt() throws {
        let json = #"{"name":"Test","level":76,"kind":"pokemon","stage":"Stage 2","evolvesFrom":"Middle","types":["Fire"],"abilities":[{"label":null,"name":"A","text":"T"}],"attacks":[{"label":"GX","cost":["Fire","[plus]"],"name":"B","damage":"100+","text":""}],"weakness":[{"type":"Water","value":""}],"retreat":3}"#
        let t = try JSONDecoder().decode(CardText.self, from: Data(json.utf8))
        XCTAssertEqual(t.headline, "Stage 2 · Evolves from Middle · LV. 76")
        XCTAssertEqual(t.attacks?.first?.cost.map { Energy(printed: $0) }, [.fire, nil])
        XCTAssertNil(t.resistance); XCTAssertEqual(t.retreat, 3)
    }

    func testCatalogsWithoutCardTextShowNone() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite"))
        let store = try CatalogStore(root: url.deletingLastPathComponent())
        XCTAssertEqual(store.printedText(try XCTUnwrap(store.card("english/base-set/4"))), [])
    }
}
