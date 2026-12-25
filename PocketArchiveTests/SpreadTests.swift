import XCTest
@testable import PocketArchive

private func ref(_ n: Int) -> PocketRef { PocketRef(kind: .printing, cardID: "english/test/\(n)", variantID: "holo") }
private func at(_ page: Int, _ slot: Int) -> SlotAddress { SlotAddress(page: page, slot: slot) }
/// A binder with `pages` pages of three by three, its first `cards` pockets filled in order.
private func binder(pages: Int, cards: Int = 0, columns: Int = 3, rows: Int = 3) -> BinderLayout {
    var l = BinderLayout()
    for _ in 0..<pages { BinderEngine.addPage(&l, columns: columns, rows: rows) }
    BinderEngine.fill(&l, refs: (0..<cards).map(ref))
    return l
}
private func keys(_ p: [BinderPage]) -> [[String?]] { p.map { $0.slots.map { $0.ref?.key } } }

/// Which pages face each other, and what putting them back into the binder does.
final class SpreadTests: XCTestCase {
    func testPagesFaceEachOtherAsInARealBinder() {
        XCTAssertEqual(BinderEngine.spreads(5, firstLeft: false), [Spread(left: nil, right: 0), Spread(left: 1, right: 2), Spread(left: 3, right: 4)])
        XCTAssertEqual(BinderEngine.spreads(5, firstLeft: true), [Spread(left: 0, right: 1), Spread(left: 2, right: 3), Spread(left: 4, right: nil)])
        XCTAssertEqual(BinderEngine.spreads(0, firstLeft: false), [])
        for n in 1...9 { for left in [true, false] { XCTAssertEqual(BinderEngine.spreads(n, firstLeft: left).flatMap(\.pages), Array(0..<n), "every page once, in order") } }
        XCTAssertEqual(BinderEngine.spread(of: 2, count: 5, firstLeft: false).title, "Pages 2 and 3")
        XCTAssertEqual(BinderEngine.spread(of: 0, count: 5, firstLeft: false).title, "Page 1")
    }

    func testANewSpreadReallyLiesSideBySide() {
        for start in 0...4 {
            for left in [true, false] {
                var l = binder(pages: start)
                let made = BinderEngine.addSpread(&l, columns: 4, rows: 3, firstLeft: left)
                XCTAssertEqual(l.pages.count, start + 2 + (made.filler ? 1 : 0))
                XCTAssertTrue(BinderEngine.spreads(l.pages.count, firstLeft: left).contains(made.spread), "\(start) pages, first \(left ? "left" : "right")")
                XCTAssertEqual(made.spread.pages.map { l.pages[$0].capacity }, [12, 12])
            }
        }
    }

    func testMergingLosesNothingAndLeavesOtherPagesAlone() {
        var l = binder(pages: 3, cards: 27)
        l.tray = [ref(50), ref(51)]
        var pages = Array(l.pages[1...2])
        pages[0].slots[0].ref = ref(50)      // from the tray, in place of card 9
        pages[1].slots.swapAt(0, 1)
        pages[1].slots[8].ref = ref(99)      // a new one, in place of card 26
        let out = BinderEngine.merge(l, spread: Spread(left: 1, right: 2), pages: pages)
        XCTAssertEqual(out.pages[0], l.pages[0])
        XCTAssertEqual(out.pages[1].slots[0].ref, ref(50))
        XCTAssertEqual(Set(out.tray.map(\.key)), Set([ref(51), ref(9), ref(26)].map(\.key)))
        let before = Set((l.placedRefs + l.tray).map(\.key)), after = Set((out.placedRefs + out.tray).map(\.key))
        XCTAssertEqual(after.subtracting(before), [ref(99).key]); XCTAssertTrue(before.isSubset(of: after))
    }

    func testTheReviewCountsWhatReallyChanges() {
        let old = binder(pages: 2, cards: 10).pages
        XCTAssertTrue(SpreadDiff(from: old, to: old).isEmpty)
        var new = old
        new[1].slots[4].ref = new[0].slots[0].ref; new[0].slots[0].ref = nil          // moved
        new[0].slots[1].ref = nil                                                     // taken out
        new[1].slots[8].ref = ref(70); new[1].slots[7].ref = ref(2)                   // added: one new, one second copy
        let d = SpreadDiff(from: old, to: new)
        XCTAssertEqual(d.moved, 1); XCTAssertEqual(d.removed, [ref(1)]); XCTAssertEqual(d.added.map(\.key).sorted(), [ref(2).key, ref(70).key].sorted())
    }

    func testTheSeamLiesBetweenThePages() {
        let s = SpreadShape(binder(pages: 2).pages)
        XCTAssertEqual(s.mirror(at(0, 0)), at(1, 2)); XCTAssertEqual(s.mirror(at(0, 5)), at(1, 3)); XCTAssertEqual(s.mirror(at(1, 7)), at(0, 7))
        XCTAssertEqual(s.neighbors(at(0, 5)).filter(\.seam).map(\.at), [at(1, 3)]); XCTAssertEqual(s.neighbors(at(1, 3)).filter(\.seam).map(\.at), [at(0, 5)])
        XCTAssertEqual(s.neighbors(at(0, 4)).count, 4); XCTAssertFalse(s.neighbors(at(0, 4)).contains(where: \.seam))
        XCTAssertEqual(s.across(at(0, 0)), 0); XCTAssertEqual(s.across(at(1, 2)), 1); XCTAssertEqual(s.center(0), at(0, 4))
        let one = SpreadShape(binder(pages: 1, columns: 4, rows: 2).pages)
        XCTAssertEqual(one.mirror(at(0, 0)), at(0, 3)); XCTAssertFalse(one.neighbors(at(0, 3)).contains(where: \.seam))
        let uneven = SpreadShape([BinderPage(name: "", columns: 2, rows: 2), BinderPage(name: "", columns: 3, rows: 3)])
        XCTAssertNil(uneven.mirror(at(0, 0)), "pages of a different width have no counterpart")
        for p in 0..<2 { for k in 0..<(p == 0 ? 4 : 9) { for n in uneven.neighbors(at(p, k)) { XCTAssertTrue(uneven.neighbors(n.at).contains { $0.at == at(p, k) }, "neighbors see each other") } } }
    }
}

/// What the suggestions do with cards whose colors are known.
final class SpreadPlannerTests: XCTestCase {
    private func card(_ n: Int, _ hex: String..., look: Int = 0, dex: Int = 0, family: String? = nil, before: [Int] = [], light: Double? = nil, piece: SpreadCard.Piece? = nil, owned: Bool = false, art: String? = nil) -> SpreadCard {
        let c = Card(id: ref(n).cardID, setID: "english/test", language: .en, name: "Card \(n)", englishName: "Card \(n)", number: "\(n)", rarity: nil, cardType: "pokemon", credit: nil, paintingID: nil,
                     defaultVariant: "holo", imageID: nil, imageVariant: nil, imageExact: true)
        let tones = hex.map { SpreadCard.Tone(lab: Lab(hex: $0), share: 1 / Double(hex.count)) }
        return SpreadCard(ref: ref(n), card: c, art: art ?? "p\(n)", look: look, dex: dex == 0 ? 1000 + n : dex, family: family, before: before, tones: tones,
                          light: light ?? tones.first?.lab.l ?? 0.5, vivid: 0.4, fullArt: false, piece: piece, owned: owned)
    }
    /// Plain colors all around the wheel, light and dark.
    private func colors(_ count: Int, from: Int = 0) -> [SpreadCard] {
        (0..<count).map { i in
            let h = Double(i * 37 % 360) / 60, v = [1.0, 0.75, 0.5, 0.3][i % 4], x = 1 - abs(h.truncatingRemainder(dividingBy: 2) - 1)
            let rgb = [(1, x, 0), (x, 1, 0), (0, 1, x), (0, x, 1), (x, 0, 1), (1, 0, x)][Int(h)]
            func b(_ c: Double) -> String { let s = String(Int((0.15 + 0.85 * c) * v * 255), radix: 16, uppercase: true); return s.count == 1 ? "0" + s : s }
            return card(from + i, b(rgb.0) + b(rgb.1) + b(rgb.2))
        }
    }
    /// Three Pokémon that evolve one into the next; another family for every `f`.
    private func line(_ f: Int) -> [SpreadCard] {
        let first = 10 * f + 1
        return [card(300 + f * 10, "2F9E49", dex: first, family: "f\(f)"), card(301 + f * 10, "2F9E49", dex: first + 1, family: "f\(f)", before: [first]),
                card(302 + f * 10, "2F9E49", dex: first + 2, family: "f\(f)", before: [first, first + 1])]
    }
    /// Cards printed as one picture; another picture for every `g`.
    private func picture(_ g: Int, parts: Int = 2) -> [SpreadCard] {
        (1...parts).map { n in card(4000 + g * 10 + n, "2E66D9", dex: 5000 + g, piece: SpreadCard.Piece(group: "g\(g)", position: n, count: parts)) }
    }
    private func plan(_ idea: SpreadIdea, _ pages: [BinderPage], _ pool: [SpreadCard], known: [SpreadCard] = [], variation: Int = 0) -> SpreadPlan? {
        SpreadPlanner.plan(idea, pages: pages, known: Dictionary(uniqueKeysWithValues: known.map { ($0.ref.key, $0) }), pool: pool, variation: variation)
    }
    private func mean(_ v: [Double]) -> Double { v.reduce(0, +) / Double(v.count) }

    func testKeptPocketsAreWorkedAround() throws {
        var pages = binder(pages: 2).pages
        let kept = card(500, "2E66D9")
        pages[0].slots[4].ref = kept.ref; pages[0].slots[4].locked = true
        pages[1].slots[0].locked = true      // an empty one that is to stay empty
        let pool = colors(60) + [card(501, "2E66D9", art: kept.art)]
        for idea in [SpreadIdea.flow, .mirror, .focus, .dusk] {
            for v in 0..<4 {
                let p = try XCTUnwrap(plan(idea, pages, pool, known: [kept], variation: v), idea.title)
                XCTAssertNil(p.placed[at(0, 4)]); XCTAssertNil(p.placed[at(1, 0)])
                XCTAssertEqual(p.placed.count, 16, idea.title)
                XCTAssertEqual(Set(p.placed.values.map(\.art)).count, 16, "no artwork twice")
                XCTAssertFalse(p.placed.values.contains { $0.art == kept.art }, "nor another printing of one that is there")
                XCTAssertFalse(p.reasons.isEmpty)
            }
        }
    }

    func testTheSameSuggestionCanBeRepeatedAndAskingAgainGivesAnother() throws {
        let pages = binder(pages: 2).pages, pool = colors(80)
        for idea in [SpreadIdea.flow, .mirror, .focus] {
            let a = try XCTUnwrap(plan(idea, pages, pool, variation: 1)), b = try XCTUnwrap(plan(idea, pages, pool, variation: 1)), c = try XCTUnwrap(plan(idea, pages, pool, variation: 2))
            XCTAssertEqual(a.placed, b.placed); XCTAssertEqual(a.reasons, b.reasons)
            XCTAssertNotEqual(a.placed, c.placed, idea.title)
        }
    }

    func testLightToDark() throws {
        let pages = binder(pages: 2).pages, shape = SpreadShape(pages)
        let p = try XCTUnwrap(plan(.dusk, pages, colors(60)))
        let outer = p.placed.filter { shape.column($0.key) == 0 }.map(\.value.light), far = p.placed.filter { shape.column($0.key) == 5 }.map(\.value.light)
        XCTAssertGreaterThan(mean(outer), mean(far) + 0.15)
        XCTAssertTrue(p.reasons[0].hasPrefix("Brightest"))
        let same = try XCTUnwrap(plan(.dusk, pages, (0..<20).map { card($0, "8C8F96") }))
        XCTAssertFalse(same.reasons[0].hasPrefix("Brightest"), "nothing is claimed that isn't so")
    }

    func testMirroredPairsMatchAcrossTheSeam() throws {
        // Two of every color, so a perfect answer exists.
        let hexes = NamedColor.allCases.prefix(9).map(\.hex), pages = binder(pages: 2).pages, shape = SpreadShape(pages)
        let pool = hexes.enumerated().flatMap { i, h in [card(i, h), card(100 + i, h)] }
        let p = try XCTUnwrap(plan(.mirror, pages, pool))
        XCTAssertEqual(p.placed.count, 18)
        let differ = p.placed.compactMap { a, c in shape.mirror(a).flatMap { p.placed[$0] }.map { c.difference($0) } }
        XCTAssertLessThan(mean(differ), 0.06)
        XCTAssertTrue(p.reasons[0].contains("across the seam"), p.reasons[0])
    }

    func testColorFlowRunsFromOneSideToTheOther() throws {
        let pages = binder(pages: 2).pages, shape = SpreadShape(pages)
        // Every step between yellow and purple, by way of orange and red, three times.
        let steps = ["F7D333", "F5AF2A", "F28A21", "E75C28", "DB2E2E", "A83A73"]
        let p = try XCTUnwrap(plan(.flow, pages, steps.enumerated().flatMap { i, h in (0..<3).map { card(i * 10 + $0, h) } }))
        let columns = (0..<6).map { c in mean(p.placed.filter { shape.column($0.key) == c }.map { Double(steps.firstIndex(of: steps[($0.value.card.number.flatMap(Int.init) ?? 0) / 10])!) }) }
        XCTAssertTrue(columns == columns.sorted() || columns == columns.sorted(by: >), "\(columns)")
    }

    func testEvolutionLinesStandInOrder() throws {
        let pool = [card(1, "2F9E49", dex: 1, family: "a"), card(2, "2F9E49", dex: 2, family: "a", before: [1]), card(3, "2F9E49", dex: 3, family: "a", before: [1, 2]),
                    card(4, "DB2E2E", dex: 4, family: "b"), card(5, "DB2E2E", dex: 5, family: "b", before: [4]), card(6, "6FBDF2", dex: 9, family: "c")] + colors(20, from: 200)
        XCTAssertEqual(SpreadPlanner.lines(pool).map { $0.map(\.dex) }, [[1, 2, 3], [4, 5]], "one Pokémon alone is no line")
        let p = try XCTUnwrap(plan(.families, binder(pages: 2).pages, pool))
        for line in [[1, 2, 3], [4, 5]] {
            let spots = line.compactMap { d in p.placed.first { $0.value.dex == d }?.key }
            XCTAssertEqual(spots.count, line.count); XCTAssertEqual(Set(spots.map { [$0.page, $0.slot / 3] }).count, 1, "in one row"); XCTAssertEqual(spots.map(\.slot), Array(spots[0].slot..<spots[0].slot + line.count), "side by side, in the order they evolve")
        }
    }

    func testAPokemonWithSeveralEvolutionsStandsBesideEachOfThem() throws {
        // Like Eevee: five things it can become, three pictures of itself.
        let evolutions: [SpreadCard] = (0..<5).map { card(20 + $0, "DB2E2E", dex: 134 + $0, family: "eevee", before: [133]) }
        let eevees: [SpreadCard] = (0..<3).map { card(10 + $0, "80543A", dex: 133, family: "eevee") }
        let pool = eevees + evolutions + colors(30, from: 200)
        let rows = SpreadPlanner.lines(pool, width: 3)
        XCTAssertEqual(rows.map { $0.map(\.dex) }, [[133, 134, 135], [133, 136, 137], [133, 138]])
        XCTAssertEqual(Set(rows.joined().map(\.art)).count, 8, "another picture every time")
        let p = try XCTUnwrap(plan(.families, binder(pages: 2).pages, pool))
        XCTAssertEqual(p.reasons[0], "Card 10 beside Card 20 and Card 21, which it can evolve into.")
        XCTAssertFalse(p.reasons.contains { $0.contains("Card 20, Card 21: in the order") }, "one doesn't evolve into the other")
        // Two ways from the same start aren't mixed up, and where the one in the middle is missing, the order is still known.
        let applin = [card(1, "A4CF4A", dex: 840, family: "applin"), card(2, "DB2E2E", dex: 841, family: "applin", before: [840]), card(3, "F28A21", dex: 1011, family: "applin", before: [840]), card(4, "F7D333", dex: 1019, family: "applin", before: [840, 1011])]
        XCTAssertEqual(SpreadPlanner.lines(applin).map { $0.map(\.dex) }, [[840, 841], [1011, 1019]], "each beside what it really comes from")
        XCTAssertEqual(SpreadPlanner.lines(applin.filter { $0.dex != 1011 && $0.dex != 841 }).map { $0.map(\.dex) }, [[840, 1019]])
        XCTAssertEqual(SpreadPlanner.lines(evolutions), [], "nothing to evolve from")
    }

    func testAnotherTryIsReallyAnother() throws {
        let plenty = colors(200) + (0..<4).flatMap { line($0) } + (0..<4).flatMap { picture($0) }
        let justEnough = colors(10) + line(0) + line(1) + picture(0) + picture(1)
        for pool in [plenty, justEnough] {
            for idea in SpreadIdea.allCases {
                var pages = binder(pages: 2).pages, last: Int?, seen: [[SlotAddress: String]] = []
                for _ in 0..<5 {
                    let known = Dictionary(uniqueKeysWithValues: pool.map { ($0.ref.key, $0) })
                    guard let (p, v) = SpreadPlanner.next(idea, pages: pages, known: known, pool: pool, after: last) else { break }
                    XCTAssertTrue(last.map { v > $0 } ?? (v == 0))
                    let now = p.placed.mapValues(\.ref.key)
                    if let before = seen.last { XCTAssertGreaterThanOrEqual(now.filter { before[$0.key] != $0.value }.count * 5, now.count, "\(idea.title) \(v)") }
                    seen.append(now); last = v
                    for a in BinderEngine.addresses(BinderLayout(pages: pages)) { pages[a.page].slots[a.slot].ref = p.placed[a]?.ref }
                }
                XCTAssertGreaterThanOrEqual(seen.count, 4, "\(idea.title), \(pool.count) cards")
            }
        }
        // One picture in two parts, one place to put it: nothing else to offer, and that is what it says.
        let one = picture(0), tight = binder(pages: 1, columns: 2, rows: 1).pages
        let first = try XCTUnwrap(SpreadPlanner.next(.connected, pages: tight, known: [:], pool: one, after: nil))
        var pages = tight; for (a, c) in first.plan.placed { pages[a.page].slots[a.slot].ref = c.ref }
        XCTAssertNil(SpreadPlanner.next(.connected, pages: pages, known: [:], pool: one, after: 0))
    }

    func testManyConnectingPicturesShareThePages() throws {
        for (columns, rows, pairs, squares, fit) in [(3, 3, 9, 0, 6), (4, 3, 22, 0, 12), (4, 4, 0, 9, 8), (4, 4, 6, 3, 9), (3, 3, 2, 1, 3), (2, 2, 5, 0, 4)] {
            let pool = (0..<squares).flatMap { picture(100 + $0, parts: 4) } + (0..<pairs).flatMap { picture($0) }
            let p = try XCTUnwrap(plan(.connected, binder(pages: 2, columns: columns, rows: rows).pages, pool))
            let laid = Dictionary(grouping: p.placed, by: { $0.value.piece!.group })
            XCTAssertEqual(laid.count, fit, "\(columns) by \(rows): \(pairs) pairs, \(squares) squares")
            for (_, cells) in laid {
                let first = try XCTUnwrap(cells.first { $0.value.piece!.position == 1 }).key
                for (a, c) in cells {
                    let n = c.piece!.position - 1
                    XCTAssertEqual(a, at(first.page, first.slot + n / 2 * columns + n % 2), "in its place")
                    XCTAssertEqual(a.slot % columns, first.slot % columns + n % 2, "in one row")
                }
            }
        }
    }

    func testPocketsThatAreToStayEmptyStayEmpty() throws {
        var pages = binder(pages: 2).pages
        for (p, s) in [(0, 1), (0, 4), (1, 3), (1, 7)] { pages[p].slots[s].locked = true }
        let pool = colors(60) + (0..<6).flatMap { line($0) } + (0..<6).flatMap { picture($0) }
        for idea in SpreadIdea.allCases {
            for v in 0..<3 {
                let p = try XCTUnwrap(plan(idea, pages, pool, variation: v))
                for (page, slot) in [(0, 1), (0, 4), (1, 3), (1, 7)] { XCTAssertNil(p.placed[at(page, slot)], "\(idea.title)") }
            }
        }
    }

    func testCardsPrintedAsOnePictureStayTogetherOnOnePage() throws {
        let legend = (1...2).map { card($0, "DB2E2E", dex: 250, piece: .init(group: "ho-oh", position: $0, count: 2), art: "l\($0)") }
        let union = (1...4).map { card(10 + $0, "2E66D9", dex: 150, piece: .init(group: "mewtwo", position: $0, count: 4), art: "u\($0)") }
        let half = [card(30, "F7D333", dex: 300, piece: .init(group: "half", position: 2, count: 4))]
        XCTAssertEqual(SpreadPlanner.blocks(union.shuffled() + legend + half).map { $0.map { $0.piece!.position } }, [[1, 2], [1, 2, 3, 4]], "only complete ones")
        for (columns, rows) in [(3, 3), (4, 4), (2, 2), (4, 3)] {
            for v in 0..<3 {
                let p = try XCTUnwrap(plan(.connected, binder(pages: 2, columns: columns, rows: rows).pages, union + legend + half + colors(40, from: 200), variation: v))
                let spots = union.compactMap { c in p.placed.first { $0.value == c }?.key }
                XCTAssertEqual(spots.count, 4); XCTAssertEqual(Set(spots.map(\.page)).count, 1, "never across the seam")
                XCTAssertEqual(spots.map { $0.slot - spots[0].slot }, [0, 1, columns, columns + 1])
                let pair = legend.compactMap { c in p.placed.first { $0.value == c }?.key }
                XCTAssertEqual(pair.count, 2); XCTAssertEqual(pair[1], at(pair[0].page, pair[0].slot + 1)); XCTAssertNotEqual(pair[1].slot % columns, 0)
                XCTAssertFalse(p.placed.values.contains { $0.piece?.group == "half" }, "a single part is not laid as if it connected")
            }
        }
        XCTAssertNil(plan(.connected, binder(pages: 2).pages, colors(40)), "nothing is said to connect that wasn't printed so")
        XCTAssertFalse(SpreadPlanner.ideas(pool: colors(40), open: 18).contains(.connected))
    }

    func testOwnedPrintingsComeFirstAndPlainCardsAreNotJudgedByColor() throws {
        let pool = [card(1, "DB2E2E", art: "x"), card(2, "DB2E2E", owned: true, art: "x")] + colors(3, from: 10)
        let p = try XCTUnwrap(plan(.dusk, binder(pages: 1, columns: 2, rows: 2).pages, pool))
        XCTAssertEqual(p.placed.values.filter { $0.art == "x" }.map(\.ref), [ref(2)])
        XCTAssertEqual(SpreadPlanner.ideas(pool: (0..<20).map { card($0) }, open: 9), [], "cards that were never measured allow no suggestion by color")
        XCTAssertNil(plan(.flow, binder(pages: 1).pages, (0..<20).map { card($0) }))
    }

    func testBestFitsForOnePocketComeFirst() {
        var pages = binder(pages: 2).pages
        let blue = card(1, "2E66D9"); pages[0].slots[4].ref = blue.ref
        let pool = [card(2, "DB2E2E"), card(3, "3A70DC"), card(4, "F7D333"), card(5, "2E66D9", art: blue.art)]
        XCTAssertEqual(SpreadPlanner.fits(at(0, 5), pages: pages, known: [blue.ref.key: blue], pool: pool).map(\.ref).first, ref(3))
        XCTAssertEqual(SpreadPlanner.fits(at(1, 8), pages: pages, known: [blue.ref.key: blue], pool: pool), pool, "nothing near it: the order stays")
    }

    /// The largest pages with a few hundred cards to choose from.
    func testSuggestionsComeAtOnce() throws {
        let pages = binder(pages: 2, columns: 4, rows: 4).pages, pool = colors(320)
        for idea in [SpreadIdea.flow, .mirror, .focus, .dusk] {
            let start = Date()
            XCTAssertEqual(try XCTUnwrap(plan(idea, pages, pool)).placed.count, 32)
            print("SAY \(idea.title): \(Int(Date().timeIntervalSince(start) * 1000)) ms")
        }
    }
}

/// The pages while they are being designed, and the draft that outlives the app.
final class SpreadDraftTests: XCTestCase {
    private func state(_ cards: Int) -> SpreadState { SpreadState(layout: binder(pages: 2, cards: cards)) }
    private func spreadCard(_ n: Int) -> SpreadCard {
        SpreadCard(ref: ref(n), card: Card(id: ref(n).cardID, setID: "s", language: .en, name: "\(n)", englishName: "\(n)", number: nil, rarity: nil, cardType: nil, credit: nil, paintingID: nil, defaultVariant: nil, imageID: nil, imageVariant: nil, imageExact: false),
                   art: "p\(n)", look: 0, dex: 0, family: nil, before: [], tones: [], light: 0.5, vivid: 0.5, fullArt: false, piece: nil, owned: false)
    }
    private func suggest(_ s: inout SpreadState, _ refs: [Int], rearranging: Bool = false) {
        let open = s.open(rearranging: rearranging)
        s.apply(SpreadPlan(idea: .flow, placed: Dictionary(uniqueKeysWithValues: zip(open, refs).map { ($0, spreadCard($1)) }), reasons: ["why"]), open: open, rearranging: rearranging)
    }

    func testASuggestionLeavesCardsYouPlacedAlone() {
        var s = state(3)
        XCTAssertEqual(s.open(rearranging: false).count, 15)
        suggest(&s, Array(100..<115))
        XCTAssertEqual(Array(keys(s.layout.pages)[0].prefix(3)), [ref(0).key, ref(1).key, ref(2).key])
        XCTAssertFalse(s.isSuggested(at(0, 0))); XCTAssertTrue(s.isSuggested(at(0, 3)))
        s.togglePin(at(0, 3))
        XCTAssertEqual(s.open(rearranging: false).count, 14, "trying again changes all but the pinned one")
        suggest(&s, Array(200..<214))
        XCTAssertEqual(s.layout.pages[0].slots[3].ref, ref(100)); XCTAssertEqual(s.layout.pages[0].slots[4].ref, ref(200))
        s.clearSuggested()
        XCTAssertEqual(s.layout.placedRefs.map(\.key), [0, 1, 2, 100].map { ref($0).key }, "what you placed and what you pinned stay")
        XCTAssertNil(s.said)
    }

    func testRearrangingKeepsEveryCard() {
        var s = state(9)
        s.togglePin(at(0, 4))
        let open = s.open(rearranging: true)
        XCTAssertEqual(open.count, 8)
        s.apply(SpreadPlan(idea: .dusk, placed: [open[0]: spreadCard(8), open[1]: spreadCard(7)], reasons: []), open: open, rearranging: true)
        XCTAssertEqual(Set(s.layout.placedRefs.map(\.key)), Set((0..<9).map { ref($0).key })); XCTAssertEqual(s.layout.placedRefs.count, 9)
        XCTAssertEqual(s.layout.pages[0].slots[4].ref, ref(4)); XCTAssertEqual(s.layout.pages[0].slots[0].ref, ref(8))
        XCTAssertFalse(s.isSuggested(at(0, 0)), "they are your cards, only elsewhere")
    }

    func testAPinTravelsWithItsCard() {
        var s = state(2)
        s.togglePin(at(0, 0))
        XCTAssertTrue(s.move(at(0, 0), to: at(1, 5))); XCTAssertTrue(s.isPinned(at(1, 5))); XCTAssertFalse(s.isPinned(at(0, 0)))
        XCTAssertTrue(s.move(at(0, 1), to: at(1, 5)), "swapped")
        XCTAssertTrue(s.isPinned(at(0, 1))); XCTAssertFalse(s.isPinned(at(1, 5)))
    }

    func testReasonsGoWhenACardIsMovedByHand() {
        var s = state(0); suggest(&s, [1, 2, 3])
        XCTAssertNotNil(s.said)
        s.move(at(0, 0), to: at(0, 8))
        XCTAssertNil(s.said); XCTAssertFalse(s.isSuggested(at(0, 8)), "a card you moved is yours")
    }

    func testACardTakenOutWaitsAside() {
        var s = state(2)
        s.takeOut(at(0, 1)); XCTAssertEqual(s.layout.tray, [ref(1)])
        XCTAssertTrue(s.put(ref(1), at: at(1, 0))); XCTAssertEqual(s.layout.tray, [])
        XCTAssertTrue(s.put(ref(9), at: at(0, 0))); XCTAssertEqual(s.layout.tray, [ref(0)], "the card that made room")
        XCTAssertEqual(s.nextFree(), at(0, 1)); XCTAssertEqual(s.nextFree(after: at(0, 8)), at(1, 1)); XCTAssertEqual(s.nextFree(after: at(1, 8)), at(0, 1))
    }

    // MARK: Drafts

    private var folder: URL!
    override func setUp() { folder = FileManager.default.temporaryDirectory.appendingPathComponent("drafts-\(UUID().uuidString)") }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func draft(_ id: UUID, _ l: BinderLayout, page: Int, firstLeft: Bool = false) -> SpreadDraft {
        let o = SpreadDraft.of(l, page: page, firstLeft: firstLeft)
        return SpreadDraft(binder: id, name: "Test", isNew: false, mode: .custom, firstLeft: firstLeft, whole: o.whole, left: o.spread.left, right: o.spread.right,
                           state: SpreadState(layout: BinderLayout(pages: o.spread.pages.map { o.whole.pages[$0] })), source: .art(ArtQuery(scenes: ["beach"], colors: ["blue"])))
    }

    func testALastPageGetsItsFacingOne() {
        let l = binder(pages: 2, cards: 12), o = SpreadDraft.of(l, page: 1, firstLeft: false)
        XCTAssertEqual(o.spread, Spread(left: 1, right: 2)); XCTAssertEqual(o.added, 1); XCTAssertEqual(l.pages.count, 2, "the binder itself isn't touched")
        XCTAssertEqual(SpreadDraft.of(l, page: 0, firstLeft: false).spread, Spread(left: nil, right: 0)); XCTAssertEqual(SpreadDraft.of(BinderLayout(), page: 0, firstLeft: true).added, 2)
    }

    func testEveryDesignIsKeptByItself() throws {
        let store = SpreadDrafts(folder: folder), id = UUID(), l = binder(pages: 5, cards: 30)
        var a = draft(id, l, page: 1); let b = draft(id, l, page: 3), other = draft(UUID(), l, page: 1)
        for d in [a, b, other] { store.keep(d) }
        a.state.put(ref(77), at: at(0, 0)); a.changed = Date().addingTimeInterval(5); store.keep(a)
        XCTAssertEqual(store.all().count, 3); XCTAssertEqual(store.all().first?.state, a.state)
        XCTAssertEqual(store.resume(id, pages: Array(l.pages[1...2]))?.state, a.state)
        XCTAssertEqual(store.all().first?.source, a.source)
        var changed = l; changed.pages[1].slots[0].ref = nil
        XCTAssertNil(store.resume(id, pages: Array(changed.pages[1...2])), "the binder changed since")
        var again = draft(id, l, page: 1); again.state.put(ref(78), at: at(0, 1)); again.changed = Date().addingTimeInterval(9); store.keep(again)
        XCTAssertEqual(store.all().filter { $0.binder == id }.count, 3, "another design of the same pages doesn't replace the first")
        store.drop(again); XCTAssertEqual(store.resume(id, pages: Array(l.pages[1...2]))?.state, a.state)
        try Data("?".utf8).write(to: folder.appendingPathComponent("broken.json")); XCTAssertEqual(store.all().count, 3, "a file that can't be read costs only itself")
        store.drop(a); XCTAssertNil(store.resume(id, pages: Array(l.pages[1...2]))); XCTAssertNotNil(store.resume(id, pages: Array(l.pages[3...4]))); XCTAssertNil(store.resume(id, pages: []))
        store.drop(binder: id); XCTAssertEqual(store.all().map(\.binder), [other.binder])
        store.drop(other); XCTAssertTrue(store.all().isEmpty)
    }

    func testADesignFindsItsPagesAgain() {
        let store = SpreadDrafts(folder: folder), l = binder(pages: 5, cards: 45)
        var d = draft(UUID(), l, page: 1); d.state.move(at(0, 0), to: at(1, 0)); store.keep(d)
        let kept = store.all()[0]
        XCTAssertEqual(kept.whole.pages.map(\.id), l.pages[1...2].map(\.id), "the binder's other pages aren't written down with it")
        // Two pages came in before it.
        var now = l; BinderEngine.addPage(&now, at: 0); BinderEngine.addPage(&now, at: 0)
        var (here, added) = kept.onto(now), saved = here.saved(into: now)
        XCTAssertEqual(here.spread, Spread(left: 3, right: 4)); XCTAssertEqual(added, 0)
        XCTAssertEqual(saved.pages.indices.filter { saved.pages[$0] != now.pages[$0] }, [3, 4], "only its own pages change")
        XCTAssertEqual(saved.pages[4].slots[0].ref, ref(9)); XCTAssertEqual(saved.tray, []); XCTAssertEqual(saved.pages.count, 7)
        // One of its pages was deleted, and another one moved up. That one isn't touched; the deleted one comes back at the end.
        now = l; BinderEngine.deletePage(&now, 2)
        (here, added) = kept.onto(now); saved = here.saved(into: now)
        XCTAssertEqual(here.spread, Spread(left: 1, right: 4)); XCTAssertEqual(added, 1)
        XCTAssertEqual(Array(saved.pages[2...3]), Array(now.pages[2...3])); XCTAssertEqual(saved.tray, [], "its cards leave the tray again"); XCTAssertEqual(saved.pages[4].name, "Page 5")
        XCTAssertEqual(Set(saved.placedRefs.map(\.key)), Set(l.placedRefs.map(\.key)))
    }

    func testNewPagesStayNewWhileTheBinderGrows() {
        let l = binder(pages: 3, cards: 27)
        var whole = l; let made = BinderEngine.addSpread(&whole, columns: 2, rows: 2, firstLeft: false).spread
        var d = SpreadDraft(binder: UUID(), name: "Test", isNew: false, mode: .custom, firstLeft: false, whole: whole, left: made.left, right: made.right,
                            state: SpreadState(layout: BinderLayout(pages: made.pages.map { whole.pages[$0] })), source: .seed)
        d.state.put(ref(60), at: at(0, 0))
        XCTAssertEqual(d.onto(l).draft.spread, made); XCTAssertEqual(d.onto(l).added, 2)
        // Meanwhile another two new pages were filled, then one more.
        var now = l; BinderEngine.addSpread(&now, columns: 3, rows: 3, firstLeft: false); now.pages[3].slots[0].ref = ref(50)
        for (pages, extra) in [(5, 0), (6, 1)] {
            while now.pages.count < pages { BinderEngine.addPage(&now) }
            let (here, added) = d.onto(now), saved = here.saved(into: now)
            XCTAssertEqual(added, 2 + extra); XCTAssertEqual(Array(saved.pages.prefix(pages)), now.pages, "what is there stays")
            XCTAssertTrue(BinderEngine.spreads(saved.pages.count, firstLeft: false).contains(here.spread), "they face each other"); XCTAssertEqual(here.spread.left, pages + extra)
            XCTAssertEqual(saved.pages[pages + extra].slots[0].ref, ref(60)); XCTAssertEqual(saved.pages[pages + extra].name, "Page \(pages + extra + 1)"); XCTAssertEqual(saved.pages[pages + extra].capacity, 4)
        }
    }

    func testCardsThatCameMeanwhileLieBesideTheDesign() {
        let l = binder(pages: 2, cards: 12)
        var d = draft(UUID(), l, page: 1); d.state.put(ref(70), at: at(0, 5)); d.state.put(ref(71), at: at(1, 0))
        // The scanner filled a pocket and started the facing page.
        var now = l; BinderEngine.addPage(&now); now.pages[1].slots[3].ref = ref(80); now.pages[2].slots[0].ref = ref(81)
        var (here, added) = d.onto(now)
        XCTAssertEqual(added, 0); XCTAssertEqual(here.spread, Spread(left: 1, right: 2)); XCTAssertEqual(here.state.layout.tray, [ref(80), ref(81)])
        XCTAssertEqual(here.saved(into: now).tray, [ref(80), ref(81)], "in the binder's tray if they aren't placed"); XCTAssertEqual(here.saved(into: now).pages[2].id, now.pages[2].id)
        XCTAssertEqual(here.onto(now).draft.state, here.state, "once is enough")
        here.state.put(ref(81), at: at(1, 1)); XCTAssertEqual(here.saved(into: now).tray, [ref(80)]); added = here.saved(into: now).placedRefs.count; XCTAssertEqual(added, 15)
    }

    func testAFacingPageOnlyJoinsTheBinderWhenSaved() {
        let l = binder(pages: 2, cards: 12)
        var d = draft(UUID(), l, page: 1)
        XCTAssertFalse(d.isChanged)
        d.state.put(ref(40), at: at(1, 0)); XCTAssertTrue(d.isChanged)
        // Meanwhile the first page was changed elsewhere.
        var now = l; now.pages[0].slots[0].ref = nil
        let saved = d.saved(into: now)
        XCTAssertEqual(saved.pages.count, 3); XCTAssertNil(saved.pages[0].slots[0].ref, "that change stays"); XCTAssertEqual(saved.pages[2].slots[0].ref, ref(40))
        XCTAssertEqual(d.onto(now).added, 1); XCTAssertEqual(d.onto(now).draft.whole.pages[0], now.pages[0])
    }

    func testAStepBackIsExact() {
        var h = History<SpreadState>(), s = state(6); let start = s
        h.record(s); s.move(at(0, 0), to: at(1, 0)); let moved = s
        h.record(s); suggest(&s, Array(100..<112))
        s = h.undo(s)!; XCTAssertEqual(s, moved); s = h.undo(s)!; XCTAssertEqual(s, start); XCTAssertFalse(h.canUndo)
        s = h.redo(s)!; XCTAssertEqual(s, moved)
    }
}
