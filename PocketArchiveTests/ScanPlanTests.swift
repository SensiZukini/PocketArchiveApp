import XCTest
@testable import PocketArchive

/// Where scanned cards go in a binder.
final class ScanPlanTests: XCTestCase {
    private func ref(_ i: Int, _ v: String? = nil) -> PocketRef { PocketRef(kind: .printing, cardID: "card-\(i)", variantID: v) }
    private func card(_ i: Int, copy: Int = 0, another: Bool = false, chosen: ScanPocket? = nil, spot: (Int, Int, Int)? = nil) -> ScanPlan.Card {
        ScanPlan.Card(copy: .init(item: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", i))!, number: copy), ref: ref(i), another: another, chosen: chosen,
                      spot: spot.map { ScanSpot(shot: $0.0, column: $0.1, row: $0.2) }, suits: { $0.cardID == "card-\(i)" })
    }
    private func binder(_ filled: [Int?], columns: Int = 2, rows: Int = 2) -> BinderLayout {
        var l = BinderLayout()
        for start in stride(from: 0, to: filled.count, by: columns * rows) {
            BinderEngine.addPage(&l, columns: columns, rows: rows)
            for k in 0..<(columns * rows) where start + k < filled.count { l.pages[l.pages.count - 1].slots[k].ref = filled[start + k].map { ref($0) } }
        }
        return l
    }
    private func target(_ l: BinderLayout, page: Int? = nil, _ change: (inout ScanTarget) -> Void = { _ in }) -> ScanTarget {
        var t = ScanTarget(binder: UUID(), page: page.map { l.pages[$0].id }); change(&t); return t
    }
    private func cards(_ l: BinderLayout, _ page: Int) -> [String?] { l.pages[page].slots.map { $0.ref?.cardID } }

    func testCardsTakeTheNextFreePockets() {
        let l = binder([1, nil, 2, nil, nil, 3, nil, nil])
        let p = ScanPlan(l, [card(10), card(11), card(12)], target(l))
        XCTAssertEqual(p.steps.map(\.place), [.pocket(SlotAddress(page: 0, slot: 1), replaces: nil), .pocket(SlotAddress(page: 0, slot: 3), replaces: nil), .pocket(SlotAddress(page: 1, slot: 0), replaces: nil)])
        XCTAssertEqual(cards(p.layout, 0), ["card-1", "card-10", "card-2", "card-11"])
        XCTAssertEqual(p.newPages, 0); XCTAssertTrue(p.layout.tray.isEmpty)
        XCTAssertEqual(l.placedRefs.count, 3, "planning changes nothing")
    }
    func testStartsOnTheChosenPage() {
        let l = binder([nil, nil, nil, nil, nil, nil, nil, nil])
        let p = ScanPlan(l, [card(10)], target(l, page: 1))
        XCTAssertEqual(p.steps[0].place.address, SlotAddress(page: 1, slot: 0))
        XCTAssertEqual(p.name(p.steps[0].place.address!), "Page 2, pocket 1")
    }
    func testACardWhosePocketWaitsForItGoesThere() {
        let l = binder([nil, 1, 2, nil])
        let p = ScanPlan(l, [card(2), card(9)], target(l))
        XCTAssertEqual(p.steps[0].place, .waiting(SlotAddress(page: 0, slot: 2)))
        XCTAssertEqual(p.steps[1].place.address, SlotAddress(page: 0, slot: 0))
        XCTAssertEqual(p.waiting, 1); XCTAssertEqual(p.placed, 1)
        XCTAssertEqual(p.layout.placedRefs.count, 3, "the card that was planned isn't put in twice")
    }
    func testASecondCopyGetsAPocketOfItsOwn() {
        let l = binder([1, nil, nil, nil])
        XCTAssertEqual(ScanPlan(l, [card(1, another: true)], target(l)).steps[0].place.address, SlotAddress(page: 0, slot: 1))
        let two = ScanPlan(l, [card(1), card(1, copy: 1)], target(l))
        XCTAssertEqual(two.steps.map(\.place), [.waiting(SlotAddress(page: 0, slot: 0)), .pocket(SlotAddress(page: 0, slot: 1), replaces: nil)])
    }
    func testAFullBinderGrowsOrUsesItsTray() {
        let l = binder([1, 2, 3, 4], columns: 2, rows: 2)
        let grown = ScanPlan(l, (10..<15).map { card($0) }, target(l))
        XCTAssertEqual(grown.newPages, 2); XCTAssertEqual(grown.layout.pages.count, 3)
        XCTAssertEqual(grown.layout.pages[1].columns, 2, "new pages have the binder's own pockets")
        XCTAssertEqual(cards(grown.layout, 1), ["card-10", "card-11", "card-12", "card-13"])
        let tray = ScanPlan(l, [card(10)], target(l) { $0.overflow = .tray })
        XCTAssertEqual(tray.steps[0].place, .tray); XCTAssertEqual(tray.layout.tray, [ref(10)]); XCTAssertEqual(tray.layout.pages, l.pages)
    }
    func testAnEmptyBinderGetsItsFirstPage() {
        let p = ScanPlan(BinderLayout(), [card(1)], target(BinderLayout()))
        XCTAssertEqual(p.newPages, 1); XCTAssertEqual(p.layout.pages[0].slots.count, 9)
    }
    func testAChosenPocketKeepsItsOldCardInTheTray() {
        let l = binder([1, 2, nil, nil]), pocket = ScanPocket(page: l.pages[0].id, slot: 1)
        let p = ScanPlan(l, [card(8), card(9, chosen: pocket)], target(l))
        XCTAssertEqual(p.steps[1].place, .pocket(SlotAddress(page: 0, slot: 1), replaces: ref(2)))
        XCTAssertEqual(p.steps[0].place.address, SlotAddress(page: 0, slot: 2), "others go around it")
        XCTAssertEqual(p.layout.tray, [ref(2)], "nothing is lost")
        XCTAssertEqual(p.replaced, [ref(2)])
    }
    func testAPocketOnAPageStillToComeCanBeChosen() {
        let l = binder([1, 2, 3, 4]), t = target(l)
        let second = ScanPlan.newPage(1, of: t.binder, l)
        let p = ScanPlan(l, [card(8), card(9, chosen: ScanPocket(page: second, slot: 2))], t)
        XCTAssertEqual(p.newPages, 2)
        XCTAssertEqual(p.steps[1].place.address, SlotAddress(page: 2, slot: 2))
        XCTAssertEqual(p.steps[0].place.address, SlotAddress(page: 1, slot: 0))
        XCTAssertEqual(Set(p.layout.pages.map(\.id)).count, 3)
        // Placed for good, then one more page: its id is new again.
        let later = ScanPlan(p.layout, (20..<28).map { card($0) }, t)
        XCTAssertEqual(Set(later.layout.pages.map(\.id)).count, later.layout.pages.count)
        XCTAssertEqual(ScanPlan(l, [card(9, chosen: ScanPocket(page: UUID(), slot: 0))], t).steps[0].place.address, SlotAddress(page: 1, slot: 0), "a page that is gone is no choice")
    }
    func testAnArtworksPocketShowsThePrintingYouPutIn() {
        var l = binder([1, nil]); l.pages[0].slots[0].ref = PocketRef(kind: .artwork, cardID: "card-1", paintingID: "p")
        func scanned(_ shows: Bool) -> ScanPlan.Card {
            ScanPlan.Card(copy: .init(item: UUID()), ref: PocketRef(kind: .artwork, cardID: "card-1-ja", paintingID: "p"), suits: { $0.paintingID == "p" }, shows: { _ in shows })
        }
        let p = ScanPlan(l, [scanned(true)], target(l))
        XCTAssertEqual(p.steps[0].place, .waiting(SlotAddress(page: 0, slot: 0)))
        XCTAssertEqual(p.layout.pages[0].slots[0].ref?.cardID, "card-1-ja")
        XCTAssertEqual(ScanPlan(l, [scanned(false)], target(l)).layout, l)
        l.pages[0].slots[0].locked = true
        XCTAssertEqual(ScanPlan(l, [scanned(true)], target(l)).layout, l, "a locked pocket isn't touched")
    }
    func testLockedPocketsAreLeftAlone() {
        var l = binder([nil, nil, nil, 1]); l.pages[0].slots[0].locked = true
        let p = ScanPlan(l, [card(5, chosen: ScanPocket(page: l.pages[0].id, slot: 0))], target(l))
        XCTAssertEqual(p.steps[0].place.address, SlotAddress(page: 0, slot: 1))
        XCTAssertNil(p.layout.pages[0].slots[0].ref)
    }

    func testAWholePageKeepsItsPockets() {
        let l = binder([1] + [Int?](repeating: nil, count: 26), columns: 3, rows: 3)
        // Eight cards with the middle pocket empty; page 1 has a card in the first pocket, so they go to page 2 as they lay.
        let lay = [(0, 0), (1, 0), (2, 0), (0, 1), (2, 1), (0, 2), (1, 2), (2, 2)]
        let p = ScanPlan(l, lay.enumerated().map { card(20 + $0, spot: (0, $1.0, $1.1)) }, target(l))
        XCTAssertEqual(cards(p.layout, 1), ["card-20", "card-21", "card-22", "card-23", nil, "card-24", "card-25", "card-26", "card-27"])
        XCTAssertEqual(p.pages, [1])
        let next = ScanPlan(l, lay.enumerated().map { card(20 + $0, spot: (0, $1.0, $1.1)) }, target(l) { $0.asTheyLie = false })
        XCTAssertEqual(cards(next.layout, 0).compactMap { $0 }.count, 9, "or simply one after the other")
    }
    func testTwoScannedPagesStayApart() {
        let l = binder([Int?](repeating: nil, count: 8))
        let p = ScanPlan(l, [card(1, spot: (0, 1, 1)), card(2, spot: (0, 0, 0)), card(3, spot: (1, 0, 0)), card(4)], target(l))
        XCTAssertEqual(cards(p.layout, 0), ["card-2", "card-4", nil, "card-1"])
        XCTAssertEqual(cards(p.layout, 1), ["card-3", nil, nil, nil])
    }
    func testTwoOfOneCardOnAPageKeepTheirPockets() {
        let l = binder([nil, nil, nil, nil])
        let p = ScanPlan(l, [card(1, spot: (0, 0, 0)), card(2, spot: (0, 1, 0)), card(1, copy: 1, spot: (0, 1, 1))], target(l))
        XCTAssertEqual(cards(p.layout, 0), ["card-1", "card-2", nil, "card-1"])
    }
    func testAPageKeepsItsGapsForCardsThatHaveAPocketElsewhere() {
        // Card 1 is planned on page 1; the page in front of the camera had it in its last pocket.
        let l = binder([1, 7, 7, 7, nil, nil, nil, nil])
        let p = ScanPlan(l, [card(2, spot: (0, 0, 0)), card(1, spot: (0, 1, 1))], target(l))
        XCTAssertEqual(p.steps[1].place, .waiting(SlotAddress(page: 0, slot: 0)))
        XCTAssertEqual(cards(p.layout, 1), ["card-2", nil, nil, nil])
    }
    func testAPageWithMorePocketsThanTheBinderGetsItsOwn() {
        let l = binder([nil, nil, nil, nil])
        let p = ScanPlan(l, [card(1, spot: (0, 0, 0)), card(2, spot: (0, 2, 2))], target(l))
        XCTAssertEqual(p.newPages, 1)
        XCTAssertEqual(p.layout.pages[1].columns, 3); XCTAssertEqual(p.layout.pages[1].rows, 3)
        XCTAssertEqual(p.steps[1].place.address, SlotAddress(page: 1, slot: 8))
    }
}

/// Reading a page's pockets off the picture.
final class PageGridTests: XCTestCase {
    /// A page of cards, turned and seen at an angle.
    private func page(_ cells: [(Int, Int)], turn: Double = 0, tilt: Double = 0) -> [Quad] {
        cells.map { c in
            let x = Double(c.0) * 68, y = Double(c.1) * 93
            return [(x, y), (x + 63, y), (x + 63, y + 88), (x, y + 88)].map { p in
                let a = p.0 * cos(turn) - p.1 * sin(turn), b = p.0 * sin(turn) + p.1 * cos(turn), w = 1 + tilt * b / 300
                return ScanPoint(x: 300 + a / w * 3, y: 200 + b / w * 3)
            }
        }
    }
    private func cells(_ v: [(Int, Int)]) -> [PageGrid.Cell] { v.map { PageGrid.Cell(column: $0.0, row: $0.1) } }
    private let nine = (0..<9).map { ($0 % 3, $0 / 3) }

    func testNinePockets() {
        XCTAssertEqual(PageGrid.cells(page(nine)), cells(nine))
        for turn in [-0.25, 0.12, 0.3, 1.5, 3.1] { XCTAssertEqual(PageGrid.cells(page(nine, turn: turn)), cells(nine), "turned by \(turn)") }
        for tilt in [-0.2, 0.15, 0.25] { XCTAssertEqual(PageGrid.cells(page(nine, tilt: tilt)), cells(nine), "tilted by \(tilt)") }
        XCTAssertEqual(PageGrid.cells(page(nine.reversed())), cells(nine.reversed()), "in whatever order they were found")
    }
    func testEmptyPocketsStayEmpty() {
        let some = [(0, 0), (2, 0), (1, 2)]
        XCTAssertEqual(PageGrid.cells(page(some)), cells(some))
        let apart = [(0, 0), (3, 3)]
        XCTAssertEqual(PageGrid.cells(page(apart)), cells(apart), "an empty line between counts")
        XCTAssertEqual(PageGrid.cells(page([(1, 1), (2, 1), (2, 2)])), cells([(0, 0), (1, 0), (1, 1)]), "counted from the first one in sight")
    }
    func testFourByFour() { let all = (0..<16).map { ($0 % 4, $0 / 4) }; XCTAssertEqual(PageGrid.cells(page(all, turn: 0.1, tilt: 0.1)), cells(all)) }
    func testACardWhoseTopIsUnknownIsTurnedLikeTheOthers() {
        let q = page(nine, turn: 0.2), upside = (0..<4).map { q[4][($0 + 2) % 4] }, side = (0..<4).map { q[4][($0 + 1) % 4] }
        XCTAssertEqual(PageGrid.turned(upside, like: [q[0], q[1]]), q[4])
        XCTAssertEqual(PageGrid.turned(side, like: [q[0], q[1]]), q[4])
    }
    func testAHeapIsNoPage() {
        var heap = page([(0, 0), (1, 0)]); heap.append(heap[0].map { ScanPoint(x: $0.x + 40, y: $0.y + 30) })
        XCTAssertNil(PageGrid.cells(heap))
        XCTAssertNil(PageGrid.cells(page([(0, 0)])), "one card says nothing about a page")
        XCTAssertNil(PageGrid.cells(page((0..<5).map { ($0, 0) })), "five in a row is no binder page")
    }

    func testPagesAreToldApart() {
        var w = PageWatch()
        let q = page(nine)
        // First only the lower right corner is in sight, then the whole page.
        let part = [4, 5, 7, 8]
        XCTAssertEqual(w.see(part.map { ($0, q[$0]) })[4], ScanSpot(shot: 0, column: 0, row: 0))
        let whole = w.see((0..<9).map { ($0, q[$0]) })
        XCTAssertEqual(whole[4], ScanSpot(shot: 0, column: 1, row: 1), "put right once the whole page is seen")
        XCTAssertEqual(w.spot(8), ScanSpot(shot: 0, column: 2, row: 2))
        XCTAssertTrue(w.see((0..<9).map { ($0, q[$0]) }).isEmpty, "nothing new")
        XCTAssertTrue(w.see([(4, q[4]), (5, q[5])]).isEmpty, "a hand over the page changes nothing")
        // The camera looks away; the next cards are another page.
        XCTAssertTrue(w.see([]).isEmpty)
        XCTAssertEqual(w.see((0..<9).map { ($0 + 20, q[$0]) })[20], ScanSpot(shot: 1, column: 0, row: 0))
        // This time the page is turned under the camera, and its cards are noticed bit by bit.
        let turning = (0..<9).map { ($0 < 5 ? $0 + 40 : $0 + 20, q[$0]) }
        XCTAssertEqual(w.see(turning)[40], ScanSpot(shot: 2, column: 0, row: 0))
        XCTAssertEqual(w.see((0..<9).map { ($0 + 40, q[$0]) })[48], ScanSpot(shot: 2, column: 2, row: 2))
        w.turn(); w.recognize(1)
        XCTAssertEqual(w.see((0..<9).map { ($0 + 60, q[$0]) })[60]?.shot, 1, "a page shown again is the same page")
        w.turn(); XCTAssertEqual(w.shot, 4)
    }
}
