import Foundation

/// Says what a price is and what it isn't: whose it is, from which day, in which currency, and that it's an estimate.
enum PriceNote {
    /// Prices are renewed every day. Beyond this many days it is worth saying that they are old.
    static let old = 3

    static func text(_ quotes: [MarketPrice], now: Date = Date()) -> String {
        var out = ["An estimate for an ungraded copy, not an offer."]
        for q in quotes where q.price != nil {
            let what = q.market == "tcgplayer" ? "TCGplayer's market price comes from its recent sales" : "Cardmarket's is its price trend, or an average where it has none"
            out.append("\(what), in \(currency(q.currency))\(q.day.isEmpty ? "" : ", as of \(longDate(q.day))").")
        }
        if let n = quotes.filter({ $0.price != nil }).compactMap({ days($0.day, now) }).max(), n > old { out.append("That is \(n) days old, because no newer one could be loaded.") }
        out.append("What a copy brings depends on its condition, its grade, fees and demand.")
        return out.joined(separator: " ")
    }

    /// The days a sum is from: "Prices as of 30 December", or from the oldest to the newest.
    static func days(from first: String, to last: String) -> String {
        last.isEmpty ? "" : first.isEmpty || first == last ? "Prices as of \(longDate(last))" : "Prices from \(longDate(first)) to \(longDate(last))"
    }

    static func currency(_ code: String) -> String { switch code { case "USD": "US dollars"; case "EUR": "euros"; default: code } }

    /// How many days ago an ISO day was.
    static func days(_ day: String, _ now: Date) -> Int? {
        let p = day.split(separator: "-").compactMap { Int($0) }
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!
        guard p.count == 3, let d = c.date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return nil }
        return max(0, c.dateComponents([.day], from: d, to: now).day ?? 0)
    }
}

/// A line of amounts in words, for VoiceOver: from when to when, the lowest, the highest and the latest.
enum SeriesWords {
    static func text(_ points: [(day: Date, amount: Double)], currency: String, zone: TimeZone = .current) -> String {
        let all = points.sorted { $0.day < $1.day }
        guard let first = all.first, let last = all.last, let low = all.min(by: { $0.amount < $1.amount }), let high = all.max(by: { $0.amount < $1.amount }) else { return "No data" }
        func money(_ v: Double) -> String { v.formatted(.currency(code: currency)) }
        func on(_ d: Date) -> String { d.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: zone)) }
        guard first.day != last.day else { return "\(money(last.amount)) on \(on(last.day))" }
        return "From \(on(first.day)) to \(on(last.day)). It began at \(money(first.amount)) and is now \(money(last.amount)). Lowest \(money(low.amount)) on \(on(low.day)), highest \(money(high.amount)) on \(on(high.day))."
    }
}
