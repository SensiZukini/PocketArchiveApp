import Foundation

/// What you own, asked by card, version or artwork. It is worked out once for the whole app, whenever the collection changes: a page
/// can have hundreds of cards on it and is drawn again for many reasons, and would otherwise read every single copy each time.
struct Owned: Equatable {
    /// The cards you have, the one added or changed last first.
    private(set) var cards: [String] = []
    /// Copies by card id. A card that is not a key is not owned.
    private(set) var copies: [String: Int] = [:]
    /// Copies by card and version (`Holding.targetKey`).
    private(set) var versions: [String: Int] = [:]
    /// Artworks you have in any printing.
    private(set) var artworks: Set<String> = []
    /// All copies.
    private(set) var count = 0
    /// Different printings, counting only copies whose version is chosen. They make your level.
    private(set) var printings = 0
    /// Copies whose version isn't chosen yet.
    private(set) var unsorted = 0

    init() {}
    /// `holdings`: the one changed last first.
    init(_ holdings: [Holding], catalog: CatalogStore?) {
        for h in holdings {
            let card = h.cardID, version = h.variantID, n = h.quantity, key = Holding.key(card, version)
            if copies[card] == nil { cards.append(card) }
            copies[card, default: 0] += n; count += n
            if version == nil { unsorted += n } else if versions[key] == nil { printings += 1 }
            versions[key, default: 0] += n
        }
        artworks = catalog?.paintingIDs(cardIDs: Set(cards)) ?? []
    }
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
