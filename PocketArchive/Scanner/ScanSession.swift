import Foundation
import Observation
import UIKit

/// The scanner, ready to use: loaded once, and let go of when memory runs short.
actor ScannerHolder {
    static let shared = ScannerHolder()
    private var kept: (key: String, scanner: CardScanner)?

    static func folder(_ catalog: CatalogStore) -> URL { catalog.rootURL.appendingPathComponent("scanner", isDirectory: true) }
    /// The models as compiled for this phone; rebuilt when missing.
    static var compiled: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("ScannerModels", isDirectory: true) }

    func scanner(in folder: URL, compiled: URL = ScannerHolder.compiled) async throws -> CardScanner {
        let key = folder.path + "\((try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent("config.json").path))?[.modificationDate] as? Date ?? .distantPast)"
        if let kept, kept.key == key { return kept.scanner }
        let index = try ScanIndex(folder: folder)
        let s = CardScanner(index: index, models: try await CoreMLScanModels(folder: folder, cache: compiled))
        kept = (key, s)
        return s
    }
    func drop() { kept = nil }

    /// Whether this phone still has to compile the models, which takes much longer than loading them.
    nonisolated static func isFirstTime(_ folder: URL) -> Bool {
        ((try? CoreMLScanModels.needed(in: folder)) ?? []).contains { !FileManager.default.fileExists(atPath: compiled.appendingPathComponent($0.copy).path) }
    }
}

/// Reads frames, one at a time, away from the main thread.
final class ScanWorker: @unchecked Sendable {
    struct Seen: Sendable {
        let place: Int; let reading: CardReading; let check: Bool; let another: Bool; let photo: UIImage?
        var cell: PageGrid.Cell?          // its pocket, on a photo of a binder page
    }
    private let queue = DispatchQueue(label: "scan", qos: .userInitiated)
    private let tracker = ScanTracker()
    private var reader: CardReader?
    private var errors = 0
    /// The part of the frame that is on the screen and not under the controls, 0...1 both ways. Set from the main thread.
    private var window = CGRect(x: 0, y: 0, width: 1, height: 1)
    private var paused = false
    private var last = Date.distantPast
    /// No more frames than this a second: enough to follow a hand, and the phone stays cool.
    static let pace = 8.0
    var onPlaces: (([ScanTracker.Place], CGSize) -> Void)?
    var onSeen: (([Seen]) -> Void)?
    /// Later looks at the foil of cards already taken, by place.
    var onLook: (([(place: Int, finish: CardFinish)]) -> Void)?
    var onTrouble: ((Error) -> Void)?

    func use(_ r: CardReader?) { queue.async { self.reader = r; self.tracker.reset() } }
    /// Changes the reader's settings between two frames.
    func change(_ c: @escaping () -> Void) { queue.async(execute: c) }
    func show(_ w: CGRect) { queue.async { self.window = w } }
    func pause(_ p: Bool) { queue.async { self.paused = p; if p { self.tracker.reset() } } }

    /// Blocks until the frame is done, so the camera drops what it can't keep up with.
    func handle(_ frame: () -> RGBImage?) { queue.sync { autoreleasepool { step(frame) } } }

    private func step(_ frame: () -> RGBImage?) {
        guard let reader, !paused, Date().timeIntervalSince(last) >= 1 / Self.pace else { return }
        last = Date()
        guard let picture = frame() else { return }
        let size = CGSize(width: picture.width, height: picture.height), w = window
        do {
            let finds = try tracker.step(picture, with: reader, isVisible: { w.contains(CGPoint(x: $0.x / size.width, y: $0.y / size.height)) },
                                         onPlaces: { self.onPlaces?($0, size) })
            errors = 0
            onPlaces?(tracker.places, size)
            if !tracker.seen.isEmpty { onLook?(tracker.seen) }
            if !finds.isEmpty { onSeen?(finds.map { Seen(place: $0.place, reading: $0.reading, check: $0.check, another: $0.isSecondCopy, photo: Self.photo($0.reading)) }) }
        } catch {
            errors += 1
            if errors == 3 { onTrouble?(error) }
        }
    }

    /// Every card in a photo from the library.
    func read(photo: RGBImage) throws -> (seen: [Seen], missed: Int) {
        try queue.sync {
            try autoreleasepool {
                guard let reader = reader as? PhotoReader else { return ([], 0) }
                let all = try reader.readAll(in: photo)
                let known = all.filter(\.isKnown), upright = known.map(\.quad)
                let grid = known.isEmpty ? nil : PageGrid.cells(upright + all.filter { !$0.isKnown }.map { PageGrid.turned($0.quad, like: upright) })
                return (known.enumerated().map { i, r in Seen(place: -1, reading: r, check: !r.isSettled, another: true, photo: Self.photo(r), cell: grid?[i]) }, all.count - known.count)
            }
        }
    }

    private static func photo(_ r: CardReading) -> UIImage? {
        guard r.picture.width > 400 else { return r.picture.uiImage }
        return ScanGeometry.resize(r.picture, to: 400, 558, .bilinear).uiImage
    }
}

/// A reader that can also take a still photo whole, with the closer look that allows.
protocol PhotoReader: CardReader { func readAll(in photo: RGBImage) throws -> [CardReading] }
extension ScannerReader: PhotoReader {}

/// What the scan screen shows.
@Observable @MainActor
final class ScanSession {
    enum Phase: Equatable { case loading, running, notAllowed, noCamera, failed(String) }
    struct Mark: Identifiable, Equatable {
        let id: Int
        let corners: [CGPoint]          // 0...1 of the frame
        let state: ScanTracker.State
    }
    /// What just happened, for the tray, the sound of it and VoiceOver.
    struct News: Equatable { let item: UUID; let isAgain: Bool; let number: Int }

    let basket: ScanBasket
    private(set) var phase = Phase.loading
    private(set) var isFirstTime = false
    private(set) var marks: [Mark] = []
    private(set) var frameSize = CGSize(width: 9, height: 16)
    private(set) var news: News?
    private(set) var readingPhotos = false
    private(set) var photoNote: String?
    var languages: LanguageScope { didSet { if languages != oldValue, let reader { let l = Self.codes(languages); worker.change { reader.languages = l } } } }
    var torch = false { didSet { camera.setTorch(torch) } }
    var page = false { didSet { camera.setPage(page); if !page { watch.turn() } } }

    @ObservationIgnored let camera = CameraFeed()
    @ObservationIgnored let worker = ScanWorker()
    @ObservationIgnored private var reader: ScannerReader?
    @ObservationIgnored private let catalog: CatalogStore
    @ObservationIgnored private var takes = 0
    @ObservationIgnored private var placed: [Int: ScanPlan.Copy] = [:]   // the scans of the cards in view
    @ObservationIgnored private var seenAgain: (item: UUID, seen: ScanWorker.Seen)?   // the last card that was here already
    @ObservationIgnored private var watch: PageWatch            // which binder page is in view, and each card's pocket on it
    #if DEBUG
    let demo: DemoScanFeed?
    #endif

    init(catalog: CatalogStore, basket: ScanBasket, languages: LanguageScope, demo: Bool = false) {
        self.catalog = catalog; self.basket = basket; self.languages = languages
        watch = PageWatch(from: basket.nextShot)
        #if DEBUG
        self.demo = demo ? DemoScanFeed(catalog: catalog) : nil
        #endif
        worker.onPlaces = { [weak self] places, size in
            let marks = places.filter { $0.missed == 0 }.map { p in Mark(id: p.id, corners: p.quad.map { CGPoint(x: $0.x / size.width, y: $0.y / size.height) }, state: p.state) }
            let upright = Self.upright(places)
            DispatchQueue.main.async { self?.show(marks, size, upright) }
        }
        worker.onSeen = { [weak self] seen in DispatchQueue.main.async { self?.take(seen) } }
        worker.onLook = { [weak self] looks in DispatchQueue.main.async { self?.look(looks) } }
        worker.onTrouble = { [weak self] e in DispatchQueue.main.async { self?.phase = .failed(e.localizedDescription) } }
        camera.onFrame = { [worker] f in worker.handle { RGBImage(f) } }
    }

    static func codes(_ s: LanguageScope) -> Set<String> { Set(s.languages.map(\.rawValue)) }

    func start() async {
        #if DEBUG
        if let demo { worker.use(demo.reader); phase = .running; demo.start(worker); return }
        #endif
        phase = .loading
        UIApplication.shared.isIdleTimerDisabled = true   // scanning a pile takes no taps
        let folder = ScannerHolder.folder(catalog)
        isFirstTime = ScannerHolder.isFirstTime(folder)
        // The camera comes up first; the models take a second or two behind it.
        var trouble: CameraFeed.Trouble?
        do { try await camera.start(page: page) } catch { trouble = error as? CameraFeed.Trouble ?? .noCamera }
        do {
            let r = ScannerReader(try await ScannerHolder.shared.scanner(in: folder), languages: Self.codes(languages))
            reader = r; worker.use(r)
            phase = trouble == .notAllowed ? .notAllowed : trouble == .noCamera ? .noCamera : .running
        } catch { phase = .failed(error.localizedDescription) }
    }
    /// While the user looks at something else, the camera is off and nothing is scanned.
    func rest(_ away: Bool) {
        worker.pause(away)
        guard reader != nil else { return }
        if away { torch = false; camera.stop() } else { Task { try? await camera.start(page: page) } }
    }
    func stop() {
        torch = false
        UIApplication.shared.isIdleTimerDisabled = false
        camera.stop()
        #if DEBUG
        demo?.stop()
        #endif
    }

    private func show(_ m: [Mark], _ size: CGSize, _ upright: [(place: Int, quad: Quad)]) {
        frameSize = size
        if marks != m { marks = m }
        guard page else { return }
        for (place, spot) in watch.see(upright) { if let c = placed[place] { basket.lay(c, spot) } }
    }

    /// The cards in view with their corners from each card's own top left. Cards not read yet lie as most of the others do.
    nonisolated private static func upright(_ places: [ScanTracker.Place]) -> [(place: Int, quad: Quad)] {
        var turns: [Int: Int] = [:]
        for p in places { if case .found = p.state { turns[p.turn, default: 0] += 1 } }
        let turn = turns.max { ($0.value, -$0.key) < ($1.value, -$1.key) }?.key ?? 0
        return places.filter { $0.missed == 0 }.map { p in (p.id, (0..<4).map { p.quad[($0 + turn) % 4] }) }
    }

    /// Notes which pocket of the page in view a card just taken lies in.
    private func lay(_ t: ScanBasket.Taken, place: Int) {
        guard page, let now = watch.spot(place) else { return }
        guard case .again(let id) = t else { if let c = placed[place] { basket.lay(c, now) }; return }
        // A page shown a second time: cards read only now belong with the others.
        let old = basket.items.first { $0.id == id }?.spots?.values.first { $0.shot != now.shot && $0.column == now.column && $0.row == now.row }
        if let old { basket.join(now.shot, into: old.shot); watch.recognize(old.shot) }
    }

    private func take(_ seen: [ScanWorker.Seen], another: Bool = false) {
        let condition = CardCondition(rawValue: UserDefaults.standard.string(forKey: "defaultCondition") ?? "") ?? .nm
        for s in seen {
            guard let t = basket.take(s.reading, check: s.check, another: another || s.another, condition: condition, photo: s.photo, catalog: catalog) else { continue }
            takes += 1
            let copy = ScanPlan.Copy(item: t.id, number: max(0, (basket.items.first { $0.id == t.id }?.quantity ?? 1) - 1))
            if s.place >= 0 { placed[s.place] = copy; lay(t, place: s.place) }
            else if let cell = s.cell { basket.lay(copy, ScanSpot(shot: watch.shot, column: cell.column, row: cell.row)) }
            var again = false
            if case .again(let id) = t { again = true; seenAgain = (id, s) }
            news = News(item: t.id, isAgain: again, number: takes)
        }
    }

    private func look(_ looks: [(place: Int, finish: CardFinish)]) {
        for l in looks { if let c = placed[l.place] { basket.look(c.item, l.finish, catalog: catalog) } }
    }

    /// One more of a card that was seen again. It is recorded as it was seen, not as the first copy was: that one may be damaged.
    func addCopy(of id: UUID) {
        if let s = seenAgain, s.item == id { seenAgain = nil; return take([s.seen], another: true) }
        guard var item = basket.items.first(where: { $0.id == id }) else { return }
        item.quantity += 1; basket.update(item)
        takes += 1; news = News(item: id, isAgain: false, number: takes)
    }

    func read(photos: [Data]) async {
        readingPhotos = true; photoNote = nil
        var found = 0, missed = 0, failed = 0
        for d in photos {
            let worker = self.worker
            let result = await Task.detached(priority: .userInitiated) { () -> (seen: [ScanWorker.Seen], missed: Int)? in
                guard let image = UIImage(data: d), let photo = RGBImage(image, longSide: 3000) else { return nil }
                return try? worker.read(photo: photo)
            }.value
            guard let result else { failed += 1; continue }
            watch.turn(); take(result.seen); watch.turn()   // every photo is a page of its own
            found += result.seen.count; missed += result.missed
        }
        readingPhotos = false
        if found == 0 { photoNote = photos.count == 1 ? "No card I know in that photo." : "No card I know in those photos." }
        else if missed + failed > 0 { photoNote = "\(plural(found, "card")) found. \(plural(missed + failed, "other couldn't", "others couldn't")) be read." }
        else { photoNote = "\(plural(found, "card")) found." }
    }

    /// One short line saying what to do next.
    var hint: String {
        switch phase {
        case .loading: return isFirstTime ? "Setting up the scanner. Only this once" : "Getting the scanner ready"
        case .notAllowed, .noCamera, .failed: return ""
        case .running: break
        }
        if readingPhotos { return "Reading your photos" }
        if marks.isEmpty { return page ? "Get the whole page in view" : "Point at a card" }
        if marks.contains(where: { $0.state == .looking }) { return "Hold still" }
        if marks.contains(where: { $0.state == .back }) { return "That's the back. Turn it over" }
        if marks.contains(where: { $0.state == .unknown }) { return "Can't place this one. Try less glare" }
        return marks.count == 1 ? "Got it. Next card" : "Got them all. Next page"
    }
}
