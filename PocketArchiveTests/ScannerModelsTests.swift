import XCTest
@testable import PocketArchive

/// The real models inside the app, on upstream's example photos of binder pages (CC BY 4.0). Runs only where SCANNER_FILES
/// names what pipeline/build_scanner.py wrote and SCANNER_EXAMPLES the photos: the CI job "scanner". Neither is in the repo.
final class ScannerModelsTests: XCTestCase {
    private struct Page: Decodable {
        struct Label: Decodable { let print: String }   // what the card really is, checked by eye by upstream
        struct Card: Decodable {
            let quad: [[Double]], label: Label
            var id: String { label.print }
        }
        let file: String, width: Int, height: Int, cards: [Card]
        /// The app looks for English and Japanese cards.
        var known: [Card] { cards.filter { $0.id.hasPrefix("english/") || $0.id.hasPrefix("japanese/") } }
    }

    private func setting(_ name: String) throws -> URL {
        guard let v = ProcessInfo.processInfo.environment[name], !v.isEmpty else { throw XCTSkip("\(name) is not set") }
        return URL(fileURLWithPath: v, isDirectory: true)
    }
    private func scanner() async throws -> CardScanner {
        let folder = try setting("SCANNER_FILES"), start = Date()
        let s = try await ScannerHolder.shared.scanner(in: folder, compiled: FileManager.default.temporaryDirectory.appendingPathComponent("ScannerModels"))
        print("SCANNER ready in \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
        return s
    }
    private func pages() throws -> [(page: Page, photo: RGBImage)] {
        let folder = try setting("SCANNER_EXAMPLES")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }
        return try files.compactMap { f in
            let page = try JSONDecoder().decode(Page.self, from: Data(contentsOf: f))
            guard !page.known.isEmpty else { return nil }
            let photo = try XCTUnwrap(UIImage(contentsOfFile: folder.appendingPathComponent(page.file).path))
            return (page, try XCTUnwrap(RGBImage(photo, longSide: 3000)))
        }
    }
    private func match(_ found: [CardReading], _ card: Page.Card, _ p: Page, _ photo: RGBImage) -> CardReading? {
        let kx = Double(photo.width) / Double(p.width), ky = Double(photo.height) / Double(p.height)
        let q = card.quad.map { ScanPoint(x: $0[0] * kx, y: $0[1] * ky) }
        return found.filter { ScanGeometry.overlap($0.quad, q) > 0.5 }.max { ScanGeometry.overlap($0.quad, q) < ScanGeometry.overlap($1.quad, q) }
    }

    /// As from the photo library: whole pages at once.
    func testPhotosOfPages() async throws {
        let reader = ScannerReader(try await scanner(), languages: ["en", "ja"])
        var right = 0, all = 0, wrong: [String] = []
        for (page, photo) in try pages() {
            let start = Date(), found = try reader.readAll(in: photo)
            print("SCANNER \(page.file): \(found.count) cards in \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
            for c in page.known {
                all += 1
                let r = match(found, c, page, photo)
                if r?.best?.cardID == c.id { right += 1 } else { wrong.append("\(page.file): \(c.id) read as \(r?.best?.cardID ?? "nothing")") }
            }
        }
        print("SCANNER_PHOTOS right=\(right) of \(all) \(wrong)")
        XCTAssertEqual(all, 48)
        XCTAssertEqual(wrong, [])
    }

    /// As from the camera: the same page frame after frame, two cards read in each.
    func testLivePages() async throws {
        let reader = ScannerReader(try await scanner(), languages: ["en", "ja"])
        for (page, photo) in try pages() where ["vintage-english-binder.jpg", "mixed-languages.jpg"].contains(page.file) {
            let tracker = ScanTracker()
            var finds: [ScanTracker.Find] = [], times: [Double] = []
            for _ in 0..<40 {
                let start = Date()
                finds += try tracker.step(photo, with: reader)
                times.append(Date().timeIntervalSince(start))
                if !tracker.places.isEmpty && tracker.places.allSatisfy({ if case .found = $0.state { true } else { false } }) { break }
            }
            times.sort()
            var wrong: [String] = []
            for c in page.known {
                let f = finds.filter { f in match([f.reading], c, page, photo) != nil }
                if f.count != 1 || f.first?.reading.best?.cardID != c.id { wrong.append("\(c.id) taken as \(f.map { $0.reading.best?.cardID ?? "?" })") }
            }
            let median = times[times.count / 2], last = times.last ?? 0
            print("SCANNER_LIVE \(page.file) frames=\(times.count) taken=\(finds.count) to_check=\(finds.filter(\.check).count) frame_s median=\(String(format: "%.2f", median)) max=\(String(format: "%.2f", last)) \(wrong)")
            XCTAssertEqual(wrong, [], page.file)
        }
    }
}
