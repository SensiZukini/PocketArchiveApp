import Foundation

/// Actual-size insert planning. Cards are always 63 × 88 mm; nothing is shrunk unless the
/// user explicitly picks the bannered scaled overview.
enum Paper: String, CaseIterable, Identifiable {
    case a4, letter, a3, tabloid
    var id: String { rawValue }
    var title: String { switch self { case .a4: "A4"; case .letter: "Letter"; case .a3: "A3"; case .tabloid: "Tabloid" } }
    var sizeMM: (w: Double, h: Double) {
        switch self { case .a4: (210, 297); case .letter: (215.9, 279.4); case .a3: (297, 420); case .tabloid: (279.4, 431.8) }
    }
    /// As it is written on the pack.
    var measure: String {
        switch self { case .a4: "210 × 297 mm"; case .letter: "8.5 × 11 in"; case .a3: "297 × 420 mm"; case .tabloid: "11 × 17 in" }
    }
    /// What the country prints on.
    static var usual: Paper { ["US", "CA", "MX", "PH", "CL", "CO", "CR", "DO", "GT", "PA", "PR", "SV", "VE"].contains(Locale.current.region?.identifier ?? "") ? .letter : .a4 }
    func size(landscape: Bool) -> CGSize { landscape ? CGSize(width: sizeMM.h, height: sizeMM.w) : CGSize(width: sizeMM.w, height: sizeMM.h) }
}

enum PrintStyle: String, CaseIterable, Identifiable {
    case color, fadedMissing, grayscale, textOnly, checklist
    var id: String { rawValue }
    var title: String {
        switch self { case .color: "Color"; case .fadedMissing: "Faded missing"; case .grayscale: "Grayscale"; case .textOnly: "Text only"; case .checklist: "Checklist" }
    }
    var hasPictures: Bool { self != .textOnly && self != .checklist }
}

enum PrintSelection: String, CaseIterable, Identifiable {
    case all, missing, owned
    var id: String { rawValue }
    var title: String { switch self { case .all: "All cards"; case .missing: "Missing"; case .owned: "Owned" } }
}

enum OversizeChoice: String, CaseIterable, Identifiable {
    case split, largerPaper, scaledOverview
    var id: String { rawValue }
}

/// One sheet of paper: which pockets are on it, and where.
struct PrintSheet: Identifiable, Hashable {
    struct Cell: Hashable { let address: SlotAddress; let column: Int; let row: Int }
    /// A line of a checklist.
    struct Entry: Hashable {
        enum Line: Hashable { case page(Int), card(SlotAddress) }
        let line: Line; let column: Int; let row: Int
        var address: SlotAddress? { if case .card(let a) = line { a } else { nil } }
    }
    /// Sheets are counted from 1. The calibration page, printed before them, is 0.
    let id: Int
    let paper: Paper
    var lie = PrintPlanner.Lie()
    var cells: [Cell] = []
    var columns = 0
    var rows = 0
    /// 1 is actual size. Only an overview the user asked for is anything else.
    var scale = 1.0
    /// The binder page, unless cards of several pages are packed together.
    var page: Int? = nil
    /// This sheet's place among those of a page that needs more than one.
    var part = 1
    var parts = 1
    var isCalibration = false
    /// A checklist instead of cards.
    var list: [Entry] = []

    var size: CGSize { paper.size(landscape: lie.landscape) }
}

struct PrintPlanner: Hashable {
    static let cardW = 63.0, cardH = 88.0
    /// Room for the sheet's name above the cards, or along their left side where there is none above.
    static let headerMM = 12.0, sideMM = 6.0
    static let margins = 4.0...20.0, gaps = 0.0...6.0

    var paper: Paper
    var gapMM: Double = 2
    var marginMM: Double = 8

    /// How the sheet is used: upright or turned, its name above the cards or beside them.
    struct Lie: Hashable {
        var landscape = false, side = false
        static let all = [Lie(), Lie(side: true), Lie(landscape: true), Lie(landscape: true, side: true)]
    }

    /// The cards alone, at actual size.
    func grid(columns: Int, rows: Int) -> CGSize {
        CGSize(width: Double(columns) * Self.cardW + Double(max(columns - 1, 0)) * gapMM, height: Double(rows) * Self.cardH + Double(max(rows - 1, 0)) * gapMM)
    }
    /// Width/height a page grid needs at actual size, including margins and header.
    func needed(columns: Int, rows: Int) -> (w: Double, h: Double) {
        let g = grid(columns: columns, rows: rows)
        return (g.width + 2 * marginMM, g.height + 2 * marginMM + Self.headerMM)
    }
    /// What the margins and the sheet's name leave for cards.
    func room(_ lie: Lie, on p: Paper? = nil) -> CGSize {
        let s = (p ?? paper).size(landscape: lie.landscape)
        return CGSize(width: s.width - 2 * marginMM - (lie.side ? Self.sideMM : 0), height: s.height - 2 * marginMM - (lie.side ? 0 : Self.headerMM))
    }

    /// How a grid of cards can lie on the sheet at actual size, or nil when it can't.
    func lie(columns: Int, rows: Int, on p: Paper? = nil) -> Lie? {
        let g = grid(columns: columns, rows: rows)
        return Lie.all.first { let r = room($0, on: p); return g.width <= r.width + 0.001 && g.height <= r.height + 0.001 }
    }
    func fits(columns: Int, rows: Int) -> Bool { lie(columns: columns, rows: rows) != nil }

    /// Max columns/rows of actual-size cards one sheet holds.
    func capacity(_ lie: Lie) -> (columns: Int, rows: Int) {
        let r = room(lie)
        func fit(_ room: Double, _ card: Double) -> Int { max(0, Int(floor((room + gapMM + 0.001) / (card + gapMM)))) }
        return (fit(Double(r.width), Self.cardW), fit(Double(r.height), Self.cardH))
    }
    /// The way to lay a sheet that holds most cards.
    var fullest: Lie { Lie.all.reduce(Lie()) { let a = capacity($0), b = capacity($1); return b.columns * b.rows > a.columns * a.rows ? $1 : $0 } }
    var capacity: (columns: Int, rows: Int) { capacity(fullest) }

    typealias Tile = (cols: Range<Int>, rows: Range<Int>)
    /// Splits a page grid into sheet tiles: each tile is (columnRange, rowRange) of the original grid.
    private func tiles(columns: Int, rows: Int, _ lie: Lie) -> [Tile] {
        let cap = capacity(lie)
        guard cap.columns > 0, cap.rows > 0 else { return [] }
        var out: [Tile] = []
        for r0 in stride(from: 0, to: rows, by: cap.rows) {
            for c0 in stride(from: 0, to: columns, by: cap.columns) {
                out.append((c0..<min(c0 + cap.columns, columns), r0..<min(r0 + cap.rows, rows)))
            }
        }
        return out
    }
    /// The split that takes the fewest sheets.
    func split(columns: Int, rows: Int) -> (lie: Lie, tiles: [Tile]) {
        let all = Lie.all.map { (lie: $0, tiles: tiles(columns: columns, rows: rows, $0)) }.filter { !$0.tiles.isEmpty }
        return all.reduce(all.first ?? (Lie(), [])) { $1.tiles.count < $0.tiles.count ? $1 : $0 }
    }
    func tiles(columns: Int, rows: Int) -> [Tile] { split(columns: columns, rows: rows).tiles }

    /// Smallest standard paper that holds the grid at actual size, if any.
    static func smallestPaper(columns: Int, rows: Int, gap: Double, margin: Double) -> Paper? {
        Paper.allCases.sorted { $0.sizeMM.w * $0.sizeMM.h < $1.sizeMM.w * $1.sizeMM.h }
            .first { PrintPlanner(paper: $0, gapMM: gap, marginMM: margin).fits(columns: columns, rows: rows) }
    }
    func largerPaper(columns: Int, rows: Int) -> Paper? { Self.smallestPaper(columns: columns, rows: rows, gap: gapMM, margin: marginMM) }

    /// The same paper with less white, where that makes a page fit: narrower margins first, then a smaller gap.
    func tighter(columns: Int, rows: Int) -> PrintPlanner? {
        for gap in stride(from: gapMM, through: Self.gaps.lowerBound, by: -1) {
            for margin in stride(from: marginMM, through: Self.margins.lowerBound, by: -1) {
                let p = PrintPlanner(paper: paper, gapMM: gap, marginMM: margin)
                if p != self && p.fits(columns: columns, rows: rows) { return p }
            }
        }
        return nil
    }

    /// How large an overview of a page comes out on this paper.
    func overview(columns: Int, rows: Int) -> (lie: Lie, scale: Double) {
        let g = grid(columns: columns, rows: rows)
        return [Lie(), Lie(landscape: true)].map { l in let r = room(l); return (lie: l, scale: min(r.width / g.width, (r.height - 4) / g.height, 1)) }
            .reduce((Lie(), 0)) { $1.scale > $0.scale ? $1 : $0 }
    }

    static func mmToPt(_ mm: Double) -> CGFloat { CGFloat(mm * 72.0 / 25.4) }

    // MARK: Sheets

    /// The top left corner of a sheet's first card, in millimetres from the paper's corner: the cards lie in the middle of the room there is.
    func origin(_ s: PrintSheet) -> CGPoint {
        let g = grid(columns: s.columns, rows: s.rows), left = s.lie.side ? Self.sideMM : 0
        let x = marginMM + left + max(0, (s.size.width - 2 * marginMM - left - g.width * s.scale) / 2)
        if s.lie.side { return CGPoint(x: x, y: marginMM + max(0, (s.size.height - 2 * marginMM - g.height * s.scale) / 2)) }
        return CGPoint(x: x, y: marginMM + Self.headerMM + (s.scale < 1 ? 4 : 0))
    }
    /// A card's place on its sheet, in millimetres.
    func rect(_ c: PrintSheet.Cell, on s: PrintSheet) -> CGRect {
        let o = origin(s)
        return CGRect(x: o.x + Double(c.column) * (Self.cardW + gapMM) * s.scale, y: o.y + Double(c.row) * (Self.cardH + gapMM) * s.scale, width: Self.cardW * s.scale, height: Self.cardH * s.scale)
    }

    /// Every sheet to print. `wanted` says which pockets have something on them; sheets without any are left out.
    func sheets(_ pages: [BinderPage], chosen: [Int], choice: OversizeChoice, packed: Bool = false, calibration: Bool = false, wanted: (SlotAddress) -> Bool) -> [PrintSheet] {
        var out: [PrintSheet] = []
        if calibration { out.append(PrintSheet(id: 0, paper: paper, isCalibration: true)) }
        func add(_ make: (Int) -> PrintSheet) { out.append(make(out.count + (calibration ? 0 : 1))) }
        let all = chosen.filter(pages.indices.contains)

        if packed {
            let lie = fullest, cap = capacity(lie), n = cap.columns * cap.rows
            guard n > 0 else { return [] }
            let cells = all.flatMap { p in pages[p].slots.indices.map { SlotAddress(page: p, slot: $0) } }.filter(wanted)
            for start in stride(from: 0, to: cells.count, by: n) {
                let part = cells[start..<min(start + n, cells.count)]
                let on = part.enumerated().map { PrintSheet.Cell(address: $1, column: $0 % cap.columns, row: $0 / cap.columns) }
                add { PrintSheet(id: $0, paper: paper, lie: lie, cells: on, columns: cap.columns, rows: (part.count + cap.columns - 1) / cap.columns) }
            }
            return out
        }
        for p in all {
            let page = pages[p]
            func cells(_ t: Tile) -> [PrintSheet.Cell] {
                t.rows.flatMap { r in t.cols.map { c in PrintSheet.Cell(address: SlotAddress(page: p, slot: r * page.columns + c), column: c - t.cols.lowerBound, row: r - t.rows.lowerBound) } }.filter { wanted($0.address) }
            }
            let whole: Tile = (0..<page.columns, 0..<page.rows)
            guard !cells(whole).isEmpty else { continue }
            if let lie = lie(columns: page.columns, rows: page.rows) {
                add { PrintSheet(id: $0, paper: paper, lie: lie, cells: cells(whole), columns: page.columns, rows: page.rows, page: p) }
            } else if choice == .scaledOverview {
                let o = overview(columns: page.columns, rows: page.rows)
                add { PrintSheet(id: $0, paper: paper, lie: o.lie, cells: cells(whole), columns: page.columns, rows: page.rows, scale: o.scale, page: p) }
            } else if choice == .largerPaper, let big = largerPaper(columns: page.columns, rows: page.rows), let lie = lie(columns: page.columns, rows: page.rows, on: big) {
                // This sheet gets the smallest paper that holds the page, so nothing is clipped.
                add { PrintSheet(id: $0, paper: big, lie: lie, cells: cells(whole), columns: page.columns, rows: page.rows, page: p) }
            } else {   // split, also where no standard paper holds the page
                let s = split(columns: page.columns, rows: page.rows), filled = s.tiles.filter { !cells($0).isEmpty }
                for (i, t) in filled.enumerated() {
                    add { PrintSheet(id: $0, paper: paper, lie: s.lie, cells: cells(t), columns: t.cols.count, rows: t.rows.count, page: p, part: i + 1, parts: filled.count) }
                }
            }
        }
        return out
    }

    // MARK: A list to tick off

    static let lineMM = 7.6, listGapMM = 7.0
    static func listWidth(_ s: PrintSheet, margin: Double) -> Double { (s.size.width - 2 * margin - listGapMM) / 2 }

    /// The cards as lines in two columns, page by page, a tick in front of the ones you have.
    func checklist(_ pages: [BinderPage], chosen: [Int], calibration: Bool = false, wanted: (SlotAddress) -> Bool) -> [PrintSheet] {
        var out: [PrintSheet] = calibration ? [PrintSheet(id: 0, paper: paper, isCalibration: true)] : []
        func next() -> PrintSheet { PrintSheet(id: out.count + (calibration ? 0 : 1), paper: paper, list: list) }
        let rows = Int((paper.sizeMM.h - 2 * marginMM - Self.headerMM) / Self.lineMM)
        guard rows > 1 else { return out }
        var list: [PrintSheet.Entry] = [], column = 0, row = 0
        func turn() {
            row = 0; column += 1
            if column == 2 { out.append(next()); list = []; column = 0 }
        }
        for p in chosen where pages.indices.contains(p) {
            let on = pages[p].slots.indices.map { SlotAddress(page: p, slot: $0) }.filter(wanted)
            guard !on.isEmpty else { continue }
            if row + 2 > rows { turn() }   // a page's name never stands alone at the foot
            list.append(.init(line: .page(p), column: column, row: row)); row += 1
            for a in on {
                if row == rows { turn() }
                list.append(.init(line: .card(a), column: column, row: row)); row += 1
            }
        }
        if !list.isEmpty { out.append(next()) }
        return out
    }
}
