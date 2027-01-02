import CryptoKit
import XCTest
@testable import PocketArchive

/// Loading card pictures the pack doesn't have, against a stand-in for the server. No test asks the real one.
final class OnlinePicturesTests: XCTestCase {
    /// What the server would do, and what it was asked.
    private actor Server {
        private(set) var asked: [String] = []
        private(set) var most = 0
        private var busy = 0, status = 200, wait: TimeInterval?, missing = Set<String>(), damaged = Set<String>(), holding = false
        func answer(_ url: URL) async -> OnlinePictures.Answer {
            let what = url.pathComponents.suffix(2).joined(separator: "/")
            asked.append(what); busy += 1; most = max(most, busy); defer { busy -= 1 }
            repeat { try? await Task.sleep(for: .milliseconds(5)) } while holding
            if status != 200 { return .init(status: status == 0 ? nil : status, wait: wait) }
            if missing.contains(what) { return .init(status: 404) }
            return .init(data: damaged.contains(what) ? OnlinePicturesTests.body(what + "?") : OnlinePicturesTests.body(what), status: 200)
        }
        func say(_ s: Int, wait: TimeInterval? = nil) { status = s; self.wait = wait }
        func lacks(_ what: String) { missing.insert(what) }
        func damages(_ what: String) { damaged.insert(what) }
        func hold(_ on: Bool) { holding = on }
        func forget() { asked = [] }
    }
    /// The clock, and who waits for it.
    private actor Clock {
        nonisolated(unsafe) static var shared = Date(timeIntervalSince1970: 1_800_000_000)
        private(set) var naps: [TimeInterval] = []
        private var sleepers: [CheckedContinuation<Void, Never>] = []
        func nap(_ s: TimeInterval) async { naps.append(s); await withCheckedContinuation { sleepers.append($0) } }
        func pass(_ s: TimeInterval) { Clock.shared += s; let all = sleepers; sleepers = []; all.forEach { $0.resume() } }
    }
    private actor Counter { private(set) var n = 0; func up() { n += 1 } }

    static func body(_ what: String) -> Data { Data([0, 0, 0, 28]) + Data("ftypavif".utf8) + Data(repeating: 7, count: 120) + Data(what.utf8) }
    private let base = FileManager.default.temporaryDirectory.appendingPathComponent("pictures-\(UUID().uuidString)", isDirectory: true)
    private var pack: URL { base.appendingPathComponent("pack", isDirectory: true) }
    private let server = Server(), clock = Clock(), again = Counter()
    private let a = String(repeating: "a1", count: 16), b = String(repeating: "b2", count: 16)
    override func tearDown() { try? FileManager.default.removeItem(at: base) }

    private func pictures(open: Bool = true) async -> OnlinePictures {
        let server = server, clock = clock, again = again
        let o = OnlinePictures(pack: pack, folder: base.appendingPathComponent("loaded", isDirectory: true), now: { Clock.shared }, nap: { await clock.nap($0) }, again: { await again.up() }) { await server.answer($0) }
        await o.open(open)
        return o
    }
    private func url(_ id: String) -> URL { pack.appendingPathComponent("images/\(id.prefix(2))/\(id).avif") }
    private func id(_ n: Int) -> String { String(format: "%032x", n) }
    private func put(_ data: Data, _ id: String) throws { try FileManager.default.createDirectory(at: url(id).deletingLastPathComponent(), withIntermediateDirectories: true); try data.write(to: url(id)) }
    private func settle(_ done: @Sendable () async -> Bool) async { for _ in 0..<400 { if await done() { return }; try? await Task.sleep(for: .milliseconds(5)) } }

    func testThePackComesFirstAndEachPictureIsLoadedOnce() async throws {
        let o = await pictures()
        try put(Data("pack".utf8), a)
        let mine = await o.file(for: url(a), height: 1400); XCTAssertEqual(mine, .init(file: url(a), size: .large))
        var asked = await server.asked; XCTAssertEqual(asked, [], "nothing is asked for that is here")

        let small = await o.file(for: url(b), height: 360)
        XCTAssertEqual(small?.size, .small); XCTAssertEqual(try Data(contentsOf: XCTUnwrap(small?.file)), Self.body("480/\(b).avif"))
        _ = await o.file(for: url(b), height: 700); asked = await server.asked; XCTAssertEqual(asked, ["480/\(b).avif"])
        let large = await o.file(for: url(b), height: 701); XCTAssertEqual(large?.size, .large)
        let list = await o.file(for: url(b), height: 100); XCTAssertEqual(list, large, "the large one serves every size")
        asked = await server.asked; XCTAssertEqual(asked, ["480/\(b).avif", "960/\(b).avif"])
        XCTAssertEqual(o.loaded(), [b: Self.body("960/\(b).avif").count], "the small one is gone")
        XCTAssertEqual(OnlinePictures.address(b, .large).absoluteString, "https://img.cardcorpus.com/s1/960/\(b).avif")

        // A later pack has it: the loaded copy goes.
        try put(Data("pack".utf8), b); await o.serve { _ in nil }
        XCTAssertEqual(o.loaded(), [:]); XCTAssertEqual(o.here(url(b))?.file, url(b)); XCTAssertEqual(o.packed(), [a, b])
    }

    func testOnlyPicturesOfTheInstalledPackAreAskedFor() async {
        let o = await pictures()
        let others = [pack.appendingPathComponent("marks/symbol/\(a).avif"), base.appendingPathComponent("else/images/a1/\(a).avif"), pack.appendingPathComponent("images/a1/short.avif"),
                      pack.appendingPathComponent("images/A1/\(a.uppercased()).avif")]
        for u in others { let f = await o.file(for: u, height: 300); XCTAssertNil(f, u.path) }
        let shut = await pictures(open: false), f = await shut.file(for: url(a), height: 300); XCTAssertNil(f, "switched off")
        let asked = await server.asked; XCTAssertEqual(asked, [])
    }

    /// Logos come from the server alone: not from the app, and not from an older pack that still has them.
    func testALogoIsLoadedAndNeverReadFromAPack() async throws {
        let o = await pictures(), logo = OnlinePictures.logo(a, of: pack)
        try FileManager.default.createDirectory(at: logo.deletingLastPathComponent(), withIntermediateDirectories: true); try Data("an older pack's".utf8).write(to: logo)
        XCTAssertNil(o.here(logo))
        let f = await o.file(for: logo, height: 100); XCTAssertEqual(f?.size, .large); XCTAssertEqual(try Data(contentsOf: XCTUnwrap(f?.file)), Self.body("960/\(a).avif"))
        _ = await o.file(for: logo, height: 1000)
        var asked = await server.asked; XCTAssertEqual(asked, ["960/\(a).avif"], "once, in one size"); XCTAssertEqual(o.here(logo), f)
        await o.forget(); XCTAssertNil(o.here(logo), "it goes with the other loaded pictures")
        let shut = await pictures(open: false), none = await shut.file(for: logo, height: 100); XCTAssertNil(none, "not without permission")
        asked = await server.asked; XCTAssertEqual(asked.count, 1)
    }

    func testAPictureThatIsNotTheRightOneIsRefused() async {
        let o = await pictures()
        await o.serve { SHA256.hash(data: Self.body("960/\($0).avif")).map { String(format: "%02x", $0) }.joined() }
        await server.damages("960/\(a).avif")
        let bad = await o.file(for: url(a), height: 1400); XCTAssertNil(bad)
        let good = await o.file(for: url(b), height: 1400); XCTAssertEqual(good?.size, .large)
        XCTAssertFalse(OnlinePictures.isAVIF(Data("<html>An error page that is long enough to be a picture, but isn't one at all. It goes on and on for a while, as they do.</html>".utf8)))
        XCTAssertEqual(o.loaded().count, 1)
    }

    /// A page of pictures: never more than a few side by side, each once, and none for a cell that has scrolled away.
    func testManyAtOnce() async {
        let o = await pictures(); await server.hold(true)
        let pages = (0..<40).map { n in Task { await o.file(for: url(id(n / 2)), height: 300) } }
        await settle { await self.server.asked.count == OnlinePictures.atOnce }
        for (n, p) in pages.enumerated() where n >= 24 { p.cancel() }
        for p in pages[24...] { let f = await p.value; XCTAssertNil(f) }
        await server.hold(false)
        for p in pages[..<24] { let f = await p.value; XCTAssertNotNil(f) }
        let asked = await server.asked, most = await server.most
        XCTAssertEqual(asked.count, 12, "two views share one request, and what nobody waits for isn't asked for"); XCTAssertEqual(Set(asked).count, 12); XCTAssertLessThanOrEqual(most, OnlinePictures.atOnce)
    }

    func testTroubleIsRetriedLaterAndLater() async {
        let o = await pictures(); await server.say(0)
        for n in 0..<3 { let f = await o.file(for: url(id(n)), height: 300); XCTAssertNil(f) }
        _ = await o.file(for: url(id(0)), height: 300)
        var asked = await server.asked, naps = await clock.naps
        XCTAssertEqual(asked.count, 3, "not again right away"); await settle { await !self.clock.naps.isEmpty }; naps = await clock.naps; XCTAssertEqual(naps, [20], "one wait for all of them")
        await clock.pass(20); await settle { await self.again.n == 1 }
        var told = await again.n; XCTAssertEqual(told, 1)
        _ = await o.file(for: url(id(0)), height: 300); await settle { await self.clock.naps.count == 2 }; naps = await clock.naps; XCTAssertEqual(naps, [20, 40])
        await server.say(200); await clock.pass(40); await settle { await self.again.n == 2 }
        let f = await o.file(for: url(id(0)), height: 300); XCTAssertNotNil(f)

        // The server asks for a pause: then nothing is asked at all.
        await server.say(429, wait: 90); _ = await o.file(for: url(id(5)), height: 300); await server.say(200); await server.forget()
        for n in 6..<9 { let f = await o.file(for: url(id(n)), height: 300); XCTAssertNil(f) }
        asked = await server.asked; XCTAssertEqual(asked, []); await settle { await self.clock.naps.count == 3 }; naps = await clock.naps; XCTAssertEqual(naps.last, 90)
        await clock.pass(91); await settle { await self.again.n == 3 }; told = await again.n; XCTAssertEqual(told, 3)
        let g = await o.file(for: url(id(6)), height: 300); XCTAssertNotNil(g)

        // One it doesn't have isn't asked for again that day.
        await server.lacks("480/\(a).avif"); await server.forget()
        for _ in 0..<2 { let f = await o.file(for: url(a), height: 300); XCTAssertNil(f) }
        await clock.pass(3600); _ = await o.file(for: url(a), height: 300); asked = await server.asked; XCTAssertEqual(asked.count, 1)
        await clock.pass(24 * 3600); _ = await o.file(for: url(a), height: 300); asked = await server.asked; XCTAssertEqual(asked.count, 2)
    }

    func testWithoutAConnectionTheSmallOneStandsIn() async {
        let o = await pictures(); _ = await o.file(for: url(a), height: 300); await o.open(false)
        let f = await o.file(for: url(a), height: 1400); XCTAssertEqual(f?.size, .small)
        await o.open(true); let g = await o.file(for: url(a), height: 1400); XCTAssertEqual(g?.size, .large)
    }

    func testCollectingForLater() async throws {
        let o = await pictures(); await server.lacks("960/\(id(3)).avif"); try put(Data("pack".utf8), id(4))
        let seen = Counter(), left = await o.collect((0..<8).map { url(id($0)) }) { _ in Task { await seen.up() } }
        XCTAssertEqual(left, 1); XCTAssertEqual(Set(o.loaded().keys), Set([0, 1, 2, 5, 6, 7].map(id)))
        let asked = await server.asked; XCTAssertEqual(asked.count, 7); XCTAssertTrue(asked.allSatisfy { $0.hasPrefix("960/") })
        await settle { await seen.n == 7 }; let n = await seen.n; XCTAssertEqual(n, 7)
        await o.forget(except: [id(0)]); XCTAssertEqual(Set(o.loaded().keys), [id(0)])
    }
}

final class PictureSupplyTests: XCTestCase {
    private actor Told { private(set) var last: Bool?; func set(_ b: Bool) { last = b } }

    @MainActor func testTheChoiceAndTheConnectionDecide() async throws {
        let name = "pictures-\(UUID().uuidString)", store = try XCTUnwrap(UserDefaults(suiteName: name)), told = Told()
        defer { store.removePersistentDomain(forName: name) }
        let s = PictureSupply(store: store) { await told.set($0) }
        XCTAssertEqual(s.mode, .always); XCTAssertTrue(s.isOpen, "before the connection is known, it is worth a try"); XCTAssertEqual(s.absence, .notInstalled, "nothing to load for this catalog")
        #if DEBUG
        s.pretend(.none)
        #endif
        XCTAssertFalse(s.isOpen); XCTAssertEqual(s.absence, .offline)
        let round = s.round
        s.connected(.metered); XCTAssertTrue(s.isOpen); XCTAssertEqual(s.absence, .notLoaded)
        for _ in 0..<200 where s.round == round { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertGreaterThan(s.round, round, "views that miss a picture ask again once there is a connection"); let open = await told.last; XCTAssertEqual(open, true)
        s.choose(.wifi); XCTAssertFalse(s.isOpen); XCTAssertEqual(s.absence, .waitsForWiFi)
        s.connected(.free); XCTAssertTrue(s.isOpen)
        s.choose(.off); XCTAssertFalse(s.isOpen); XCTAssertEqual(s.absence, .switchedOff)
        XCTAssertEqual(PictureSupply(store: store) { _ in }.mode, .off, "it is remembered")
    }
}

final class PictureStockTests: XCTestCase {
    /// On the test catalog, whose pictures all count as missing.
    func testWhatIsHereIsCounted() throws {
        let store = try CatalogStore(root: try XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite")).deletingLastPathComponent())
        let cards: Set<String> = ["english/base-set/4", "english/base-set/2"], mine = store.pictures(ofCards: cards), sizes = store.pictureSizes()
        let expected = Set(cards.flatMap { id in [store.card(id)].compactMap { $0 }.filter(\.imageExact).compactMap(\.imageID) + store.variants(card: id).filter(\.imageExact).compactMap(\.imageID) })
        XCTAssertEqual(mine, expected); XCTAssertEqual(store.pictures(ofCards: []), [])
        let nowhere = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let s = PictureStock(store, cards: cards, online: OnlinePictures(pack: nowhere, folder: nowhere.appendingPathComponent("loaded")))
        XCTAssertEqual(s.all, sizes.count); XCTAssertEqual(s.here, 0); XCTAssertEqual(s.mine, mine.filter { sizes[$0] != nil }.count)
    }
}

final class FolderTests: XCTestCase {
    func testTheFolderInTheFilesApp() {
        XCTAssertEqual(FolderWay.address(URL(fileURLWithPath: "/var/mobile/Containers/Data/My App/Documents", isDirectory: true))?.absoluteString, "shareddocuments:///var/mobile/Containers/Data/My%20App/Documents")
    }
}
