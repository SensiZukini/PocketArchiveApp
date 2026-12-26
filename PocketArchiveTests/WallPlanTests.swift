@testable import PocketArchive
import XCTest

/// Every tile of a wall has its place before it is drawn, and those near the screen are found without looking at the others.
final class WallPlanTests: XCTestCase {
    private let card = 63.0 / 88

    func testAGridFillsTheWidth() {
        // Seven cards, three to a row, on a page 362 points wide. The fourth has a second line under it.
        let captions = [30.0, 30, 30, 44, 30, 30, 30].map { WallPlan.Caption(height: $0) }
        let p = WallPlan.grid(captions, columns: 3, shape: card, gap: 12, between: 18)
        let w = (362.0 - 24) / 3, h = w / card, tops = p.tops(362)
        XCTAssertEqual(p.rows.map(\.tiles), [0..<3, 3..<6, 6..<7])
        XCTAssertEqual(tops[1], h + 30 + 18, accuracy: 1e-9)
        XCTAssertEqual(tops[2] - tops[1], h + 44 + 18, accuracy: 1e-9)   // as tall as its tallest
        XCTAssertEqual(p.height(tops), 3 * h + 30 + 44 + 30 + 2 * 18, accuracy: 1e-9)
        for (n, x) in [(0, 0), (1, w + 12), (2, 2 * (w + 12)), (5, 2 * (w + 12)), (6, 0)] {
            let t = p.place(n, 362, tops)
            XCTAssertEqual(t.x, x, accuracy: 1e-9); XCTAssertEqual(t.width, w, accuracy: 1e-9); XCTAssertEqual(t.y, tops[n / 3])
        }
        // A single card is as large as in a full row.
        let one = WallPlan.grid([.init(height: 30)], columns: 3, shape: card, gap: 12, between: 18)
        XCTAssertEqual(one.place(0, 362, one.tops(362)).width, w, accuracy: 1e-9)
    }

    func testAnAlbumFillsTheWidthAndKeepsTheOrder() {
        var rng = Seeded(state: 7)
        let shapes = (0..<400).map { _ in Double.random(in: 0.6...1.7, using: &rng) }
        for goal in [1.2, 1.55, 2.35, 3.1] {
            let p = WallPlan.album(shapes, goal: goal, captions: Array(repeating: .init(height: 21), count: 400), gap: 8, between: 14), tops = p.tops(362)
            XCTAssertEqual(p.rows.flatMap { Array($0.tiles) }, Array(0..<400), "every picture once, in order")
            for (n, r) in p.rows.enumerated() {
                let end = p.place(r.tiles.upperBound - 1, 362, tops), start = p.place(r.tiles.lowerBound, 362, tops)
                XCTAssertEqual(start.x, 0)
                // As wide as the page, unless what is in it would get much higher than the other rows that way.
                if shapes[r.tiles].reduce(0, +) >= goal * 0.72 { XCTAssertEqual(end.x + end.width, 362, accuracy: 1e-6, "row \(n)") }
                else { XCTAssertLessThan(end.x + end.width, 362); XCTAssertLessThan(start.width / shapes[r.tiles.lowerBound], 362 / goal * 1.4) }
                XCTAssertEqual(tops[n + 1] - tops[n], start.width / shapes[r.tiles.lowerBound] + 21 + 14, accuracy: 1e-6)
            }
        }
        // One small picture alone doesn't fill the page.
        let one = WallPlan.album([0.716], goal: 2.35, captions: [.init(height: 21)], gap: 8, between: 14)
        XCTAssertLessThan(one.place(0, 362, one.tops(362)).width, 170)
    }

    func testTheTilesNearTheScreen() {
        let p = WallPlan.grid(Array(repeating: .init(height: 30), count: 10_000), columns: 3, shape: card, gap: 12, between: 18), tops = p.tops(362)
        for from in stride(from: -3000.0, through: tops.last! + 3000, by: 977) {
            let there = p.tiles(from: from, to: from + 2400, tops)
            let slow = p.rows.indices.filter { tops[$0 + 1] > from && tops[$0] < from + 2400 }
            if let a = slow.first, let b = slow.last { XCTAssertEqual(there, p.rows[a].tiles.lowerBound..<p.rows[b].tiles.upperBound, "\(from)") }
            else { XCTAssertEqual(there, from < 0 ? 0..<3 : 9_999..<10_000, "the nearest row, \(from)") }
            XCTAssertLessThan(there.count, 45)
        }
    }

    func testAnEmptyWall() {
        for p in [WallPlan.grid([], columns: 3, shape: card, gap: 12, between: 18), .album([], goal: 2, captions: [], gap: 8, between: 14)] {
            XCTAssertEqual(p.tops(362), [0]); XCTAssertEqual(p.height(p.tops(362)), 0); XCTAssertEqual(p.tiles(from: 0, to: 900, p.tops(362)), 0..<0)
        }
    }

    /// A name that is too long for its picture gets another line, and only then.
    func testLongNamesGetTheirRoom() {
        // Every letter ten points wide, a blank five.
        let letters = LetterWidths { $0 == " " ? 5 : 10 }
        XCTAssertEqual(letters.needs("Pikachu").one, 70); XCTAssertEqual(letters.needs("Pikachu").two, 70, "one word stays in one piece")
        XCTAssertEqual(letters.needs("Mr. Mime").one, 75); XCTAssertEqual(letters.needs("Mr. Mime").two, 40)
        XCTAssertEqual(letters.needs("Team Rocket's Mewtwo ex").two, 125, "Team Rocket's, and Mewtwo ex below it")
        XCTAssertEqual(letters.needs("ピカチュウ").one, 50); XCTAssertEqual(letters.needs("").one, 0)

        func caption(_ name: String, lines: Int = 2) -> WallPlan.Caption {
            let n = letters.needs(name)
            return .init(height: 40, line: 18, one: n.one, two: lines > 2 ? n.two : 0)
        }
        let long = caption("Team Rocket's Mewtwo ex"), three = caption("Team Rocket's Mewtwo ex", lines: 3)
        XCTAssertEqual([240, 215, 214, 125, 124, 10].map(long.height), [40, 40, 58, 58, 58, 58])
        XCTAssertEqual([240, 215, 214, 125, 124, 10].map(three.height), [40, 40, 58, 58, 76, 76])

        // Only its own row gets higher, and only where the pictures are narrower than the name.
        let names = ["Gastly", "Switch", "Mew ex", "Giovanni's Charisma", "Gastly", "Switch", "Gastly"].map { caption($0) }
        for (page, more) in [(362.0, 18.0), (900, 0)] {
            let p = WallPlan.grid(names, columns: 3, shape: card, gap: 12, between: 18), tops = p.tops(page), h = (page - 24) / 3 / card
            for (row, extra) in [0, more, 0].enumerated() { XCTAssertEqual(tops[row + 1] - tops[row], h + 58 + extra, accuracy: 1e-9, "row \(row), page \(page)") }
        }
        // In an album every picture has its own width: the same name fits under the wide one, but not under the narrow one.
        let two = [caption("Lapras ex"), caption("Lapras ex")]
        for (shapes, more) in [([1.4, 1.4], 0.0), ([1.9, 0.6], 18)] {
            let p = WallPlan.album(shapes, goal: 2.35, captions: two, gap: 8, between: 14), tops = p.tops(362), h = 354 / shapes.reduce(0, +)
            XCTAssertEqual(tops[1], h + 40 + more + 14, accuracy: 1e-9)
        }
    }

    // MARK: Lists whose rows are as tall as what is in them

    func testWhatWasScrolledPastNeverMoves() {
        // 500 rows, some with a second line. One scrolls down a screen at a time.
        let real = (0..<500).map { $0 % 7 == 0 ? 92.0 : 68 }, list = RowHeights<Int>()
        _ = list.show(Array(0..<500), columns: 1, between: 0, guess: 60, size: 1)
        XCTAssertEqual(list.tops(362).last, 500 * 60)
        var y = 0.0, was: [Int: Double] = [:]
        while y < 20_000 {
            for r in WallPlan.rows(list.tops(362), from: y - 600, to: y + 1840) { list.learn(real[r], tile: r, page: 362) }
            let tops = list.tops(362), there = WallPlan.rows(tops, from: y, to: y + 874)
            for r in 0..<there.upperBound { if let before = was[r] { XCTAssertEqual(tops[r], before, "row \(r) moved") }; was[r] = tops[r] }
            XCTAssertGreaterThan(there.count, 9)
            y += 240
        }
        XCTAssertEqual(list.tops(362)[100], real[..<100].reduce(0, +))
        XCTAssertEqual(list.tops(362).last!, real.reduce(0, +), accuracy: 200, "those that haven't been there are taken for as tall as the others on average")
    }

    func testAListRemembersItsRows() {
        let list = RowHeights<String>()
        let first = list.show(["a", "b", "c", "d"], columns: 1, between: 10, guess: 60, size: 1)
        for (n, h) in [70.0, 90, 70, 110].enumerated() { list.learn(h, tile: n, page: 362) }
        XCTAssertEqual(list.tops(362), [0, 80, 180, 260, 380])
        XCTAssertEqual(list.show(["a", "b", "c", "d"], columns: 1, between: 10, guess: 60, size: 1), first, "nothing new")
        // Filtered, and then all of them again.
        XCTAssertNotEqual(list.show(["d", "b"], columns: 1, between: 10, guess: 60, size: 1), first)
        XCTAssertEqual(list.tops(362), [0, 120, 220])
        _ = list.show(["a", "b", "c", "d", "e"], columns: 1, between: 10, guess: 60, size: 1)
        XCTAssertEqual(list.tops(362), [0, 80, 180, 260, 380, 475])   // the new one as tall as the others on average
        // At another text size or another width, all of them are measured again.
        _ = list.show(["a", "b"], columns: 1, between: 0, guess: 60, size: 2); XCTAssertEqual(list.tops(362), [0, 60, 120])
        list.learn(99, tile: 0, page: 362); list.learn(50, tile: 1, page: 300)
        XCTAssertEqual(list.tops(300), [0, 50, 100]); XCTAssertEqual(list.tops(362), [0, 99, 198], "each width knows its own rows")
        list.learn(1, tile: 7, page: 300); XCTAssertEqual(list.tops(300), [0, 50, 100], "one that is no longer there")
        XCTAssertEqual(list.tops(200), [0, 50, 100], "a width nothing is known about: as at the last one")
    }

    /// SwiftUI asks about widths in any order and as often as it likes. An answer must not depend on what it asked before, or a page
    /// that is asked twice a pass never comes to rest.
    func testOneWidthDoesNotChangeTheAnswerAtAnother() {
        let list = RowHeights<Int>()
        let first = list.show([1, 2, 3], columns: 1, between: 0, guess: 60, size: 1)
        for _ in 0..<3 {
            for t in 0..<3 { list.learn(70, tile: t, page: 362); list.learn(88, tile: t, page: 362.5) }
            XCTAssertEqual(list.tops(362), [0, 70, 140, 210]); XCTAssertEqual(list.tops(362.5), [0, 88, 176, 264]); XCTAssertEqual(list.tops(362), [0, 70, 140, 210])
        }
        // Not every width a page ever had is kept, and those that are know the rows the list had before.
        for w in 0..<40 { list.learn(50, tile: 0, page: 100 + Double(w)) }
        list.learn(70, tile: 0, page: 362)
        XCTAssertNotEqual(list.show([3, 1], columns: 1, between: 0, guess: 60, size: 1), first)
        XCTAssertEqual(list.tops(362), [0, 70, 140]); XCTAssertEqual(list.tops(139), [0, 50, 100])
    }

    func testARowOfTilesIsAsTallAsItsTallest() {
        let grid = RowHeights<Int>()
        _ = grid.show(Array(0..<7), columns: 3, between: 12, guess: 100, size: 1)
        for (n, h) in [120.0, 140, 120, 120, 120, 120].enumerated() { grid.learn(h, tile: n, page: 360) }
        XCTAssertEqual(grid.tops(360), [0, 152, 284, 426])
        XCTAssertEqual(WallPlan.rows(grid.tops(360), from: 150, to: 290), 0..<3); XCTAssertEqual(WallPlan.rows(grid.tops(360), from: 160, to: 280), 1..<2)
        _ = grid.show([], columns: 3, between: 12, guess: 100, size: 1)
        XCTAssertEqual(grid.tops(360), [0]); XCTAssertEqual(WallPlan.rows(grid.tops(360), from: 0, to: 900), 0..<0)
    }

    /// A page that hasn't been laid out yet has no width.
    func testNoWidth() {
        let p = WallPlan.grid(Array(repeating: .init(height: 30), count: 4), columns: 3, shape: card, gap: 12, between: 18), tops = p.tops(0)
        XCTAssertTrue(tops.allSatisfy(\.isFinite)); XCTAssertEqual(p.place(1, 0, tops).width, 0)
    }

    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 { state = state &* 6364136223846793005 &+ 1442695040888963407; return state ^ (state >> 29) }
    }
}
