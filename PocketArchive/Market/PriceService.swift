import Foundation

/// Live market prices from prices.cardcorpus.com (TCGplayer USD, Cardmarket EUR).
/// Requests carry only a public set id; nothing about the user is sent. Missing prices stay missing.
struct MarketPrice: Hashable {
    let market: String        // "tcgplayer" | "cardmarket"
    let currency: String
    let price: Double?
    let low: Double?
    let high: Double?
    let day: String
}

struct SetPrices {
    let day: String
    /// local card id -> variant id -> prices
    let cards: [String: [String: [MarketPrice]]]
}

struct PriceHistory {
    struct Point: Identifiable, Hashable { var id: String { "\(market)@\(day.timeIntervalSince1970)" }; let market: String; let day: Date; let price: Double }
    let currency: [String: String]
    let points: [String: [Point]]   // variant id -> points
    let change30d: [String: [String: Double]]
}

actor PriceService {
    static let shared = PriceService()
    static let base = URL(string: "https://prices.cardcorpus.com")!
    private var sets: [String: SetPrices] = [:]
    private var histories: [String: PriceHistory] = [:]
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 15
        c.requestCachePolicy = .useProtocolCachePolicy   // server sends max-age=14400
        return URLSession(configuration: c)
    }()

    /// Card ids are "<catalog>/<set>/<local>"; set ids "<catalog>/<set>".
    static func split(_ cardID: String) -> (set: String, local: String)? {
        guard let i = cardID.lastIndex(of: "/") else { return nil }
        return (String(cardID[..<i]), String(cardID[cardID.index(after: i)...]))
    }

    func prices(set: String) async -> SetPrices? {
        if let hit = sets[set] { return hit }
        guard let url = Self.url("\(set).json"), let data = await fetch(url),
              let parsed = Self.parseSet(data) else { return nil }
        sets[set] = parsed
        return parsed
    }

    func prices(card cardID: String) async -> [String: [MarketPrice]] {
        guard let (s, local) = Self.split(cardID), let p = await prices(set: s) else { return [:] }
        return p.cards[local] ?? [:]
    }

    func history(card cardID: String) async -> PriceHistory? {
        if let hit = histories[cardID] { return hit }
        guard let (s, local) = Self.split(cardID),
              let url = Self.url("history/\(s)/\(local).json"), let data = await fetch(url),
              let parsed = Self.parseHistory(data) else { return nil }
        histories[cardID] = parsed
        return parsed
    }

    /// Percent-encodes the path so ids with spaces, "?" or "#" still form a valid URL (URL(string:) returns nil for them).
    static func url(_ path: String) -> URL? {
        guard let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: encoded, relativeTo: base)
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
        if let at = retryAt[url], at > Date() { return nil }
        let session = self.session
        let task = Task<(Data?, Int?), Never> {
            guard let r = try? await session.data(from: url) else { return (nil, nil) }
            let status = (r.1 as? HTTPURLResponse)?.statusCode
            return (status == 200 ? r.0 : nil, status)
        }
        inFlight[url] = task
        let (data, status) = await task.value
        inFlight[url] = nil
        retryAt[url] = data == nil ? Date().addingTimeInterval(Self.retryDelay(status: status)) : nil
        return data
    }

    // MARK: Parsing (static so tests can feed recorded responses)

    static func parseSet(_ data: Data) -> SetPrices? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cards = root["cards"] as? [String: Any] else { return nil }
        func meta(_ m: String) -> (String, String) {
            let d = root[m] as? [String: Any]
            return ((d?["currency"] as? String) ?? (m == "tcgplayer" ? "USD" : "EUR"), (d?["day"] as? String) ?? (root["day"] as? String ?? ""))
        }
        let metas = ["tcgplayer": meta("tcgplayer"), "cardmarket": meta("cardmarket")]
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
        return SetPrices(day: root["day"] as? String ?? "", cards: out)
    }

    static func parseHistory(_ data: Data) -> PriceHistory? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let days = root["days"] as? [String], let copies = root["copies"] as? [String: Any] else { return nil }
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.timeZone = TimeZone(identifier: "UTC"); f.locale = Locale(identifier: "en_US_POSIX")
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
    var source: String { market == "tcgplayer" ? "TCGplayer" : "Cardmarket" }
    func formatted(_ v: Double?) -> String { v.map { $0.formatted(.currency(code: currency)) } ?? "–" }
}
