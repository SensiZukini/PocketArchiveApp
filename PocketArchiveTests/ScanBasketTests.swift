import XCTest
@testable import PocketArchive

/// Scanned cards on their way to the collection, on the bundled fixture catalog.
@MainActor
final class ScanBasketTests: XCTestCase {
    private var catalog: CatalogStore!
    private var folder: URL!

    override func setUp() async throws {
        let db = try XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite"))
        catalog = try CatalogStore(root: db.deletingLastPathComponent())
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("scans-\(UUID().uuidString)")
    }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private func reading(_ ids: String..., firstEdition: Bool = false, language: String? = nil, finish: CardFinish? = nil) -> CardReading {
        CardReading(quad: [], matches: ids.enumerated().map { .init(cardID: $0.element, similarity: 0.95 - Double($0.offset) * 0.01) }, quality: .sure, isSettled: true, numberAgrees: true,
                    otherLanguage: language, isFirstEdition: firstEdition, finish: finish, picture: RGBImage(width: 1, height: 1, pixels: [0, 0, 0]), fingerprint: [])
    }
    @discardableResult
    private func take(_ b: ScanBasket, _ r: CardReading, check: Bool = false, another: Bool = false, photo: UIImage? = nil) -> ScanBasket.Taken? {
        b.take(r, check: check, another: another, condition: .lp, photo: photo, catalog: catalog)
    }

    func testTheSameCardSeenAgainIsNotCountedTwice() throws {
        let b = ScanBasket(folder: nil)
        guard case .new(let id) = try XCTUnwrap(take(b, reading("english/base-set/4", "english/base-set/1"))) else { return XCTFail("new") }
        XCTAssertEqual(b.items.first?.condition, .lp)
        XCTAssertEqual(b.items.first?.alternatives, ["english/base-set/1"])
        XCTAssertEqual(take(b, reading("english/base-set/4")), .again(id))
        XCTAssertEqual(b.count, 1)
        XCTAssertEqual(take(b, reading("english/base-set/4"), another: true), .copy(id), "two of them lie side by side")
        XCTAssertEqual(b.count, 2)
        XCTAssertEqual(b.items.count, 1)
        XCTAssertNil(take(b, reading("english/base-set/not-a-card")), "a card this catalog doesn't have can't be recorded")
    }

    func testVersionFollowsTheFirstEditionStamp() throws {
        let b = ScanBasket(folder: nil)
        take(b, reading("english/base-set/4"))
        take(b, reading("english/base-set/4", firstEdition: true))
        XCTAssertEqual(b.items.count, 2, "a 1st Edition is another card to its owner")
        XCTAssertEqual(b.items[1].variantID, catalog.card("english/base-set/4")?.defaultVariant)
        let stamped = catalog.variants(card: "english/base-set/4").first { $0.variantID == b.items[0].variantID }
        XCTAssertEqual(stamped?.edition, "first_edition")
        XCTAssertEqual(stamped?.finish, "holo")
    }

    func testChoosingAnotherCardSettlesIt() throws {
        let b = ScanBasket(folder: nil)
        take(b, reading("english/base-set/4", "english/base-set/1"), check: true)
        XCTAssertEqual(b.unchecked.count, 1)
        b.choose("english/base-set/1", for: b.items[0].id, catalog: catalog)
        let i = b.items[0]
        XCTAssertEqual(i.cardID, "english/base-set/1")
        XCTAssertEqual(i.alternatives, ["english/base-set/4"], "the first answer can be taken back")
        XCTAssertTrue(catalog.variants(card: i.cardID).contains { $0.variantID == i.variantID }, "the version belongs to the new card")
        XCTAssertTrue(b.unchecked.isEmpty)
    }

    private func seen(_ k: CardFinish.Kind, _ by: Float = 6) -> CardFinish { CardFinish(logits: CardFinish.Kind.allCases.map { $0 == k ? by : 0 })! }
    private func finish(_ i: ScanItem) -> String? { catalog.variants(card: i.cardID).first { $0.variantID == i.variantID }?.finish }

    func testAReverseHoloIsNotItsNormalCard() throws {
        let b = ScanBasket(folder: nil), id = "english/legendary-treasures/1"
        take(b, reading(id, finish: seen(.plain)))
        XCTAssertEqual(finish(b.items[0]), "non_holo"); XCTAssertEqual(b.items[0].askVersion, false)
        take(b, reading(id, finish: seen(.reverse)))
        XCTAssertEqual(b.items.map(finish), ["reverse_holo", "non_holo"], "two cards to a collector")
        let reverse = b.items[0].id, normal = b.items[1].id
        XCTAssertEqual(take(b, reading(id, finish: seen(.reverse))), .again(reverse))
        XCTAssertEqual(take(b, reading(id, finish: seen(.plain)), another: true), .copy(normal))
        let one = ScanBasket(folder: nil)
        take(one, reading(id, finish: seen(.reverse)))
        XCTAssertEqual(take(one, reading(id, finish: seen(.plain, 2))), .again(one.items[0].id), "a doubtful look is no second card")
    }

    func testMoreLooksSettleTheVersionUntilTheUserDoes() throws {
        let b = ScanBasket(folder: nil), id = "english/legendary-treasures/1"
        take(b, reading(id, finish: seen(.plain, 0.4)))
        let item = b.items[0].id
        XCTAssertEqual(b.unchecked.count, 1, "too close to call")
        for _ in 0..<3 { b.look(item, seen(.reverse), catalog: catalog) }
        XCTAssertEqual(finish(b.items[0]), "reverse_holo"); XCTAssertTrue(b.unchecked.isEmpty)
        b.chooseVersion(catalog.card(id)?.defaultVariant, for: item)
        for _ in 0..<5 { b.look(item, seen(.reverse), catalog: catalog) }
        XCTAssertEqual(finish(b.items[0]), "non_holo", "what the user says stays")
    }

    /// Scans kept by an earlier build know nothing of finishes.
    func testScansOfAnEarlierBuildAreKept() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = #"[{"id":"6B29FC40-CA47-1067-B31D-00DD010662DA","cardID":"english/base-set/4","variantID":"unlimited-holo","condition":"\#(CardCondition.nm.rawValue)","quantity":2,"alternatives":[],"check":false,"firstEdition":false}]"#
        try Data(old.utf8).write(to: folder.appendingPathComponent("items.json"))
        XCTAssertEqual(ScanBasket(folder: folder).count, 2)
    }

    func testScansWaitWhileTheAppIsClosed() async throws {
        let photo = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 56)).image { c in UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: 40, height: 56)) }
        let b = ScanBasket(folder: folder)
        take(b, reading("english/base-set/4", language: "it"), check: true, photo: photo)
        take(b, reading("english/base-set/1"))
        let id = b.items[1].id
        let file = folder.appendingPathComponent("\(id.uuidString).jpg")
        for _ in 0..<50 where !FileManager.default.fileExists(atPath: file.path) { try await Task.sleep(for: .milliseconds(100)) }

        let later = ScanBasket(folder: folder)
        XCTAssertEqual(later.items, b.items)
        XCTAssertEqual(later.items[1].otherLanguage, "it")
        XCTAssertNotNil(later.photo(id))
        later.removeAll()
        XCTAssertTrue(ScanBasket(folder: folder).items.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path), "no photo stays behind")
    }

    /// The picture fills the screen and is cut off at two sides; the outlines have to land on the cards all the same.
    func testOutlinesLandOnTheCards() {
        let f = ScanFit(frame: CGSize(width: 2160, height: 3840), view: CGSize(width: 393, height: 852))   // taller than the frame: cut off left and right
        XCTAssertEqual(f.toView(CGPoint(x: 0.5, y: 0.5)), CGPoint(x: 196.5, y: 426))
        XCTAssertEqual(f.toView(CGPoint(x: 0.5, y: 0)).y, 0, accuracy: 0.01)
        XCTAssertLessThan(f.toView(CGPoint(x: 0, y: 0.5)).x, 0)
        let p = CGPoint(x: 0.31, y: 0.72), back = f.toFrame(f.toView(p))
        XCTAssertEqual(back.x, p.x, accuracy: 1e-9); XCTAssertEqual(back.y, p.y, accuracy: 1e-9)
    }
}
