import Foundation

/// Which wishes came true. The app only offers to mark them: nothing changes unless you say so.
enum WishMatcher {
    /// Whether a copy is what a wish asks for. A regular holo never fulfils a reverse-holo target.
    static func fits(_ h: Holding, _ w: WishlistEntry, catalog: CatalogStore) -> Bool {
        guard h.condition.rank <= w.minCondition.rank else { return false }
        switch w.kind {
        case .printing:
            return w.cardID == h.cardID && (w.variantID == nil || w.variantID == h.variantID)
        case .artwork:
            guard let card = catalog.card(h.cardID), let p = w.paintingID, card.paintingID == p else { return false }
            return w.languageLimit == nil || w.languageLimit == card.language.rawValue
        }
    }

    /// Wishes for which as many copies as they ask for came into the collection since they were made, or last decided about.
    /// Copies from before that don't count: you made the wish knowing them.
    static func cameTrue(_ wishes: [WishlistEntry], _ holdings: [Holding], catalog: CatalogStore) -> [WishlistEntry] {
        let copies = Dictionary(grouping: holdings, by: \.cardID)
        return wishes.filter { w in
            guard w.state == .wanted else { return false }
            let cards = w.kind == .printing ? [w.cardID].compactMap { $0 } : w.paintingID.map { catalog.cards(painting: $0).map(\.id) } ?? []
            let since = w.history.last?.date ?? w.createdAt
            let came = cards.flatMap { copies[$0] ?? [] }.filter { $0.createdAt >= since && fits($0, w, catalog: catalog) }
            return came.reduce(0) { $0 + $1.quantity } >= max(w.quantity, 1)
        }
    }

    /// The wish a copy you just added makes come true. The other copies are only looked at if there is one close to it.
    static func match(_ h: Holding, in wishes: [WishlistEntry], catalog: CatalogStore, copies: () -> [Holding]) -> WishlistEntry? {
        let close = wishes.filter { $0.state == .wanted && fits(h, $0, catalog: catalog) }
        return close.isEmpty ? nil : cameTrue(close, copies().filter { $0 !== h } + [h], catalog: catalog).first
    }
}

extension WishlistEntry {
    /// The pocket that keeps a place for it. Without a version, any version of the card fills it.
    var pocket: PocketRef? { cardID.map { PocketRef(kind: kind == .artwork ? .artwork : .printing, cardID: $0, variantID: variantID, paintingID: paintingID) } }
    func toggle() { setState(state == .wanted ? .fulfilled : .wanted, note: "Changed manually") }
}
/// What is on the wishlist, asked by pocket.
struct Wanted: Equatable {
    private let cards: Set<String>, paintings: Set<String>
    init(_ wishes: [WishlistEntry]) { cards = Set(wishes.compactMap(\.cardID)); paintings = Set(wishes.compactMap(\.paintingID)) }
    /// A pocket for an artwork is wanted with any of its printings, one for a printing with that card.
    func contains(_ r: PocketRef) -> Bool { cards.contains(r.cardID) || (r.kind == .artwork && r.paintingID.map(paintings.contains) == true) }
}
extension BinderLayout {
    /// Whether there is a pocket for what a wish asks for, or it waits in the tray.
    func has(_ w: WishlistEntry) -> Bool {
        let all = placedRefs + tray
        return w.kind == .artwork ? all.contains { $0.cardID == w.cardID || ($0.paintingID != nil && $0.paintingID == w.paintingID) } : all.contains { $0.cardID == w.cardID }
    }
}
