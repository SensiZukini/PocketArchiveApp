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
    /// Cards the collection doesn't have yet are recorded there too. Off unless the user says so: a pocket is not a copy.
    var records = false

    enum Overflow: String, Codable, CaseIterable { case pages, tray }
}

/// A pocket the user chose for a scanned card. Pages are known by their id, so it still fits after others were moved or added.
struct ScanPocket: Codable, Hashable { var page: UUID; var slot: Int }

/// Where a card lay on a page shown to the camera. `shot` counts the pages.
struct ScanSpot: Codable, Hashable { var shot: Int; var column: Int; var row: Int }

/// Where every scanned card would go in a binder. Working it out changes nothing.
struct ScanPlan: Equatable {
    enum Place: Hashable {
        /// The binder already plans this very card here: its pocket was waiting for it.
        case waiting(SlotAddress)
        case pocket(SlotAddress, replaces: PocketRef?)
        /// No free pocket: beside the pages.
        case tray

        var address: SlotAddress? { switch self { case .waiting(let a), .pocket(let a, _): a; case .tray: nil } }
    }
    struct Step: Hashable { let item: UUID; let copy: Int; let ref: PocketRef; let place: Place }
    /// One scanned card as the binder records it. `suits` says whether a pocket's card is this one.
    struct Card {
        let item: UUID
        let ref: PocketRef
        var copies = 1
        /// The user wants a pocket of its own for it, although the binder has the card already.
        var another = false
        var chosen: ScanPocket? = nil
        var spot: ScanSpot? = nil
        /// A pocket waiting for its artwork shows this printing from now on.
        var shows = false
        let suits: (PocketRef) -> Bool
    }

    private(set) var steps: [Step] = []
    /// The binder as it would be.
    private(set) var layout: BinderLayout
    private(set) var newPages = 0

    /// `cards` come in the order they were scanned.
    init(_ before: BinderLayout, _ cards: [Card], _ target: ScanTarget) {
        layout = before
        let first = target.page.flatMap { id in before.pages.firstIndex { $0.id == id } } ?? 0
        let grid = (before.pages[safe: first] ?? before.pages.last).map { ($0.columns, $0.rows) } ?? (3, 3)
        var done: [String: Step] = [:], used = Set<SlotAddress>()
        func key(_ c: Card, _ n: Int) -> String { "\(c.item)#\(n)" }
        func isFree(_ a: SlotAddress) -> Bool { BinderEngine.slot(layout, a).map { $0.ref == nil && !$0.locked } == true && !used.contains(a) }
        func put(_ c: Card, _ n: Int, at a: SlotAddress) {
            let old = layout.pages[a.page].slots[a.slot].ref
            layout.pages[a.page].slots[a.slot].ref = c.ref
            if let old, !c.suits(old) { layout.tray.append(old) }
            used.insert(a)
            done[key(c, n)] = Step(item: c.item, copy: n, ref: c.ref, place: .pocket(a, replaces: old.flatMap { c.suits($0) ? nil : $0 }))
        }
        func newPage(_ columns: Int, _ rows: Int) -> Int {
            BinderEngine.addPage(&layout, columns: columns, rows: rows); newPages += 1
            return layout.pages.count - 1
        }

        // What the user chose comes first, so everything else goes around it.
        for c in cards {
            guard let p = c.chosen, let page = layout.pages.firstIndex(where: { $0.id == p.page }) else { continue }
            let a = SlotAddress(page: page, slot: p.slot)
            guard let s = BinderEngine.slot(layout, a), !s.locked, !used.contains(a) else { continue }
            put(c, 0, at: a)
        }
        // Then the cards whose pocket is waiting for them.
        for c in cards where !c.another && done[key(c, 0)] == nil {
            guard let a = BinderEngine.addresses(layout).first(where: { !used.contains($0) && BinderEngine.slot(layout, $0)?.ref.map(c.suits) == true }) else { continue }
            used.insert(a)
            if c.shows, !layout.pages[a.page].slots[a.slot].locked { layout.pages[a.page].slots[a.slot].ref = c.ref }
            done[key(c, 0)] = Step(item: c.item, copy: 0, ref: c.ref, place: .waiting(a))
        }
        // Whole pages as they lay in front of the camera.
        if target.asTheyLie {
            let left = cards.filter { $0.spot != nil && done[key($0, 0)] == nil }
            var from = first
            for shot in Set(left.compactMap { $0.spot?.shot }).sorted() {
                let on = left.filter { $0.spot!.shot == shot }
                let columns = on.map { $0.spot!.column }.max()! + 1, rows = on.map { $0.spot!.row }.max()! + 1
                func holds(_ p: Int) -> Bool {
                    let page = layout.pages[p]
                    return page.columns >= columns && page.rows >= rows && on.allSatisfy { isFree(SlotAddress(page: p, slot: $0.spot!.row * page.columns + $0.spot!.column)) }
                }
                var page = layout.pages.indices.dropFirst(from).first(where: holds)
                if page == nil && target.overflow == .pages && columns <= 4 && rows <= 4 { page = newPage(max(grid.0, columns), max(grid.1, rows)) }
                guard let page else { continue }
                for c in on {
                    let a = SlotAddress(page: page, slot: c.spot!.row * layout.pages[page].columns + c.spot!.column)
                    if isFree(a) { put(c, 0, at: a) }
                }
                from = page + 1
            }
        }
        // Everything else takes the next free pocket.
        for c in cards {
            for n in 0..<max(c.copies, 1) where done[key(c, n)] == nil {
                if let a = BinderEngine.addresses(layout).first(where: { $0.page >= first && isFree($0) }) { put(c, n, at: a) }
                else if target.overflow == .pages { put(c, n, at: SlotAddress(page: newPage(grid.0, grid.1), slot: 0)) }
                else { layout.tray.append(c.ref); done[key(c, n)] = Step(item: c.item, copy: n, ref: c.ref, place: .tray) }
            }
        }
        steps = cards.flatMap { c in (0..<max(c.copies, 1)).compactMap { done[key(c, $0)] } }
    }

    func step(_ item: UUID) -> Step? { steps.first { $0.item == item } }
    /// Pockets that get a card they don't have now.
    var placed: Int { steps.filter { if case .pocket = $0.place { true } else { false } }.count }
    var waiting: Int { steps.filter { if case .waiting = $0.place { true } else { false } }.count }
    var toTray: Int { steps.filter { $0.place == .tray }.count }
    var replaced: [PocketRef] { steps.compactMap { if case .pocket(_, let old) = $0.place { old } else { nil } } }
    /// The pages with something new on them, in order.
    var pages: [Int] { Set(steps.compactMap { $0.place.address?.page }).sorted() }

    /// "Page 3, pocket 5", with the page's own name.
    func name(_ a: SlotAddress) -> String { "\(layout.pages[safe: a.page]?.name ?? "Page \(a.page + 1)"), pocket \(a.slot + 1)" }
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
            let c = ScanGeometry.centre(q)
            return ((c.x * down.y - c.y * down.x) / det, (across.x * c.y - across.y * c.x) / det)
        }
        guard let columns = lines(at.map(\.u)), let rows = lines(at.map(\.v)) else { return nil }
        let out = zip(columns, rows).map { Cell(column: $0, row: $1) }
        return Set(out).count == out.count ? out : nil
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
    mutating func recognise(_ old: Int) { shot = old }
}
