import XCTest
@testable import PocketArchive

/// What the live scanner takes, when, and how often, with a reader that says what each test tells it to.
final class ScanTrackerTests: XCTestCase {
    /// A card lying in the picture: what the reader makes of it, one answer per reading (the last one repeats).
    final class Scripted: CardReader {
        struct Lying { var quad: Quad; var look: Float; var answers: [Answer]; var finish: CardFinish? }
        struct Answer { var id: String; var similarity = 0.95, quality = ScanQuality.sure, settled = true, number = true }
        var cards: [Lying] = []
        var readings = 0

        func places(in picture: RGBImage) -> [Quad] { cards.map(\.quad) }
        func read(_ quad: Quad, in picture: RGBImage, beside: [String]) -> CardReading {
            let i = at(quad), a = cards[i].answers[0]
            if cards[i].answers.count > 1 { cards[i].answers.removeFirst() }
            readings += 1
            return CardReading(quad: quad, matches: [.init(cardID: a.id, similarity: a.similarity)], quality: a.quality, isSettled: a.settled, numberAgrees: a.number,
                               otherLanguage: nil, isFirstEdition: false, finish: cards[i].finish, picture: ScanTrackerTests.blank, fingerprint: [cards[i].look, (1 - cards[i].look * cards[i].look).squareRoot()])
        }
        func look(_ upright: [Quad], finishes: [Bool], in picture: RGBImage) -> [CardLook] {
            zip(upright, finishes).map { q, f in let c = cards[at(q)]; return CardLook(fingerprint: [c.look, (1 - c.look * c.look).squareRoot()], finish: f ? c.finish : nil) }
        }
        private func at(_ q: Quad) -> Int { cards.indices.max { ScanGeometry.overlap(cards[$0].quad, q) < ScanGeometry.overlap(cards[$1].quad, q) }! }
    }
    static let blank = RGBImage(width: 1, height: 1, pixels: [0, 0, 0])

    private func box(_ x: Double, _ y: Double = 0) -> Quad {
        [ScanPoint(x: x, y: y), ScanPoint(x: x + 63, y: y), ScanPoint(x: x + 63, y: y + 88), ScanPoint(x: x, y: y + 88)]
    }
    private func run(_ t: ScanTracker, _ r: Scripted, frames: Int) throws -> [ScanTracker.Find] {
        try (0..<frames).flatMap { _ in try t.step(Self.blank, with: r) }
    }

    func testACertainCardIsTakenOnce() throws {
        let t = ScanTracker(), r = Scripted()
        r.cards = [.init(quad: box(0), look: 1, answers: [.init(id: "a")])]
        XCTAssertTrue(try run(t, r, frames: 1).isEmpty, "a card is read only once it lies still")
        let finds = try run(t, r, frames: 30)
        XCTAssertEqual(finds.map(\.reading.best?.cardID), ["a"])
        XCTAssertEqual(r.readings, 1)
        XCTAssertEqual(finds.first?.check, false)
    }

    func testWithoutItsNumberACardHasToComeOutTheSameTwice() throws {
        let t = ScanTracker(), r = Scripted()
        r.cards = [.init(quad: box(0), look: 1, answers: [.init(id: "a", number: false), .init(id: "b", number: false), .init(id: "a", number: false)])]
        let finds = try run(t, r, frames: 10)
        XCTAssertEqual(finds.map(\.reading.best?.cardID), ["a"]); XCTAssertEqual(finds.first?.check, false)
        XCTAssertEqual(r.readings, 3)
    }

    func testAnUndecidedCardIsTakenWithAMark() throws {
        let t = ScanTracker(), r = Scripted()
        let doubt = { (id: String) in Scripted.Answer(id: id, quality: .printingUnclear, settled: false) }
        r.cards = [.init(quad: box(0), look: 1, answers: [doubt("a"), doubt("b"), doubt("b"), doubt("a"), doubt("b")])]
        let finds = try run(t, r, frames: 20)
        XCTAssertEqual(finds.map(\.reading.best?.cardID), ["b"], "the card it was most often taken for")
        XCTAssertEqual(finds.first?.check, true)
        XCTAssertEqual(t.places.map(\.state), [.found("b", check: true)])
    }

    func testBacksAndStrangersAreNeverTaken() throws {
        let t = ScanTracker(), r = Scripted()
        r.cards = [.init(quad: box(0), look: 1, answers: [.init(id: "a", similarity: 0.9, quality: .back)]),
                   .init(quad: box(100), look: 1, answers: [.init(id: "b", similarity: 0.5, quality: .unsure, settled: true)])]
        XCTAssertTrue(try run(t, r, frames: 25).isEmpty)
        XCTAssertEqual(Set(t.places.map(\.state)), [.back, .unknown])
        // Turned over, it is read after all.
        r.cards[0].answers = [.init(id: "a")]
        XCTAssertEqual(try run(t, r, frames: 10).map(\.reading.best?.cardID), ["a"])
    }

    func testAPageGivesEveryCard() throws {
        let t = ScanTracker(), r = Scripted()
        r.cards = (0..<9).map { n in .init(quad: box(Double(n % 3) * 70, Double(n / 3) * 95), look: 1, answers: [.init(id: "c\(n)")]) }
        let finds = try run(t, r, frames: 8)
        XCTAssertEqual(Set(finds.compactMap { $0.reading.best?.cardID }), Set((0..<9).map { "c\($0)" }))
        XCTAssertEqual(finds.count, 9)
    }

    /// Dealing cards onto one spot: the box hardly changes, the card does.
    func testACardExchangedInPlaceIsNoticed() throws {
        let t = ScanTracker(), r = Scripted()
        r.cards = [.init(quad: box(0), look: 1, answers: [.init(id: "a")])]
        XCTAssertEqual(try run(t, r, frames: 5).count, 1)
        r.cards = [.init(quad: box(1), look: 0.2, answers: [.init(id: "b")])]
        XCTAssertEqual(try run(t, r, frames: 12).map(\.reading.best?.cardID), ["b"])
    }

    func testMovingCardsKeepTheirPlaceAndMovingFastWaits() throws {
        let t = ScanTracker(), r = Scripted()
        r.cards = [.init(quad: box(0), look: 1, answers: [.init(id: "a")])]
        for n in 0..<3 { r.cards[0].quad = box(Double(n) * 20); XCTAssertTrue(try t.step(Self.blank, with: r).isEmpty, "too fast to read") }
        XCTAssertEqual(try run(t, r, frames: 3).count, 1)
        for n in 0..<20 { r.cards[0].quad = box(40 + Double(n) * 8); XCTAssertTrue(try t.step(Self.blank, with: r).isEmpty, "still the same card") }
        r.cards = []
        XCTAssertTrue(try run(t, r, frames: 5).isEmpty); XCTAssertTrue(t.places.isEmpty)
    }

    func testTwoCopiesSideBySideAreTwo() throws {
        let t = ScanTracker(), r = Scripted()
        r.cards = [.init(quad: box(0), look: 1, answers: [.init(id: "a")]), .init(quad: box(100), look: 1, answers: [.init(id: "a")])]
        XCTAssertEqual(try run(t, r, frames: 6).map(\.isSecondCopy), [false, true])
    }

    func testCardsOffTheScreenAreLeftAlone() throws {
        let t = ScanTracker(), r = Scripted()
        r.cards = [.init(quad: box(500), look: 1, answers: [.init(id: "a")])]
        for _ in 0..<5 { XCTAssertTrue(try t.step(Self.blank, with: r, isVisible: { $0.x < 400 }).isEmpty) }
        XCTAssertEqual(r.readings, 0)
    }

    /// Foil shows at one angle and not at another: a card already taken is looked at a few more times.
    func testTheFoilOfATakenCardIsLookedAtAgain() throws {
        let t = ScanTracker(), r = Scripted()
        r.cards = [.init(quad: box(0), look: 1, answers: [.init(id: "a")], finish: CardFinish(logits: [2, 0, 0, 0, 0, 0]))]
        var finds: [ScanTracker.Find] = [], seen = 0
        for _ in 0..<40 {
            finds += try t.step(Self.blank, with: r)
            for s in t.seen { XCTAssertEqual(s.place, finds.first?.place); seen += 1 }
        }
        XCTAssertEqual(finds.count, 1)
        XCTAssertEqual(finds.first?.reading.finish?.looks, 1)
        XCTAssertEqual(seen, ScanTracker.glances, "not for ever: that would only warm the phone")
    }
}
