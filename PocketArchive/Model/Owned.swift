import Foundation

/// What you own, asked by card, version or artwork. It is worked out once for the whole app, whenever the collection changes: a page
/// can have hundreds of cards on it and is drawn again for many reasons, and would otherwise read every single copy each time.
struct Owned: Equatable {
    /// The cards you have, the one added or changed last first.
    private(set) var cards: [String] = []
    /// Copies by card id. A card that is not a key is not owned.
    private(set) var copies: [String: Int] = [:]
    /// Copies by card and version (`Holding.targetKey`). One whose version isn't chosen belongs to the only version of its card, if
    /// the catalog documents just one; otherwise it stays under "no version", because nobody can say which it is.
    private(set) var versions: [String: Int] = [:]
    /// Artworks you have in any printing.
    private(set) var artworks: Set<String> = []
    /// All copies.
    private(set) var count = 0
    /// Different printings, counting only copies whose version is chosen. They make your level.
    private(set) var printings = 0
    /// Copies whose version isn't chosen yet.
    private(set) var unsorted = 0
    /// The one time it was worked out, which all copies of it share.
    private final class Origin {}
    private var origin: Origin?

    init() {}
    /// `holdings`: the one changed last first.
    init(_ holdings: [Holding], catalog: CatalogStore?) {
        var unchosen: [String: Int] = [:]
        for h in holdings {
            let card = h.cardID, version = h.variantID, n = h.quantity, key = Holding.key(card, version)
            if copies[card] == nil { cards.append(card) }
            copies[card, default: 0] += n; count += n
            if version == nil { unsorted += n; unchosen[card, default: 0] += n } else if versions[key] == nil { printings += 1 }
            versions[key, default: 0] += n
        }
        if let catalog, !unchosen.isEmpty {
            catalog.learnVersions(of: Array(unchosen.keys))
            for (card, n) in unchosen {
                let all = catalog.versions(card)
                guard all.count == 1, !all[0].variantID.isEmpty else { continue }
                versions[Holding.key(card, nil)] = nil
                versions[all[0].id, default: 0] += n
            }
        }
        artworks = catalog?.paintingIDs(cardIDs: Set(cards)) ?? []
        origin = Origin()
    }
    /// SwiftUI asks this for every page that is open, whenever anything has changed. So what settles it quickly comes first, before
    /// thousands of cards are compared.
    static func == (a: Owned, b: Owned) -> Bool {
        if let origin = a.origin, origin === b.origin { return true }
        return a.count == b.count && a.printings == b.printings && a.unsorted == b.unsorted
            && a.cards == b.cards && a.versions == b.versions && a.copies == b.copies && a.artworks == b.artworks
    }
}
/// Hands out the same one again as long as nothing in it has changed.
final class LastOwned {
    private var last = Owned()
    func or(_ new: Owned) -> Owned { if new != last { last = new }; return last }
}

enum PocketStatus: String, CaseIterable {
    case owned = "Owned", need = "Need", wanted = "Wanted", empty = "Empty", locked = "Locked"
    var symbol: String {
        switch self {
        case .owned: "checkmark.circle.fill"; case .need: "circle.dashed"; case .wanted: "star.fill"
        case .empty: "square.dashed"; case .locked: "lock.fill"
        }
    }
}

/// What your collection and your wishlist say about a pocket.
struct PocketStatusResolver: Equatable {
    var owned = Owned()
    var wanted = Wanted([])
    /// Printing pockets need that exact variant, or any if none was chosen; artwork pockets are owned by any printing of the painting.
    func isOwned(_ r: PocketRef) -> Bool {
        switch r.kind {
        case .printing: r.variantID.map { owned.versions[Holding.key(r.cardID, $0)] != nil } ?? (owned.copies[r.cardID] != nil)
        case .artwork: owned.copies[r.cardID] != nil || r.paintingID.map(owned.artworks.contains) == true
        }
    }
    func status(_ slot: PocketSlot) -> PocketStatus {
        guard let r = slot.ref else { return slot.locked ? .locked : .empty }
        if isOwned(r) { return .owned }
        return wanted.contains(r) ? .wanted : .need
    }
}
