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

    /// A card that is black all over, so that its edges can be found.
    private func blackCard() throws -> URL {
        let url = folder.appendingPathComponent("black.png"), f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        let png = UIGraphicsImageRenderer(size: CGSize(width: 630, height: 880), format: f).pngData { c in UIColor.black.setFill(); c.fill(CGRect(x: 0, y: 0, width: 630, height: 880)) }
        try png.write(to: url); return url
    }
    private func job(_ planner: PrintPlanner, _ pages: [BinderPage], picture: URL?) -> PrintJob {
        var all: [SlotAddress: PrintJob.Insert] = [:]
        for (p, page) in pages.enumerated() { for s in page.slots.indices { all[SlotAddress(page: p, slot: s)] = .init(cardID: "c\(p)-\(s)", picture: picture, lines: ["Card \(p)-\(s)"], isOwned: s % 2 == 0) } }
        var j = PrintJob(title: "Holos", pageNames: pages.map(\.name), inserts: all, planner: planner); j.labels = false; j.cutGuides = false
        return j
    }
    private func write(_ sheets: [PrintSheet], _ j: PrintJob) throws -> PDFDocument {
        let url = folder.appendingPathComponent("\(UUID().uuidString).pdf")
        try InsertPDF.write(sheets, j, to: url)
        return try XCTUnwrap(PDFDocument(url: url))
    }

    /// A page as it comes out of a printer that prints at 100 %, ten dots to the millimetre.
    private struct Print {
        static let dots = 10.0
        let width: Int, height: Int, dark: [Bool]
        init(_ page: PDFPage) throws {
            let pdf = try XCTUnwrap(page.pageRef), box = pdf.getBoxRect(.mediaBox), s = Self.dots * 25.4 / 72
            let w = Int((box.width * s).rounded()), h = Int((box.height * s).rounded())
            let c = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
            c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
            c.scaleBy(x: s, y: s); c.translateBy(x: -box.minX, y: -box.minY); c.drawPDFPage(pdf)
            let dots = try XCTUnwrap(c.data).bindMemory(to: UInt8.self, capacity: w * h)
            width = w; height = h; dark = (0..<(w * h)).map { dots[$0] < 140 }
        }
        /// From the first to the last dark dot along a line, in millimetres.
        func across(y: Double, from: Double = 0, to: Double? = nil) -> (from: Double, to: Double)? {
            let row = Int(y * Self.dots) * width, a = Int(from * Self.dots), b = min(width, to.map { Int($0 * Self.dots) } ?? width)
            guard let first = (a..<b).first(where: { dark[row + $0] }), let last = (a..<b).last(where: { dark[row + $0] }) else { return nil }
            return (Double(first) / Self.dots, Double(last + 1) / Self.dots)
        }
        func down(x: Double, from: Double = 0, to: Double? = nil) -> (from: Double, to: Double)? {
            let column = Int(x * Self.dots), a = Int(from * Self.dots), b = min(height, to.map { Int($0 * Self.dots) } ?? height)
            guard let first = (a..<b).first(where: { dark[$0 * width + column] }), let last = (a..<b).last(where: { dark[$0 * width + column] }) else { return nil }
            return (Double(first) / Self.dots, Double(last + 1) / Self.dots)
        }
    }
    /// The picture keeps 2 points clear of the cut line on every side.
    private let clear = 2 * 25.4 / 72

    private func assertCard(_ p: Print, at r: CGRect, scale: Double = 1, _ name: String) throws {
        let c = clear * scale
        let x = try XCTUnwrap(p.across(y: r.midY, from: r.minX - 0.5, to: r.maxX + 0.5), name), y = try XCTUnwrap(p.down(x: r.midX, from: r.minY - 0.5, to: r.maxY + 0.5), name)
        XCTAssertEqual(x.from, r.minX + c, accuracy: 0.15, name); XCTAssertEqual(x.to, r.maxX - c, accuracy: 0.15, name)
        XCTAssertEqual(y.from, r.minY + c, accuracy: 0.15, name); XCTAssertEqual(y.to, r.maxY - c, accuracy: 0.15, name)
        XCTAssertEqual(x.to - x.from + 2 * c, 63 * scale, accuracy: 0.2, "63 mm wide: \(name)"); XCTAssertEqual(y.to - y.from + 2 * c, 88 * scale, accuracy: 0.2, "88 mm high: \(name)")
    }

    func testCardsOnPaperAreAsLargeAsCards() throws {
        let picture = try blackCard()
        for paper in Paper.allCases {
            let planner = PrintPlanner(paper: paper, gapMM: gap, marginMM: margin), pages = [BinderPage(name: "Page 1", columns: 3, rows: 3), BinderPage(name: "Page 2", columns: 2, rows: 2)]
            let sheets = planner.sheets(pages, chosen: [0, 1], choice: .split) { _ in true }, pdf = try write(sheets, job(planner, pages, picture: picture))
            XCTAssertEqual(pdf.pageCount, sheets.count, paper.title)
            for s in sheets {
                let page = try XCTUnwrap(pdf.page(at: s.id - 1)), box = page.bounds(for: .mediaBox), size = PrintJob.points(s.size)
                XCTAssertEqual(box.width, size.width, accuracy: 0.05, paper.title); XCTAssertEqual(box.height, size.height, accuracy: 0.05, paper.title); XCTAssertEqual(s.scale, 1)
                let print = try Print(page)
                for cell in [s.cells.first, s.cells.last].compactMap({ $0 }) { try assertCard(print, at: planner.rect(cell, on: s), "\(paper.title), sheet \(s.id), pocket \(cell.address.slot)") }
            }
        }
    }

    /// A page of sixteen doesn't fit on A4: whole cards on more sheets or on larger paper, or smaller only where it says so.
    func testAPageThatDoesNotFitIsNeverShrunkQuietly() throws {
        let picture = try blackCard(), planner = PrintPlanner(paper: .a4, gapMM: gap, marginMM: margin), pages = [BinderPage(name: "Wall", columns: 4, rows: 4)]
        for choice in OversizeChoice.allCases {
            let sheets = planner.sheets(pages, chosen: [0], choice: choice) { _ in true }, pdf = try write(sheets, job(planner, pages, picture: picture))
            XCTAssertEqual(sheets.flatMap(\.cells).count, 16)
            for s in sheets {
                let page = try XCTUnwrap(pdf.page(at: s.id - 1)), says = (page.string ?? "").contains("NOT ACTUAL SIZE")
                XCTAssertEqual(says, s.scale < 1, "\(choice): \(page.string ?? "")"); XCTAssertEqual(s.scale < 1, choice == .scaledOverview)
                let cell = try XCTUnwrap(s.cells.last)
                try assertCard(Print(page), at: planner.rect(cell, on: s), scale: s.scale, "\(choice), sheet \(s.id)")
            }
            XCTAssertEqual(sheets.first?.paper, choice == .largerPaper ? .tabloid : .a4)
        }
    }

    /// What is said before anything is printed: a part of a binder page without cards on it isn't a sheet.
    func testOnlySheetsWithCardsAreCounted() throws {
        let planner = PrintPlanner(paper: .letter, gapMM: gap, marginMM: margin)
        func split(_ cards: Int...) throws -> PrintSetup.Way {   // how many pockets of each page of sixteen have a card, from the first one on
            let pages = cards.indices.map { BinderPage(name: "Page \($0 + 1)", columns: 4, rows: 4) }
            var j = job(planner, pages, picture: nil); j.inserts = j.inserts.filter { $0.key.slot < cards[$0.key.page] }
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
            let p = try Print(try XCTUnwrap(try write([sheets[0]], job(planner, pages, picture: nil)).page(at: 0)))
            let side = try XCTUnwrap(p.across(y: 50, to: 70)), height = try XCTUnwrap(p.down(x: 25, from: 35, to: 95)), ruler = try XCTUnwrap(p.across(y: 106))
            let pen = 0.5 * 25.4 / 72   // the lines have a width of their own
            XCTAssertEqual(side.to - side.from - pen, 50, accuracy: 0.15, paper.title); XCTAssertEqual(height.to - height.from - pen, 50, accuracy: 0.15, paper.title)
            XCTAssertEqual(ruler.to - ruler.from - pen, 100, accuracy: 0.15, paper.title)
            XCTAssertEqual(side.from, 15, accuracy: 0.15); XCTAssertEqual(ruler.from, 15, accuracy: 0.15)
        }
    }

    /// Everything a sheet says can be read on it, whatever it shows of the cards.
    func testLabelsAndPocketsAreOnTheSheet() throws {
        let planner = PrintPlanner(paper: .letter, gapMM: gap, marginMM: margin), pages = [BinderPage(name: "Holos", columns: 3, rows: 3)]
        for style in PrintStyle.allCases {
            var j = job(planner, pages, picture: nil); j.style = style; j.labels = true
            let sheets = style == .checklist ? planner.checklist(pages, chosen: [0]) { _ in true } : planner.sheets(pages, chosen: [0], choice: .split) { _ in true }
            let text = try (0..<sheets.count).map { try XCTUnwrap(try write(sheets, j).page(at: $0)?.string) }.joined()
            for s in 0..<9 { XCTAssertTrue(text.contains("Card 0-\(s)"), "\(style.title): pocket \(s)") }
            XCTAssertTrue(text.contains("Holos"), style.title)
        }
    }
}
