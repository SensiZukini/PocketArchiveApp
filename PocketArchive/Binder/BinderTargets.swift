import Foundation

/// Turns a set of catalog cards into binder pocket targets for a mode.
/// What a binder gives a pocket to: each artwork, each printing, or the cards you pick.
struct BinderRule: Equatable { var mode: BinderMode, shows: RepresentativePreference, championships: Bool, jumbo: Bool, errors: Bool }

extension Binder {
    var rule: BinderRule {
        get { BinderRule(mode: mode, shows: representative, championships: includeWorldChampionship, jumbo: includeJumbo, errors: includeErrors) }
        set { mode = newValue.mode; representative = newValue.shows; includeWorldChampionship = newValue.championships; includeJumbo = newValue.jumbo; includeErrors = newValue.errors }
    }
}

enum BinderTargets {
    static func refs(cards: [Card], mode: BinderMode, binder: Binder, catalog: CatalogStore, ownedKeys: Set<String>) -> [PocketRef] {
        let ownedCards = Set(ownedKeys.map { String($0.split(separator: "#").first ?? "") })
        switch mode {
        case .printing:
            var out: [PocketRef] = []
            var setNames: [String: String] = [:]
            for c in cards {
                let setName = setNames[c.setID] ?? (catalog.set(c.setID)?.englishName ?? "")
                setNames[c.setID] = setName
                if !binder.includeWorldChampionship && setName.hasPrefix("World Championships") { continue }
                for v in catalog.variants(card: c.id) {
                    if v.role == "oversized" && !binder.includeJumbo { continue }
                    if v.role == "error" && !binder.includeErrors { continue }
                    out.append(PocketRef(kind: .printing, cardID: c.id, variantID: v.variantID))
                }
            }
            return out
        case .artwork:
            // Group only on a verified painting id; cards without one stay separate.
            var order: [String] = []
            var groups: [String: [Card]] = [:]
            for c in cards {
                let k = c.paintingID.map { "p:" + $0 } ?? "c:" + c.id
                if groups[k] == nil { order.append(k) }
                groups[k, default: []].append(c)
            }
            return order.compactMap { k in
                guard let g = groups[k], let rep = representative(g, binder.representative, ownedCards) else { return nil }
                return PocketRef(kind: .artwork, cardID: rep.id, paintingID: rep.paintingID)
            }
        case .custom:
            return cards.map { PocketRef(kind: .printing, cardID: $0.id, variantID: $0.defaultVariant) }
        }
    }

    static func representative(_ g: [Card], _ pref: RepresentativePreference, _ owned: Set<String>) -> Card? {
        if pref == .ownedFirst, let o = g.first(where: { owned.contains($0.id) }) { return o }
        let lang: CatalogLanguage = pref == .english ? .en : .ja
        if pref != .ownedFirst, let l = g.first(where: { $0.language == lang }) { return l }
        return g.first
    }
}
