import XCTest
@testable import PocketArchive

final class BinderEngineTests: XCTestCase {
    func ref(_ n: Int) -> PocketRef { PocketRef(kind: .printing, cardID: "english/test/\(n)", variantID: "non-holo") }

    func testSixteenLayouts() {
        XCTAssertEqual(BinderEngine.layouts.count, 16)
        XCTAssertEqual(Set(BinderEngine.layouts.map { "\($0.0)x\($0.1)" }).count, 16)
    }

    func testFillAddsPagesAndKeepsOrder() {
        let l = BinderEngine.build(refs: (0..<20).map(ref), columns: 3, rows: 3)
        XCTAssertEqual(l.pages.count, 3)
        XCTAssertEqual(l.placedRefs, (0..<20).map(ref))
    }

    func testDeletePageSendsCardsToTray() {
        var l = BinderEngine.build(refs: (0..<12).map(ref), columns: 3, rows: 3)
        BinderEngine.deletePage(&l, 1)
        XCTAssertEqual(l.pages.count, 1)
        XCTAssertEqual(l.tray, (9..<12).map(ref))
        XCTAssertEqual(l.placedRefs.count + l.tray.count, 12, "nothing is silently deleted")
    }

    func testShrinkLayoutOverflowGoesToTray() {
        var l = BinderEngine.build(refs: (0..<9).map(ref), columns: 3, rows: 3)
        BinderEngine.setLayout(&l, page: 0, columns: 2, rows: 2)
        XCTAssertEqual(l.pages[0].capacity, 4)
        XCTAssertEqual(l.tray.count, 5)
    }

    func testSwapExchangesPockets() {
        var l = BinderEngine.build(refs: (0..<4).map(ref), columns: 2, rows: 2)
        BinderEngine.place(&l, ref: ref(0), at: SlotAddress(page: 0, slot: 3), mode: .swap, from: SlotAddress(page: 0, slot: 0))
        XCTAssertEqual(l.pages[0].slots.map(\.ref), [ref(3), ref(1), ref(2), ref(0)])
    }

    func testInsertShiftSkipsLockedAndOverflowsToTray() {
        var l = BinderEngine.build(refs: (0..<4).map(ref), columns: 2, rows: 2)
        BinderEngine.toggleLock(&l, SlotAddress(page: 0, slot: 2))
        BinderEngine.place(&l, ref: ref(9), at: SlotAddress(page: 0, slot: 0), mode: .insertShift)
        XCTAssertEqual(l.pages[0].slots.map(\.ref), [ref(9), ref(0), ref(2), ref(1)])
        XCTAssertEqual(l.tray, [ref(3)])
    }

    func testLockedPocketCannotBeReplacedOrRemoved() {
        var l = BinderEngine.build(refs: [ref(0)], columns: 1, rows: 1)
        BinderEngine.toggleLock(&l, SlotAddress(page: 0, slot: 0))
        XCTAssertFalse(BinderEngine.place(&l, ref: ref(1), at: SlotAddress(page: 0, slot: 0), mode: .swap))
        BinderEngine.remove(&l, SlotAddress(page: 0, slot: 0))
        XCTAssertEqual(l.pages[0].slots[0].ref, ref(0))
    }

    func testRetargetPreviewAndLockedKept() {
        var l = BinderEngine.build(refs: (0..<6).map(ref), columns: 3, rows: 3)
        BinderEngine.toggleLock(&l, SlotAddress(page: 0, slot: 5))   // ref(5) locked
        let (out, p) = BinderEngine.retarget(l, to: [ref(0), ref(1), ref(7), ref(8)])
        XCTAssertEqual(p.beforePockets, 6)
        XCTAssertEqual(p.toTray, 3)          // 2, 3, 4
        XCTAssertEqual(p.lockedKept, 1)
        XCTAssertEqual(p.added, 2)
        XCTAssertEqual(out.pages[0].slots[5].ref, ref(5))
        XCTAssertEqual(Set(out.tray), Set([ref(2), ref(3), ref(4)]))
        XCTAssertTrue(out.placedRefs.contains(ref(7)) && out.placedRefs.contains(ref(8)))
    }

    func testSortRespectsLocks() {
        var l = BinderEngine.build(refs: [ref(3), ref(1), ref(2)], columns: 3, rows: 1)
        BinderEngine.toggleLock(&l, SlotAddress(page: 0, slot: 0))
        BinderEngine.sort(&l) { $0.cardID }
        XCTAssertEqual(l.pages[0].slots.map(\.ref), [ref(3), ref(1), ref(2)])
    }

    func testUndoRedo() {
        var h = UndoHistory()
        let a = BinderEngine.build(refs: [ref(0)]), b = BinderEngine.build(refs: [ref(1)])
        h.record(a)
        XCTAssertEqual(h.undo(b), a)
        XCTAssertEqual(h.redo(a), b)
    }

    func testMoveToPageUsesFreePocketOrTray() {
        var l = BinderEngine.build(refs: (0..<2).map(ref), columns: 1, rows: 1)
        BinderEngine.move(&l, from: SlotAddress(page: 0, slot: 0), toPage: 1)
        XCTAssertEqual(l.tray, [ref(0)], "target page full, so the card goes to the tray")
    }

    /// The pages last read are remembered. What is stored always counts more.
    func testRememberedPagesAreTheStoredOnes() throws {
        let id = UUID(), other = UUID(), e = JSONEncoder()
        let first = BinderEngine.build(refs: (1...30).map { PocketRef(kind: .printing, cardID: "c\($0)") })
        var second = first; BinderEngine.addPage(&second); second.tray = [PocketRef(kind: .artwork, cardID: "x")]
        let a = try e.encode(first), b = try e.encode(second)
        XCTAssertEqual(LayoutMemory.layout(a, of: id), first); XCTAssertEqual(LayoutMemory.layout(a, of: id), first)
        XCTAssertEqual(LayoutMemory.layout(b, of: id), second, "changed from outside, as when a backup is restored")
        XCTAssertEqual(LayoutMemory.layout(b, of: other), second); XCTAssertEqual(LayoutMemory.layout(a, of: id), first)
        LayoutMemory.keep(second, b, of: id); XCTAssertEqual(LayoutMemory.layout(b, of: id), second)
        XCTAssertEqual(LayoutMemory.layout(Data(), of: id), BinderLayout(), "a new binder has no pages"); XCTAssertEqual(LayoutMemory.layout(b, of: id), second)
        for _ in 0..<100 { _ = LayoutMemory.layout(a, of: UUID()) }   // more binders than it remembers
        XCTAssertEqual(LayoutMemory.layout(b, of: id), second)
    }
}
