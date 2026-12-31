import Foundation

extension CatalogStore {
    /// Everything the composer needs to know about some pockets' cards, in the same order. Colors come from the
    /// illustration; cards whose illustration was never measured have none.
    func spreadCards(_ refs: [PocketRef], owned: (PocketRef) -> Bool) -> [SpreadCard] {
        guard !refs.isEmpty else { return [] }
        struct Look { var key: String, look: Int, dex: Int, light: Double, vivid: Double, tones: [SpreadCard.Tone], full: Bool }
        var looks: [String: Look] = [:]
        let ids = Array(Set(refs.map(\.cardID)))
        if knowsArtwork {
            for i in stride(from: 0, to: ids.count, by: 500) {
                let chunk = ids[i..<min(i + 500, ids.count)], marks = chunk.map { _ in "?" }.joined(separator: ",")
                let rows = (try? db.query("""
                    SELECT c.id, a.key, a.look, a.dex, a.light, a.vivid, a.palette, w.w, w.h FROM cards c JOIN arts a ON a.key=COALESCE(c.painting_id, 'c:'||c.id)
                    LEFT JOIN art_crops w ON w.card=c.id WHERE c.id IN (\(marks))
                    """, chunk.map { .text($0) }) { r in
                    (r.text(0), Look(key: r.text(1), look: r.int(2) ?? 0, dex: r.int(3) ?? 0, light: Double(r.int(4) ?? 50) / 100, vivid: Double(r.int(5) ?? 30) / 100,
                                     tones: Self.swatches(r.text(6)).map { .init(lab: Lab(hex: $0.hex), share: $0.weight) }, full: (r.int(7) ?? 0) * (r.int(8) ?? 0) > 780_000))
                }) ?? []
                for (id, l) in rows { looks[id] = l }
            }
        }
        let cards = Dictionary(self.cards(ids: ids).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let lines = speciesLines(), pieces = pieceSpots()
        return refs.compactMap { ref in
            guard let card = cards[ref.cardID] else { return nil }
            let l = looks[ref.cardID], dex = l?.dex ?? 0
            return SpreadCard(ref: ref, card: card, art: l?.key ?? Self.artKey(card), look: l?.look ?? 0, dex: dex, family: lines[dex]?.family, before: lines[dex]?.before ?? [],
                              tones: l?.tones ?? [], light: l?.light ?? 0.5, vivid: l?.vivid ?? 0.3, fullArt: l?.full ?? false, piece: pieces[card.id], owned: owned(ref))
        }
    }

    /// Which evolution line a Pokémon belongs to, and what it evolves from, the first one first.
    private func speciesLines() -> [Int: (family: String, before: [Int])] {
        once("species lines") {
            var from: [Int: Int] = [:], family: [Int: String] = [:]
            for (dex, f, e) in (try? db.query("SELECT dex, family_id, evolves_from FROM species") { ($0.int(0) ?? 0, $0.string(1), $0.int(2)) }) ?? [] { family[dex] = f; from[dex] = e }
            return family.reduce(into: [:]) { out, item in
                var before: [Int] = [], d = item.key
                while let p = from[d], before.count < 5 { before.insert(p, at: 0); d = p }
                out[item.key] = (item.value, before)
            }
        }
    }

    /// Cards that were printed as part of one picture, and which part each is.
    private func pieceSpots() -> [String: SpreadCard.Piece] {
        once("piece spots") {
            let rows = (try? db.query("SELECT card_id, group_key, position FROM pieces") { ($0.text(0), $0.text(1), $0.int(2) ?? 0) }) ?? []
            let count = Dictionary(grouping: rows, by: \.1).mapValues(\.count)
            return Dictionary(rows.map { ($0.0, SpreadCard.Piece(group: $0.1, position: $0.2, count: count[$0.1] ?? 0)) }, uniquingKeysWith: { a, _ in a })
        }
    }
}
