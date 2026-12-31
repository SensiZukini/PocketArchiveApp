import XCTest
@testable import PocketArchive

/// Inserts are printed at the size of a real card, 63 by 88 millimetres, or not at all: nothing is ever made smaller on the quiet.
final class PrintPlannerTests: XCTestCase {
    private let sizes = BinderEngine.layouts
    private func pages(_ grids: (Int, Int)...) -> [BinderPage] { grids.map { BinderPage(name: "Page", columns: $0.0, rows: $0.1) } }
    private func planners() -> [PrintPlanner] { Paper.allCases.flatMap { p in [(0.0, 4.0), (2, 8), (3, 10), (6, 20)].map { PrintPlanner(paper: p, gapMM: $0.0, marginMM: $0.1) } } }

    func testThreeByThreeFitsA4AtActualSize() {
        XCTAssertTrue(PrintPlanner(paper: .a4, gapMM: 2, marginMM: 8).fits(columns: 3, rows: 3))
    }
    func testFourByFourDoesNotFitA4AndSplits() {
        let p = PrintPlanner(paper: .a4, gapMM: 2, marginMM: 8)
        XCTAssertFalse(p.fits(columns: 4, rows: 4))
        let tiles = p.tiles(columns: 4, rows: 4)
        XCTAssertEqual(tiles.reduce(0) { $0 + $1.cols.count * $1.rows.count }, 16, "every pocket printed exactly once")
        XCTAssertGreaterThan(tiles.count, 1)
    }
    func testLargerPaperSuggestion() {
        // Tabloid (279.4 × 431.8) has a smaller area than A3 and still holds 4×4 at actual size.
        XCTAssertEqual(PrintPlanner.smallestPaper(columns: 4, rows: 4, gap: 2, margin: 8), .tabloid)
    }
    func testMillimetresToPoints() {
        XCTAssertEqual(Double(PrintPlanner.mmToPt(25.4)), 72, accuracy: 0.0001)
        XCTAssertEqual(Double(PrintPlanner.mmToPt(63)), 178.58, accuracy: 0.01); XCTAssertEqual(Double(PrintPlanner.mmToPt(88)), 249.45, accuracy: 0.01)
    }

    /// Every page size on every paper, whatever is chosen for pages that don't fit.
    func testEveryCardIsOnAnySheetOnceAtItsRealSizeAndInsideTheMargins() {
        for planner in planners() {
            for (c, r) in sizes {
                for choice in OversizeChoice.allCases {
                    let page = pages((c, r)), sheets = planner.sheets(page, chosen: [0], choice: choice) { _ in true }
                    let name = "\(c)×\(r) on \(planner.paper.title), margin \(planner.marginMM), gap \(planner.gapMM), \(choice.rawValue)"
                    XCTAssertEqual(sheets.flatMap(\.cells).map(\.address.slot).sorted(), Array(0..<(c * r)), name)
                    XCTAssertEqual(sheets.map(\.id), Array(1...max(sheets.count, 1)), name)
                    for s in sheets {
                        XCTAssertTrue(s.scale == 1 || choice == .scaledOverview, "only an overview that was asked for is smaller: \(name)")
                        if choice != .largerPaper { XCTAssertEqual(s.paper, planner.paper, name) }
                        let top = planner.marginMM + (s.lie.side ? 0 : PrintPlanner.headerMM), left = planner.marginMM + (s.lie.side ? PrintPlanner.sideMM : 0)
                        let rects = s.cells.map { planner.rect($0, on: s) }
                        for q in rects {
                            XCTAssertEqual(q.width, 63 * s.scale, accuracy: 1e-9); XCTAssertEqual(q.height, 88 * s.scale, accuracy: 1e-9)
                            XCTAssertGreaterThanOrEqual(q.minX, left - 0.01, name); XCTAssertGreaterThanOrEqual(q.minY, top - 0.01, name)
                            XCTAssertLessThanOrEqual(q.maxX, s.size.width - planner.marginMM + 0.01, name); XCTAssertLessThanOrEqual(q.maxY, s.size.height - planner.marginMM + 0.01, name)
                        }
                        for i in rects.indices { for j in rects.indices where j > i { XCTAssertFalse(rects[i].insetBy(dx: 0.01, dy: 0.01).intersects(rects[j].insetBy(dx: 0.01, dy: 0.01)), "cards overlap: \(name)") } }
                    }
                }
            }
        }
    }

    func testAPageThatFitsNeverNeedsAChoice() {
        for planner in planners() {
            for (c, r) in sizes where planner.fits(columns: c, rows: r) {
                for choice in OversizeChoice.allCases {
                    let s = planner.sheets(pages((c, r)), chosen: [0], choice: choice) { _ in true }
                    XCTAssertEqual(s.count, 1); XCTAssertEqual(s[0].scale, 1); XCTAssertEqual(s[0].paper, planner.paper)
                }
            }
        }
    }

    func testLetterHoldsAWholePageOnceTheMarginsAreNarrower() throws {
        // 3 × 3 with a 2 mm gap is 268 mm high; Letter is 279.4.
        let p = PrintPlanner(paper: .letter, gapMM: 2, marginMM: 8)
        XCTAssertFalse(p.fits(columns: 3, rows: 3))
        let t = try XCTUnwrap(p.tighter(columns: 3, rows: 3))
        XCTAssertTrue(t.fits(columns: 3, rows: 3)); XCTAssertEqual(t.paper, .letter); XCTAssertGreaterThanOrEqual(t.marginMM, 4)
        let s = t.sheets(pages((3, 3)), chosen: [0], choice: .split) { _ in true }
        XCTAssertEqual(s.count, 1); XCTAssertEqual(s[0].scale, 1)
        XCTAssertNil(PrintPlanner(paper: .a4).tighter(columns: 4, rows: 4), "no margin makes four rows fit A4")
    }

    func testOnlyWantedPocketsArePrintedAndEmptySheetsLeftOut() {
        let p = PrintPlanner(paper: .a4), three = pages((3, 3), (3, 3), (4, 4))
        let some: Set<SlotAddress> = [SlotAddress(page: 0, slot: 1), SlotAddress(page: 2, slot: 15)]
        let s = p.sheets(three, chosen: [0, 1, 2], choice: .split, wanted: some.contains)
        XCTAssertEqual(s.map(\.page), [0, 2]); XCTAssertEqual(Set(s.flatMap(\.cells).map(\.address)), some)
        XCTAssertEqual(s[1].part, 1); XCTAssertEqual(s[1].parts, 1, "one sheet of a split page is the only one with a card on it")
        XCTAssertEqual(p.sheets(three, chosen: [1, 9], choice: .split) { $0.page == 1 }.map(\.page), [1], "a page that isn't there is passed over")
        XCTAssertEqual(p.sheets(three, chosen: [0], choice: .split, calibration: true) { _ in true }.map(\.isCalibration), [true, false])
        // The calibration page is printed first, and the sheets with cards are still counted from 1.
        XCTAssertEqual(p.sheets(three, chosen: [0, 1], choice: .split, calibration: true) { _ in true }.map(\.id), [0, 1, 2])
        XCTAssertEqual(p.checklist(three, chosen: [0, 1], calibration: true) { _ in true }.map(\.id), [0, 1])
    }

    func testPackingUsesTheFewestSheets() {
        let p = PrintPlanner(paper: .a4), four = pages((3, 3), (3, 3), (4, 4), (2, 2))
        let s = p.sheets(four, chosen: [0, 1, 2, 3], choice: .split, packed: true) { $0.slot % 2 == 0 }
        let cells = s.flatMap(\.cells).map(\.address)
        XCTAssertEqual(cells.count, 5 + 5 + 8 + 2); XCTAssertEqual(Set(cells).count, 20); XCTAssertEqual(s.count, 3, "nine to a sheet")
        XCTAssertTrue(s.allSatisfy { $0.scale == 1 && $0.paper == .a4 })
        XCTAssertEqual(cells, cells.sorted { ($0.page, $0.slot) < ($1.page, $1.slot) }, "in the binder's order")
    }

    func testAnOverviewSaysHowSmallItIs() {
        let p = PrintPlanner(paper: .a4), o = p.overview(columns: 4, rows: 4)
        XCTAssertLessThan(o.scale, 1); XCTAssertGreaterThan(o.scale, 0.6)
        XCTAssertEqual(p.sheets(pages((4, 4)), chosen: [0], choice: .scaledOverview) { _ in true }.map(\.scale), [o.scale])
        XCTAssertEqual(p.overview(columns: 1, rows: 1).scale, 1, "never larger than life")
    }

    func testAChecklistNamesEveryCardOnce() {
        let p = PrintPlanner(paper: .letter), many = (0..<12).map { _ in BinderPage(name: "Page", columns: 4, rows: 4) }
        let s = p.checklist(many, chosen: Array(0..<12)) { $0.slot != 3 }
        let cards = s.flatMap(\.list).compactMap(\.address)
        XCTAssertEqual(cards.count, 12 * 15); XCTAssertEqual(Set(cards).count, cards.count)
        let rows = Int((279.4 - 2 * p.marginMM - PrintPlanner.headerMM) / PrintPlanner.lineMM)
        for sheet in s {
            XCTAssertEqual(Set(sheet.list.map { [$0.column, $0.row] }).count, sheet.list.count, "one line, one place"); XCTAssertTrue(sheet.list.allSatisfy { $0.row < rows && $0.column < 2 })
            for (i, e) in sheet.list.enumerated() { if case .page = e.line { XCTAssertTrue(sheet.list.indices.contains(i + 1) && sheet.list[i + 1].address != nil && sheet.list[i + 1].column == e.column, "a page's name stands above its first card") } }
        }
    }

    /// A binder of a hundred full pages.
    func testALargeBinderIsPlannedAtOnce() {
        let many = (0..<100).map { _ in BinderPage(name: "Page", columns: 4, rows: 4) }, start = Date()
        XCTAssertEqual(PrintPlanner(paper: .letter).sheets(many, chosen: Array(0..<100), choice: .split) { _ in true }.flatMap(\.cells).count, 1600)
        XCTAssertLessThan(Date().timeIntervalSince(start), 1)
    }
}
