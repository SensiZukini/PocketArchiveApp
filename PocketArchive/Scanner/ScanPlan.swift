import Foundation

/// The binder scanned cards go into, and how.
struct ScanTarget: Codable, Hashable {
    var binder: UUID
    /// The page to begin with; nil begins with the first.
    var page: UUID? = nil
    /// Cards scanned as a whole page keep their places on it.
    var asTheyLie = true
    /// What happens when there is no free pocket left.
    var overflow = Overflow.pages

    enum Overflow: String, Codable, CaseIterable { case pages, tray }
}

/// A pocket the user chose for a scanned card. Pages are known by their id, so it still fits after others were moved or added.
struct ScanPocket: Codable, Hashable { var page: UUID; var slot: Int }

/// Where a card lay on a page shown to the camera. `shot` counts the pages.
struct ScanSpot: Codable, Hashable { var shot: Int; var column: Int; var row: Int }

/// Where every scanned card would go in a binder. Working it out changes nothing.
struct ScanPlan: Equatable {
    /// One copy of a scanned card.
    struct Copy: Hashable { let item: UUID; var number = 0 }
    enum Place: Hashable {
        /// The binder has this very card here already, or plans it: nothing has to change.
        case waiting(SlotAddress)
        case pocket(SlotAddress, replaces: PocketRef?)
        /// No free pocket: beside the pages.
        case tray

        var address: SlotAddress? { switch self { case .waiting(let a), .pocket(let a, _): a; case .tray: nil } }
    }
    struct Step: Hashable, Identifiable { let copy: Copy; let ref: PocketRef; let place: Place; var id: Copy { copy } }
    /// One copy as the binder records it.
    struct Card {
        let copy: Copy
        let ref: PocketRef
        /// The user wants a pocket of its own for it, although the binder has the card already.
        var another = false
        var chosen: ScanPocket? = nil
        var spot: ScanSpot? = nil
        /// Whether what a pocket holds is this card.
        let suits: (PocketRef) -> Bool
        /// Whether a pocket that waited for its artwork should show this printing of it from now on.
        var shows: (PocketRef) -> Bool = { _ in false }
    }

    private(set) var steps: [Step] = []
    /// The binder as it would be.
    private(set) var layout: BinderLayout
    private(set) var newPages = 0
    /// Where the next card would go; nil: on a new page, or in the tray.
    private(set) var next: SlotAddress?

    /// `cards` come in the order they were scanned.
    init(_ before: BinderLayout, _ cards: [Card], _ target: ScanTarget) {
        layout = before
        let first = target.page.flatMap { id in before.pages.firstIndex { $0.id == id } } ?? 0
        let grid = (before.pages[safe: first] ?? before.pages.last).map { ($0.columns, $0.rows) } ?? (3, 3)
        var done: [Copy: Step] = [:], used = Set<SlotAddress>()
        func isFree(_ a: SlotAddress) -> Bool { BinderEngine.slot(layout, a).map { $0.ref == nil && !$0.locked } == true && !used.contains(a) }
        func put(_ c: Card, at a: SlotAddress) {
            let old = layout.pages[a.page].slots[a.slot].ref, same = old.map(c.suits) == true
            layout.pages[a.page].slots[a.slot].ref = c.ref
            if let old, !same { layout.tray.append(old) }
            used.insert(a)
            done[c.copy] = Step(copy: c.copy, ref: c.ref, place: .pocket(a, replaces: same ? nil : old))
        }
        func newPage(_ columns: Int, _ rows: Int) -> Int {
            BinderEngine.addPage(&layout, columns: columns, rows: rows)
            layout.pages[layout.pages.count - 1].id = Self.newPage(newPages, of: target.binder, before)
            newPages += 1
            return layout.pages.count - 1
        }
        func page(_ id: UUID) -> Int? {
            if let i = layout.pages.firstIndex(where: { $0.id == id }) { return i }
            // One of the pages still to come: the user chose a pocket on it.
            guard target.overflow == .pages, let n = (0..<20).first(where: { Self.newPage($0, of: target.binder, before) == id }) else { return nil }
            while newPages <= n { _ = newPage(grid.0, grid.1) }
            return layout.pages.count - 1
        }

        // What the user chose comes first, so everything else goes around it.
        for c in cards {
            guard let p = c.chosen, let page = page(p.page) else { continue }
            let a = SlotAddress(page: page, slot: p.slot)
            guard let s = BinderEngine.slot(layout, a), !s.locked, !used.contains(a) else { continue }
            put(c, at: a)
        }
        // Then the cards whose pocket is there already.
        for c in cards where !c.another && done[c.copy] == nil {
            guard let a = BinderEngine.addresses(layout).first(where: { !used.contains($0) && BinderEngine.slot(layout, $0)?.ref.map(c.suits) == true }) else { continue }
            used.insert(a)
            if let old = layout.pages[a.page].slots[a.slot].ref, c.shows(old), !layout.pages[a.page].slots[a.slot].locked { layout.pages[a.page].slots[a.slot].ref = c.ref }
            done[c.copy] = Step(copy: c.copy, ref: c.ref, place: .waiting(a))
        }
        // Whole pages as they lay in front of the camera.
        if target.asTheyLie {
            let left = cards.filter { $0.spot != nil && done[$0.copy] == nil }
            var from = first
            for shot in Set(left.compactMap { $0.spot?.shot }).sorted() {
                let on = left.filter { $0.spot!.shot == shot }
                // The whole page as it lay counts, also the cards whose pocket is somewhere else.
                let lay = cards.compactMap(\.spot).filter { $0.shot == shot }
                let columns = lay.map(\.column).max()! + 1, rows = lay.map(\.row).max()! + 1
                func holds(_ p: Int) -> Bool {
                    let page = layout.pages[p]
                    return page.columns >= columns && page.rows >= rows && on.allSatisfy { isFree(SlotAddress(page: p, slot: $0.spot!.row * page.columns + $0.spot!.column)) }
                }
                var page = layout.pages.indices.dropFirst(from).first(where: holds)
                if page == nil && target.overflow == .pages && columns <= 4 && rows <= 4 { page = newPage(max(grid.0, columns), max(grid.1, rows)) }
                guard let page else { continue }
                for c in on {
                    let a = SlotAddress(page: page, slot: c.spot!.row * layout.pages[page].columns + c.spot!.column)
                    if isFree(a) { put(c, at: a) }
                }
                from = page + 1
            }
        }
        // Everything else takes the next free pocket.
        for c in cards where done[c.copy] == nil {
            if let a = BinderEngine.addresses(layout).first(where: { $0.page >= first && isFree($0) }) { put(c, at: a) }
            else if target.overflow == .pages { put(c, at: SlotAddress(page: newPage(grid.0, grid.1), slot: 0)) }
            else { layout.tray.append(c.ref); done[c.copy] = Step(copy: c.copy, ref: c.ref, place: .tray) }
        }
        steps = cards.compactMap { done[$0.copy] }
        next = BinderEngine.addresses(layout).first { $0.page >= first && isFree($0) }
    }

    /// The id of the n-th page a plan adds. The same every time, so a pocket on it can be chosen before it exists.
    static func newPage(_ n: Int, of binder: UUID, _ before: BinderLayout) -> UUID {
        let taken = Set(before.pages.map(\.id))
        var left = n, k = 0
        while true {
            var u = binder.uuid
            u.0 ^= 0x5a; u.14 = u.14 &+ UInt8(truncatingIfNeeded: k >> 8); u.15 = u.15 &+ UInt8(truncatingIfNeeded: k)
            let id = UUID(uuid: u); k += 1
            if taken.contains(id) { continue }
            if left == 0 { return id }
            left -= 1
        }
    }

    func step(_ c: Copy) -> Step? { steps.first { $0.copy == c } }
    /// Pockets that get a card they don't have now.
    var placed: Int { steps.filter { if case .pocket = $0.place { true } else { false } }.count }
    var waiting: Int { steps.filter { if case .waiting = $0.place { true } else { false } }.count }
    var toTray: Int { steps.filter { $0.place == .tray }.count }
    var replaced: [PocketRef] { steps.compactMap { if case .pocket(_, let old) = $0.place { old } else { nil } } }
    /// The pages scanned cards are on, in order.
    var pages: [Int] { Set(steps.compactMap { $0.place.address?.page }).sorted() }

    /// "Page 3, pocket 5", with the page's own name.
    func name(_ a: SlotAddress) -> String { "\(layout.title(a.page)), pocket \(a.slot + 1)" }
}

/// Reads off a picture of a binder page which pocket each card is in.
enum PageGrid {
    struct Cell: Hashable { let column: Int; let row: Int }

    /// The column and row of every card, counted from the top left one in sight. Nil when the cards don't lie in rows and
    /// columns, or in more than four of either.
    static func cells(_ quads: [Quad]) -> [Cell]? {
        guard quads.count > 1, quads.allSatisfy({ $0.count == 4 }) else { return nil }
        // The page's own directions: the average of what the cards say about across and down.
        let n = Double(quads.count)
        let across = quads.reduce(ScanPoint(x: 0, y: 0)) { ScanPoint(x: $0.x + ($1[1].x - $1[0].x + $1[2].x - $1[3].x) / (2 * n), y: $0.y + ($1[1].y - $1[0].y + $1[2].y - $1[3].y) / (2 * n)) }
        let down = quads.reduce(ScanPoint(x: 0, y: 0)) { ScanPoint(x: $0.x + ($1[3].x - $1[0].x + $1[2].x - $1[1].x) / (2 * n), y: $0.y + ($1[3].y - $1[0].y + $1[2].y - $1[1].y) / (2 * n)) }
        let det = across.x * down.y - across.y * down.x
        guard abs(det) > 1e-9 else { return nil }
        // Each card's middle in card widths across and card heights down.
        let at = quads.map { q -> (u: Double, v: Double) in
            let c = ScanGeometry.center(q)
            return ((c.x * down.y - c.y * down.x) / det, (across.x * c.y - across.y * c.x) / det)
        }
        guard let columns = lines(at.map(\.u)), let rows = lines(at.map(\.v)) else { return nil }
        let out = zip(columns, rows).map { Cell(column: $0, row: $1) }
        return Set(out).count == out.count ? out : nil
    }

    /// The corners of `q` from the one that makes it lie as most of `others` do: for a card whose own top isn't known.
    static func turned(_ q: Quad, like others: [Quad]) -> Quad {
        guard q.count == 4, !others.isEmpty else { return q }
        let x = others.reduce(0) { $0 + $1[1].x - $1[0].x }, y = others.reduce(0) { $0 + $1[1].y - $1[0].y }
        let start = (0..<4).max { (a: Int, b: Int) -> Bool in
            func along(_ i: Int) -> Double { let e = q[(i + 1) % 4] - q[i]; return (e.x * x + e.y * y) / max(e.length, 1e-9) }
            return along(a) < along(b)
        } ?? 0
        return (0..<4).map { q[($0 + start) % 4] }
    }

    /// Puts positions into evenly spaced lines. Pockets are a little further apart than a card is wide; a wide gap means an empty line between.
    private static func lines(_ v: [Double]) -> [Int]? {
        let order = v.indices.sorted { v[$0] < v[$1] }
        var out = [Int](repeating: 0, count: v.count), line = 0, group = [v[order[0]]]
        for i in order.dropFirst() {
            let mean = group.reduce(0, +) / Double(group.count), step = v[i] - mean
            if step > 0.55 { line += max(1, Int((step / 1.09).rounded())); group = [v[i]] } else { group.append(v[i]) }
            out[i] = line
        }
        return line < 4 ? out : nil
    }
}

/// Follows which binder page is in front of the camera while pages are scanned, and which pocket each card lies in.
struct PageWatch {
    private(set) var shot: Int
    private var last: Int
    private var cells: [Int: PageGrid.Cell] = [:]     // by place, of the page in view
    private var most = 0

    /// `from`: pages before this number were scanned earlier.
    init(from: Int = 0) { shot = from; last = from }

    /// The cards in view, by place, corners from each card's top left. Returns the places whose pocket is known or changed now.
    mutating func see(_ quads: [(place: Int, quad: Quad)]) -> [Int: ScanSpot] {
        guard !quads.isEmpty else { return [:] }
        let known = quads.filter { cells[$0.place] != nil }.count
        if !cells.isEmpty && known == 0 { turn() }
        // The view with most cards of the page says best where its first column and row are.
        guard quads.count >= max(2, most), let grid = PageGrid.cells(quads.map(\.quad)) else { return [:] }
        var fresh: [Int: PageGrid.Cell] = [:]
        for (q, c) in zip(quads, grid) { fresh[q.place] = c }
        // Another card in a pocket whose card is gone: the page was turned while the camera was on it.
        let gone = Set(cells.filter { fresh[$0.key] == nil }.values)
        if fresh.contains(where: { cells[$0.key] == nil && gone.contains($0.value) }) && Double(gone.count) >= Double(cells.count) / 2 { turn() }
        most = quads.count
        let changed = fresh.filter { cells[$0.key] != $0.value }
        cells.merge(fresh) { $1 }
        return changed.mapValues { ScanSpot(shot: shot, column: $0.column, row: $0.row) }
    }
    func spot(_ place: Int) -> ScanSpot? { cells[place].map { ScanSpot(shot: shot, column: $0.column, row: $0.row) } }
    /// The next page.
    mutating func turn() { last += 1; shot = last; cells = [:]; most = 0 }
    /// The page in view is one that was shown before.
    mutating func recognize(_ old: Int) { shot = old }
}
