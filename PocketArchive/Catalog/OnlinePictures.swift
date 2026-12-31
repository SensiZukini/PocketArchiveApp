import CryptoKit
import Foundation
import Network
import Observation

/// Card pictures the installed pack doesn't have, and set logos. They come from CardCorpus' picture server when a page shows them, each one
/// once, and stay on this iPhone. The pack's own card pictures are always looked at first, so with a complete pack none is ever asked for.
/// Logos are neither in the app nor in a pack: those of older packs aren't looked at.
///
/// A request names one picture, which tells CardCorpus what someone looks at (`OnlineSource`). Nothing is asked for on behalf of a catalog
/// that isn't the installed one.
actor OnlinePictures {
    /// The server's widths the app uses. A card is 1.4 times as high as it is wide.
    enum Size: Int, Comparable, Sendable {
        case small = 480, large = 960
        static func < (a: Size, b: Size) -> Bool { a.rawValue < b.rawValue }
        /// The one that is sharp at this height.
        static func of(height: CGFloat) -> Size { height > 700 ? .large : .small }
    }
    struct Found: Equatable, Sendable { let file: URL; let size: Size }
    struct Answer: Sendable { var data: Data? = nil; var status: Int? = nil; var wait: TimeInterval? = nil }   // `wait`: the server's Retry-After
    typealias Get = @Sendable (URL) async -> Answer

    static var shared = OnlinePictures(pack: CatalogLocation.active, folder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Pictures", isDirectory: true))
    static let server = URL(string: "https://\(OnlineSource.pictures.host)/s1")!
    /// The most that are asked for side by side.
    static let atOnce = 6

    private nonisolated let pack: URL, folder: URL
    private let get: Get
    private let now: @Sendable () -> Date
    private let nap: @Sendable (TimeInterval) async -> Void
    private nonisolated let accepts: @Sendable (Data) -> Bool
    /// Told when pictures that didn't come are worth another try.
    private let again: @Sendable () async -> Void
    private var isOpen = false
    /// What the catalog says a picture's large file must be.
    private var checksum: @Sendable (String) -> String? = { _ in nil }

    private struct Key: Hashable { let id: String; let size: Size }
    private var waiting: [Key: [UUID: CheckedContinuation<Bool, Never>]] = [:]
    private var line: [Key] = []            // asked for, in this order, and not begun
    private var running = Set<Key>()
    private var notBefore: [Key: Date] = [:]
    private var pausedUntil = Date.distantPast
    private var delay = OnlinePictures.firstDelay
    private var retryAt: Date?              // when `again` is told next
    static let firstDelay: TimeInterval = 20

    init(pack: URL, folder: URL, now: @escaping @Sendable () -> Date = { Date() }, nap: @escaping @Sendable (TimeInterval) async -> Void = { try? await Task.sleep(for: .seconds($0)) },
         accepts: @escaping @Sendable (Data) -> Bool = OnlinePictures.isAVIF, again: @escaping @Sendable () async -> Void = { await PictureSupply.shared.again() }, get: Get? = nil) {
        self.pack = pack; self.folder = folder; self.now = now; self.nap = nap; self.accepts = accepts; self.again = again
        let session = OnlineSource.session(timeout: 20, atOnce: Self.atOnce)
        self.get = get ?? { url in
            guard OnlineSource.allows(url), let (data, r) = try? await session.data(from: url), let r = r as? HTTPURLResponse else { return Answer() }
            let whole = r.expectedContentLength < 0 || r.expectedContentLength == Int64(data.count)
            return Answer(data: r.statusCode == 200 && whole ? data : nil, status: r.statusCode, wait: r.value(forHTTPHeaderField: "Retry-After").flatMap(TimeInterval.init))
        }
    }

    // MARK: Names

    /// The server's name for a set's logo or one of the pack's pictures: its file is called after it. Nil for anything else.
    private nonisolated func id(_ picture: URL) -> String? {
        let name = picture.deletingPathExtension().lastPathComponent
        guard name.utf8.count == 32, name.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }), picture.path.hasPrefix(pack.path + "/images/") || isLogo(picture) else { return nil }
        return name
    }
    private nonisolated func isLogo(_ picture: URL) -> Bool { picture.path.hasPrefix(pack.path + "/\(Self.logos)/") }
    private static let logos = "marks/logo"
    /// What a set's logo is asked for by.
    static func logo(_ id: String, of pack: URL) -> URL { pack.appendingPathComponent("\(logos)/\(id).avif") }
    private nonisolated func place(_ k: Key) -> URL { folder.appendingPathComponent("\(k.id.prefix(2))/\(k.id)-\(k.size.rawValue).avif") }
    static func address(_ id: String, _ size: Size) -> URL { server.appendingPathComponent("\(size.rawValue)/\(id).avif") }
    static func isAVIF(_ d: Data) -> Bool { d.count > 100 && d.dropFirst(4).prefix(8) == Data("ftypavif".utf8) }

    // MARK: What is here

    /// A picture that was loaded before, the larger one if there are two.
    private nonisolated func kept(_ id: String) -> Found? {
        for s in [Size.large, .small] { let f = place(Key(id: id, size: s)); if FileManager.default.fileExists(atPath: f.path) { return Found(file: f, size: s) } }
        return nil
    }
    /// Where a picture can be read right now: in the pack, or loaded before.
    nonisolated func here(_ picture: URL) -> Found? {
        if !isLogo(picture), FileManager.default.fileExists(atPath: picture.path) { return Found(file: picture, size: .large) }
        return id(picture).flatMap(kept)
    }

    // MARK: Asking for it

    /// The picture's file, loaded if need be. A smaller one stands in while the large one can't be had.
    func file(for picture: URL, height: CGFloat) async -> Found? {
        let want = isLogo(picture) ? .large : Size.of(height: height)   // a logo's large file is as small as a card's small one
        if let have = here(picture), have.size >= want { return have }
        guard let id = id(picture) else { return nil }
        _ = await load(Key(id: id, size: want))
        return kept(id)
    }

    /// Loads all of these that aren't here in full size, a few at a time, so that a page someone opens meanwhile isn't kept waiting.
    /// Gives back how many are still missing altogether.
    func collect(_ pictures: [URL], done: @Sendable (Int) -> Void = { _ in }) async -> Int {
        var left = pictures.filter { here($0)?.size != .large }.makeIterator(), n = 0
        await withTaskGroup(of: Void.self) { group in
            func next() { if !Task.isCancelled, let p = left.next() { group.addTask { _ = await self.file(for: p, height: 1400) } } }
            for _ in 0..<3 { next() }
            while await group.next() != nil { n += 1; done(n); next() }
        }
        return pictures.filter { here($0) == nil }.count
    }

    private func load(_ k: Key) async -> Bool {
        guard mayAsk(k) else { return false }
        let ticket = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { c in
                if Task.isCancelled { c.resume(returning: false); return }
                waiting[k, default: [:]][ticket] = c
                if !running.contains(k), !line.contains(k) { line.append(k) }
                begin()
            }
        } onCancel: { Task { await self.leave(k, ticket) } }
    }
    private func mayAsk(_ k: Key) -> Bool {
        guard isOpen else { return false }
        let at = max(pausedUntil, notBefore[k] ?? .distantPast)
        if at <= now() { return true }
        if at < now().addingTimeInterval(1800) { tryAgain(at: at) }
        return false
    }

    /// Its view is gone. A picture nobody waits for any more isn't begun.
    private func leave(_ k: Key, _ ticket: UUID) {
        waiting[k]?.removeValue(forKey: ticket)?.resume(returning: false)
        if waiting[k]?.isEmpty == true { waiting[k] = nil; line.removeAll { $0 == k } }
    }

    private func begin() {
        while running.count < Self.atOnce, !line.isEmpty {
            let k = line.removeFirst()
            guard mayAsk(k) else { finish(k, false); continue }
            running.insert(k)
            Task { await self.fetch(k) }
        }
    }
    private func finish(_ k: Key, _ came: Bool) { for c in (waiting.removeValue(forKey: k) ?? [:]).values { c.resume(returning: came) } }

    private func fetch(_ k: Key) async {
        let a = await get(Self.address(k.id, k.size))
        running.remove(k)
        let came = a.data.map { keep($0, k) } ?? false
        if came { delay = Self.firstDelay; notBefore[k] = nil } else { put(off: k, a) }
        finish(k, came)
        begin()
    }

    private func keep(_ d: Data, _ k: Key) -> Bool {
        guard accepts(d) else { return false }
        if k.size == .large, let sum = checksum(k.id), !sum.isEmpty, SHA256.hash(data: d).map({ String(format: "%02x", $0) }).joined() != sum { return false }
        let to = place(k), fm = FileManager.default
        if !fm.fileExists(atPath: folder.path) {
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
            var it = folder, no = URLResourceValues(); no.isExcludedFromBackup = true; try? it.setResourceValues(no)   // it can all be loaded again
        }
        try? fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? d.write(to: to, options: .atomic)) != nil else { return false }
        if k.size == .large { try? fm.removeItem(at: place(Key(id: k.id, size: .small))) }
        return true
    }

    /// When to ask again for a picture that didn't come. The views that show it hear of it then.
    private func put(off k: Key, _ a: Answer) {
        switch a.status {
        case 404?, 410?: notBefore[k] = now().addingTimeInterval(24 * 3600)   // the server doesn't have it
        case 200? where a.data != nil: notBefore[k] = now().addingTimeInterval(3600)   // not the picture it should be, or no room for it
        case 429?, 503?:
            pausedUntil = now().addingTimeInterval(min(max(a.wait ?? 60, 5), 1700))
            tryAgain(at: pausedUntil)
        default:   // no answer, or one that says it's the server's trouble: longer each time, and all of them together
            if retryAt == nil { tryAgain(at: now().addingTimeInterval(delay)); delay = min(delay * 2, 600) }
            notBefore[k] = retryAt
        }
    }
    private func tryAgain(at: Date) {
        guard retryAt == nil else { return }
        retryAt = at
        Task { await nap(max(at.timeIntervalSince(now()), 0)); retryAt = nil; await again() }
    }

    // MARK: Settings and upkeep

    /// Whether pictures may be loaded now: the setting and the connection allow it.
    func open(_ yes: Bool) {
        isOpen = yes
        if yes { notBefore = notBefore.filter { $0.value > now().addingTimeInterval(1800) }; delay = Self.firstDelay } else { for k in line { finish(k, false) }; line = [] }
    }

    /// A catalog was opened: its checksums count now, and what its pack has needn't be kept twice.
    func serve(_ checksum: @escaping @Sendable (String) -> String?) {
        self.checksum = checksum
        for f in files() where FileManager.default.fileExists(atPath: pack.appendingPathComponent("images/\(f.id.prefix(2))/\(f.id).avif").path) { try? FileManager.default.removeItem(at: f.url) }
    }

    private nonisolated func files() -> [(url: URL, id: String, bytes: Int)] {
        guard let all = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey]) else { return [] }
        return all.compactMap { $0 as? URL }.filter { $0.pathExtension == "avif" }.map { ($0, String($0.lastPathComponent.prefix(32)), (try? $0.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
    }
    /// The pack's pictures that are on this iPhone.
    nonisolated func packed() -> Set<String> {
        let fm = FileManager.default, images = pack.appendingPathComponent("images")
        return Set(((try? fm.contentsOfDirectory(atPath: images.path)) ?? []).flatMap { (try? fm.contentsOfDirectory(atPath: images.appendingPathComponent($0).path)) ?? [] }
            .filter { $0.hasSuffix(".avif") }.map { String($0.dropLast(5)) })
    }
    /// What was loaded, by picture, with the bytes it takes.
    nonisolated func loaded() -> [String: Int] { Dictionary(files().map { ($0.id, $0.bytes) }, uniquingKeysWith: +) }
    /// Takes loaded pictures off this iPhone, but for these.
    func forget(except: Set<String> = []) { for f in files() where !except.contains(f.id) { try? FileManager.default.removeItem(at: f.url) } }
}

/// Whether missing pictures may be loaded: what the user chose, and the connection.
@MainActor @Observable
final class PictureSupply {
    static let shared = PictureSupply()
    enum Mode: String, CaseIterable, Identifiable {
        case always, wifi, off
        var id: String { rawValue }
        var title: String { switch self { case .always: "Always"; case .wifi: "Wi‑Fi only"; case .off: "Off" } }
    }
    enum Link { case unknown, none, metered, free }

    private(set) var mode: Mode
    private(set) var link = Link.unknown
    /// Goes up when pictures that didn't come are worth another try. Views that miss one ask again then.
    private(set) var round = 0
    @ObservationIgnored private let store: UserDefaults
    @ObservationIgnored private var watch: NWPathMonitor?
    @ObservationIgnored private let tell: @Sendable (Bool) async -> Void
    /// Only the installed catalog's pictures can be loaded. A test catalog's can't, and that is no fault of the connection.
    @ObservationIgnored private(set) var isServing = false
    static let key = "cardPictures"

    /// `builtIn`: whether this build may load pictures at all.
    init(store: UserDefaults = .standard, builtIn: Bool = OnlineSource.pictures.isBuiltIn(), tell: @escaping @Sendable (Bool) async -> Void = { await OnlinePictures.shared.open($0) }) {
        self.store = store; self.tell = tell
        mode = !builtIn ? .off : store.string(forKey: Self.key).flatMap(Mode.init) ?? .always
    }

    var isOpen: Bool {
        switch mode {
        case .off: false
        case .wifi: link == .free
        case .always: link != .none
        }
    }

    func choose(_ m: Mode) { mode = m; store.set(m.rawValue, forKey: Self.key); pass() }
    func connected(_ l: Link) { if l != link { link = l; pass() } }
    func again() { round += 1 }
    private func pass() {
        Task { let open = isOpen; await tell(open); if open { again() } }
    }

    /// From now on the connection is watched and missing pictures are loaded.
    func start() {
        guard !isServing else { return }
        isServing = true
        let m = NWPathMonitor()
        m.pathUpdateHandler = { p in
            let l: Link = p.status != .satisfied ? .none : p.isExpensive ? .metered : .free
            Task { @MainActor in PictureSupply.shared.connected(l) }
        }
        m.start(queue: DispatchQueue(label: "pictures.connection"))
        watch = m
        pass()
    }
    #if DEBUG
    /// A demo run stands for a connection of its own.
    func pretend(_ l: Link) { isServing = true; mode = .always; link = l; pass() }
    #endif

    /// Why a picture that exists isn't there.
    var absence: ImageAbsence {
        guard isServing else { return .notInstalled }
        return switch (mode, link) {
        case (.off, _): .switchedOff
        case (_, .none): .offline
        case (.wifi, .metered): .waitsForWiFi
        default: .notLoaded
        }
    }
}
