import PDFKit
import XCTest
@testable import PocketArchive

/// The PDF itself, measured with a ruler: what is drawn on its pages has the size it has in the hand.
final class PrintPDFTests: XCTestCase {
    private var folder: URL!
    private let gap = 2.0, margin = 8.0

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("pdf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: folder) }

    private func job(_ planner: PrintPlanner, _ pages: [BinderPage]) -> PrintJob {
        var all: [SlotAddress: PrintJob.Insert] = [:]
        for (p, page) in pages.enumerated() { for s in page.slots.indices { all[SlotAddress(page: p, slot: s)] = .init(cardID: "c\(p)-\(s)", name: "Card \(p)-\(s)", place: "PAL · \(s)/193", isOwned: s % 2 == 0) } }
        return PrintJob(title: "Holos", pageNames: pages.map(\.name), inserts: all, planner: planner)
    }
    private func write(_ sheets: [PrintSheet], _ j: PrintJob) throws -> PDFDocument {
        let url = folder.appendingPathComponent("\(UUID().uuidString).pdf")
        try InsertPDF.write(sheets, j, to: url)
        return try XCTUnwrap(PDFDocument(url: url))
    }

    /// A page as it comes out of a printer that prints at 100 %, or a part of one, in millimetres from the paper's top left corner.
    private struct Print {
        let dots: Double     // to the millimetre
        let width: Int, height: Int, dark: [Bool]
        init(_ page: PDFPage, dots: Double = 10, only part: CGRect? = nil) throws {
            let pdf = try XCTUnwrap(page.pageRef), box = pdf.getBoxRect(.mediaBox), mm = 25.4 / 72, s = dots * mm
            let part = part ?? CGRect(x: 0, y: 0, width: box.width * mm, height: box.height * mm)
            let w = Int((part.width * dots).rounded()), h = Int((part.height * dots).rounded())
            let c = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
            c.scaleBy(x: s, y: s); c.translateBy(x: -box.minX - part.minX / mm, y: -box.minY - (box.height - part.maxY / mm)); c.drawPDFPage(pdf)
            let ink = try XCTUnwrap(c.data).bindMemory(to: UInt8.self, capacity: w * h)
            self.dots = dots; width = w; height = h; dark = (0..<(w * h)).map { ink[$0] < 140 }
        }
        /// From the first to the last dark dot along a line, in millimetres.
        func across(y: Double, from: Double = 0, to: Double? = nil) -> (from: Double, to: Double)? {
            let row = Int(y * dots) * width, a = Int(from * dots), b = min(width, to.map { Int($0 * dots) } ?? width)
            guard let first = (a..<b).first(where: { dark[row + $0] }), let last = (a..<b).last(where: { dark[row + $0] }) else { return nil }
            return (Double(first) / dots, Double(last + 1) / dots)
        }
        func down(x: Double, from: Double = 0, to: Double? = nil) -> (from: Double, to: Double)? {
            let column = Int(x * dots), a = Int(from * dots), b = min(height, to.map { Int($0 * dots) } ?? height)
            guard let first = (a..<b).first(where: { dark[$0 * width + column] }), let last = (a..<b).last(where: { dark[$0 * width + column] }) else { return nil }
            return (Double(first) / dots, Double(last + 1) / dots)
        }
    }
    /// The dashed line to cut along runs exactly at a card's edge. Close up, its strokes are the only long ones there are.
    private func assertCard(_ page: PDFPage, at r: CGRect, scale: Double = 1, _ name: String) throws {
        let around = r.insetBy(dx: -1, dy: -1), p = try Print(page, dots: 40, only: around)
        var columns = Array(repeating: 0, count: p.width), rows = Array(repeating: 0, count: p.height)
        for y in 0..<p.height { for x in 0..<p.width where p.dark[y * p.width + x] { columns[x] += 1; rows[y] += 1 } }
        func edges(_ n: [Int], along: Int, from: Double) throws -> (from: Double, to: Double) {
            let long = n.indices.filter { n[$0] * 4 > along }   // dashes cover half of it
            return (Double(try XCTUnwrap(long.first, name)) / p.dots + from, Double(try XCTUnwrap(long.last, name) + 1) / p.dots + from)
        }
        let x = try edges(columns, along: p.height, from: around.minX), y = try edges(rows, along: p.width, from: around.minY)
        XCTAssertEqual(x.from, r.minX, accuracy: 0.12, name); XCTAssertEqual(x.to, r.maxX, accuracy: 0.12, name)
        XCTAssertEqual(y.from, r.minY, accuracy: 0.12, name); XCTAssertEqual(y.to, r.maxY, accuracy: 0.12, name)
        let pen = 0.3 * 25.4 / 72   // half of the line lies outside on either side
        XCTAssertEqual(x.to - x.from - pen, 63 * scale, accuracy: 0.1, "63 mm wide: \(name)"); XCTAssertEqual(y.to - y.from - pen, 88 * scale, accuracy: 0.1, "88 mm high: \(name)")
    }
    /// How many pictures a page of the file holds.
    private func pictures(_ page: PDFPage) throws -> Int {
        let sheet = try XCTUnwrap(page.pageRef?.dictionary); var has: CGPDFDictionaryRef?, objects: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(sheet, "Resources", &has), let has, CGPDFDictionaryGetDictionary(has, "XObject", &objects), let objects else { return 0 }
        return CGPDFDictionaryGetCount(objects)
    }

    func testCardsOnPaperAreAsLargeAsCards() throws {
        for paper in Paper.allCases {
            let planner = PrintPlanner(paper: paper, gapMM: gap, marginMM: margin), pages = [BinderPage(name: "Page 1", columns: 3, rows: 3), BinderPage(name: "Page 2", columns: 2, rows: 2)]
            let sheets = planner.sheets(pages, chosen: [0, 1], choice: .split) { _ in true }, pdf = try write(sheets, job(planner, pages))
            XCTAssertEqual(pdf.pageCount, sheets.count, paper.title)
            for s in sheets {
                let page = try XCTUnwrap(pdf.page(at: s.id - 1)), box = page.bounds(for: .mediaBox), size = PrintJob.points(s.size)
                XCTAssertEqual(box.width, size.width, accuracy: 0.05, paper.title); XCTAssertEqual(box.height, size.height, accuracy: 0.05, paper.title); XCTAssertEqual(s.scale, 1)
                for cell in [s.cells.first, s.cells.last].compactMap({ $0 }) { try assertCard(page, at: planner.rect(cell, on: s), "\(paper.title), sheet \(s.id), pocket \(cell.address.slot)") }
            }
        }
    }

    /// A page of sixteen doesn't fit on A4: whole cards on more sheets or on larger paper, or smaller only where it says so.
    func testAPageThatDoesNotFitIsNeverShrunkQuietly() throws {
        let planner = PrintPlanner(paper: .a4, gapMM: gap, marginMM: margin), pages = [BinderPage(name: "Wall", columns: 4, rows: 4)]
        for choice in OversizeChoice.allCases {
            let sheets = planner.sheets(pages, chosen: [0], choice: choice) { _ in true }, pdf = try write(sheets, job(planner, pages))
            XCTAssertEqual(sheets.flatMap(\.cells).count, 16)
            for s in sheets {
                let page = try XCTUnwrap(pdf.page(at: s.id - 1)), says = (page.string ?? "").contains("NOT ACTUAL SIZE")
                XCTAssertEqual(says, s.scale < 1, "\(choice): \(page.string ?? "")"); XCTAssertEqual(s.scale < 1, choice == .scaledOverview)
                let cell = try XCTUnwrap(s.cells.last)
                try assertCard(page, at: planner.rect(cell, on: s), scale: s.scale, "\(choice), sheet \(s.id)")
            }
            XCTAssertEqual(sheets.first?.paper, choice == .largerPaper ? .tabloid : .a4)
        }
    }

    /// What is said before anything is printed: a part of a binder page without cards on it isn't a sheet.
    func testOnlySheetsWithCardsAreCounted() throws {
        let planner = PrintPlanner(paper: .letter, gapMM: gap, marginMM: margin)
        func split(_ cards: Int...) throws -> PrintSetup.Way {   // how many pockets of each page of sixteen have a card, from the first one on
            let pages = cards.indices.map { BinderPage(name: "Page \($0 + 1)", columns: 4, rows: 4) }
            var j = job(planner, pages); j.inserts = j.inserts.filter { $0.key.slot < cards[$0.key.page] }
            let s = PrintSetup(layout: BinderLayout(pages: pages), chosen: Array(cards.indices), planner: planner, job: j, selection: .all, choice: .split, packed: false, calibration: false)
            let way = try XCTUnwrap(s.trouble?.ways.first { $0.id == "split" })
            XCTAssertEqual(Int(way.title.prefix { $0.isNumber }), s.sheets.count, "\(cards): \(way.title)")
            return way
        }
        XCTAssertEqual(try split(7).title, "1 sheet is enough"); XCTAssertTrue(try split(7).detail.contains("Empty parts"))
        XCTAssertEqual(try split(16).title, "2 sheets"); XCTAssertFalse(try split(16).detail.contains("Empty parts"))
        XCTAssertEqual(try split(16, 7).title, "3 sheets"); XCTAssertTrue(try split(16, 7).detail.contains("Empty parts"))
    }

    /// The first sheet shows whether the printer keeps to the size: a square of 50 mm, a ruler of 100 mm and the outline of a card.
    func testTheCalibrationSheetMeasuresWhatItSays() throws {
        for paper in Paper.allCases {
            let planner = PrintPlanner(paper: paper, gapMM: gap, marginMM: margin), pages = [BinderPage(name: "Page 1", columns: 3, rows: 3)]
            let sheets = planner.sheets(pages, chosen: [0], choice: .split, calibration: true) { _ in true }
            XCTAssertTrue(sheets[0].isCalibration)
            let p = try Print(try XCTUnwrap(try write([sheets[0]], job(planner, pages)).page(at: 0)))
            let side = try XCTUnwrap(p.across(y: 50, to: 70)), height = try XCTUnwrap(p.down(x: 25, from: 35, to: 95)), ruler = try XCTUnwrap(p.across(y: 106))
            let pen = 0.5 * 25.4 / 72   // the lines have a width of their own
            XCTAssertEqual(side.to - side.from - pen, 50, accuracy: 0.15, paper.title); XCTAssertEqual(height.to - height.from - pen, 50, accuracy: 0.15, paper.title)
            XCTAssertEqual(ruler.to - ruler.from - pen, 100, accuracy: 0.15, paper.title)
            XCTAssertEqual(side.from, 15, accuracy: 0.15); XCTAssertEqual(ruler.from, 15, accuracy: 0.15)
        }
    }

    /// Name, set code and number of every card can be read on a sheet, and there is no picture on it.
    func testASheetHoldsWordsAndNoPictures() throws {
        let square = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { c in UIColor.red.setFill(); c.fill(CGRect(x: 0, y: 0, width: 8, height: 8)) }
        let drawn = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 200, height: 200)).pdfData { c in c.beginPage(); square.draw(in: CGRect(x: 20, y: 20, width: 90, height: 90)) }
        XCTAssertGreaterThan(try pictures(XCTUnwrap(PDFDocument(data: drawn)?.page(at: 0))), 0, "a picture would be noticed")

        let planner = PrintPlanner(paper: .letter, gapMM: gap, marginMM: margin), pages = [BinderPage(name: "Holos", columns: 3, rows: 3)]
        for style in PrintStyle.allCases {
            for packed in [false, true] where style == .inserts || !packed {
                var j = job(planner, pages); j.style = style; j.packed = packed
                let sheets = style == .checklist ? planner.checklist(pages, chosen: [0]) { _ in true } : planner.sheets(pages, chosen: [0], choice: .split, packed: packed) { _ in true }
                let pdf = try write(sheets, j), sides = try (0..<sheets.count).map { try XCTUnwrap(pdf.page(at: $0)) }, text = sides.compactMap(\.string).joined()
                for s in 0..<9 { XCTAssertTrue(text.contains("Card 0-\(s)"), "\(style.title): pocket \(s)"); XCTAssertTrue(text.contains("PAL · \(s)/193"), "\(style.title): pocket \(s)") }
                XCTAssertTrue(text.contains("Holos"), style.title); XCTAssertEqual(text.contains("pocket 9"), packed)
                for p in sides { XCTAssertEqual(try pictures(p), 0, style.title) }
            }
        }
    }

    /// What is printed of a card comes from the catalog: its names, its set's code or name, its number, and nothing else.
    func testAnInsertSaysNameSetAndNumber() throws {
        let store = try CatalogStore(root: XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite")).deletingLastPathComponent())
        var page = BinderPage(name: "Page 1", columns: 2, rows: 1)
        page.slots[0].ref = PocketRef(kind: .printing, cardID: "english/base-set/4"); page.slots[1].ref = PocketRef(kind: .printing, cardID: "japanese/expansion-pack-base-set/no-001")
        let all = PrintJob.inserts(BinderLayout(pages: [page]), chosen: [0], catalog: store, status: PocketStatusResolver())
        XCTAssertEqual(all[SlotAddress(page: 0, slot: 0)], .init(cardID: "english/base-set/4", name: "Charizard", place: "BS · 4/102", isOwned: false))
        XCTAssertEqual(all[SlotAddress(page: 0, slot: 1)], .init(cardID: "japanese/expansion-pack-base-set/no-001", name: "Bulbasaur", native: "フシギダネ", place: "Expansion Pack (Base Set) · No. 001", isOwned: false))
    }
}
