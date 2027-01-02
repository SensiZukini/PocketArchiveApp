import Foundation

/// Market prices from prices.cardcorpus.com, renewed there every day: TCGplayer's market price (USD), which it works out
/// from recent sales, and Cardmarket's trend (EUR), or an average where there is no trend. A request names sets or a card, so it tells
/// CardCorpus which ones someone has to do with (`OnlineSource`). A version without recent sales has no price, and none is made up.
struct MarketPrice: Hashable, Codable {
    let market: String        // "tcgplayer" | "cardmarket"
    let currency: String
    let price: Double?
    let low: Double?
    let high: Double?
    let day: String
}

struct SetPrices: Codable {
    let day: String
    /// local card id -> variant id -> prices
    let cards: [String: [String: [MarketPrice]]]
    /// When they were asked for.
    var asked = Date()
    /// From a request for many sets, which leaves out what copies are listed for.
    var isBrief = false
}

struct PriceHistory {
    /// The days of a history are midnights of this zone.
    static let zone = TimeZone(identifier: "UTC")!
    struct Point: Identifiable, Hashable { var id: String { "\(market)@\(day.timeIntervalSince1970)" }; let market: String; let day: Date; let price: Double }
    let currency: [String: String]
    let points: [String: [Point]]   // variant id -> points
    let change30d: [String: [String: Double]]
}

actor PriceService {
    static let shared = PriceService(folder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Prices", isDirectory: true))
    static let base = URL(string: "https://\(OnlineSource.prices.host)")!
    /// Prices older than this are asked for again. The source renews them once a day.
    static let life: TimeInterval = 20 * 3600
    /// The most sets one request may name.
    static let setsPerRequest = 64

    typealias Get = @Sendable (URL) async -> (data: Data?, status: Int?)
    private var sets: [String: SetPrices] = [:]
    private var histories: [String: (history: PriceHistory, asked: Date)] = [:]
    private let folder: URL?      // the newest prices are kept here, so they are there at once and without a connection
    private let get: Get
    private let now: @Sendable () -> Date

    init(folder: URL?, now: @escaping @Sendable () -> Date = { Date() }, get: Get? = nil) {
        self.folder = folder; self.now = now
        let session = OnlineSource.session(timeout: 15)
        self.get = get ?? { url in
            guard OnlineGate.prices.isOpen, OnlineSource.allows(url), let r = try? await session.data(from: url) else { return (nil, nil) }
            let status = (r.1 as? HTTPURLResponse)?.statusCode
            return (status == 200 ? r.0 : nil, status)
        }
    }

    /// Card ids are "<catalog>/<set>/<local>"; set ids "<catalog>/<set>".
    static func split(_ cardID: String) -> (set: String, local: String)? {
        guard let i = cardID.lastIndex(of: "/") else { return nil }
        return (String(cardID[..<i]), String(cardID[cardID.index(after: i)...]))
    }

    /// A set's prices, at most a day old; older ones when there is no connection.
    func prices(set: String) async -> SetPrices? {
        let have = kept(set)
        if let have, !have.isBrief, isFresh(have) { return have }
        guard let url = Self.url("\(set).json"), let data = await fetch(url), var parsed = Self.parseSet(data) else { return have }
        parsed.asked = now()
        keep(parsed, for: set)
        return parsed
    }

    func prices(card cardID: String) async -> [String: [MarketPrice]] {
        guard let (s, local) = Self.split(cardID), let p = await prices(set: s) else { return [:] }
        return p.cards[local] ?? [:]
    }

    /// The one price to show for a version of a card.
    func price(card cardID: String, variant: String) async -> MarketPrice? {
        guard let (s, local) = Self.split(cardID) else { return nil }
        var p = kept(s)
        if p.map(isFresh) != true { p = await prices(set: s) }
        return MarketPrice.main(p?.cards[local]?[variant] ?? [])
    }

    /// Renews the prices of these sets where they are more than a day old, many sets to a request. True when any changed.
    @discardableResult
    func refresh(sets wanted: Set<String>) async -> Bool {
        let old = wanted.filter { kept($0).map(isFresh) != true }.sorted()
        var changed = false
        for i in stride(from: 0, to: old.count, by: Self.setsPerRequest) {
            let some = Array(old[i..<min(i + Self.setsPerRequest, old.count)])
            guard let url = Self.url(sets: some), let data = await fetch(url), let answer = Self.parseSets(data) else { continue }
            for s in some {
                guard var p = answer[s] else { continue }
                p.asked = now()
                keep(p, for: s); changed = true
            }
        }
        return changed
    }

    private func isFresh(_ p: SetPrices) -> Bool { now().timeIntervalSince(p.asked) < Self.life && p.asked <= now() }

    private func file(_ set: String) -> URL? { folder?.appendingPathComponent(set.replacingOccurrences(of: "/", with: "__") + ".json") }
    private func kept(_ set: String) -> SetPrices? {
        if let hit = sets[set] { return hit }
        guard let f = file(set), let d = try? Data(contentsOf: f), let p = try? JSONDecoder().decode(SetPrices.self, from: d) else { return nil }
        sets[set] = p
        return p
    }
    private func keep(_ p: SetPrices, for set: String) {
        sets[set] = p
        guard let folder, let f = file(set), let d = try? JSONEncoder().encode(p) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? d.write(to: f, options: .atomic)
    }

    /// Takes every kept price off this iPhone.
    func forget() {
        sets = [:]; histories = [:]; retryAt = [:]
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    func history(card cardID: String) async -> PriceHistory? {
        let have = histories[cardID]
        if let have, now().timeIntervalSince(have.asked) < Self.life { return have.history }
        guard let (s, local) = Self.split(cardID),
              let url = Self.url("history/\(s)/\(local).json"), let data = await fetch(url),
              let parsed = Self.parseHistory(data) else { return have?.history }
        histories[cardID] = (parsed, now())
        return parsed
    }

    /// Percent-encodes the path so ids with spaces, "?" or "#" still form a valid URL (URL(string:) returns nil for them).
    static func url(_ path: String) -> URL? {
        guard let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: encoded, relativeTo: base)
    }

    /// A value for a query: "&" and "+" may stand in one, but there they would end or change the value.
    static func queryValue(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=;?#"))) ?? ""
    }
    static func url(sets: [String]) -> URL? {
        URL(string: "sets.json?sets=\(queryValue(sets.joined(separator: ",")))", relativeTo: base)
    }

    /// Requests under way, so a grid of cards from one set shares one download instead of starting one each.
    private var inFlight: [URL: Task<(Data?, Int?), Never>] = [:]
    /// URLs that failed, and when they may be asked for again.
    private var retryAt: [URL: Date] = [:]

    /// How long to wait before asking for a URL that failed. 404 means the server has no prices for it (it will not
    /// appear within minutes); anything else (offline, timeout, 5xx) is worth a retry soon.
    static func retryDelay(status: Int?) -> TimeInterval { status == 404 ? 3600 : 60 }

    private func fetch(_ url: URL) async -> Data? {
        if let running = inFlight[url] { return await running.value.0 }
        if let at = retryAt[url], at > now() { return nil }
        let get = self.get
        let task = Task<(Data?, Int?), Never> { await get(url) }
        inFlight[url] = task
        let (data, status) = await task.value
        inFlight[url] = nil
        retryAt[url] = data == nil ? now().addingTimeInterval(Self.retryDelay(status: status)) : nil
        return data
    }

    // MARK: Parsing (static so tests can feed recorded responses)

    static func parseSet(_ data: Data) -> SetPrices? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cards = root["cards"] as? [String: Any] else { return nil }
        return SetPrices(day: root["day"] as? String ?? "", cards: self.cards(cards, Self.metas(root)))
    }

    /// The answer for many sets at once: prices only.
    static func parseSets(_ data: Data) -> [String: SetPrices]? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sets = root["sets"] as? [String: Any] else { return nil }
        let metas = Self.metas(root), day = metas.values.map(\.day).max() ?? ""
        return sets.compactMapValues { ($0 as? [String: Any]).map { SetPrices(day: day, cards: cards($0, metas), isBrief: true) } }
    }

    private static func metas(_ root: [String: Any]) -> [String: (currency: String, day: String)] {
        func meta(_ m: String) -> (currency: String, day: String) {
            let d = root[m] as? [String: Any]
            return ((d?["currency"] as? String) ?? (m == "tcgplayer" ? "USD" : "EUR"), (d?["day"] as? String) ?? (root["day"] as? String ?? ""))
        }
        return ["tcgplayer": meta("tcgplayer"), "cardmarket": meta("cardmarket")]
    }

    private static func cards(_ cards: [String: Any], _ metas: [String: (currency: String, day: String)]) -> [String: [String: [MarketPrice]]] {
        var out: [String: [String: [MarketPrice]]] = [:]
        for (local, v) in cards {
            guard let variants = v as? [String: Any] else { continue }
            var vs: [String: [MarketPrice]] = [:]
            for (variant, mv) in variants {
                guard let markets = mv as? [String: Any] else { continue }
                vs[variant] = markets.keys.sorted().compactMap { m in
                    guard let q = markets[m] as? [String: Any], let (cur, day) = metas[m] else { return nil }
                    let p = MarketPrice(market: m, currency: cur, price: num(q["price"]), low: num(q["low"]), high: num(q["high"]), day: day)
                    return p.price == nil && p.low == nil && p.high == nil ? nil : p
                }
            }
            out[local] = vs
        }
        return out
    }

    static func parseHistory(_ data: Data) -> PriceHistory? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let days = root["days"] as? [String], let copies = root["copies"] as? [String: Any] else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = PriceHistory.zone; f.locale = Locale(identifier: "en_US_POSIX")
        let dates = days.map { f.date(from: $0) }
        var points: [String: [PriceHistory.Point]] = [:]
        for (variant, mv) in copies {
            guard let markets = mv as? [String: Any] else { continue }
            var pts: [PriceHistory.Point] = []
            for (m, series) in markets {
                guard let arr = series as? [Any] else { continue }
                for (i, v) in arr.enumerated() where i < dates.count {
                    if let p = num(v), let d = dates[i] { pts.append(.init(market: m, day: d, price: p)) }
                }
            }
            points[variant] = pts
        }
        var change: [String: [String: Double]] = [:]
        for (variant, mv) in (root["change30d"] as? [String: Any]) ?? [:] {
            change[variant] = ((mv as? [String: Any]) ?? [:]).compactMapValues(num)
        }
        return PriceHistory(currency: (root["currency"] as? [String: String]) ?? [:], points: points, change30d: change)
    }

    private static func num(_ v: Any?) -> Double? { (v as? NSNumber).map(\.doubleValue) }
}

extension MarketPrice {
    /// The one price to show for a version: TCGplayer's, or Cardmarket's where TCGplayer has none.
    static func main(_ all: [MarketPrice]) -> MarketPrice? {
        all.first { $0.market == "tcgplayer" && $0.price != nil } ?? all.first { $0.price != nil }
    }
    var source: String { market == "tcgplayer" ? "TCGplayer" : "Cardmarket" }
    func formatted(_ v: Double?) -> String { v.map { $0.formatted(.currency(code: currency)) } ?? "–" }
}
