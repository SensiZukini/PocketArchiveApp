import SwiftData
import XCTest
@testable import PocketArchive

/// What a collector has recorded has to survive every update. Build 48 is the first that changes how it is stored: binders know
/// which side page 1 is on, and there are art picks.
@MainActor
final class PersistenceTests: XCTestCase {
    private var folder: URL!
    private let day = Date(timeIntervalSince1970: 1_700_000_000), later = Date(timeIntervalSince1970: 1_710_000_000.25)
    private let picture = Data((0..<400_000).map { UInt8(truncatingIfNeeded: $0 &* 31 ^ $0 >> 7) })   // large enough to lie outside the store

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private func open(_ models: [any PersistentModel.Type]) throws -> ModelContainer {
        let schema = Schema(models)
        return try ModelContainer(for: schema, configurations: [ModelConfiguration("PocketArchive", schema: schema, url: folder.appendingPathComponent("PocketArchive.store"))])
    }
    private var layout: BinderLayout {
        var l = BinderEngine.build(refs: (1...11).map { PocketRef(kind: .printing, cardID: "english/base-set/\($0)", variantID: $0 % 2 == 0 ? "unlimited-holo" : nil) }, columns: 3, rows: 3)
        l.pages[0].name = "Holos"; l.pages[0].slots[4].locked = true; l.tray = [PocketRef(kind: .artwork, cardID: "japanese/base/4", paintingID: "painting-9")]
        return l
    }

    private func writeAsBuild47(_ layout: BinderLayout) throws {
        let container = try open(Build47.models), c = ModelContext(container)
        let h = Build47.Holding()
        h.cardID = "english/base-set/4"; h.variantID = "unlimited-holo"; h.conditionRaw = "LP"; h.quantity = 3; h.gradingCompany = "PSA"; h.grade = "9"; h.certNumber = "12345678"
        h.purchasePrice = 249.5; h.currency = "EUR"; h.purchaseDate = day; h.seller = "A shop"; h.storageLocation = "Blue binder"; h.notes = "Straße, 日本 ✓"; h.createdAt = day; h.updatedAt = later
        let bare = Build47.Holding(); bare.cardID = "japanese/base/1"
        let w = Build47.WishlistEntry()
        w.kindRaw = "artwork"; w.cardID = "english/base-set/2"; w.paintingID = "painting-9"; w.languageLimit = "ja"; w.minConditionRaw = "NM"; w.quantity = 2; w.priority = 1; w.targetPrice = 40
        w.currency = "JPY"; w.notes = "Any printing"; w.stateRaw = "fulfilled"; w.historyJSON = #"[{"date":0,"state":"fulfilled","note":"Found"}]"#; w.displayName = "Blastoise"; w.createdAt = day
        let b = Build47.Binder()
        b.name = "Base Set holos"; b.modeRaw = "printing"; b.representativeRaw = "japanese"; b.includeWorldChampionship = true; b.includeErrors = true
        b.sourceJSON = #"{"kind":"set","parameter":"english/base-set","languages":["en"]}"#; b.layoutData = try JSONEncoder().encode(layout); b.createdAt = day; b.updatedAt = later
        let l = Build47.UserList(); l.name = "Up for trade"; l.kindRaw = "species"; l.parameter = "25"; l.cardIDs = ["english/base-set/58", "japanese/base/25"]; l.createdAt = day
        let e = Build47.ActivityEvent(); e.kind = "add"; e.summary = "Added Charizard"; e.cardID = "english/base-set/4"; e.date = day
        let p = Build47.UserProfile(); p.name = "Robin"; p.bio = "Holos."; p.avatarData = picture; p.bannerData = Data(picture.reversed()); p.preferredLanguage = "ja"
        let r = Build47.ImageReport(); r.cardID = "english/base-set/9"; r.variantID = "v"; r.imageID = "i"; r.reason = "Wrong picture"; r.date = day
        for m in [h, bare, w, b, l, e, p, r] as [any PersistentModel] { c.insert(m) }
        try c.save()
        withExtendedLifetime(container) {}
    }

    func testAStoreOfBuild47OpensWithEverythingInIt() throws {
        let layout = layout
        try writeAsBuild47(layout)
        let container = try open(UserSchema.models), c = ModelContext(container)

        let holdings = try c.fetch(FetchDescriptor<Holding>(sortBy: [SortDescriptor(\.quantity, order: .reverse)]))
        XCTAssertEqual(holdings.count, 2)
        let h = try XCTUnwrap(holdings.first)
        XCTAssertEqual([h.cardID, h.variantID, h.conditionRaw, h.gradingCompany, h.grade, h.certNumber, h.currency, h.seller, h.storageLocation, h.notes],
                       ["english/base-set/4", "unlimited-holo", "LP", "PSA", "9", "12345678", "EUR", "A shop", "Blue binder", "Straße, 日本 ✓"])
        XCTAssertEqual(h.quantity, 3); XCTAssertEqual(h.purchasePrice, 249.5); XCTAssertEqual(h.purchaseDate, day); XCTAssertEqual(h.createdAt, day); XCTAssertEqual(h.updatedAt, later)
        XCTAssertNil(holdings.last?.variantID); XCTAssertNil(holdings.last?.purchasePrice)

        let w = try XCTUnwrap(try c.fetch(FetchDescriptor<WishlistEntry>()).first)
        XCTAssertEqual([w.kindRaw, w.cardID, w.variantID, w.paintingID, w.languageLimit, w.minConditionRaw, w.currency, w.notes, w.stateRaw, w.displayName],
                       ["artwork", "english/base-set/2", nil, "painting-9", "ja", "NM", "JPY", "Any printing", "fulfilled", "Blastoise"])
        XCTAssertEqual(w.quantity, 2); XCTAssertEqual(w.priority, 1); XCTAssertEqual(w.targetPrice, 40); XCTAssertEqual(w.history.map(\.note), ["Found"]); XCTAssertEqual(w.createdAt, day)

        let b = try XCTUnwrap(try c.fetch(FetchDescriptor<Binder>()).first)
        XCTAssertEqual([b.name, b.modeRaw, b.representativeRaw], ["Base Set holos", "printing", "japanese"])
        XCTAssertEqual([b.includeWorldChampionship, b.includeJumbo, b.includeErrors], [true, false, true])
        XCTAssertEqual(b.layout, layout, "every pocket, the locks and the tray"); XCTAssertEqual(b.source?.parameter, "english/base-set"); XCTAssertEqual(b.createdAt, day); XCTAssertEqual(b.updatedAt, later)
        XCTAssertFalse(b.firstPageLeft, "pages lie as they did")

        let l = try XCTUnwrap(try c.fetch(FetchDescriptor<UserList>()).first)
        XCTAssertEqual([l.name, l.kindRaw, l.parameter], ["Up for trade", "species", "25"]); XCTAssertEqual(l.cardIDs, ["english/base-set/58", "japanese/base/25"]); XCTAssertEqual(l.createdAt, day)
        let e = try XCTUnwrap(try c.fetch(FetchDescriptor<ActivityEvent>()).first)
        XCTAssertEqual([e.kind, e.summary, e.cardID], ["add", "Added Charizard", "english/base-set/4"]); XCTAssertEqual(e.date, day)
        let p = try XCTUnwrap(try c.fetch(FetchDescriptor<UserProfile>()).first)
        XCTAssertEqual([p.name, p.bio, p.preferredLanguage], ["Robin", "Holos.", "ja"]); XCTAssertEqual(p.avatarData, picture); XCTAssertEqual(p.bannerData, Data(picture.reversed()))
        let r = try XCTUnwrap(try c.fetch(FetchDescriptor<ImageReport>()).first)
        XCTAssertEqual([r.cardID, r.variantID, r.imageID, r.reason], ["english/base-set/9", "v", "i", "Wrong picture"]); XCTAssertEqual(r.date, day)
        XCTAssertEqual(try c.fetchCount(FetchDescriptor<ArtPick>()), 0)
        withExtendedLifetime(container) {}
    }

    /// The store that build 47 itself wrote on a simulator, with a made-up collection. Only its two pictures were taken out.
    func testARealStoreOfBuild47Opens() throws {
        let kept = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "build47", withExtension: "store"))
        try FileManager.default.copyItem(at: kept, to: folder.appendingPathComponent("PocketArchive.store"))
        for _ in 0..<2 {   // opened, and opened again
            let container = try open(UserSchema.models), c = ModelContext(container)
            let holdings = try c.fetch(FetchDescriptor<Holding>())
            XCTAssertEqual(holdings.count, 204); XCTAssertEqual(holdings.reduce(0) { $0 + $1.quantity }, 270); XCTAssertEqual(holdings.filter { $0.purchasePrice != nil }.count, 96)
            let binders = try c.fetch(FetchDescriptor<Binder>(sortBy: [SortDescriptor(\.name)]))
            XCTAssertEqual(Dictionary(uniqueKeysWithValues: binders.map { ($0.name, $0.layout.placedRefs.count) }), ["151 illustration rares": 42, "Base Set holos": 16, "Charizard": 9, "Eevee and friends": 9])
            XCTAssertEqual(binders.reduce(0) { $0 + $1.layout.pages.count }, 11); XCTAssertFalse(binders.contains { $0.firstPageLeft })
            let wishes = try c.fetch(FetchDescriptor<WishlistEntry>())
            XCTAssertEqual(wishes.count, 9); XCTAssertEqual(wishes.filter { $0.kindRaw == "artwork" && $0.stateRaw == "fulfilled" }.count, 1)
            XCTAssertEqual(try c.fetch(FetchDescriptor<UserList>()).first { $0.kind == .manual }?.cardIDs.count, 13)
            XCTAssertEqual(try c.fetch(FetchDescriptor<UserProfile>()).map(\.name), ["Robin"])
            XCTAssertEqual(try c.fetchCount(FetchDescriptor<ActivityEvent>()), 4); XCTAssertEqual(try c.fetchCount(FetchDescriptor<ImageReport>()), 1); XCTAssertEqual(try c.fetchCount(FetchDescriptor<ArtPick>()), 0)
            withExtendedLifetime(container) {}
        }
    }

    /// Collections are counted by version since build 116. Nothing is rewritten for it: every record stays as it was saved, no version is
    /// taken for yours that isn't written down, and the figures are the same after the app was closed and opened again.
    func testAnOldCollectionIsCountedByVersionAndStaysAsItIs() throws {
        try writeAsBuild47(layout)
        let catalog = try CatalogStore(root: try XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite")).deletingLastPathComponent())
        let charizard = "english/base-set/4", pikachu = "english/base-set/58"
        func look() throws -> (records: [String], counted: Collected) {
            let container = try open(UserSchema.models), c = ModelContext(container), all = try c.fetch(FetchDescriptor<Holding>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))
            defer { withExtendedLifetime(container) {} }
            return (all.map { "\($0.id) \($0.cardID) \($0.variantID ?? "-") \($0.quantity) \($0.updatedAt.timeIntervalSince1970)" }.sorted(), Collected(owned: Owned(all, catalog: catalog), catalog: catalog))
        }
        var container: ModelContainer? = try open(UserSchema.models)
        do { let c = ModelContext(container!); c.insert(Holding(cardID: pikachu, variantID: nil, quantity: 2)); try c.save() }
        container = nil
        let first = try look(), cards = catalog.cards(ids: [charizard, pikachu])
        XCTAssertEqual(first.records.count, 3)
        for _ in 0..<2 {
            let again = try look()
            XCTAssertEqual(again.records, first.records, "nothing is rewritten"); XCTAssertEqual(again.counted, first.counted)
            let one = again.counted.standing(charizard); XCTAssertEqual(zip(one.versions, one.copies).filter { $1 > 0 }.map(\.0.variantID), ["unlimited-holo"]); XCTAssertEqual(one.copies.reduce(0, +), 3); XCTAssertGreaterThan(one.total, 1)
            let other = again.counted.standing(pikachu); XCTAssertEqual(other.have, 0, "nobody said which version they are"); XCTAssertEqual(other.loose, 2); XCTAssertEqual(Set(other.marks), [.unclear])
            XCTAssertEqual(again.counted.look(at: cards, for: .need).entries.count, one.total - 1 + other.total); XCTAssertEqual(again.counted.look(at: cards, for: .have).entries.map(\.id), [charizard, pikachu])
        }
    }

    /// The update once more, then a session with the new things, then the app is opened again.
    func testWhatIsNewIsKeptBesideWhatIsOld() throws {
        try writeAsBuild47(layout)
        func session(_ work: (ModelContext) throws -> Void) throws { let container = try open(UserSchema.models); try work(ModelContext(container)); withExtendedLifetime(container) {} }
        try session { c in
            let b = try XCTUnwrap(try c.fetch(FetchDescriptor<Binder>()).first); b.firstPageLeft = true
            c.insert(ArtPick(artKey: "painting-9", cardID: "english/base-set/2", state: .saved, blind: true)); c.insert(ArtPick(artKey: "c:english/base-set/3", cardID: "english/base-set/3", state: .skipped, blind: false))
            try c.save()
        }
        try session { c in
            let b = try XCTUnwrap(try c.fetch(FetchDescriptor<Binder>()).first)
            XCTAssertTrue(b.firstPageLeft); XCTAssertEqual(b.layout.placedRefs.count, 11)
            let picks = try c.fetch(FetchDescriptor<ArtPick>(sortBy: [SortDescriptor(\.artKey)]))
            XCTAssertEqual(picks.map(\.artKey), ["c:english/base-set/3", "painting-9"]); XCTAssertEqual(picks.map(\.state), [.skipped, .saved]); XCTAssertEqual(picks.map(\.isSecret), [false, true])
            XCTAssertEqual(try c.fetchCount(FetchDescriptor<Holding>()), 2)
        }
    }

    /// Should a store ever not open, it is put aside with all it holds. It is never deleted.
    func testAStoreThatDoesNotOpenIsPutAside() throws {
        let name = "PutAside-\(UUID().uuidString)", support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        for ext in ["store", "store-shm", "store-wal"] { try Data(ext.utf8).write(to: support.appendingPathComponent("\(name).\(ext)")) }
        BackupService.quarantineStore(named: name)
        let kept = try FileManager.default.contentsOfDirectory(at: support, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix(name) }
        defer { for f in kept { try? FileManager.default.removeItem(at: f) } }
        XCTAssertEqual(Set(try kept.map { String(decoding: try Data(contentsOf: $0), as: UTF8.self) }), ["store", "store-shm", "store-wal"])
        XCTAssertTrue(kept.allSatisfy { $0.lastPathComponent.hasPrefix("\(name)-quarantine-") }, "\(kept.map(\.lastPathComponent))")
    }
}

/// Backups go from one phone to the next, and from an older build to this one.
@MainActor
final class BackupTests: XCTestCase {
    private var before: Set<String> = []
    private let day = Date(timeIntervalSince1970: 1_700_000_000)
    private func files() -> Set<String> { Set((try? FileManager.default.contentsOfDirectory(atPath: BackupService.backupDir.path)) ?? []) }
    private let old = SpreadDrafts(folder: FileManager.default.temporaryDirectory.appendingPathComponent("spreads-" + UUID().uuidString)), new = SpreadDrafts(folder: FileManager.default.temporaryDirectory.appendingPathComponent("spreads-" + UUID().uuidString))
    override func setUp() async throws { before = files() }
    override func tearDown() async throws {
        for f in files().subtracting(before) { try? FileManager.default.removeItem(at: BackupService.backupDir.appendingPathComponent(f)) }
        for d in [old, new] { try? FileManager.default.removeItem(at: d.folder) }
    }

    private func empty() throws -> ModelContainer {
        let schema = Schema(UserSchema.models)
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
    }
    private func fill(_ c: ModelContext) throws {
        let h = Holding(cardID: "english/base-set/4", variantID: "unlimited-holo", condition: .lp, quantity: 2)
        h.gradingCompany = "PSA"; h.grade = "9"; h.certNumber = "1"; h.purchasePrice = 12.5; h.currency = "EUR"; h.purchaseDate = day; h.seller = "A shop"; h.storageLocation = "Box"; h.notes = "日本"; h.createdAt = day
        h.memory = "Traded with my brother"; h.memoryDate = day; h.memoryPhoto = Data([4, 5, 6])
        let w = WishlistEntry(artwork: "painting-9", language: "ja", name: "Blastoise", sampleCardID: "english/base-set/2"); w.targetPrice = 9; w.priority = 1; w.createdAt = day
        let b = Binder(name: "Facing pages", mode: .printing); b.layout = BinderEngine.build(refs: (1...10).map { PocketRef(kind: .printing, cardID: "english/base-set/\($0)") }, columns: 2, rows: 2)
        b.firstPageLeft = true; b.representative = .japanese; b.includeJumbo = true; b.createdAt = day; b.coverRaw = "fire"; b.stickerRaw = "star"
        let l = UserList(name: "Up for trade", kind: .manual); l.cardIDs = ["english/base-set/58"]; l.createdAt = day
        let shown = ArtPick(artKey: "painting-9", cardID: "english/base-set/2", state: .saved, blind: false); shown.revealedAt = day; shown.decidedAt = day
        let secret = ArtPick(artKey: "painting-3", cardID: "english/base-set/3", state: .saved, blind: true); secret.decidedAt = day
        let me = UserProfile(); me.name = "Robin"; me.bio = "Holos"; me.avatarData = Data([1, 2, 3]); me.bannerData = Data(repeating: 7, count: 200_000)
        let event = ActivityEvent(kind: "add", summary: "Added 2× Charizard", cardID: "english/base-set/4"); event.date = day
        let report = ImageReport(cardID: "english/base-set/9", variantID: nil, imageID: "img-9", reason: "Blurry"); report.date = day
        for m in [h, w, b, l, shown, secret, me, event, report] as [any PersistentModel] { c.insert(m) }
        try c.save()
        old.keep(design(b))
    }
    private func design(_ b: Binder) -> SpreadDraft {
        var state = SpreadState(layout: BinderLayout(pages: Array(b.layout.pages.prefix(2)))); state.layout.pages[0].slots[0].ref = PocketRef(kind: .artwork, cardID: "english/base-set/77")
        return SpreadDraft(binder: b.id, name: b.name, isNew: false, mode: b.mode, firstLeft: true, whole: b.layout, left: 0, right: 1, state: state, source: .collection, changed: day)
    }
    /// Everything a backup holds, in an order of its own, without the moment it was written.
    private func contents(_ c: ModelContext, _ spreads: SpreadDrafts) throws -> [String] {
        let s = try BackupService.snapshot(c, spreads: spreads), e = JSONEncoder(); e.outputFormatting = .sortedKeys; e.dateEncodingStrategy = .iso8601
        func lines<T: Encodable>(_ a: [T]) throws -> [String] { try a.map { String(decoding: try e.encode($0), as: UTF8.self) } }
        let designs = try (s.spreads ?? []).map { try JSONDecoder().decode(SpreadDraft.self, from: $0) }
        return try (lines(s.holdings) + lines(s.wishes) + lines(s.binders) + lines(s.lists) + lines(s.picks ?? []) + lines([s.profile]) + lines(s.activity ?? []) + lines(s.reports ?? []) + lines(designs)).sorted()
    }

    func testEverythingComesBack() throws {
        let a = try empty(), b = try empty()
        try fill(a.mainContext)
        let file = try BackupService.export(context: a.mainContext, spreads: old)
        b.mainContext.insert(UserProfile())   // the empty one every new phone has
        XCTAssertEqual(try BackupService.restore(from: file, context: b.mainContext, spreads: new), .init(added: 8, kept: 0))
        XCTAssertEqual(try contents(b.mainContext, new), try contents(a.mainContext, old)); XCTAssertEqual(try contents(a.mainContext, old).count, 10)
        let binder = try XCTUnwrap(try b.mainContext.fetch(FetchDescriptor<Binder>()).first)
        XCTAssertTrue(binder.firstPageLeft); XCTAssertEqual(binder.layout.placedRefs.count, 10)
        XCTAssertEqual(new.all().map(\.binder), [binder.id], "the design still belongs to its binder")
        XCTAssertEqual(try b.mainContext.fetch(FetchDescriptor<UserProfile>()).map(\.name), ["Robin"])
        // Once more, by mistake.
        XCTAssertEqual(try BackupService.restore(from: file, context: b.mainContext, spreads: new), .init(added: 0, kept: 8))
        XCTAssertEqual(try contents(b.mainContext, new), try contents(a.mainContext, old), "nothing is there twice")
    }

    /// Deleted things come back. What was changed since stays as it is, and pages that look different come back beside it.
    func testAWeeklyBackupIsDueAfterAWeekAndOnlyWhenAskedFor() {
        let now = day.addingTimeInterval(100 * 24 * 3600), d = 24.0 * 3600
        XCTAssertFalse(WeeklyBackup.isDue(on: false, last: nil, now: now), "never unless it's turned on")
        XCTAssertTrue(WeeklyBackup.isDue(on: true, last: nil, now: now))
        XCTAssertFalse(WeeklyBackup.isDue(on: true, last: now.addingTimeInterval(-6 * d), now: now))
        XCTAssertTrue(WeeklyBackup.isDue(on: true, last: now.addingTimeInterval(-7 * d), now: now))
        XCTAssertTrue(WeeklyBackup.isDue(on: true, last: now.addingTimeInterval(d), now: now), "a clock turned back doesn't stop it")
    }

    func testOnlyTheOldestWeeklyFilesGo() {
        let weekly = (10...19).map { "PocketArchive-weekly-202601\($0)-090000.json" }
        let others = ["PocketArchive-backup-20250101-090000.json", "PocketArchive-weekly.json", "PocketArchive-weekly-20250101.txt", "Taxes.json"]
        XCTAssertEqual(WeeklyBackup.outdated((weekly + others).shuffled()), [weekly[1], weekly[0]])
        XCTAssertEqual(WeeklyBackup.outdated(others), [], "nobody else's file is touched")
    }

    func testAWeeklyBackupIsWrittenAndOpens() async throws {
        let a = try empty(), b = try empty(), home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let name = "weekly-test-\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        func written() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: home.path) }
        await WeeklyBackup.run(a.mainContext, defaults: defaults, home: home)
        XCTAssertEqual(try written(), [], "an empty app writes nothing")
        try fill(a.mainContext)
        // A folder that can't be opened any more: the file is kept here, and the problem is told.
        defaults.set(Data([1, 2, 3]), forKey: WeeklyBackup.folderKey)
        let now = Date()
        await WeeklyBackup.run(a.mainContext, defaults: defaults, home: home, now: now)
        XCTAssertEqual(try written().count, 1); XCTAssertNotEqual(defaults.string(forKey: WeeklyBackup.problemKey), "")
        let last = Date(timeIntervalSince1970: defaults.double(forKey: WeeklyBackup.lastKey))
        XCTAssertFalse(WeeklyBackup.isDue(on: true, last: last, now: now.addingTimeInterval(3600))); XCTAssertTrue(WeeklyBackup.isDue(on: true, last: last, now: now.addingTimeInterval(25 * 3600)), "tried again the next day")
        let file = home.appendingPathComponent(try XCTUnwrap(try written().first))
        XCTAssertGreaterThan(try BackupService.restore(from: file, context: b.mainContext, spreads: new).added, 0)
        XCTAssertEqual(try b.mainContext.fetch(FetchDescriptor<Holding>()).map(\.memory), ["Traded with my brother"])
    }

    func testWhatIsMissingComesBackAndNothingIsDoubled() throws {
        let c = try empty(), x = c.mainContext
        try fill(x)
        for n in 0..<3 { let h = Holding(cardID: "english/base-set/7", variantID: "v\(n)"); h.createdAt = day.addingTimeInterval(0.2 * Double(n)); x.insert(h) }   // three copies of one card, recorded in the same second
        let file = try BackupService.export(context: x, spreads: old)
        let all = try x.fetch(FetchDescriptor<Holding>())
        let zard = try XCTUnwrap(all.first { $0.cardID == "english/base-set/4" }); zard.quantity = 5; zard.variantID = nil
        x.delete(try XCTUnwrap(all.first { $0.variantID == "v1" })); x.insert(Holding(cardID: "english/base-set/90", variantID: nil))
        x.delete(try XCTUnwrap(try x.fetch(FetchDescriptor<WishlistEntry>()).first))
        let binder = try XCTUnwrap(try x.fetch(FetchDescriptor<Binder>()).first), pages = binder.layout; binder.name = "My pages"
        let list = try XCTUnwrap(try x.fetch(FetchDescriptor<UserList>()).first); list.name = "Trades"
        let me = try XCTUnwrap(try x.fetch(FetchDescriptor<UserProfile>()).first); me.bio = ""; me.avatarData = Data([9])
        old.drop(try XCTUnwrap(old.all().first))
        XCTAssertEqual(try BackupService.restore(from: file, context: x, spreads: old), .init(added: 4, kept: 7), "a copy, the wish, the line in the profile and the design")
        func counts() throws -> [String: Int] { Dictionary(try x.fetch(FetchDescriptor<Holding>()).map { ($0.cardID, $0.quantity) }, uniquingKeysWith: +) }
        XCTAssertEqual(try counts(), ["english/base-set/4": 5, "english/base-set/7": 3, "english/base-set/90": 1])
        XCTAssertEqual(try x.fetchCount(FetchDescriptor<WishlistEntry>()), 1); XCTAssertEqual(old.all().count, 1)
        XCTAssertEqual([me.name, me.bio], ["Robin", "Holos"]); XCTAssertEqual(me.avatarData, Data([9]), "the portrait chosen since stays")
        XCTAssertEqual(try x.fetch(FetchDescriptor<Binder>()).map(\.name), ["My pages"]); XCTAssertEqual(try x.fetch(FetchDescriptor<UserList>()).map(\.name), ["Trades"])
        // Now their contents change as well.
        var other = pages; BinderEngine.remove(&other, SlotAddress(page: 0, slot: 0)); binder.layout = other; list.cardIDs.append("english/base-set/60")
        XCTAssertEqual(try BackupService.restore(from: file, context: x, spreads: old), .init(added: 2, kept: 9))
        XCTAssertEqual(try BackupService.restore(from: file, context: x, spreads: old), .init(added: 0, kept: 11), "and only once")
        let binders = try x.fetch(FetchDescriptor<Binder>(sortBy: [SortDescriptor(\.name)]))
        XCTAssertEqual(binders.map(\.name), ["Facing pages (backup)", "My pages"]); XCTAssertEqual(binders.map { $0.layout }, [pages, other]); XCTAssertEqual(Set(binders.map(\.id)).count, 2)
        XCTAssertEqual(try x.fetch(FetchDescriptor<UserList>(sortBy: [SortDescriptor(\.name)])).map { $0.name + ": \($0.cardIDs.count)" }, ["Trades: 2", "Up for trade (backup): 1"])
        XCTAssertEqual(try counts().values.reduce(0, +), 9)
    }

    func testADesignThatCannotBeReadHoldsUpNothing() throws {
        let a = try empty(), b = try empty()
        try fill(a.mainContext)
        let file = try BackupService.export(context: a.mainContext, spreads: old)
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        json["spreads"] = [Data("{}".utf8).base64EncodedString()] + (json["spreads"] as? [String] ?? [])
        try JSONSerialization.data(withJSONObject: json).write(to: file)
        XCTAssertEqual(try BackupService.restore(from: file, context: b.mainContext, spreads: new), .init(added: 8, kept: 0, lostDesigns: 1), "and it is told")
        XCTAssertEqual(new.all().count, 1)
    }

    // MARK: The very copy, or nothing

    /// A file as builds up to 104 wrote them, without ids, in the order of `first`.
    private func saved(_ c: ModelContext, ids: Bool, first: String) throws -> URL {
        var b = try BackupService.snapshot(c, spreads: old)
        b.holdings.sort { x, _ in x.variantID == first }; b.wishes.sort { x, _ in x.variantID == first }
        if !ids { for i in b.holdings.indices { b.holdings[i].id = nil }; for i in b.wishes.indices { b.wishes[i].id = nil } }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("copy-\(UUID().uuidString).json")
        try BackupService.encoded(b).write(to: url)
        return url
    }

    /// The normal and the reverse holo of a card, scanned together, are made in the same second. The one that is gone comes back.
    func testTheVeryCopyComesBack() throws {
        for ids in [true, false] { for first in ["normal", "reverse"] { for gone in ["normal", "reverse"] {
            let box = try empty(), c = box.mainContext, say = "\(ids ? "with" : "without") ids, \(first) first, \(gone) gone"
            for (n, v) in ["normal", "reverse"].enumerated() {
                let h = Holding(cardID: "english/base-set/4", variantID: v, quantity: n + 1); h.createdAt = day.addingTimeInterval(0.002 * Double(n)); h.notes = "In the \(v) box"; c.insert(h)
                let w = WishlistEntry(printing: "english/base-set/5", variantID: v, name: "Clefairy"); w.createdAt = h.createdAt; c.insert(w)
            }
            try c.save()
            let file = try saved(c, ids: ids, first: first); defer { try? FileManager.default.removeItem(at: file) }
            let before = Dictionary(uniqueKeysWithValues: try c.fetch(FetchDescriptor<Holding>()).map { ($0.variantID ?? "", $0.id) })
            for h in try c.fetch(FetchDescriptor<Holding>()) { if h.variantID == gone { c.delete(h) } else { h.notes = "Moved"; h.quantity = 7 } }   // the other one was changed since
            for w in try c.fetch(FetchDescriptor<WishlistEntry>()) where w.variantID == gone { c.delete(w) }
            XCTAssertEqual(try BackupService.restore(from: file, context: c, spreads: old), .init(added: 2, kept: 2), say)
            let now = try c.fetch(FetchDescriptor<Holding>())
            XCTAssertEqual(now.map { "\($0.variantID ?? "") \($0.quantity) \($0.notes)" }.sorted(), ["normal \(gone == "normal" ? "1 In the normal box" : "7 Moved")", "reverse \(gone == "reverse" ? "2 In the reverse box" : "7 Moved")"], say)
            XCTAssertEqual(try c.fetch(FetchDescriptor<WishlistEntry>()).compactMap(\.variantID).sorted(), ["normal", "reverse"], say)
            if ids { XCTAssertEqual(now.first { $0.variantID == gone }?.id, before[gone], "it is the same record again") }
            XCTAssertEqual(try BackupService.restore(from: file, context: c, spreads: old), .init(added: 0, kept: 4), say)
        } } }
    }

    /// Everything about a copy can have changed since: its id still tells which one it is.
    func testAChangedCopyIsKnownByItsId() throws {
        let box = try empty(), c = box.mainContext
        for v in ["normal", "reverse"] { let h = Holding(cardID: "english/base-set/4", variantID: v); h.createdAt = day; c.insert(h) }
        try c.save()
        let file = try saved(c, ids: true, first: "normal"); defer { try? FileManager.default.removeItem(at: file) }
        for h in try c.fetch(FetchDescriptor<Holding>()) { if h.variantID == "normal" { c.delete(h) } else { h.cardID = "english/base-set/9"; h.variantID = "normal"; h.condition = .hp } }
        XCTAssertEqual(try BackupService.restore(from: file, context: c, spreads: old), .init(added: 1, kept: 1))
        XCTAssertEqual(try c.fetch(FetchDescriptor<Holding>()).map { $0.cardID + " " + ($0.variantID ?? "") }.sorted(), ["english/base-set/4 normal", "english/base-set/9 normal"])
    }

    /// Two copies never share an id, whatever a file says.
    func testAnIdThatIsThereTwiceIsGivenOnce() throws {
        let a = try empty(), b = try empty(), c = b.mainContext, h = Holding(cardID: "english/base-set/4", variantID: "normal"); a.mainContext.insert(h); try a.mainContext.save()
        var s = try BackupService.snapshot(a.mainContext, spreads: old); s.holdings.append(s.holdings[0]); s.holdings[1].cardID = "english/base-set/5"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("twice-\(UUID().uuidString).json"); defer { try? FileManager.default.removeItem(at: file) }
        try BackupService.encoded(s).write(to: file)
        XCTAssertEqual(try BackupService.restore(from: file, context: c, spreads: new).added, 2)
        XCTAssertEqual(Set(try c.fetch(FetchDescriptor<Holding>()).map(\.id)).count, 2)
    }

    func testARestoreThatCannotBeSavedChangesNothing() throws {
        struct Full: Error {}
        let a = try empty(), b = try empty(), c = b.mainContext
        try fill(a.mainContext)
        let shelf = Portfolio(name: "Trades"), lone = Holding(cardID: "english/base-set/8", variantID: nil); lone.portfolioID = shelf.id; lone.createdAt = day
        a.mainContext.insert(shelf); a.mainContext.insert(lone); try a.mainContext.save()
        let file = try BackupService.export(context: a.mainContext, spreads: old)
        // Here the same copy is in no portfolio, and the profile is half empty: the restore would change both.
        let mine = Holding(cardID: "english/base-set/8", variantID: nil); mine.createdAt = day; mine.id = lone.id; c.insert(mine)
        let me = UserProfile(); me.name = "Sam"; c.insert(me); try c.save()
        let was = try contents(c, new)
        XCTAssertThrowsError(try BackupService.restore(from: file, context: c, spreads: new) { _ in throw Full() })
        XCTAssertTrue(try contents(c, new) == was)
        try c.save()   // as the app does by itself a moment later
        XCTAssertTrue(try contents(c, new) == was, "nothing was left behind to be stored"); XCTAssertNil(mine.portfolioID); XCTAssertEqual(me.bio, "")
        XCTAssertTrue(new.all().isEmpty)
        XCTAssertEqual(try BackupService.restore(from: file, context: c, spreads: new).kept, 1); XCTAssertEqual(mine.portfolioID, shelf.id); XCTAssertEqual([me.name, me.bio], ["Sam", "Holos"])
    }

    func testABackupOfANewerAppIsRefused() throws {
        let a = try empty(), b = try empty()
        try fill(a.mainContext)
        let file = try BackupService.export(context: a.mainContext, spreads: old), there = files()
        try Data(#"{"format": 2, "copies": "in some other way"}"#.utf8).write(to: file)
        XCTAssertThrowsError(try BackupService.restore(from: file, context: b.mainContext, spreads: new)) { XCTAssertTrue($0.localizedDescription.contains("newer version"), $0.localizedDescription) }
        try Data("Not a backup".utf8).write(to: file)
        XCTAssertThrowsError(try BackupService.restore(from: file, context: b.mainContext, spreads: new)) { XCTAssertTrue($0 is DecodingError) }
        XCTAssertEqual(try b.mainContext.fetchCount(FetchDescriptor<Holding>()), 0); XCTAssertEqual(files(), there, "and no copy was saved for nothing")
    }

    /// Files of builds up to 47 know neither art picks nor the side of page 1.
    func testABackupOfAnOlderBuildIsRead() throws {
        let a = try empty(), b = try empty()
        try fill(a.mainContext)
        let file = try BackupService.export(context: a.mainContext, spreads: old)
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        for new in ["picks", "profile", "activity", "reports", "spreads", "portfolios"] { XCTAssertNotNil(json[new], new); json[new] = nil }
        json["binders"] = (json["binders"] as? [[String: Any]])?.map { b in var b = b; b["firstPageLeft"] = nil; b["id"] = nil; b["cover"] = nil; b["sticker"] = nil; return b }
        json["holdings"] = (json["holdings"] as? [[String: Any]])?.map { h in var h = h; h["updatedAt"] = nil; h["portfolio"] = nil; for k in ["id", "memory", "memoryDate", "memoryPhoto"] { h[k] = nil }; return h }
        json["wishes"] = (json["wishes"] as? [[String: Any]])?.map { w in var w = w; XCTAssertNotNil(w["id"]); w["id"] = nil; return w }
        try JSONSerialization.data(withJSONObject: json).write(to: file)
        XCTAssertEqual(try BackupService.restore(from: file, context: b.mainContext, spreads: new), .init(added: 4, kept: 0))
        XCTAssertEqual(try b.mainContext.fetch(FetchDescriptor<Binder>()).map(\.firstPageLeft), [false])
        XCTAssertEqual(try b.mainContext.fetchCount(FetchDescriptor<ArtPick>()), 0)
        XCTAssertEqual(try b.mainContext.fetch(FetchDescriptor<Holding>()).map(\.quantity), [2])
        XCTAssertEqual(try BackupService.restore(from: file, context: a.mainContext, spreads: old), .init(added: 0, kept: 4), "on the phone it came from")
    }

    /// Portfolios come back with their cards. One of the same name is the same one, and a copy you have put elsewhere stays there.
    func testPortfoliosComeBack() throws {
        let a = try empty(), b = try empty(), c = a.mainContext
        let trades = Portfolio(name: "Trades"), slabs = Portfolio(name: "Slabs"); trades.createdAt = day; slabs.createdAt = day
        c.insert(trades); c.insert(slabs)
        for (n, home) in [trades.id, trades.id, slabs.id, nil].enumerated() {
            let h = Holding(cardID: "english/base-set/\(n + 1)", variantID: nil); h.portfolioID = home; h.createdAt = day.addingTimeInterval(Double(n) + 0.7); h.updatedAt = h.createdAt; c.insert(h)
        }
        try c.save()
        let file = try BackupService.export(context: c, spreads: old)
        func homes(_ c: ModelContext) throws -> [String] {
            let names = Dictionary(uniqueKeysWithValues: try c.fetch(FetchDescriptor<Portfolio>()).map { ($0.id, $0.name) })
            return try c.fetch(FetchDescriptor<Holding>()).map { "\($0.cardID.suffix(1)) \($0.portfolioID.map { names[$0] ?? "?" } ?? "none")" }.sorted()
        }
        let all = ["1 Trades", "2 Trades", "3 Slabs", "4 none"]
        XCTAssertEqual(try BackupService.restore(from: file, context: b.mainContext, spreads: new), .init(added: 6, kept: 0)); XCTAssertEqual(try homes(b.mainContext), all)
        XCTAssertEqual(try BackupService.restore(from: file, context: b.mainContext, spreads: new), .init(added: 0, kept: 6))

        // Deleted with the cards kept, and one of them moved since.
        let copies = try c.fetch(FetchDescriptor<Holding>())
        for h in copies where h.portfolioID == trades.id { h.portfolioID = h.cardID.hasSuffix("2") ? slabs.id : nil }
        c.delete(trades); try c.save()
        XCTAssertEqual(try homes(c), ["1 none", "2 Slabs", "3 Slabs", "4 none"])
        XCTAssertEqual(try BackupService.restore(from: file, context: c, spreads: old), .init(added: 1, kept: 5)); XCTAssertEqual(try homes(c), ["1 Trades", "2 Slabs", "3 Slabs", "4 none"])

        // All cards removed, and a portfolio of the same name made anew.
        for h in try c.fetch(FetchDescriptor<Holding>()) { c.delete(h) }
        for p in try c.fetch(FetchDescriptor<Portfolio>()) { c.delete(p) }
        let anew = Portfolio(name: "Trades"); c.insert(anew); try c.save()
        XCTAssertEqual(try BackupService.restore(from: file, context: c, spreads: old), .init(added: 5, kept: 1)); XCTAssertEqual(try homes(c), all)
        XCTAssertEqual(try c.fetchCount(FetchDescriptor<Portfolio>()), 2)
        XCTAssertEqual(Set(BackupService.saved().map(\.file.lastPathComponent)).intersection([file.lastPathComponent]).count, 1, "the app lists the files it has")
    }

    /// Restoring adds and never takes away, and an artwork has one decision: the one made since.
    func testRestoringLeavesWhatIsThere() throws {
        let a = try empty(), b = try empty()
        try fill(a.mainContext)
        let file = try BackupService.export(context: a.mainContext, spreads: old), c = b.mainContext
        c.insert(Holding(cardID: "english/base-set/1", variantID: nil)); c.insert(ArtPick(artKey: "painting-9", cardID: "japanese/base/2", state: .skipped, blind: false)); try c.save()
        XCTAssertEqual(try BackupService.restore(from: file, context: c, spreads: new), .init(added: 7, kept: 1))
        XCTAssertEqual(Set(try c.fetch(FetchDescriptor<Holding>()).map(\.cardID)), ["english/base-set/1", "english/base-set/4"])
        let picks = try c.fetch(FetchDescriptor<ArtPick>(sortBy: [SortDescriptor(\.artKey)]))
        XCTAssertEqual(picks.map(\.artKey), ["painting-3", "painting-9"]); XCTAssertEqual(picks.map(\.state), [.saved, .skipped]); XCTAssertEqual(picks.map(\.isSecret), [true, false])
        XCTAssertTrue(files().subtracting(before).contains { $0.hasPrefix("PocketArchive-pre-restore") }, "what was there before is kept as a file too")
    }
}

/// The data models of build 47 as they are stored. They must never change: phones out there have stores like this.
enum Build47 {
    static let models: [any PersistentModel.Type] = [Holding.self, WishlistEntry.self, Binder.self, UserList.self, ActivityEvent.self, UserProfile.self, ImageReport.self]

    @Model final class Holding {
        var id: UUID = UUID()
        var cardID: String = ""
        var variantID: String? = nil
        var conditionRaw: String = "NM"
        var quantity: Int = 1
        var gradingCompany: String = ""
        var grade: String = ""
        var certNumber: String = ""
        var purchasePrice: Double? = nil
        var currency: String = "USD"
        var purchaseDate: Date? = nil
        var seller: String = ""
        var storageLocation: String = ""
        var notes: String = ""
        var createdAt: Date = Date()
        var updatedAt: Date = Date()
        init() {}
    }
    @Model final class WishlistEntry {
        var id: UUID = UUID()
        var kindRaw: String = "printing"
        var cardID: String? = nil
        var variantID: String? = nil
        var paintingID: String? = nil
        var languageLimit: String? = nil
        var minConditionRaw: String = "LP"
        var quantity: Int = 1
        var priority: Int = 2
        var targetPrice: Double? = nil
        var currency: String = "USD"
        var notes: String = ""
        var stateRaw: String = "wanted"
        var historyJSON: String = "[]"
        var displayName: String = ""
        var createdAt: Date = Date()
        init() {}
    }
    @Model final class Binder {
        var id: UUID = UUID()
        var name: String = "Binder"
        var modeRaw: String = "custom"
        var representativeRaw: String = "ownedFirst"
        var includeWorldChampionship: Bool = false
        var includeJumbo: Bool = false
        var includeErrors: Bool = false
        var sourceJSON: String = ""
        var layoutData: Data = Data()
        var createdAt: Date = Date()
        var updatedAt: Date = Date()
        init() {}
    }
    @Model final class UserList {
        var id: UUID = UUID()
        var name: String = "List"
        var kindRaw: String = "manual"
        var parameter: String = ""
        var cardIDs: [String] = []
        var createdAt: Date = Date()
        init() {}
    }
    @Model final class ActivityEvent {
        var id: UUID = UUID()
        var date: Date = Date()
        var kind: String = ""
        var summary: String = ""
        var cardID: String? = nil
        init() {}
    }
    @Model final class UserProfile {
        var id: UUID = UUID()
        var name: String = ""
        var bio: String = ""
        @Attribute(.externalStorage) var avatarData: Data? = nil
        @Attribute(.externalStorage) var bannerData: Data? = nil
        var preferredLanguage: String = "both"
        init() {}
    }
    @Model final class ImageReport {
        var id: UUID = UUID()
        var cardID: String = ""
        var variantID: String? = nil
        var imageID: String? = nil
        var reason: String = ""
        var date: Date = Date()
        init() {}
    }
}
