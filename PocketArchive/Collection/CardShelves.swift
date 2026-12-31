import Foundation

/// What your cards can be put on shelves by.
enum ShelfKind: String, CaseIterable, Identifiable {
    case set, pokemon, artist, type, year
    var id: String { rawValue }
    var title: String { switch self { case .set: "Set"; case .pokemon: "Pokémon"; case .artist: "Illustrator"; case .type: "Type"; case .year: "Year" } }
}

/// Some of your cards that belong together.
struct CardShelf: Identifiable, Hashable {
    let kind: ShelfKind
    /// The set, Pokémon number, illustrator, type or year.
    let key: String
    let title: String
    let cards: [Card]
    /// How many cards there are of it, for a set.
    var total: Int? = nil
    var id: String { "\(kind.rawValue) \(key)" }
    var detail: String { total.map { cards.count >= $0 ? "Complete, \(cardCount($0))" : "\(cards.count) of \($0)" } ?? cardCount(cards.count) }
}

/// Where a shelf's own page finds it again, though cards may have come or gone.
struct ShelfPlace: Hashable { let kind: ShelfKind, key: String, title: String, portfolio: UUID? }

extension CatalogStore {
    /// The Pokémon on each of these cards.
    func dexes(of ids: [String]) -> [String: [Int]] {
        var out: [String: [Int]] = [:]
        for i in stride(from: 0, to: ids.count, by: 500) {
            let some = ids[i..<min(i + 500, ids.count)], marks = some.map { _ in "?" }.joined(separator: ",")
            for (card, dex) in (try? db.query("SELECT card_id, dex FROM card_species WHERE card_id IN (\(marks)) ORDER BY dex", some.map { .text($0) }, map: { ($0.text(0), $0.int(1) ?? 0) })) ?? [] {
                out[card, default: []].append(dex)
            }
        }
        return out
    }

    /// Cards on shelves, the fullest first, cards without a Pokémon last; years with the latest first. On each they stay in the order they come in.
    func shelves(_ cards: [Card], by kind: ShelfKind) -> [CardShelf] {
        var order: [String] = [], names: [String: String] = [:], on: [String: [Card]] = [:]
        func put(_ c: Card, _ key: String, _ name: @autoclosure () -> String) {
            if names[key] == nil { names[key] = name(); order.append(key) }
            on[key, default: []].append(c)
        }
        /// Cards without a Pokémon.
        func other(_ c: Card) { switch c.cardType { case "trainer": put(c, "trainer", "Trainers"); case "energy": put(c, "energy", "Energy"); default: put(c, "other", "Others") } }
        switch kind {
        case .set:
            for c in cards { put(c, c.setID, set(c.setID).map { $0.englishName + ($0.language == .ja ? " · JP" : "") } ?? c.setID) }
        case .artist:
            for c in cards { put(c, c.credit ?? "", c.credit ?? "Not recorded") }
        case .year:
            for c in cards { let y = String((set(c.setID)?.released ?? "").prefix(4)); put(c, y, y.isEmpty ? "Not recorded" : y) }
        case .pokemon, .type:
            let all = Dictionary(allSpecies().map { ($0.dex, $0) }, uniquingKeysWith: { a, _ in a }), of = dexes(of: cards.map(\.id))
            for c in cards {
                let shown = (of[c.id] ?? []).compactMap { all[$0] }
                if shown.isEmpty { other(c) }
                else if kind == .pokemon { for s in shown { put(c, "\(s.dex)", s.nameEN) } }
                else if let t = shown[0].types.first { put(c, t, t.capitalized) } else { other(c) }
            }
        }
        let out = order.map { CardShelf(kind: kind, key: $0, title: names[$0] ?? $0, cards: on[$0] ?? [], total: kind == .set ? cardCount(set: $0) : nil) }
        if kind == .year { return out.sorted { $0.key > $1.key } }
        let last: Set = ["trainer", "energy", "other", ""]
        return out.sorted { a, b in
            if last.contains(a.key) != last.contains(b.key) { return last.contains(b.key) }
            return a.cards.count == b.cards.count ? a.title < b.title : a.cards.count > b.cards.count
        }
    }
}
