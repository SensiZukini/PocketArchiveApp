import Foundation

/// Which artworks come up.
enum BlindRound {
    static let size = 10

    /// Everything that can come up: illustrations that can be shown without any of the card's words, and that weren't
    /// decided on before, nor anything that looks nearly the same as one that was.
    static func pool(_ arts: [Art], kind: ArtQuery.Kind, decided: Set<String>) -> [Art] {
        let looks = Set(arts.lazy.filter { $0.look != 0 && decided.contains($0.key) }.map(\.look))
        return arts.filter { a in
            a.crop != nil && !decided.contains(a.key) && (a.look == 0 || !looks.contains(a.look)) && (kind != .all || a.kind != .items)
        }
    }

    /// Ten of them at random, every one as likely as any other, without two of the same Pokémon, artist or look in a round.
    static func draw<G: RandomNumberGenerator>(_ pool: [Art], count: Int = size, using rng: inout G) -> [Art] {
        var out: [Art] = [], left = pool, passed: [Art] = []
        while out.count < count, !left.isEmpty {
            let i = Int.random(in: 0..<left.count, using: &rng)
            left.swapAt(i, left.count - 1)
            let a = left.removeLast()
            let repeats = out.contains { ($0.look != 0 && $0.look == a.look) || ($0.dex != 0 && $0.dex == a.dex) || ($0.card.credit != nil && $0.card.credit == a.card.credit) }
            if repeats { passed.append(a) } else { out.append(a) }
            if passed.count > 400 { break }
        }
        for a in passed where out.count < count && !out.contains(where: { $0.look != 0 && $0.look == a.look }) { out.append(a) }   // a small choice may have to repeat a Pokémon
        return out
    }
}
