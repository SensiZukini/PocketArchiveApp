import Foundation

// Read-only queries behind the shelves: which cards stand for a set, and how far a collection has come.

struct SetProgress: Identifiable, Hashable {
    var id: String { self.set.id }
    let set: CardSet
    let have: Int
    let total: Int
    var fraction: Double { total > 0 ? Double(have) / Double(total) : 0 }
}

extension CatalogStore {
    /// The cards that show a set at its best: pictured ones first, then by rarity.
    func highlights(set id: String, limit: Int = 3) -> [Card] {
        cardsWhere("""
            WHERE c.set_id=? ORDER BY c.image_exact DESC, CASE
                WHEN c.rarity LIKE '%Special Illustration%' OR c.rarity LIKE '%Special Art%' THEN 0
                WHEN c.rarity LIKE '%Illustration%' OR c.rarity LIKE '%Art Rare%' THEN 1
                WHEN c.rarity LIKE '%Holo%' THEN 2
                WHEN c.rarity LIKE '%Ultra%' OR c.rarity LIKE '%Super%' OR c.rarity LIKE '%Hyper%' THEN 3
                WHEN c.rarity LIKE '%Uncommon%' OR c.rarity LIKE '%Common%' OR c.rarity IS NULL THEN 5 ELSE 4 END, c.sort LIMIT ?
            """, [.text(id), .int(limit)])
    }

    /// Every set you have a card of, furthest along first.
    func progress(owned: Set<String>) -> [SetProgress] {
        progressLock.lock(); let last = lastProgress; progressLock.unlock()
        if let last, last.owned == owned { return last.sets }   // several screens ask this on every keystroke of a search
        let sets = Dictionary(grouping: cards(ids: Array(owned)), by: \.setID).compactMap { id, cards in
            set(id).map { SetProgress(set: $0, have: cards.count, total: cardCount(set: id)) }
        }
        .sorted { ($0.fraction, $0.have, $1.set.englishName) > ($1.fraction, $1.have, $0.set.englishName) }
        progressLock.lock(); lastProgress = (owned, sets); progressLock.unlock()
        return sets
    }

    /// Where cards stand on a collector's shelf: sets by their release, in each the cards as on the set's page. Places compare as text.
    func shelfPlaces(_ ids: [String]) -> [String: String] {
        var out: [String: String] = [:]
        for i in stride(from: 0, to: ids.count, by: 500) {
            let chunk = ids[i..<min(i + 500, ids.count)]
            let marks = chunk.map { _ in "?" }.joined(separator: ",")
            let rows = try? db.query("SELECT c.id, printf('%s %05d %05d', COALESCE(s.released, '9999'), s.sort, c.sort) FROM cards c JOIN sets s ON s.id=c.set_id WHERE c.id IN (\(marks))",
                                     chunk.map { .text($0) }) { ($0.text(0), $0.text(1)) }
            for (id, place) in rows ?? [] { out[id] = place }
        }
        return out
    }

    /// The Pokémon you have at least one card of.
    func species(ownedCards: Set<String>) -> Set<Int> {
        var out = Set<Int>()
        let ids = Array(ownedCards)
        for i in stride(from: 0, to: ids.count, by: 500) {
            let chunk = ids[i..<min(i + 500, ids.count)]
            let marks = chunk.map { _ in "?" }.joined(separator: ",")
            out.formUnion((try? db.query("SELECT DISTINCT dex FROM card_species WHERE card_id IN (\(marks))", chunk.map { .text($0) }) { $0.int(0) ?? 0 }) ?? [])
        }
        return out
    }

    func species(ofCard id: String) -> [Species] {
        let dexes = (try? db.query("SELECT dex FROM card_species WHERE card_id=? ORDER BY dex", [.text(id)]) { $0.int(0) ?? 0 }) ?? []
        return dexes.compactMap { species($0) }
    }

    /// First and last release year of some sets: "1999–2003".
    static func years(_ sets: [CardSet]) -> String? {
        let ys = sets.map { String($0.released.prefix(4)) }.filter { $0.count == 4 }.sorted()
        guard let a = ys.first, let b = ys.last else { return nil }
        return a == b ? a : "\(a)–\(b)"
    }
}
