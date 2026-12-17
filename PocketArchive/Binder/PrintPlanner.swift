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
}

enum PrintStyle: String, CaseIterable, Identifiable {
    case color, fadedMissing, grayscale, textOnly, checklist
    var id: String { rawValue }
    var title: String {
        switch self { case .color: "Color"; case .fadedMissing: "Faded missing"; case .grayscale: "Grayscale"; case .textOnly: "Text only"; case .checklist: "Checklist" }
    }
}

enum PrintSelection: String, CaseIterable, Identifiable {
    case all, missing, owned
    var id: String { rawValue }
    var title: String { switch self { case .all: "Full checklist"; case .missing: "Missing only"; case .owned: "Owned only" } }
}

enum OversizeChoice: String, CaseIterable, Identifiable {
    case split, largerPaper, scaledOverview
    var id: String { rawValue }
    var title: String {
        switch self { case .split: "Split across sheets at actual size"; case .largerPaper: "Use larger paper"; case .scaledOverview: "Scaled overview (not actual size)" }
    }
}

struct PrintPlanner {
    static let cardW = 63.0, cardH = 88.0
    static let headerMM = 12.0

    var paper: Paper
    var gapMM: Double = 2
    var marginMM: Double = 8

    /// Width/height a page grid needs at actual size, including margins and header.
    func needed(columns: Int, rows: Int) -> (w: Double, h: Double) {
        (Double(columns) * Self.cardW + Double(columns - 1) * gapMM + 2 * marginMM,
         Double(rows) * Self.cardH + Double(rows - 1) * gapMM + 2 * marginMM + Self.headerMM)
    }

    func fits(columns: Int, rows: Int) -> Bool {
        let n = needed(columns: columns, rows: rows)
        return n.w <= paper.sizeMM.w + 0.001 && n.h <= paper.sizeMM.h + 0.001
    }

    /// Max columns/rows of actual-size cards one sheet holds.
    var capacity: (columns: Int, rows: Int) {
        let s = paper.sizeMM
        let c = Int(floor((s.w - 2 * marginMM + gapMM) / (Self.cardW + gapMM)))
        let r = Int(floor((s.h - 2 * marginMM - Self.headerMM + gapMM) / (Self.cardH + gapMM)))
        return (max(c, 0), max(r, 0))
    }

    /// Splits a page grid into sheet tiles: each tile is (columnRange, rowRange) of the original grid.
    func tiles(columns: Int, rows: Int) -> [(cols: Range<Int>, rows: Range<Int>)] {
        let cap = capacity
        guard cap.columns > 0, cap.rows > 0 else { return [] }
        var out: [(Range<Int>, Range<Int>)] = []
        for r0 in stride(from: 0, to: rows, by: cap.rows) {
            for c0 in stride(from: 0, to: columns, by: cap.columns) {
                out.append((c0..<min(c0 + cap.columns, columns), r0..<min(r0 + cap.rows, rows)))
            }
        }
        return out
    }

    /// Smallest standard paper that holds the grid at actual size, if any.
    static func smallestPaper(columns: Int, rows: Int, gap: Double, margin: Double) -> Paper? {
        Paper.allCases.sorted { $0.sizeMM.w * $0.sizeMM.h < $1.sizeMM.w * $1.sizeMM.h }
            .first { PrintPlanner(paper: $0, gapMM: gap, marginMM: margin).fits(columns: columns, rows: rows) }
    }

    static func mmToPt(_ mm: Double) -> CGFloat { CGFloat(mm * 72.0 / 25.4) }
}
