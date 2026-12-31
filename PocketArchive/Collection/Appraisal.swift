import Foundation
import SwiftData

/// What each version you own sells for, worked out once and used by every page that shows a value.
struct Appraisal: Equatable {
    struct Price: Equatable {
        let amount: Double, currency: String, day: String
        var text: String { amount.formatted(.currency(code: currency)) }
    }
    /// By card and version (`Holding.targetKey`). `nil` for a version that has no price.
    private(set) var prices: [String: Price?] = [:]
    init(_ prices: [String: Price?] = [:]) { self.prices = prices }

    func price(_ h: Holding) -> Price? { prices[h.targetKey] ?? nil }
    /// The most one of these copies is worth.
    func best(_ copies: [Holding]) -> Price? { copies.compactMap(price).max { $0.amount < $1.amount } }

    /// The most expensive cards, the most expensive one first. Copies of one card count once. An amount in euros, which only stands in
    /// where there is none in dollars, is compared as it is.
    func dearest(_ copies: [Holding], _ most: Int) -> [String] {
        var best: [String: Double] = [:]
        for h in copies { if let p = price(h), p.amount > best[h.cardID] ?? -1 { best[h.cardID] = p.amount } }
        return best.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.prefix(most).map(\.key)
    }

    func value(_ copies: [Holding]) -> CollectionValue {
        var v = CollectionValue(totals: [:], priced: 0, unpriced: 0, day: "")
        for h in copies {
            guard let known = prices[h.targetKey] else { continue }   // its price is on its way
            if let p = known { v.totals[p.currency, default: 0] += p.amount * Double(h.quantity); v.priced += h.quantity; v.day = max(v.day, p.day) }
            else { v.unpriced += h.quantity }
        }
        return v
    }
}

extension AppModel {
    /// What the prices of a collection depend on.
    func pricesKey(_ copies: [Holding]) -> String { "\(copies.count) \(copies.first?.updatedAt.timeIntervalSince1970 ?? 0) \(pricesRenewed) \(gates.isOpen(.prices))" }

    /// Looks up the price of every version among them. Pass the whole collection.
    func appraise(_ copies: [Holding]) async {
        guard gates.isOpen(.prices) else { appraisal = nil; return }
        let versions = Dictionary(copies.map { ($0.targetKey, ($0.cardID, $0.variantID)) }, uniquingKeysWith: { a, _ in a })
        var out: [String: Appraisal.Price?] = [:]
        for (key, (card, version)) in versions {
            if Task.isCancelled { return }
            var found: Appraisal.Price?
            if let version, let p = await PriceService.shared.price(card: card, variant: version), let amount = p.price { found = .init(amount: amount, currency: p.currency, day: p.day) }
            out.updateValue(found, forKey: key)
        }
        let all = Appraisal(out)
        if !Task.isCancelled, all != appraisal { appraisal = all }
    }

    /// Up to three cards that stand for some copies: the most expensive ones. Where fewer have a price, the ones added last fill up.
    func faces(of copies: [Holding]) -> [Card] {
        var ids = appraisal?.dearest(copies, 3) ?? []
        for h in copies where ids.count < 3 && !ids.contains(h.cardID) { ids.append(h.cardID) }
        return catalog?.cards(ids: ids) ?? []
    }
}
