import CoreML
import ImageIO
import XCTest
@testable import PocketArchive

/// The app's scanner with its real models, on upstream's example photos of binder pages (CC BY 4.0). mac-tests.sh builds
/// this for the Mac: the iOS simulator on an Intel Mac answers the matcher and the picker with nonsense, the same files
/// straight on that Mac are right. SCANNER_FILES names what pipeline/build_scanner.py wrote, SCANNER_EXPECTED what
/// expected.py did, SCANNER_EXAMPLES the photos. None of it is in the repo.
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

    /// Every line at once: a crash would take the ones still waiting with it.
    override class func setUp() { setvbuf(stdout, nil, _IOLBF, 0) }

    private let queue = DispatchQueue(label: "scan", qos: .userInitiated)
    /// On a queue of its own and with the memory given back after every step, as the app does it (`ScanWorker`).
    private func work<T>(_ body: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { c in queue.async { c.resume(with: Result { try autoreleasepool(invoking: body) }) } }
    }
    private func seconds(since start: Date) -> String { String(format: "%.2f", Date().timeIntervalSince(start)) }

    private func setting(_ name: String) throws -> URL {
        let v = try XCTUnwrap(ProcessInfo.processInfo.environment[name], "\(name) is not set")
        return URL(fileURLWithPath: v, isDirectory: true)
    }
    private static var kept: CardScanner?
    private func scanner() async throws -> CardScanner {
        if let s = Self.kept { return s }
        let folder = try setting("SCANNER_FILES"), start = Date()
        // As on the iPhone, on whatever chip suits each model; an Intel Mac only has its processor.
        let units: MLComputeUnits = ProcessInfo.processInfo.environment["SCANNER_UNITS"] == "cpu" ? .cpuOnly : .all
        let models = try await CoreMLScanModels(folder: folder, cache: FileManager.default.temporaryDirectory.appendingPathComponent("ScannerModels"), units: units)
        let s = CardScanner(index: try ScanIndex(folder: folder), models: models)
        print("SCANNER ready in \(String(format: "%.1f", Date().timeIntervalSince(start))) s")
        Self.kept = s
        return s
    }
    /// A photo the right way up, its long side at most `longSide`.
    private func picture(_ url: URL, longSide: Int) throws -> RGBImage {
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil), url.lastPathComponent)
        let how: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: longSide]
        let image = try XCTUnwrap(CGImageSourceCreateThumbnailAtIndex(source, 0, how as CFDictionary)), w = image.width, h = image.height
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let page = try XCTUnwrap(CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        page.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let from = try XCTUnwrap(page.data).assumingMemoryBound(to: UInt8.self)
        var pixels = [UInt8](repeating: 0, count: w * h * 3)
        withExtendedLifetime(page) { for i in 0..<w * h { for c in 0..<3 { pixels[i * 3 + c] = from[i * 4 + c] } } }
        return RGBImage(width: w, height: h, pixels: pixels)
    }
    private func pages() throws -> [(page: Page, photo: RGBImage)] {
        let folder = try setting("SCANNER_EXAMPLES")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }
        return try files.compactMap { f in
            let page = try JSONDecoder().decode(Page.self, from: Data(contentsOf: f))
            guard !page.known.isEmpty else { return nil }
            return (page, try picture(folder.appendingPathComponent(page.file), longSide: 3000))
        }
    }
    private func match(_ found: [CardReading], _ card: Page.Card, _ p: Page, _ photo: RGBImage) -> CardReading? {
        let kx = Double(photo.width) / Double(p.width), ky = Double(photo.height) / Double(p.height)
        let q = card.quad.map { ScanPoint(x: $0[0] * kx, y: $0[1] * ky) }
        return found.filter { ScanGeometry.overlap($0.quad, q) > 0.5 }.max { ScanGeometry.overlap($0.quad, q) < ScanGeometry.overlap($1.quad, q) }
    }

    /// Each model alone, on its way through Core ML and the app's code: the same answers as PyTorch's (expected.py),
    /// and how long that takes.
    func testEachModelAnswersAsPyTorchDoes() async throws {
        struct Answer: Decodable { let count: Int, every: Int, values: [Float] }
        let expected = try JSONDecoder().decode([String: Answer].self, from: Data(contentsOf: setting("SCANNER_EXPECTED").appendingPathComponent("answers.json")))
        let m = try await scanner().models
        func numbers(_ n: Int) -> [Float] { (0..<n).map { Float($0 % 251) / 250 } }
        let photo = RGBImage(width: 960, height: 1280, pixels: (0..<960 * 1280 * 3).map { UInt8($0 % 251) })
        let runs: [(name: String, run: () throws -> [Float])] = [
            ("detector", { try m.cells(photo) }),
            ("matcher", { try m.fingerprints(numbers(4 * 3 * 224 * 224)) }),
            ("picker", { try m.printFingerprint(numbers(3 * 448 * 320)) }),
            ("number-reader", { try m.characters(numbers(180 * 48 * 384)) }),
            ("finish", { try XCTUnwrap(m.finish(numbers(3 * 320 * 224))) }),
            ("language", { try m.languages(numbers(3 * 336 * 448)) }),
        ]
        for (name, run) in runs {
            let want = try XCTUnwrap(expected[name], name)
            for i in 1...2 {
                let start = Date(), out = try await work(run), took = seconds(since: start)
                XCTAssertEqual(out.count, want.count, name)
                XCTAssertTrue(out.allSatisfy(\.isFinite), name)
                let got = stride(from: 0, to: out.count, by: want.every).map { out[$0] }
                let agree = Self.alike(got, want.values)
                print("SCANNER_MODEL \(name) \(i): \(took) s, alike \(agree), says \(got.prefix(4)) for \(want.values.prefix(4))")
                XCTAssertGreaterThan(agree, 0.99, name)
            }
        }
        print("SCANNER_MOVED to the processor: \((m as? CoreMLScanModels)?.moved ?? [])")
    }
    /// How far two rows of numbers rise and fall together, 1 when they are the same.
    private static func alike(_ a: [Float], _ b: [Float]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 0 }
        let n = Double(a.count), ma = a.reduce(0.0) { $0 + Double($1) } / n, mb = b.reduce(0.0) { $0 + Double($1) } / n
        var ab = 0.0, aa = 0.0, bb = 0.0
        for (x, y) in zip(a, b) { let u = Double(x) - ma, v = Double(y) - mb; ab += u * v; aa += u * u; bb += v * v }
        return ab / max((aa * bb).squareRoot(), 1e-12)
    }

    /// Says what every reading came to, for the log.
    private final class Told: CardReader {
        let reader: ScannerReader
        init(_ r: ScannerReader) { reader = r }
        func places(in picture: RGBImage) throws -> [Quad] { try reader.places(in: picture) }
        func look(_ upright: [Quad], finishes: [Bool], in picture: RGBImage) throws -> [CardLook] { try reader.look(upright, finishes: finishes, in: picture) }
        func read(_ quad: Quad, in picture: RGBImage, beside: [String]) throws -> CardReading {
            let r = try reader.read(quad, in: picture, beside: beside)
            print("SCANNER_READ \(ScannerModelsTests.told(r))")
            return r
        }
    }
    private static func told(_ r: CardReading) -> String {
        "\(r.matches.prefix(2).map { "\($0.cardID) \(String(format: "%.3f", $0.similarity))" }) \(r.quality) settled=\(r.isSettled) number=\(r.numberAgrees) finish=\(r.finish?.scores.map { String(format: "%.2f", $0) } ?? [])"
    }

    /// As from the photo library: whole pages at once.
    func testPhotosOfPages() async throws {
        let reader = ScannerReader(try await scanner(), languages: ["en", "ja"])
        var right = 0, all = 0, wrong: [String] = []
        for (page, photo) in try pages() {
            let start = Date(), found = try await work { try reader.readAll(in: photo) }
            print("SCANNER \(page.file): \(found.count) cards in \(seconds(since: start)) s")
            for r in found { print("SCANNER_READ \(Self.told(r))") }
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
        let reader = Told(ScannerReader(try await scanner(), languages: ["en", "ja"]))
        for (page, photo) in try pages() where ["vintage-english-binder.jpg", "mixed-languages.jpg"].contains(page.file) {
            let tracker = ScanTracker()
            var finds: [ScanTracker.Find] = [], times: [Double] = []
            for i in 1...20 {   // eight are enough when all is well
                let start = Date()
                finds += try await work { try tracker.step(photo, with: reader) }
                times.append(Date().timeIntervalSince(start))
                print("SCANNER_FRAME \(page.file) \(i): \(seconds(since: start)) s, \(finds.count) taken")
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
