import XCTest
@testable import PocketArchive

/// Which version of a card is recorded, from what the pictures say about its foil.
final class ScanVersionTests: XCTestCase {
    private func version(_ id: String, _ finish: String?, edition: String? = nil, stamp: String = "") -> CardVariant {
        CardVariant(cardID: "c", variantID: id, name: id, role: nil, finish: finish, edition: edition, stamp: stamp, distribution: nil, tell: nil, imageID: nil, imageExact: false)
    }
    /// A finish seen this clearly.
    private func seen(_ k: CardFinish.Kind, _ by: Float = 6) -> CardFinish { CardFinish(logits: CardFinish.Kind.allCases.map { $0 == k ? by : 0 })! }

    func testTheFoilPicksTheVersion() {
        let all = [version("standard", "non_holo"), version("reverse", "reverse_holo")]
        XCTAssertEqual(ScanVersion.pick(all, usual: "standard", firstEdition: false, finish: seen(.reverse)).id, "reverse")
        XCTAssertEqual(ScanVersion.pick(all, usual: "standard", firstEdition: false, finish: seen(.plain)).id, "standard")
        XCTAssertFalse(ScanVersion.pick(all, usual: "standard", firstEdition: false, finish: seen(.reverse)).ask)
        XCTAssertTrue(ScanVersion.pick(all, usual: "standard", firstEdition: false, finish: seen(.reverse, 0.5)).ask, "hardly more likely than the other")
    }

    func testAFinishTheCardDoesNotComeInIsNeverChosen() {
        let holo = [version("holo", "holo"), version("reverse", "reverse_holo")]
        let v = ScanVersion.pick(holo, usual: "holo", firstEdition: false, finish: CardFinish(logits: [9, 5, 1, 0, 0, 0]))
        XCTAssertEqual(v.id, "holo"); XCTAssertFalse(v.ask)
        let only = ScanVersion.pick([version("standard", "non_holo")], usual: "standard", firstEdition: false, finish: seen(.reverse))
        XCTAssertEqual(only.id, "standard"); XCTAssertFalse(only.ask, "there is nothing to choose")
    }

    func testWithoutTheFinishModelItIsTheUsualVersion() {
        let v = ScanVersion.pick([version("reverse", "reverse_holo"), version("standard", "non_holo")], usual: "standard", firstEdition: false, finish: nil)
        XCTAssertEqual(v.id, "standard"); XCTAssertFalse(v.ask)
    }

    func testStampedPrintsAndEditionsStayApart() {
        let all = [version("unlimited", "holo", edition: "unlimited"), version("first", "holo", edition: "first_edition"),
                   version("prerelease", "reverse_holo", stamp: "prerelease"), version("first-reverse", "reverse_holo", edition: "first_edition"), version("reverse", "reverse_holo", edition: "unlimited")]
        XCTAssertEqual(ScanVersion.pick(all, usual: "unlimited", firstEdition: false, finish: seen(.reverse)).id, "reverse", "a stamp would have to be seen")
        XCTAssertEqual(ScanVersion.pick(all, usual: "unlimited", firstEdition: true, finish: seen(.reverse)).id, "first-reverse")
        XCTAssertEqual(ScanVersion.pick(all, usual: "unlimited", firstEdition: true, finish: nil).id, "first")
    }

    func testPatternsTheModelCannotNameAreAsked() {
        let all = [version("standard", "non_holo"), version("love", "love_ball"), version("energy", "energy_symbol")]
        XCTAssertTrue(ScanVersion.pick(all, usual: "standard", firstEdition: false, finish: seen(.symbols)).ask)
        XCTAssertFalse(ScanVersion.pick(all, usual: "standard", firstEdition: false, finish: seen(.plain)).ask)
    }

    func testLooksAreAveraged() throws {
        var f = seen(.plain, 1)
        for _ in 0..<3 { f.add(seen(.reverse, 4)) }
        XCTAssertEqual(f.looks, 4)
        XCTAssertEqual(f.best(of: [.plain, .reverse])?.kind, .reverse)
        XCTAssertNil(CardFinish(logits: [1, 2]), "not this model's answer")
        XCTAssertNil(CardFinish(logits: [.nan, 0, 0, 0, 0, 0]))
        let back = try JSONDecoder().decode(CardFinish.self, from: JSONEncoder().encode(f))
        XCTAssertEqual(back, f)
    }
}
