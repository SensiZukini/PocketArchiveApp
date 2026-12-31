import UIKit

/// What goes on the sheets, read from the catalog once, so that drawing can happen away from the main thread. The preview and
/// the PDF are drawn by the same code: what you see is what comes out.
///
/// Paper only ever gets words: a card's name, its set's code and its number. No card picture can be printed.
struct PrintJob: Sendable, Hashable {
    struct Insert: Sendable, Hashable {
        let cardID: String
        /// The card's name, and the printed one of a Japanese card.
        let name: String
        var native: String? = nil
        /// The set's code, or its name where it has none, and the card's number.
        let place: String
        let isOwned: Bool
    }
    var title: String
    var pageNames: [String]
    var inserts: [SlotAddress: Insert]
    var planner: PrintPlanner
    var style = PrintStyle.inserts
    var cutGuides = true
    /// Cards of several pages share a sheet, so each says where it belongs.
    var packed = false

    /// Only what one sheet shows: its preview changes when this does.
    func part(for s: PrintSheet) -> PrintJob {
        var p = self
        let on = Set(s.cells.map(\.address)).union(s.list.compactMap(\.address))
        p.inserts = inserts.filter { on.contains($0.key) }
        return p
    }
}

extension PrintJob {
    /// What is in the pockets of the chosen pages.
    static func inserts(_ layout: BinderLayout, chosen: [Int], catalog: CatalogStore?, status: PocketStatusResolver) -> [SlotAddress: Insert] {
        var all: [SlotAddress: Insert] = [:]
        for p in chosen where layout.pages.indices.contains(p) {
            for (s, slot) in layout.pages[p].slots.enumerated() {
                guard let ref = slot.ref, let catalog, let card = catalog.card(ref.cardID) else { continue }
                let set = catalog.set(card.setID), code = set?.code.flatMap { $0.isEmpty ? nil : $0 }
                all[SlotAddress(page: p, slot: s)] = Insert(cardID: card.id, name: card.title, native: card.subtitle, place: [code ?? set?.englishName, card.number].compactMap { $0 }.joined(separator: " · "), isOwned: status.isOwned(ref))
            }
        }
        return all
    }

    /// Whether a pocket has a card on it that the user wants printed.
    static func wants(_ i: Insert?, _ selection: PrintSelection) -> Bool {
        guard let i else { return false }
        return selection == .all || i.isOwned == (selection == .owned)
    }
}

// MARK: Drawing, in points from the paper's top left corner

extension PrintJob {
    private static func pt(_ mm: Double) -> CGFloat { PrintPlanner.mmToPt(mm) }
    static func points(_ r: CGRect) -> CGRect { CGRect(x: pt(r.minX), y: pt(r.minY), width: pt(r.width), height: pt(r.height)) }
    static func points(_ s: CGSize) -> CGSize { CGSize(width: pt(s.width), height: pt(s.height)) }

    func draw(_ s: PrintSheet) {
        if s.isCalibration { drawCalibration(s); return }
        drawName(s)
        if !s.list.isEmpty { drawList(s); return }
        let on = Set(s.cells.map { $0.row * s.columns + $0.column })
        if s.scale < 1 {
            // An overview shows the whole page, empty pockets included, and says what it is.
            for i in 0..<(s.columns * s.rows) where !on.contains(i) {
                outline(Self.points(planner.rect(.init(address: SlotAddress(page: 0, slot: 0), column: i % s.columns, row: i / s.columns), on: s)), light: true)
            }
            let m = planner.marginMM, bar = CGRect(x: m, y: m + 5, width: s.size.width - 2 * m, height: 7)
            UIColor.black.setFill(); UIRectFill(Self.points(bar))
            text("SCALED OVERVIEW — NOT ACTUAL SIZE (\(Int((s.scale * 100).rounded(.down)))%)", in: Self.points(bar.insetBy(dx: 2, dy: 1.2)), size: 10, bold: true, color: .white)
        }
        for c in s.cells { autoreleasepool { draw(c, Self.points(planner.rect(c, on: s)), s) } }
    }

    private func text(_ s: String, in r: CGRect, size: CGFloat, bold: Bool = false, color: UIColor = .black, lines: CGFloat = 1) {
        let p = NSMutableParagraphStyle(); p.lineBreakMode = lines > 1 ? .byWordWrapping : .byTruncatingTail
        (s as NSString).draw(with: CGRect(x: r.minX, y: r.minY, width: r.width, height: lines > 1 ? r.height : max(r.height, size * 1.3)), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
                             attributes: [.font: bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size), .foregroundColor: color, .paragraphStyle: p], context: nil)
    }

    private func name(_ s: PrintSheet) -> String {
        var parts = [title]
        if let p = s.page, pageNames.indices.contains(p) { parts.append(pageNames[p] + (s.parts > 1 ? ", part \(s.part) of \(s.parts)" : "")) }
        parts.append("sheet \(s.id)")
        return parts.joined(separator: " · ")
    }
    /// Above the cards, or up their left side where the paper has no room above.
    private func drawName(_ s: PrintSheet) {
        let m = planner.marginMM
        guard s.lie.side, let c = UIGraphicsGetCurrentContext() else {
            text(name(s), in: Self.points(CGRect(x: m, y: m, width: s.size.width - 2 * m, height: 4)), size: 8); return
        }
        let o = planner.origin(s), h = planner.grid(columns: s.columns, rows: s.rows).height
        c.saveGState()
        c.translateBy(x: Self.pt(o.x - PrintPlanner.sideMM + 0.5), y: Self.pt(o.y + h)); c.rotate(by: -.pi / 2)
        text(name(s), in: CGRect(x: 0, y: 0, width: Self.pt(h), height: 11), size: 8)
        c.restoreGState()
    }

    private func outline(_ r: CGRect, light: Bool = false) {
        let p = UIBezierPath(rect: r); p.lineWidth = 0.3
        if !light { p.setLineDash([2, 2], count: 2, phase: 0) }
        UIColor(white: light ? 0.8 : 0.5, alpha: 1).setStroke(); p.stroke()
    }

    /// How high a text gets in so much width, up to a number of lines.
    private func height(_ s: String, width: CGFloat, size: CGFloat, bold: Bool = false, lines: CGFloat) -> CGFloat {
        let font = bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size)
        let r = (s as NSString).boundingRect(with: CGSize(width: width, height: 10_000), options: [.usesLineFragmentOrigin], attributes: [.font: font], context: nil)
        return min(r.height, font.lineHeight * lines).rounded(.up)
    }

    /// A pocket's insert: the name at the top, where it shows above a card that is only pushed in halfway; code and number at the foot, as on a card.
    private func draw(_ cell: PrintSheet.Cell, _ rect: CGRect, _ s: PrintSheet) {
        if cutGuides { outline(rect) }
        guard let i = inserts[cell.address] else { return }
        let k = s.scale, r = rect.insetBy(dx: 13 * k, dy: 15 * k)
        let head = height(i.name, width: r.width, size: 16 * k, bold: true, lines: 4)
        text(i.name, in: CGRect(x: r.minX, y: r.minY, width: r.width, height: head), size: 16 * k, bold: true, lines: 4)
        if let native = i.native {
            text(native, in: CGRect(x: r.minX, y: r.minY + head + 4 * k, width: r.width, height: height(native, width: r.width, size: 11 * k, lines: 2)), size: 11 * k, color: UIColor(white: 0.3, alpha: 1), lines: 2)
        }
        var foot = r.maxY
        if packed {
            let pocket = "\(pageNames.indices.contains(cell.address.page) ? pageNames[cell.address.page] : "Page \(cell.address.page + 1)"), pocket \(cell.address.slot + 1)", h = height(pocket, width: r.width, size: 8 * k, lines: 2)
            text(pocket, in: CGRect(x: r.minX, y: foot - h, width: r.width, height: h), size: 8 * k, color: UIColor(white: 0.3, alpha: 1), lines: 2)
            foot -= h + 5 * k
        }
        let h = height(i.place, width: r.width, size: 13 * k, bold: true, lines: 3)
        text(i.place, in: CGRect(x: r.minX, y: foot - h, width: r.width, height: h), size: 13 * k, bold: true, lines: 3)
    }

    // MARK: A list to tick off

    private func drawList(_ s: PrintSheet) {
        let m = planner.marginMM, w = PrintPlanner.listWidth(s, margin: m), h = PrintPlanner.lineMM
        for e in s.list {
            let r = CGRect(x: m + Double(e.column) * (w + PrintPlanner.listGapMM), y: m + PrintPlanner.headerMM + Double(e.row) * h, width: w, height: h)
            switch e.line {
            case .page(let p):
                text(pageNames.indices.contains(p) ? pageNames[p] : "Page \(p + 1)", in: Self.points(CGRect(x: r.minX, y: r.minY + 2.6, width: w, height: 4)), size: 10, bold: true)
                UIColor(white: 0.5, alpha: 1).setFill(); UIRectFill(Self.points(CGRect(x: r.minX, y: r.maxY - 0.2, width: w, height: 0.15)))
            case .card(let a):
                guard let i = inserts[a] else { continue }
                let box = Self.points(CGRect(x: r.minX, y: r.minY + 2, width: 3.4, height: 3.4)), b = UIBezierPath(rect: box)
                b.lineWidth = 0.6; UIColor.black.setStroke(); b.stroke()
                if i.isOwned {
                    let t = UIBezierPath(); t.lineWidth = 1.1
                    t.move(to: CGPoint(x: box.minX + box.width * 0.2, y: box.midY)); t.addLine(to: CGPoint(x: box.minX + box.width * 0.42, y: box.maxY - box.height * 0.22)); t.addLine(to: CGPoint(x: box.maxX - box.width * 0.14, y: box.minY + box.height * 0.18)); t.stroke()
                }
                text("\(a.slot + 1)", in: Self.points(CGRect(x: r.minX + 4.6, y: r.minY + 2, width: 5, height: 3.4)), size: 8, color: UIColor(white: 0.35, alpha: 1))
                let x = r.minX + 10, wide = w - 10
                text(i.name, in: Self.points(CGRect(x: x, y: r.minY + 0.9, width: wide, height: 3.6)), size: 8.5, bold: true)
                text([i.native, i.place].compactMap { $0 }.joined(separator: " · "), in: Self.points(CGRect(x: x, y: r.minY + 4.3, width: wide, height: 3)), size: 6.5, color: UIColor(white: 0.25, alpha: 1))
            }
        }
    }

    // MARK: Is the printer true to size?

    private func drawCalibration(_ s: PrintSheet) {
        let pt = Self.pt, w = s.size.width
        text("Calibration — print at 100% / Actual Size", in: Self.points(CGRect(x: 15, y: 15, width: w - 30, height: 7)), size: 14, bold: true)
        text("The square must measure exactly 50 mm and the ruler 100 mm. If not, turn off “Fit to page”.", in: Self.points(CGRect(x: 15, y: 24, width: w - 30, height: 8)), size: 9, lines: 2)
        let sq = UIBezierPath(rect: Self.points(CGRect(x: 15, y: 40, width: 50, height: 50))); sq.lineWidth = 0.5; UIColor.black.setStroke(); sq.stroke()
        text("50 mm", in: Self.points(CGRect(x: 33, y: 62, width: 20, height: 5)), size: 9)
        let y = pt(110), ruler = UIBezierPath()
        ruler.move(to: CGPoint(x: pt(15), y: y)); ruler.addLine(to: CGPoint(x: pt(115), y: y))
        for mm in 0...100 { let x = pt(15 + Double(mm)); ruler.move(to: CGPoint(x: x, y: y)); ruler.addLine(to: CGPoint(x: x, y: y - (mm % 10 == 0 ? pt(5) : mm % 5 == 0 ? pt(3) : pt(1.5)))) }
        ruler.lineWidth = 0.4; ruler.stroke()
        for cm in 0...10 { text("\(cm)", in: CGRect(x: pt(14 + Double(cm * 10)), y: y + 2, width: 20, height: 9), size: 7) }
        let card = Self.points(CGRect(x: 15, y: 130, width: PrintPlanner.cardW, height: PrintPlanner.cardH))
        outline(card)
        text("A card is this size, 63 × 88 mm. Lay one on it.", in: card.insetBy(dx: 10, dy: 90), size: 9, lines: 3)
    }
}

// MARK: Onto paper

enum InsertPDF {
    /// Writes the sheets as one PDF, each page as large as its paper. `done` is told the number of sheets finished.
    static func write(_ sheets: [PrintSheet], _ job: PrintJob, to url: URL, done: @Sendable (Int) -> Void = { _ in }) throws {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: "\(job.title) inserts", kCGPDFContextCreator as String: "Pocket Archive"]
        let bounds = CGRect(origin: .zero, size: PrintJob.points(sheets.first?.size ?? Paper.usual.size(landscape: false)))
        try UIGraphicsPDFRenderer(bounds: bounds, format: format).writePDF(to: url) { ctx in
            for (n, s) in sheets.enumerated() where !Task.isCancelled {
                autoreleasepool {
                    ctx.beginPage(withBounds: CGRect(origin: .zero, size: PrintJob.points(s.size)), pageInfo: [:])
                    job.draw(s)
                }
                done(n + 1)
            }
        }
        try Task.checkCancellation()
    }
    static func url(_ title: String) -> URL {
        let name = title.components(separatedBy: CharacterSet(charactersIn: "/\\:")).joined(separator: "-").trimmingCharacters(in: .whitespaces)
        return FileManager.default.temporaryDirectory.appendingPathComponent("\(name.isEmpty ? "Binder" : name) inserts.pdf")
    }
}

/// Draws sheets for the screen, one after the other, away from the main thread.
actor SheetPainter {
    static let shared = SheetPainter()
    private let cache: NSCache<NSNumber, UIImage> = { let c = NSCache<NSNumber, UIImage>(); c.totalCostLimit = 48 * 1024 * 1024; return c }()

    func image(_ s: PrintSheet, _ job: PrintJob, longSide: CGFloat) async -> UIImage? {
        var h = Hasher(); h.combine(s); h.combine(job); h.combine(longSide)
        let key = NSNumber(value: h.finalize())
        if let hit = cache.object(forKey: key) { return hit }
        let size = PrintJob.points(s.size), scale = longSide / max(size.width, size.height)
        if Task.isCancelled { return nil }
        let format = UIGraphicsImageRendererFormat(); format.scale = scale; format.opaque = true
        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            UIColor.white.setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            job.draw(s)
        }
        cache.setObject(img, forKey: key, cost: Int(size.width * scale * size.height * scale * 4))
        return img
    }
}
