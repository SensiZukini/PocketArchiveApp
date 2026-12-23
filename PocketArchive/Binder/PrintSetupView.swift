import SwiftUI
import SwiftData
import ImageIO
import CoreImage

struct PrintSetupView: View {
    let binder: Binder
    let layout: BinderLayout
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Query private var holdings: [Holding]
    @AppStorage("printPaper") private var paperRaw = Paper.a4.rawValue
    @State private var gap = 2.0
    @State private var margin = 8.0
    @State private var style = PrintStyle.color
    @State private var selection = PrintSelection.all
    @State private var choice = OversizeChoice.split
    @State private var pagesChosen: Set<Int> = []
    @State private var labels = true
    @State private var cutGuides = true
    @State private var calibration = true
    @State private var pdfURL: URL?

    var body: some View {
        let paper = Paper(rawValue: paperRaw) ?? .a4
        let planner = PrintPlanner(paper: paper, gapMM: gap, marginMM: margin)
        let pages = chosenPages()
        let oversize = pages.filter { !planner.fits(columns: layout.pages[$0].columns, rows: layout.pages[$0].rows) }
        PaperNavigationStack {
            Form {
                Section {
                    LabeledContent("Paper") { Picker("Paper", selection: $paperRaw) { ForEach(Paper.allCases) { Text($0.title).tag($0.rawValue) } }.labelsHidden() }
                    Stepper("Gap between cards: \(gap, specifier: "%.0f") mm", value: $gap, in: 0...6)
                    Stepper("Margin: \(margin, specifier: "%.0f") mm", value: $margin, in: 4...20)
                } footer: {
                    Text("Prints this binder's pages at real card size, 63 × 88 mm. Print at 100% or Actual Size, never “Fit to page”.")
                }
                .listRowBackground(theme.surface)
                Section("Pages") {
                    ForEach(layout.pages.indices, id: \.self) { i in
                        Toggle("\(layout.pages[i].name) (\(layout.pages[i].columns) × \(layout.pages[i].rows))", isOn: Binding(
                            get: { pagesChosen.isEmpty || pagesChosen.contains(i) },
                            set: { on in
                                if pagesChosen.isEmpty { pagesChosen = Set(layout.pages.indices) }
                                if on { pagesChosen.insert(i) } else { pagesChosen.remove(i) }
                            }))
                    }
                }
                .listRowBackground(theme.surface)
                if !oversize.isEmpty {
                    Section {
                        Picker("What to do", selection: $choice) { ForEach(OversizeChoice.allCases) { Text($0.title).tag($0) } }.pickerStyle(.inline).labelsHidden()
                        if choice == .largerPaper {
                            let worst = oversize.map { layout.pages[$0] }.max { $0.capacity < $1.capacity }!
                            if let p = PrintPlanner.smallestPaper(columns: worst.columns, rows: worst.rows, gap: gap, margin: margin) {
                                Button("Switch to \(p.title)") { paperRaw = p.rawValue }
                            } else { Text("No standard paper holds this grid at actual size; split it instead.").font(.footnote) }
                        }
                    } header: {
                        Text("Some pages don't fit \(paper.title)")
                    } footer: {
                        Text("\(plural(oversize.count, "page")) \(oversize.count == 1 ? "needs" : "need") more than \(paper.title) holds at real size (\(planner.capacity.columns) × \(planner.capacity.rows) cards a sheet).")
                    }
                    .listRowBackground(theme.surface)
                }
                Section("Look") {
                    Picker("Style", selection: $style) { ForEach(PrintStyle.allCases) { Text($0.title).tag($0) } }
                    Picker("Cards", selection: $selection) { ForEach(PrintSelection.allCases) { Text($0.title).tag($0) } }
                    Toggle("Labels", isOn: $labels)
                    Toggle("Cut guides", isOn: $cutGuides)
                    Toggle("Calibration page (ruler and 50 mm square)", isOn: $calibration)
                }
                .listRowBackground(theme.surface)
            }
            .tint(theme.accent)
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    Button(pdfURL == nil ? "Create PDF" : "Create again") {
                        pdfURL = PDFInsertRenderer(app: app, binder: binder, layout: layout, pages: pages, planner: planner, style: style,
                                                   selection: selection, oversize: choice, labels: labels, cutGuides: cutGuides,
                                                   calibration: calibration, holdings: holdings).render()
                    }
                    .buttonStyle(PillStyle(kind: pdfURL == nil ? .solid : .soft)).accessibilityIdentifier("create-pdf")
                    if let pdfURL { ShareLink(item: pdfURL) { Label("Share or print", systemImage: "square.and.arrow.up") }.buttonStyle(.pill) }
                }
                .padding(.horizontal, Metrics.margin).padding(.top, 10).padding(.bottom, 8)
                .background(theme.paper.opacity(0.95).ignoresSafeArea())
            }
            .navigationTitle("Print inserts").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    func chosenPages() -> [Int] { layout.pages.indices.filter { pagesChosen.isEmpty || pagesChosen.contains($0) } }
}

@MainActor struct PDFInsertRenderer {
    let app: AppModel
    let binder: Binder
    let layout: BinderLayout
    let pages: [Int]
    let planner: PrintPlanner
    let style: PrintStyle
    let selection: PrintSelection
    let oversize: OversizeChoice
    let labels: Bool
    let cutGuides: Bool
    let calibration: Bool
    let holdings: [Holding]

    func render() -> URL? {
        let pt = PrintPlanner.mmToPt
        let size = planner.paper.sizeMM
        let bounds = CGRect(x: 0, y: 0, width: pt(size.w), height: pt(size.h))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(binder.name.replacingOccurrences(of: "/", with: "-")) inserts.pdf")
        let owned = PocketStatusResolver(holdings: holdings, wishes: [], catalog: app.catalog)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        var sheet = 0
        do {
            try renderer.writePDF(to: url) { ctx in
                if calibration { ctx.beginPage(); sheet += 1; drawCalibration(bounds) }
                for p in pages {
                    let page = layout.pages[p]
                    let fits = planner.fits(columns: page.columns, rows: page.rows)
                    let bigger = fits || oversize != .largerPaper ? nil
                        : PrintPlanner.smallestPaper(columns: page.columns, rows: page.rows, gap: planner.gapMM, margin: planner.marginMM)
                    if fits || bigger != nil {
                        // Larger paper: this sheet gets the smallest paper that holds the grid, so nothing is clipped.
                        let s = (bigger ?? planner.paper).sizeMM
                        ctx.beginPage(withBounds: CGRect(x: 0, y: 0, width: pt(s.w), height: pt(s.h)), pageInfo: [:]); sheet += 1
                        drawGrid(page, pageNo: p, cols: 0..<page.columns, rows: 0..<page.rows, scale: 1, sheet: sheet, banner: nil, owned: owned)
                    } else if oversize == .split || oversize == .largerPaper {   // no standard paper holds it: split

                        for t in planner.tiles(columns: page.columns, rows: page.rows) {
                            ctx.beginPage(); sheet += 1
                            drawGrid(page, pageNo: p, cols: t.cols, rows: t.rows, scale: 1, sheet: sheet, banner: nil, owned: owned)
                        }
                    } else {
                        let n = planner.needed(columns: page.columns, rows: page.rows)
                        let scale = min(size.w / n.w, size.h / n.h)
                        ctx.beginPage(); sheet += 1
                        drawGrid(page, pageNo: p, cols: 0..<page.columns, rows: 0..<page.rows, scale: scale, sheet: sheet,
                                 banner: "SCALED OVERVIEW — NOT ACTUAL SIZE", owned: owned)
                    }
                }
            }
            return url
        } catch { return nil }
    }

    func text(_ s: String, at p: CGPoint, size: CGFloat, bold: Bool = false, width: CGFloat = 400) {
        let attrs: [NSAttributedString.Key: Any] = [.font: bold ? UIFont.boldSystemFont(ofSize: size) : UIFont.systemFont(ofSize: size), .foregroundColor: UIColor.black]
        (s as NSString).draw(in: CGRect(x: p.x, y: p.y, width: width, height: size * 2.6), withAttributes: attrs)
    }

    func drawCalibration(_ b: CGRect) {
        let pt = PrintPlanner.mmToPt
        text("Calibration — print at 100% / Actual Size", at: CGPoint(x: pt(15), y: pt(15)), size: 14, bold: true)
        text("The square must measure exactly 50 mm and the ruler 100 mm. If not, turn off “Fit to page”.", at: CGPoint(x: pt(15), y: pt(24)), size: 9, width: b.width - pt(30))
        let sq = UIBezierPath(rect: CGRect(x: pt(15), y: pt(40), width: pt(50), height: pt(50))); sq.lineWidth = 0.5; UIColor.black.setStroke(); sq.stroke()
        text("50 mm", at: CGPoint(x: pt(30), y: pt(62)), size: 9)
        let y = pt(110)
        let ruler = UIBezierPath(); ruler.move(to: CGPoint(x: pt(15), y: y)); ruler.addLine(to: CGPoint(x: pt(115), y: y))
        for mm in 0...100 { let x = pt(15 + Double(mm)); ruler.move(to: CGPoint(x: x, y: y)); ruler.addLine(to: CGPoint(x: x, y: y - (mm % 10 == 0 ? pt(5) : mm % 5 == 0 ? pt(3) : pt(1.5)))) }
        ruler.lineWidth = 0.4; ruler.stroke()
        for cm in 0...10 { text("\(cm)", at: CGPoint(x: pt(14 + Double(cm * 10)), y: y + 2), size: 7) }
    }

    func drawGrid(_ page: BinderPage, pageNo: Int, cols: Range<Int>, rows: Range<Int>, scale: Double, sheet: Int, banner: String?,
                  owned: PocketStatusResolver) {
        let pt = PrintPlanner.mmToPt
        let m = planner.marginMM
        text("\(binder.name) · \(page.name) · sheet \(sheet)\(cols.count < page.columns || rows.count < page.rows ? " (part)" : "")",
             at: CGPoint(x: pt(m), y: pt(m) - 2), size: 8)
        if let banner {
            UIColor.black.setFill()
            UIRectFill(CGRect(x: pt(m), y: pt(m + 4), width: pt(planner.paper.sizeMM.w - 2 * m), height: pt(7)))
            let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.boldSystemFont(ofSize: 10), .foregroundColor: UIColor.white]
            (banner as NSString).draw(at: CGPoint(x: pt(m + 2), y: pt(m + 5)), withAttributes: attrs)
        }
        let w = PrintPlanner.cardW * scale, h = PrintPlanner.cardH * scale, g = planner.gapMM * scale
        let top = m + PrintPlanner.headerMM * (banner == nil ? 1 : 1.2)
        for (ri, r) in rows.enumerated() {
            for (ci, c) in cols.enumerated() {
                let idx = r * page.columns + c
                guard page.slots.indices.contains(idx) else { continue }
                let rect = CGRect(x: pt(m + Double(ci) * (w + g)), y: pt(top + Double(ri) * (h + g)), width: pt(w), height: pt(h))
                drawPocket(page.slots[idx], rect: rect, owned: owned)
            }
        }
    }

    func drawPocket(_ slot: PocketSlot, rect: CGRect, owned: PocketStatusResolver) {
        if cutGuides {
            let p = UIBezierPath(rect: rect); p.lineWidth = 0.3; p.setLineDash([2, 2], count: 2, phase: 0); UIColor.gray.setStroke(); p.stroke()
        }
        guard let ref = slot.ref, let catalog = app.catalog, let card = catalog.card(ref.cardID) else { return }
        let isOwned = owned.isOwned(ref)
        if selection == .missing && isOwned { return }
        if selection == .owned && !isOwned { return }
        let imgRect = rect.insetBy(dx: 2, dy: 2)
        if style != .textOnly && style != .checklist {
            if card.imageExact, let url = catalog.imageURL(card.imageID), let img = loadImage(url) {
                let ctx = UIGraphicsGetCurrentContext()
                ctx?.saveGState()
                let alpha: CGFloat = (style == .fadedMissing && !isOwned) ? 0.3 : 1
                (style == .grayscale ? grayscale(img) : img).draw(in: imgRect, blendMode: .normal, alpha: alpha)
                ctx?.restoreGState()
            } else {
                text("Image not available", at: CGPoint(x: imgRect.minX + 4, y: imgRect.midY - 20), size: 7, width: imgRect.width - 8)
            }
        }
        if labels || style == .textOnly || style == .checklist {
            let variant = ref.variantID.flatMap { v in catalog.variants(card: card.id).first { $0.variantID == v }?.name } ?? ""
            let setName = catalog.set(card.setID)?.englishName ?? ""
            let lines = [card.title, card.subtitle, "\(card.number ?? "") · \(setName) · \(card.language.short)", variant,
                         isOwned ? "✓ in collection" : "○ not in collection"].compactMap { $0 }.filter { !$0.isEmpty }
            let y = style == .textOnly || style == .checklist ? rect.minY + 6 : rect.maxY - CGFloat(lines.count) * 9 - 4
            if style != .textOnly && style != .checklist {
                UIColor.white.withAlphaComponent(0.85).setFill()
                UIRectFill(CGRect(x: rect.minX + 2, y: y - 2, width: rect.width - 4, height: rect.maxY - y))
            }
            for (i, l) in lines.enumerated() { text(l, at: CGPoint(x: rect.minX + 4, y: y + CGFloat(i) * 9), size: 7, bold: i == 0, width: rect.width - 8) }
        }
    }

    func loadImage(_ url: URL) -> UIImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
        return UIImage(cgImage: cg)
    }
    func grayscale(_ img: UIImage) -> UIImage {
        guard let ci = CIImage(image: img), let f = CIFilter(name: "CIPhotoEffectMono") else { return img }
        f.setValue(ci, forKey: kCIInputImageKey)
        guard let out = f.outputImage, let cg = CIContext().createCGImage(out, from: out.extent) else { return img }
        return UIImage(cgImage: cg)
    }
}
