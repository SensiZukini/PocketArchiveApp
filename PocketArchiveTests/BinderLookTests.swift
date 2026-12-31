import XCTest
@testable import PocketArchive

final class BinderLookTests: XCTestCase {
    func testACoverWearsOffOverAYear() {
        let made = Date(timeIntervalSince1970: 1_750_000_000), day = 24.0 * 3600
        XCTAssertEqual(CoverLook.wear(since: made, now: made), 0)
        XCTAssertEqual(CoverLook.wear(since: made, now: made.addingTimeInterval(365 * day / 2)), 0.5, accuracy: 0.001)
        XCTAssertEqual(CoverLook.wear(since: made, now: made.addingTimeInterval(4000 * day)), 1)
        XCTAssertEqual(CoverLook.wear(since: made, now: made.addingTimeInterval(-day)), 0, "a clock turned back")
    }

    func testABinderWithoutAChoiceHasNone() {
        let b = Binder(name: "Plain", mode: .artwork)
        XCTAssertNil(b.look.color); XCTAssertNil(b.look.sticker)
        b.coverRaw = "fire"; b.stickerRaw = "star"
        XCTAssertEqual(b.look.color, .fire); XCTAssertEqual(b.look.sticker, .star)
    }

    func testAFinishedPageIsCelebratedOnce() throws {
        let name = "pages-\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: name)), page = UUID()
        defer { defaults.removePersistentDomain(forName: name) }
        XCTAssertTrue(FinishedPages.isNew(page, defaults: defaults))
        XCTAssertFalse(FinishedPages.isNew(page, defaults: defaults))
        XCTAssertTrue(FinishedPages.isNew(UUID(), defaults: defaults))
    }
}
