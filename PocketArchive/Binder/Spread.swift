import Foundation

// Two facing pages as one composition. Everything here is plain logic (unit-tested): which pages face each other, what a
// card's artwork looks like, and how to arrange cards so they go together. A suggestion only ever uses what was measured
// on the artwork or what is documented, and says which of the two it was.

/// What you see when the binder lies open. The first page faces the inside of the cover, unless the binder says otherwise.
struct Spread: Hashable, Identifiable {
    var left: Int?
    var right: Int?
    var id: Int { left ?? right ?? 0 }
    var pages: [Int] { [left, right].compactMap { $0 } }
    var title: String { pages.count == 2 ? "Pages \(pages[0] + 1) and \(pages[1] + 1)" : "Page \((pages.first ?? 0) + 1)" }
}

extension BinderEngine {
    static func spreads(_ count: Int, firstLeft: Bool) -> [Spread] {
        guard count > 0 else { return [] }
        var out: [Spread] = [], i = 0
        if !firstLeft { out.append(Spread(left: nil, right: 0)); i = 1 }
        while i < count { out.append(Spread(left: i, right: i + 1 < count ? i + 1 : nil)); i += 2 }
        return out
    }
    static func spread(of page: Int, count: Int, firstLeft: Bool) -> Spread {
        spreads(count, firstLeft: firstLeft).first { $0.pages.contains(page) } ?? Spread(left: nil, right: 0)
    }

    /// Two new pages that face each other at the end of the binder. Where the next page would be a right-hand one, an empty
    /// page goes in first, so the two really lie side by side.
    static func addSpread(_ l: inout BinderLayout, columns: Int, rows: Int, firstLeft: Bool) -> (spread: Spread, filler: Bool) {
        let nextIsLeft = (l.pages.count % 2 == 0) == firstLeft
        if !nextIsLeft { addPage(&l, columns: columns, rows: rows) }
        addPage(&l, columns: columns, rows: rows); addPage(&l, columns: columns, rows: rows)
        return (Spread(left: l.pages.count - 2, right: l.pages.count - 1), !nextIsLeft)
    }

    /// Puts finished pages back into the binder. Cards that were on them and no longer are go to the tray; cards that came
    /// from the tray leave it. Nothing disappears.
    static func merge(_ l: BinderLayout, spread: Spread, pages: [BinderPage]) -> BinderLayout {
        var out = l
        let diff = SpreadDiff(from: spread.pages.compactMap { l.pages[safe: $0] }, to: pages)
        for (i, p) in zip(spread.pages, pages) where out.pages.indices.contains(i) { out.pages[i] = p }
        for r in diff.added { if let k = out.tray.firstIndex(where: { $0.key == r.key }) { out.tray.remove(at: k) } }
        out.tray += diff.removed
        return out
    }
}

/// What a draft would change.
struct SpreadDiff: Equatable {
    var added: [PocketRef] = []
    var removed: [PocketRef] = []
    var moved = 0
    var isEmpty: Bool { added.isEmpty && removed.isEmpty && moved == 0 }

    init(from old: [BinderPage], to new: [BinderPage]) {
        func spots(_ pages: [BinderPage]) -> [(at: SlotAddress, ref: PocketRef)] {
            pages.enumerated().flatMap { p, page in page.slots.enumerated().compactMap { s, slot in slot.ref.map { (SlotAddress(page: p, slot: s), $0) } } }
        }
        var before = Dictionary(grouping: spots(old), by: \.ref.key)
        var later: [(at: SlotAddress, ref: PocketRef)] = []
        for n in spots(new) {   // the ones that stayed first, so a second copy counts as the one that moved
            if let k = before[n.ref.key]?.firstIndex(where: { $0.at == n.at }) { before[n.ref.key]?.remove(at: k) } else { later.append(n) }
        }
        for n in later { if before[n.ref.key]?.isEmpty == false { before[n.ref.key]?.removeFirst(); moved += 1 } else { added.append(n.ref) } }
        removed = before.values.flatMap { $0 }.sorted { ($0.at.page, $0.at.slot) < ($1.at.page, $1.at.slot) }.map(\.ref)
    }
}

// MARK: What a card's artwork looks like

/// A color as the eye tells it apart (OKLab): equal distances look equally different.
struct Lab: Hashable {
    var l: Double, a: Double, b: Double
    init(l: Double, a: Double, b: Double) { self.l = l; self.a = a; self.b = b }
    init(hex: String) {
        let v = UInt32(hex, radix: 16) ?? 0
        func linear(_ x: UInt32) -> Double { let c = Double(x & 255) / 255; return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let r = linear(v >> 16), g = linear(v >> 8), b = linear(v)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        self.init(l: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s, a: 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s, b: 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)
    }
    func distance(_ o: Lab) -> Double { let x = l - o.l, y = a - o.a, z = b - o.b; return (x * x + y * y + z * z).squareRoot() }
    func mixed(_ o: Lab, _ t: Double) -> Lab { Lab(l: l + (o.l - l) * t, a: a + (o.a - a) * t, b: b + (o.b - b) * t) }
}

/// A card that could go into a pocket, with everything the planner may use about it.
struct SpreadCard: Hashable, Identifiable {
    struct Tone: Hashable { let lab: Lab; let share: Double }
    struct Piece: Hashable { let group: String; let position: Int; let count: Int }
    let ref: PocketRef
    let card: Card
    let art: String             // the artwork: two printings of one share it
    let look: Int
    let dex: Int
    let family: String?
    let before: [Int]           // the Pokémon it evolves from, the first one first
    let tones: [Tone]           // measured on the illustration, biggest first; empty where there is none
    let light: Double, vivid: Double
    let fullArt: Bool
    let piece: Piece?
    var owned: Bool
    var id: String { ref.key }

    /// How much of the picture is close to a color, 0...1.
    func covers(_ c: Lab) -> Double { tones.reduce(0) { $0 + $1.share * max(0, 1 - $1.lab.distance(c) / 0.24) } }
    /// What it costs to stand where a color is wanted: how little of it there is, and how far off the rest is. Far off costs
    /// much more than a little off, so no pocket pays for all the others.
    func misses(_ c: Lab) -> Double { tones.reduce(1 - covers(c)) { let d = $1.lab.distance(c) / 0.24; return $0 + 0.35 * $1.share * d * d } }
    /// How different two pictures' colors are: 0 for the same, about 0.3 and up for nothing in common.
    func difference(_ o: SpreadCard) -> Double {
        func way(_ x: [Tone], _ y: [Tone]) -> Double { x.reduce(0) { s, t in s + t.share * (y.lazy.map { $0.lab.distance(t.lab) }.min() ?? 0.4) } }
        return tones.isEmpty || o.tones.isEmpty ? 0.3 : (way(tones, o.tones) + way(o.tones, tones)) / 2
    }
}

// MARK: Suggestions

enum SpreadIdea: String, CaseIterable, Identifiable, Codable {
    case flow, mirror, focus, families, dusk, connected
    var id: String { rawValue }
    var title: String {
        switch self {
        case .flow: "Color flow"; case .mirror: "Mirrored"; case .focus: "Center stage"; case .families: "Evolution lines"; case .dusk: "Light to dark"; case .connected: "Connecting cards"
        }
    }
    var detail: String {
        switch self {
        case .flow: "One color runs into the next across both pages"
        case .mirror: "Matching colors at the same distance from the middle"
        case .focus: "A strong picture in the middle of each page, its colors around it"
        case .families: "Pokémon beside what they evolve into"
        case .dusk: "Bright pictures on the left, dark ones on the right"
        case .connected: "Cards printed as one picture, laid together"
        }
    }
}

struct SpreadPlan {
    let idea: SpreadIdea
    var placed: [SlotAddress: SpreadCard]
    /// Why the cards are where they are, in plain words. Every line is checked against the finished arrangement.
    var reasons: [String]
}

/// Where the pockets are when both pages lie open.
struct SpreadShape {
    let pages: [(columns: Int, rows: Int)]
    init(_ pages: [BinderPage]) { self.pages = pages.map { ($0.columns, $0.rows) } }

    var width: Int { pages.reduce(0) { $0 + $1.columns } }
    func column(_ a: SlotAddress) -> Int { pages[..<a.page].reduce(0) { $0 + $1.columns } + a.slot % pages[a.page].columns }
    func row(_ a: SlotAddress) -> Int { a.slot / pages[a.page].columns }
    /// 0 at the outer left edge, 1 at the outer right one.
    func across(_ a: SlotAddress) -> Double { width > 1 ? Double(column(a)) / Double(width - 1) : 0.5 }

    /// The pocket at the same distance on the other side of the middle: of the seam, or of a page on its own.
    func mirror(_ a: SlotAddress) -> SlotAddress? {
        let c = a.slot % pages[a.page].columns, r = row(a)
        let p = pages.count == 2 ? 1 - a.page : a.page
        guard pages[p].columns == pages[a.page].columns, r < pages[p].rows else { return nil }
        let m = SlotAddress(page: p, slot: r * pages[p].columns + pages[p].columns - 1 - c)
        return m == a ? nil : m
    }
    /// The pockets right beside this one. The seam lies between the pages, so `seam` neighbors touch less.
    func neighbors(_ a: SlotAddress) -> [(at: SlotAddress, seam: Bool)] {
        let (cols, rows) = pages[a.page], c = a.slot % cols, r = a.slot / cols
        var out: [(SlotAddress, Bool)] = []
        if c > 0 { out.append((SlotAddress(page: a.page, slot: a.slot - 1), false)) } else if a.page == 1, r < pages[0].rows { out.append((SlotAddress(page: 0, slot: r * pages[0].columns + pages[0].columns - 1), true)) }
        if c < cols - 1 { out.append((SlotAddress(page: a.page, slot: a.slot + 1), false)) } else if a.page == 0, pages.count == 2, r < pages[1].rows { out.append((SlotAddress(page: 1, slot: r * pages[1].columns), true)) }
        if r > 0 { out.append((SlotAddress(page: a.page, slot: a.slot - cols), false)) }
        if r < rows - 1 { out.append((SlotAddress(page: a.page, slot: a.slot + cols), false)) }
        return out
    }
    /// The middle of a page; with an even number of columns, the one nearer the seam.
    func center(_ p: Int) -> SlotAddress {
        let (cols, rows) = pages[p]
        let c = cols % 2 == 1 ? cols / 2 : pages.count == 2 && p == 1 ? cols / 2 - 1 : cols / 2
        return SlotAddress(page: p, slot: (rows - 1) / 2 * cols + c)
    }
}

/// The same numbers for the same seed, so a suggestion can be repeated exactly.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(_ seed: Int) { state = UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15 &+ 0x2545F4914F6CDD1D }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

enum SpreadPlanner {
    /// Colors that lead into one another.
    static let ramps: [[NamedColor]] = [
        [.sky, .blue, .purple, .pink], [.yellow, .orange, .red, .purple], [.lime, .green, .teal, .blue], [.cream, .pink, .lilac, .sky], [.black, .blue, .teal, .sky],
        [.cream, .yellow, .orange, .brown], [.red, .orange, .yellow, .green, .blue, .purple], [.white, .sky, .teal, .green], [.black, .purple, .pink, .cream], [.brown, .green, .lime, .yellow]
    ]

    /// Which ideas can be carried out with these cards.
    static func ideas(pool: [SpreadCard], open free: Int) -> [SpreadIdea] {
        let measured = Set(pool.lazy.filter { !$0.tones.isEmpty }.map(\.art)).count
        return SpreadIdea.allCases.filter { idea in
            switch idea {
            case .flow, .mirror, .focus, .dusk: return free >= 3 && measured >= 3
            case .families:
                let there = Set(pool.lazy.filter { $0.piece == nil }.map(\.dex))
                return pool.contains { $0.piece == nil && $0.family != nil && $0.before.contains(where: there.contains) }
            case .connected: return !blocks(pool).isEmpty
            }
        }
    }

    /// Fills every pocket that isn't kept. `known` holds the cards already on the pages; the kept ones are worked around.
    static func plan(_ idea: SpreadIdea, pages: [BinderPage], known: [String: SpreadCard], pool: [SpreadCard], variation: Int) -> SpreadPlan? {
        let shape = SpreadShape(pages)
        var kept: [SlotAddress: SpreadCard] = [:], open: [SlotAddress] = []
        for (p, page) in pages.enumerated() {
            for (s, slot) in page.slots.enumerated() {
                let a = SlotAddress(page: p, slot: s)
                if !slot.locked { open.append(a) } else if let r = slot.ref, let c = known[r.key] { kept[a] = c }
            }
        }
        let used = Set(kept.values.map(\.art))
        var seen = Set<String>()
        // One printing of each artwork is enough, and an owned one is worth more than one still to be found.
        let cards = (pool.filter(\.owned) + pool.filter { !$0.owned }).filter { !used.contains($0.art) && seen.insert($0.art).inserted }
        let measured = cards.filter { !$0.tones.isEmpty && $0.piece == nil }
        guard !open.isEmpty else { return nil }
        var board = Board(shape: shape, kept: kept, open: open, pool: thin(measured, variation, open: open.count), variation: variation)
        switch idea {
        case .flow:
            guard !measured.isEmpty else { return nil }
            let ways = ramps + ramps.map { $0.reversed() }
            func aim(_ ramp: [NamedColor], _ x: Double) -> Lab {
                let labs = ramp.map { Lab(hex: $0.hex) }, t = x * Double(labs.count - 1), i = min(Int(t), labs.count - 2)
                return labs[i].mixed(labs[i + 1], t - Double(i))
            }
            // How well each way can be walked with these cards, and past the ones that stay.
            let columns = Dictionary(grouping: open, by: shape.across)
            let rated = ways.enumerated().map { i, ramp -> (Int, Double) in
                var cost = 0.0
                for (x, spots) in columns { let t = aim(ramp, x); cost += board.pool.map { $0.misses(t) }.sorted().prefix(spots.count).reduce(0, +) }
                for (a, c) in kept { cost += 2 * c.misses(aim(ramp, shape.across(a))) }
                return (i, cost / Double(open.count + kept.count))
            }.sorted { $0.1 < $1.1 }
            let good = rated.filter { $0.1 <= rated[0].1 + 0.12 }.prefix(8)
            let ramp = ways[good[good.startIndex + variation % good.count].0]
            board.solve(own: { a, c in c.misses(aim(ramp, shape.across(a))) }, beside: 0.35, mirrored: 0)
            let fit = open.compactMap { a in board.at[a].map { $0.covers(aim(ramp, shape.across(a))) } }
            let words = ramp.map { $0.title.lowercased() }
            let way = "\(words.first!) on the left to \(words.last!) on the right"
            let through = words.count > 2 ? ", by way of \(words[1..<(words.count - 1)].formatted(.list(type: .and)))" : ""
            return SpreadPlan(idea: idea, placed: board.placed, reasons: [mean(fit) >= 0.38 ? "From \(way)\(through)." : "As close to \(way) as these cards come."])
        case .mirror:
            guard !measured.isEmpty else { return nil }
            let themes = NamedColor.allCases.map { c -> (NamedColor, Double) in
                let lab = Lab(hex: c.hex)
                let could: Double = board.pool.map { $0.covers(lab) }.sorted(by: >).prefix(open.count).reduce(0, +)
                let has: Double = kept.values.reduce(0) { $0 + $1.covers(lab) }
                return (c, could + 3 * has)
            }.sorted { $0.1 > $1.1 }
            let theme = themes[variation % min(5, themes.count)].0, lab = Lab(hex: theme.hex)
            board.solve(own: { a, c in 0.45 * c.misses(lab) + 0.12 * abs(c.vivid - (1 - abs(shape.across(a) - 0.5) * 1.2)) }, beside: 0.08, mirrored: 1.6)
            let pairs = open.compactMap { a -> Double? in
                guard let m = shape.mirror(a), let x = board.at[a], let y = board.at[m], a.page < m.page || (a.page == m.page && a.slot < m.slot) || kept[m] != nil else { return nil }
                return x.difference(y)
            }
            let close = pairs.filter { $0 < 0.13 }.count
            return SpreadPlan(idea: idea, placed: board.placed, reasons: [
                close > 0 ? "\(close) of \(pairs.count) pairs match in color across \(shape.pages.count == 2 ? "the seam" : "the middle of the page")." : "The closest pairs these cards allow, on either side of the middle.",
                "Most of it leans on \(theme.title.lowercased())."
            ])
        case .focus:
            guard !measured.isEmpty else { return nil }
            func strength(_ c: SpreadCard) -> Double { c.vivid + (c.fullArt ? 0.25 : 0) + ((c.tones.map(\.lab.l).max() ?? 0) - (c.tones.map(\.lab.l).min() ?? 0)) * 0.4 }
            var heroes: [Int: SpreadCard] = [:], strong = board.pool.sorted { strength($0) > strength($1) }.prefix(10 + variation % 7 * 4).map { $0 }
            var rng = SeededGenerator(variation)
            for p in shape.pages.indices {
                let a = shape.center(p)
                if let k = kept[a] { heroes[p] = k; continue }
                guard open.contains(a) else { continue }
                if variation > 0 { strong.shuffle(using: &rng) }
                if let i = strong.firstIndex(where: { c in !heroes.values.contains { $0.art == c.art || ($0.dex != 0 && $0.dex == c.dex) } }) { let c = strong.remove(at: i); heroes[p] = c; board.fix(c, at: a) }
            }
            guard !heroes.isEmpty else { return nil }
            board.solve(own: { a, c in heroes[a.page].map { 1.4 * c.difference($0) + 0.4 * max(0, c.vivid - $0.vivid) } ?? 0.3 }, beside: 0.12, mirrored: 0)
            let names = heroes.sorted { $0.key < $1.key }.map(\.value.card.title)
            return SpreadPlan(idea: idea, placed: board.placed, reasons: ["\(names.formatted(.list(type: .and))) \(names.count == 1 ? "sits in the middle, and the cards around it share its colors" : "sit in the middle of the pages, each among cards that share its colors")."])
        case .families:
            let used = board.place(lines: lines(cards, width: shape.pages.map(\.columns).max() ?? 3, variation: variation))
            guard !used.isEmpty else { return nil }
            let lined = board   // the other pockets go by the lines beside them
            board.solve(own: { a, c in lined.near(a).map { c.difference($0) }.min() ?? 0.3 }, beside: 0.2, mirrored: 0)
            return SpreadPlan(idea: idea, placed: board.placed, reasons: used.prefix(3).map(evolving) + (used.count > 3 ? ["\(used.count - 3) more \(used.count == 4 ? "line" : "lines") the same way."] : []) + (board.placed.count > used.joined().count ? ["The other pockets go by color."] : []))
        case .dusk:
            guard !measured.isEmpty else { return nil }
            let lights = (board.pool + Array(kept.values)).map(\.light).sorted()
            let top = lights[Int(Double(lights.count - 1) * 0.92)], low = lights[Int(Double(lights.count - 1) * 0.08)]
            board.solve(own: { a, c in 2.2 * abs(c.light - (top + (low - top) * shape.across(a))) }, beside: 0.3, mirrored: 0)
            let half = open.reduce(into: ([Double](), [Double]())) { r, a in if let c = board.at[a] { if shape.across(a) < 0.5 { r.0.append(c.light) } else { r.1.append(c.light) } } }
            return SpreadPlan(idea: idea, placed: board.placed, reasons: [mean(half.0) - mean(half.1) > 0.08 ? "Brightest pictures on the outer left, darkest on the outer right." : "As far from light to dark as these cards go."])
        case .connected:
            let groups = blocks(cards)
            guard !groups.isEmpty else { return nil }
            let placed = board.place(blocks: groups, first: variation % groups.count)
            guard !placed.isEmpty else { return nil }
            let joined = placed.flatMap { $0 }
            board.solve(own: { a, c in joined.filter { !$0.tones.isEmpty }.map { c.difference($0) }.min() ?? 0.3 }, beside: 0.2, mirrored: 0)
            return SpreadPlan(idea: idea, placed: board.placed, reasons: placed.prefix(3).map { "\($0[0].card.title): \($0.count) cards printed as one picture, laid together on one page." }
                              + (placed.count > 3 ? ["\(placed.count - 3) more \(placed.count == 4 ? "picture" : "pictures") the same way."] : []) + (board.placed.count > joined.count ? ["The other pockets go by color."] : []))
        }
    }

    /// The next try that really looks different from what lies there now. Nil if these cards allow no other.
    static func next(_ idea: SpreadIdea, pages: [BinderPage], known: [String: SpreadCard], pool: [SpreadCard], after last: Int?) -> (plan: SpreadPlan, variation: Int)? {
        guard let last else { return plan(idea, pages: pages, known: known, pool: pool, variation: 0).map { ($0, 0) } }
        for v in (last + 1)...(last + 8) {
            guard let p = plan(idea, pages: pages, known: known, pool: pool, variation: v) else { return nil }
            let changed = p.placed.filter { a, c in pages[a.page].slots[a.slot].ref?.key != c.ref.key }.count
            if changed * 5 >= p.placed.count { return (p, v) }
        }
        return nil
    }

    /// The cards that go best into one pocket, next to what is already around it.
    static func fits(_ a: SlotAddress, pages: [BinderPage], known: [String: SpreadCard], pool: [SpreadCard]) -> [SpreadCard] {
        let shape = SpreadShape(pages)
        func at(_ s: SlotAddress) -> SpreadCard? { pages[s.page].slots[safe: s.slot]?.ref.flatMap { known[$0.key] } }
        let near = shape.neighbors(a).compactMap { at($0.at) }, across = shape.mirror(a).flatMap(at)
        guard !near.isEmpty || across != nil else { return pool }
        let there = pages.flatMap { $0.slots.compactMap { $0.ref.flatMap { known[$0.key] } } }
        return pool.map { c -> (SpreadCard, Double) in
            var cost = near.reduce(0) { $0 + c.difference($1) } / Double(max(near.count, 1)) + (across.map { 0.5 * c.difference($0) } ?? 0)
            if c.tones.isEmpty { cost += 1 }
            if there.contains(where: { $0.art == c.art }) { cost += 2 } else if near.contains(where: { $0.dex != 0 && $0.dex == c.dex }) { cost += 0.15 }
            return (c, cost)
        }.sorted { $0.1 < $1.1 }.map(\.0)
    }

    // MARK: Parts of a plan

    private static func mean(_ v: [Double]) -> Double { v.isEmpty ? 0 : v.reduce(0, +) / Double(v.count) }

    /// What to choose from. A few hundred cards are plenty, and leaving some out at random is what makes another try
    /// another one. Your own stay in as far as there is room.
    private static func thin(_ cards: [SpreadCard], _ variation: Int, open: Int) -> [SpreadCard] {
        let enough = variation == 0 ? 320 : min(320, max(open * 3, cards.count * 3 / 5))
        guard cards.count > enough else { return cards }
        var rng = SeededGenerator(variation &* 31 &+ 7)
        let mine = Array(cards.filter(\.owned).shuffled(using: &rng).prefix(enough / 2)), kept = Set(mine.map(\.id))
        return mine + cards.filter { !kept.contains($0.id) }.shuffled(using: &rng).prefix(enough - mine.count)
    }

    /// Rows of Pokémon beside what they evolve into, one card for each and at most `width` to a row. Where one can become
    /// several, they share its row. Every family has its turn before any gets another row with other pictures.
    static func lines(_ pool: [SpreadCard], width: Int = 3, variation: Int = 0) -> [[SpreadCard]] {
        var rng = SeededGenerator(variation), turns: [[[SpreadCard]]] = []
        let choice = variation == 0 ? 30 : 8   // from fewer pictures, another try finds other ones
        let families = Dictionary(grouping: pool.filter { $0.family != nil && $0.dex != 0 && $0.piece == nil }) { $0.family! }
        for (_, cards) in families.sorted(by: { $0.key < $1.key }) {
            var left = Dictionary(grouping: cards, by: \.dex)
            let there = left.keys.sorted()
            if variation > 0 { for d in there { let mixed = left[d]!.shuffled(using: &rng); left[d] = mixed.filter(\.owned) + mixed.filter { !$0.owned } } }
            let before = Dictionary(uniqueKeysWithValues: there.map { d in (d, left[d]![0].before.filter(there.contains)) })
            let passed = Set(before.values.joined())
            // Everything that ends a line, by what comes before it.
            let ends = Dictionary(grouping: there.filter { !passed.contains($0) && !before[$0]!.isEmpty }) { before[$0]! }
            for (stem, last) in ends.sorted(by: { $0.key.lexicographicallyPrecedes($1.key) }) {
                let room = min(max(1, width - stem.count), last.count)
                for turn in 0..<8 {
                    let who = stem + (0..<room).map { last[(turn * room + $0) % last.count] }
                    var row: [SpreadCard] = []
                    for (n, d) in who.enumerated() {
                        // The picture closest in color to the one before it; for the first, to any that could come after it.
                        let beside = row.last.map { [$0] } ?? Array((who.dropFirst(n + 1).lazy.compactMap { left[$0] }.first { !$0.isEmpty } ?? []).prefix(choice))
                        let rated = (left[d] ?? []).prefix(choice).enumerated().map { i, c in (i, (beside.map { c.difference($0) }.min() ?? 0) + (c.owned ? 0 : 0.02)) }
                        guard let best = rated.min(by: { ($0.1, $0.0) < ($1.1, $1.0) }) else { continue }
                        row.append(left[d]!.remove(at: best.0))
                    }
                    guard row.count > 1, stem.contains(row[0].dex) else { break }
                    if turns.count == turn { turns.append([]) }
                    if turns.indices.contains(turn) { turns[turn].append(row) }
                }
            }
        }
        return turns.flatMap { rows in
            let rows = variation > 0 ? rows.shuffled(using: &rng) : rows
            return rows.enumerated().sorted { ($1.element.count, $0.offset) < ($0.element.count, $1.offset) }.map(\.element)
        }
    }
    /// What a row of `lines` shows, in words.
    private static func evolving(_ row: [SpreadCard]) -> String {
        let ends = row.filter { c in !row.contains { $0.before.contains(c.dex) } }.map(\.card.title), stem = row.dropLast(ends.count).map(\.card.title)
        guard ends.count > 1, let last = stem.last else { return "\(row.map(\.card.title).joined(separator: ", ")): in the order they evolve." }
        return "\(stem.formatted(.list(type: .and))) beside \(ends.formatted(.list(type: .and))), which \(stem.count == 1 ? "it" : last) can evolve into."
    }

    /// Complete sets of cards that were printed as one picture.
    static func blocks(_ pool: [SpreadCard]) -> [[SpreadCard]] {
        Dictionary(grouping: pool.filter { $0.piece != nil }) { $0.piece!.group }.sorted { $0.key < $1.key }.compactMap { _, cards in
            let sorted = cards.sorted { $0.piece!.position < $1.piece!.position }
            return Set(sorted.map { $0.piece!.position }).count == sorted[0].piece!.count && sorted.count == sorted[0].piece!.count ? sorted : nil
        }
    }

    private struct Board {
        let shape: SpreadShape
        let kept: [SlotAddress: SpreadCard]
        var open: [SlotAddress]
        var pool: [SpreadCard]
        let variation: Int
        private(set) var at: [SlotAddress: SpreadCard]
        private var fixed = Set<SlotAddress>()

        init(shape: SpreadShape, kept: [SlotAddress: SpreadCard], open: [SlotAddress], pool: [SpreadCard], variation: Int) {
            self.shape = shape; self.kept = kept; self.open = open; self.pool = pool; self.variation = variation; at = kept
        }
        var placed: [SlotAddress: SpreadCard] { at.filter { kept[$0.key] == nil } }
        func near(_ a: SlotAddress) -> [SpreadCard] { shape.neighbors(a).compactMap { at[$0.at] } }

        mutating func fix(_ c: SpreadCard, at a: SlotAddress) { at[a] = c; fixed.insert(a); pool.removeAll { $0.art == c.art } }

        /// Lines go side by side into free pockets of one row.
        mutating func place(lines: [[SpreadCard]]) -> [[SpreadCard]] {
            var waiting = lines, used: [[SpreadCard]] = []
            for (p, page) in shape.pages.enumerated() {
                for r in 0..<page.rows {
                    var c = 0
                    while c < page.columns {
                        let free = (c..<page.columns).prefix { self.open.contains(SlotAddress(page: p, slot: r * page.columns + $0)) }.count
                        if free < 2 { c += max(free, 1); continue }
                        guard let i = waiting.firstIndex(where: { $0.count <= free }) ?? waiting.indices.first else { return used }
                        let line = Array(waiting.remove(at: i).prefix(free))
                        guard line.count > 1 else { continue }
                        for (k, card) in line.enumerated() { fix(card, at: SlotAddress(page: p, slot: r * page.columns + c + k)) }
                        used.append(line); c += line.count
                    }
                }
            }
            return used
        }

        /// Cards printed as one picture, two wide and one or two high. Never across the seam. A few stand in the middle of
        /// the pages; many share the pages between them.
        mutating func place(blocks: [[SpreadCard]], first: Int) -> [[SpreadCard]] {
            func high(_ b: [SpreadCard]) -> Int { (b.count + 1) / 2 }
            var waiting = blocks.indices.map { blocks[(first + $0) % blocks.count] }, used: [[SpreadCard]] = []
            for p in shape.pages.indices {
                let (cols, rows) = shape.pages[p], after = shape.pages.count - p
                let mine = waiting.prefix((waiting.count + after - 1) / after).filter { high($0) <= rows }
                guard cols >= 2, !mine.isEmpty else { continue }
                // Lanes two pockets wide, no more than needed, filled evenly and centered.
                let lanes = min(cols / 2, (mine.map(high).reduce(0, +) + rows - 1) / rows)
                var lane = Array(repeating: [[SpreadCard]](), count: lanes), tall = Array(repeating: 0, count: lanes)
                for b in mine.filter({ high($0) > 1 }) + mine.filter({ high($0) == 1 }) {
                    let l = tall.indices.min { tall[$0] < tall[$1] }!
                    guard tall[l] + high(b) <= rows else { continue }
                    lane[l].append(b); tall[l] += high(b)
                }
                let spare = cols - 2 * lanes, left = shape.pages.count == 2 && p == 0 ? (spare + 1) / 2 : spare / 2   // an odd column stays outside
                for l in lane.indices {
                    var r = (rows - tall[l]) / 2
                    for b in lane[l] {
                        if put(b, near: (r, left + 2 * l), on: p) { used.append(b) }
                        r += high(b)
                    }
                }
                waiting.removeAll { b in used.contains { $0[0].id == b[0].id } }
            }
            return used
        }
        /// Onto the free pockets closest to where it should go.
        private mutating func put(_ block: [SpreadCard], near want: (r: Int, c: Int), on p: Int) -> Bool {
            let (cols, rows) = shape.pages[p], high = (block.count + 1) / 2
            func off(_ s: (r: Int, c: Int)) -> Int { abs(s.r - want.r) + abs(s.c - want.c) }
            let spots = (0...(rows - high)).flatMap { r in (0...(cols - 2)).map { c in (r: r, c: c) } }.sorted { (off($0), $0.r, $0.c) < (off($1), $1.r, $1.c) }
            for s in spots {
                let cells = block.indices.map { SlotAddress(page: p, slot: (s.r + $0 / 2) * cols + s.c + $0 % 2) }
                guard cells.allSatisfy({ open.contains($0) && at[$0] == nil }) else { continue }
                for (a, card) in zip(cells, block) { fix(card, at: a) }
                return true
            }
            return false
        }

        /// Fills the open pockets, then swaps and exchanges cards for as long as that makes the pages better.
        /// `own` is what a card costs in a pocket by itself, `beside` and `mirrored` weigh how much it should look like its neighbors and its counterpart.
        mutating func solve(own: (SlotAddress, SpreadCard) -> Double, beside: Double, mirrored: Double) {
            let spots = open.filter { !fixed.contains($0) }
            guard !spots.isEmpty, !pool.isEmpty else { return }
            // Pockets and cards by number, so that two pictures are compared once at most and the rest is looked up.
            let there = at.sorted { ($0.key.page, $0.key.slot) < ($1.key.page, $1.key.slot) }
            let places = spots + there.map(\.key), cards = pool + there.map(\.value), n = cards.count
            let number = Dictionary(uniqueKeysWithValues: places.enumerated().map { ($1, $0) })
            let near = spots.map { a in shape.neighbors(a).compactMap { x in number[x.at].map { (at: $0, weight: beside * (x.seam ? 0.6 : 1)) } } }
            let facing = spots.map { a in mirrored > 0 ? shape.mirror(a).flatMap { number[$0] } ?? -1 : -1 }
            // With few cards the best arrangement is always the same one, so another try sees them a little differently.
            var rng = SeededGenerator(variation &+ 99)
            let loose = variation > 0 && pool.count < spots.count * 3 ? 0.15 : 0
            let alone = spots.map { a in pool.map { c in own(a, c) + (c.owned ? 0 : 0.02) + (loose > 0 ? Double.random(in: 0...loose, using: &rng) : 0) } }
            let look = cards.map(\.look), dex = cards.map(\.dex), light = cards.map(\.light)
            var artists: [String: Int] = [:]
            let artist = cards.map { c in c.card.credit.map { x in artists[x] ?? { artists[x] = artists.count; return artists[x]! }() } ?? -1 }
            var apart = [Double](repeating: -1, count: n * n)
            func difference(_ i: Int, _ j: Int) -> Double {
                let k = i < j ? i * n + j : j * n + i
                if apart[k] < 0 { apart[k] = cards[i].difference(cards[j]) }
                return apart[k]
            }
            var on = Array(repeating: -1, count: spots.count) + there.indices.map { pool.count + $0 }   // the card in each place
            func cost(_ a: Int, _ c: Int, ignoring b: Int = -1) -> Double {
                var sum = alone[a][c]
                for (k, weight) in near[a] where k != b && on[k] >= 0 {
                    let o = on[k]
                    sum += weight * difference(c, o)
                    if dex[c] != 0 && dex[c] == dex[o] { sum += 0.5 }
                    if artist[c] >= 0 && artist[c] == artist[o] { sum += 0.03 }
                }
                let m = facing[a]
                if m >= 0 && m != b && on[m] >= 0 { sum += mirrored * (difference(c, on[m]) + 0.3 * abs(light[c] - light[on[m]])); if dex[c] != 0 && dex[c] == dex[on[m]] { sum += 0.1 } }
                if look[c] != 0 || dex[c] != 0 {
                    for k in on.indices where k != a && k != b && on[k] >= 0 {
                        let o = on[k]
                        if look[c] != 0 && look[c] == look[o] { sum += 0.8 } else if dex[c] != 0 && dex[c] == dex[o] { sum += 0.12 }
                    }
                }
                return sum
            }
            var spare = Array(pool.indices)
            func best(_ a: Int) -> (index: Int, cost: Double)? {
                var out: (index: Int, cost: Double)?
                for (i, c) in spare.enumerated() where alone[a][c] < out?.cost ?? .infinity {   // it can only get dearer than it is alone
                    let x = cost(a, c)
                    if x < out?.cost ?? .infinity { out = (i, x) }
                }
                return out
            }
            // The middle first: it matters most and has the most neighbors.
            for a in spots.indices.sorted(by: { (abs(shape.across(spots[$0]) - 0.5), $0) < (abs(shape.across(spots[$1]) - 0.5), $1) }) {
                guard let b = best(a) else { break }
                on[a] = spare.remove(at: b.index)
            }
            for _ in 0..<6 {
                var better = false
                for a in spots.indices where on[a] >= 0 {
                    if let b = best(a), b.cost < cost(a, on[a]) - 1e-6 { swap(&on[a], &spare[b.index]); better = true }
                    for b in spots.indices where b != a && on[b] >= 0 {
                        let before = cost(a, on[a], ignoring: b) + cost(b, on[b], ignoring: a)
                        if cost(a, on[b], ignoring: b) + cost(b, on[a], ignoring: a) < before - 1e-6 { on.swapAt(a, b); better = true }
                    }
                }
                if !better { break }
            }
            for (a, place) in spots.enumerated() where on[a] >= 0 { at[place] = pool[on[a]] }
            pool = spare.map { pool[$0] }
        }
    }
}
