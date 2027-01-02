#if DEBUG
import Observation
import SwiftUI

/// Stands in for the camera and the models where there are none (`-demoScan`, debug builds only): drawn cards on a desk,
/// none at first, one after the other, then a page of nine. Everything after the reading is the real thing.
@Observable @MainActor
final class DemoScanFeed {
    /// A basket as it is after a change of the pack: the catalog no longer has the card of the scan in it.
    @MainActor static func basketWithALostScan() -> ScanBasket {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lost-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode([ScanItem(cardID: "english/a-set-that-is-gone/1", variantID: nil, alternatives: ["english/base-set/4"])]).write(to: folder.appendingPathComponent("items.json"))
        return ScanBasket(folder: folder)
    }

    private(set) var picture: UIImage?
    @ObservationIgnored let reader = DemoReader()
    @ObservationIgnored private let catalog: CatalogStore
    @ObservationIgnored private var running: Task<Void, Never>?
    static let size = CGSize(width: 720, height: 1560)

    init(catalog: CatalogStore) { self.catalog = catalog }

    func start(_ worker: ScanWorker) {
        guard running == nil else { return }
        let scenes = self.scenes()
        running = Task { [weak self, reader] in
            for (n, cards) in scenes.enumerated() {
                guard let self else { return }
                let image = self.draw(cards)
                self.picture = image
                guard let frame = RGBImage(image, longSide: 2000) else { return }
                let seconds = n == scenes.count - 1 ? 600.0 : 3
                for _ in 0..<Int(seconds * 5) {
                    if Task.isCancelled { return }
                    await Task.detached { worker.handle { reader.lying = cards; return frame } }.value
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
        }
    }
    func stop() { running?.cancel(); running = nil }

    /// A card, a doubtful one in its place, and a page holding both of them again.
    private func scenes() -> [[DemoReader.Lying]] {
        var pool: [Card] = []
        for s in ["english/base-set", "english/scarlet-violet-151", "japanese/pokemon-card-151"] { pool += catalog.cards(inSet: s).filter { !catalog.variants(card: $0.id).isEmpty }.prefix(9) }
        if pool.count < 3 { pool = catalog.sets(language: .en).flatMap { catalog.cards(inSet: $0.id) } }
        guard pool.count >= 3 else { return [] }
        // The first one is a reverse holo, if any card here comes as one.
        let reverse = catalog.sets(language: .en).lazy.flatMap { self.catalog.cards(inSet: $0.id) }.first { c in
            let kinds = self.catalog.variants(card: c.id).map { CardFinish.Kind(finish: $0.finish) }
            return kinds.contains(.plain) && kinds.contains(.reverse)
        }
        if let reverse { pool.removeAll { $0.id == reverse.id }; pool.insert(reverse, at: 0) }
        let shine = reverse == nil ? nil : CardFinish(logits: [0, 0, 6, 0, 0, 0])
        func one(_ i: Int, sure: Bool) -> DemoReader.Lying {
            let w = 400.0, h = w * 88 / 63, x = (Self.size.width - w) / 2, y = 330.0
            let others: [String] = pool[(i + 1)...].prefix(4).map(\.id)
            return .init(card: pool[i], others: others, index: i, sure: sure, rect: CGRect(x: x, y: y, width: w, height: h), finish: i == 0 ? shine : nil)
        }
        let w = 196.0, h = w * 88 / 63
        func onPage(_ i: Int) -> DemoReader.Lying {
            let x = 48 + Double(i % 3) * (w + 18), y = 210 + Double(i / 3) * (h + 18)
            return .init(card: pool[i], others: [], index: i, sure: true, rect: CGRect(x: x, y: y, width: w, height: h), finish: i == 0 ? shine : nil)
        }
        let page: [DemoReader.Lying] = (0..<min(9, pool.count)).map(onPage)
        return [[], [one(0, sure: true)], [one(1, sure: false)], page]
    }

    private func draw(_ cards: [DemoReader.Lying]) -> UIImage {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        return UIGraphicsImageRenderer(size: Self.size, format: format).image { ctx in
            let space = CGColorSpaceCreateDeviceRGB(), all = CGRect(origin: .zero, size: Self.size)
            let desk = CGGradient(colorsSpace: space, colors: [UIColor(red: 0.45, green: 0.36, blue: 0.30, alpha: 1).cgColor, UIColor(red: 0.24, green: 0.19, blue: 0.17, alpha: 1).cgColor] as CFArray, locations: nil)!
            ctx.cgContext.drawLinearGradient(desk, start: .zero, end: CGPoint(x: all.maxX, y: all.maxY), options: [])
            for c in cards {
                let path = UIBezierPath(roundedRect: c.rect, cornerRadius: c.rect.width * 0.045)
                ctx.cgContext.saveGState()
                ctx.cgContext.setShadow(offset: CGSize(width: 0, height: 8), blur: 18, color: UIColor.black.withAlphaComponent(0.5).cgColor)
                UIColor(catalog.energy(of: c.card).base).setFill(); path.fill()
                ctx.cgContext.restoreGState()
                ctx.cgContext.saveGState(); path.addClip()
                if let u = catalog.imageURL(c.card.imageID), let i = UIImage(contentsOfFile: u.path) { i.draw(in: c.rect) }
                else {
                    (c.card.number ?? "").draw(at: CGPoint(x: c.rect.minX + c.rect.width * 0.1, y: c.rect.minY + c.rect.width * 0.08),
                                               withAttributes: [.font: UIFont.systemFont(ofSize: c.rect.width * 0.16, weight: .heavy), .foregroundColor: UIColor.white])
                }
                ctx.cgContext.restoreGState()
            }
        }
    }
}

final class DemoReader: CardReader {
    struct Lying: Sendable { let card: Card; let others: [String]; let index: Int; let sure: Bool; let rect: CGRect; var finish: CardFinish? }
    var lying: [Lying] = []

    private static func quad(_ r: CGRect) -> Quad { [ScanPoint(x: r.minX, y: r.minY), ScanPoint(x: r.maxX, y: r.minY), ScanPoint(x: r.maxX, y: r.maxY), ScanPoint(x: r.minX, y: r.maxY)] }
    private static func look(_ i: Int) -> [Float] { (0..<32).map { $0 == i ? 1 : 0 } }
    private func at(_ q: Quad) -> Lying { lying.max { ScanGeometry.overlap(Self.quad($0.rect), q) < ScanGeometry.overlap(Self.quad($1.rect), q) }! }

    func places(in picture: RGBImage) -> [Quad] { lying.map { Self.quad($0.rect) } }
    func look(_ upright: [Quad], finishes: [Bool], in picture: RGBImage) -> [CardLook] { upright.map { CardLook(fingerprint: Self.look(at($0).index), finish: nil) } }
    func read(_ quad: Quad, in picture: RGBImage, beside: [String]) -> CardReading {
        let c = at(quad), others = c.others.enumerated().map { CardReading.Match(cardID: $0.element, similarity: 0.9 - Double($0.offset) * 0.02) }
        return CardReading(quad: quad, matches: [.init(cardID: c.card.id, similarity: 0.95)] + others, quality: c.sure ? .sure : .printingUnclear, isSettled: c.sure, numberAgrees: c.sure,
                           otherLanguage: nil, isFirstEdition: false, finish: c.finish, picture: ScanGeometry.straighten(picture, quad, width: 400, height: 558), fingerprint: Self.look(c.index))
    }
}

struct DemoScanView: View {
    let feed: DemoScanFeed
    var body: some View {
        GeometryReader { g in
            if let p = feed.picture { Image(uiImage: p).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).clipped() }
        }
    }
}
#endif
