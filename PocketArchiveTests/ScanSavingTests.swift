import SwiftData
import XCTest
@testable import PocketArchive

/// Scans on their way into the store: each is saved once, or it stays in the basket.
@MainActor
final class ScanSavingTests: XCTestCase {
    private var catalog: CatalogStore!
    private var folder: URL!
    private struct Full: LocalizedError { var errorDescription: String? { "No space is left." } }
    private let fails: (ModelContext) throws -> Void = { _ in throw Full() }

    override func setUp() async throws {
        let db = try XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite"))
        catalog = try CatalogStore(root: db.deletingLastPathComponent())
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("saving-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private func store() throws -> ModelContainer {
        let schema = Schema(UserSchema.models)
        return try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
    }
    private func basket(_ items: [ScanItem]) throws -> ScanBasket {
        try JSONEncoder().encode(items).write(to: folder.appendingPathComponent("items.json"))
        return ScanBasket(folder: folder)
    }
    private func item(_ n: Int, _ quantity: Int = 1, binder: UUID? = nil) -> ScanItem {
        let id = "english/base-set/\(n)"
        return ScanItem(cardID: id, variantID: catalog.card(id)?.defaultVariant, quantity: quantity, binder: binder)
    }
    private let gone = ScanItem(cardID: "english/a-set-that-is-gone/1", variantID: nil, quantity: 3)
    private func copies(_ c: ModelContext) throws -> Int { try c.fetch(FetchDescriptor<Holding>()).reduce(0) { $0 + $1.quantity } }
    private func events(_ c: ModelContext) throws -> Int { try c.fetchCount(FetchDescriptor<ActivityEvent>()) }

    func testAFailedSaveAddsNothingAndTryingAgainAddsEachOnce() throws {
        let box = try store(), c = box.mainContext, scans = (1...50).map { item($0) }, b = try basket(scans)
        let mine = Holding(cardID: "english/base-set/60", variantID: nil); c.insert(mine)   // edited just before, and not saved yet
        for _ in 0..<2 {
            XCTAssertThrowsError(try b.addCurrent(to: c, portfolio: nil, catalog: catalog, saving: fails)) { XCTAssertEqual($0.localizedDescription, "No space is left.") }
            XCTAssertEqual(b.items, scans, "they stay where they are"); XCTAssertEqual(ScanBasket(folder: folder).items, scans)
            try c.save()   // as the app does by itself a moment later
            XCTAssertEqual(try copies(c), 1, "nothing was left behind to be stored"); XCTAssertEqual(try events(c), 0)
        }
        XCTAssertEqual(try b.addCurrent(to: c, portfolio: nil, catalog: catalog), 50)
        XCTAssertEqual(try copies(c), 51); XCTAssertEqual(try events(c), 50)
        XCTAssertTrue(b.items.isEmpty); XCTAssertTrue(ScanBasket(folder: folder).items.isEmpty)
        XCTAssertEqual(try b.addCurrent(to: c, portfolio: nil, catalog: catalog), 0); XCTAssertEqual(try copies(c), 51)
    }

    /// The app ends after the cards were saved and before the basket was emptied.
    func testClosedInBetweenNothingIsCountedTwice() throws {
        let box = try store(), c = box.mainContext, scans = [item(1, 2), item(2)], b = try basket(scans)
        _ = try c.inOnePiece { try ScanRecords.make(scans.map { ($0, $0.quantity) }, portfolio: nil, catalog: catalog, in: c) }
        let later = ScanBasket(folder: folder)
        XCTAssertEqual(later.items, b.items)
        XCTAssertEqual(try later.addCurrent(to: c, portfolio: nil, catalog: catalog), 3); XCTAssertEqual(try copies(c), 3, "they were there already"); XCTAssertEqual(try events(c), 2)
        // Opened again, the app finds that out by itself. A scan taken since stays.
        let again = try basket(scans + [item(3)])
        again.forget(saved: Set(try c.fetch(FetchDescriptor<Holding>()).map(\.id)))
        XCTAssertEqual(again.items.map(\.cardID), ["english/base-set/3"])
    }

    func testAScanOfAnUnknownCardWaits() throws {
        let box = try store(), c = box.mainContext, b = try basket([item(1), gone, item(2, 2)])
        XCTAssertEqual(b.sorted(catalog).known.count, 2); XCTAssertEqual(b.sorted(catalog).unknown, [gone])
        XCTAssertEqual(try b.addCurrent(to: c, portfolio: nil, catalog: catalog), 3, "the unknown one doesn't count")
        XCTAssertEqual(b.items, [gone]); XCTAssertEqual(try copies(c), 3)
        XCTAssertEqual(try b.addCurrent(to: c, portfolio: nil, catalog: catalog), 0); XCTAssertEqual(b.items, [gone], "nothing but unknown ones"); XCTAssertEqual(try events(c), 2)
        b.choose("english/base-set/3", for: gone.id, catalog: catalog)
        XCTAssertEqual(try b.addCurrent(to: c, portfolio: nil, catalog: catalog), 3); XCTAssertTrue(b.items.isEmpty)
    }

    func testWhatIsRecorded() throws {
        let box = try store(), c = box.mainContext, shelf = UUID()
        var i = item(4, 2); i.otherLanguage = "it"; i.condition = .damaged
        let b = try basket([i])
        XCTAssertEqual(try b.addCurrent(to: c, portfolio: shelf, catalog: catalog), 2)
        let h = try XCTUnwrap(try c.fetch(FetchDescriptor<Holding>()).first)
        XCTAssertEqual([h.cardID, h.variantID, h.notes], [i.cardID, i.variantID, "Printed in Italian"]); XCTAssertEqual(h.condition, .damaged); XCTAssertEqual(h.quantity, 2)
        XCTAssertEqual(h.portfolioID, shelf); XCTAssertEqual(h.id, i.id, "the record is known by its scan")
    }

    // MARK: Into a binder

    private func binder(_ c: ModelContext) throws -> Binder {
        let b = Binder(name: "Trades", mode: .printing); b.layout = BinderEngine.build(refs: [], columns: 3, rows: 3)
        if b.layout.pages.isEmpty { var l = b.layout; BinderEngine.addPage(&l, columns: 3, rows: 3); b.layout = l }
        c.insert(b); try c.save()
        return b
    }

    func testABinderAndTheCollectionChangeTogetherOrNotAtAll() throws {
        let box = try store(), c = box.mainContext, to = try binder(c), empty = to.layout
        var lost = gone; lost.binder = to.id
        let scans = [item(1, binder: to.id), item(2, 2, binder: to.id)], b = try basket(scans + [lost]); b.aim(at: ScanTarget(binder: to.id))
        func plan() throws -> ScanPlacing { try XCTUnwrap(ScanPlacing(b, [to], catalog: catalog)) }
        func missing() -> [(item: ScanItem, count: Int)] { ScanPlacing.missing(b.sorted(catalog).known, have: [:]) }
        XCTAssertEqual(try plan().plan.steps.count, 3, "an unknown card gets no pocket")

        XCTAssertThrowsError(try b.place(plan(), missing: missing(), record: true, portfolio: nil, catalog: catalog, in: c, saving: fails))
        try c.save()
        XCTAssertEqual(to.layout, empty); XCTAssertEqual(try copies(c), 0); XCTAssertEqual(try events(c), 0); XCTAssertEqual(b.items, scans + [lost])

        let done = try b.place(plan(), missing: missing(), record: true, portfolio: nil, catalog: catalog, in: c)
        XCTAssertEqual(to.layout, done.plan.layout); XCTAssertNotEqual(to.layout, empty); XCTAssertEqual(try copies(c), 3); XCTAssertEqual(b.items, [lost])
        XCTAssertEqual(try c.fetch(FetchDescriptor<Holding>()).map(\.storageLocation), ["Trades", "Trades"])

        // An undo that can't be saved undoes nothing.
        XCTAssertThrowsError(try b.undo(done, in: c, saving: fails))
        try c.save()
        XCTAssertEqual(to.layout, done.plan.layout); XCTAssertEqual(try copies(c), 3); XCTAssertEqual(try events(c), 2); XCTAssertEqual(b.items, [lost])

        try b.undo(done, in: c)
        XCTAssertEqual(to.layout, empty); XCTAssertEqual(try copies(c), 0); XCTAssertEqual(try events(c), 0); XCTAssertEqual(b.items, scans + [lost])
        _ = try b.place(plan(), missing: missing(), record: true, portfolio: nil, catalog: catalog, in: c)
        XCTAssertEqual(try copies(c), 3, "and once more")
    }
}
