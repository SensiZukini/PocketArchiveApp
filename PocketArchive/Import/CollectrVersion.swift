import Foundation

extension CollectrMatcher {
    enum Version: Equatable {
        /// The version Collectr names, or the only one there is.
        case known(String)
        /// Collectr doesn't say enough, or names one the catalog doesn't have.
        case open
    }

    private enum Foil {
        case plain, holo, reverse
        /// What a finish of the catalog is to Collectr, which knows only three.
        init?(_ finish: String?) {
            switch finish ?? "" {
            case "": return nil
            case "non_holo", "glossy": self = .plain
            case let f where f.contains("reverse") || f.hasSuffix("_ball") || f.contains("symbol") || f.contains("logo"): self = .reverse
            default: self = .holo
            }
        }
        /// Collectr's “Variance”: Normal, Holofoil, 1st Edition Holofoil, Reverse Holofoil …
        init?(variance: String) {
            let v = variance.plain
            guard !v.isEmpty else { return nil }
            self = v.contains("reverse") ? .reverse : v.contains("holo") ? .holo : .plain
        }
    }

    /// Whether a card comes in the finish a row names.
    static func shines(_ row: CollectrRow, _ all: [CardVariant]) -> Bool {
        guard let foil = Foil(variance: row.variance) else { return false }
        return all.contains { Foil($0.finish) == foil }
    }

    /// Which version of the card a row is. It names a finish, and in the name's brackets sometimes a pattern, a stamp or a shop.
    static func version(_ all: [CardVariant], usual: String?, row: CollectrRow) -> Version {
        guard !all.isEmpty else { return .open }
        let variance = row.variance.plain, set = row.set.plain, foil = Foil(variance: row.variance)
        // The first English set is two there: “Base Set (Shadowless)” has the early prints, “Base Set” the later ones.
        let edition: String? = variance.contains("1st") || variance.contains("first") ? "first_edition" : (variance + set).contains("shadowless") ? "shadowless"
            : (variance + set).contains("unlimited") || set == "base set" ? "unlimited" : nil
        // “1st Edition” alone says nothing about the finish.
        let foilCounts = variance.contains("edition") || variance == "unlimited" || variance == "shadowless" ? (variance.contains("holo") ? 4.0 : 1) : 4
        let said = Set(Asked(row).hints.flatMap { words($0) }.map { $0 == "cosmo" ? "cosmos" : $0 }), notHolo = said.isSuperset(of: ["non", "holo"])
        let special = notHolo ? [] : said.intersection(Self.telling), hasPlainOnes = all.contains { $0.stamp?.isEmpty != false }
        func spaced(_ s: String?) -> Set<String> { Set(words((s ?? "").replacingOccurrences(of: "_", with: " "))) }

        func score(_ v: CardVariant) -> Double {
            var s = 0.0
            let finish = v.finish ?? "", stamped = v.stamp?.isEmpty == false
            let pattern = said.intersection(spaced(finish)).subtracting(Self.common)
            let mark = said.intersection(spaced(v.stamp).union(spaced(v.distribution)).union(words(v.name))).subtracting(Self.common).subtracting(pattern)
            // The finish. A pattern in the brackets counts more: a card with a Poké Ball pattern is simply a holofoil to Collectr.
            let ball = finish.hasSuffix("_ball") && !pattern.isEmpty
            if ball { s += 6 } else if let foil, let its = Foil(finish) { s += its == foil ? foilCounts : -(stamped && !mark.isEmpty ? 1 : foilCounts) }
            if notHolo { s += Foil(finish) == .plain ? 2 : -2 }
            if !["", "non_holo", "holo", "reverse_holo"].contains(finish), !ball { s += !pattern.isEmpty ? 1.5 : stamped && !mark.isEmpty ? -0.3 : -1 }
            // The edition.
            if let edition { s += v.edition == edition ? 2 : v.edition == nil ? 0 : -2 } else if let e = v.edition, e != "unlimited", e != "first_edition" { s -= 2 }
            // Stamps, shops and events.
            if stamped { s += !mark.isEmpty ? 2.5 + Double(mark.count) : hasPlainOnes ? -3 : 0 } else { s += 0.5 * Double(mark.count) }
            if stamped, said.isDisjoint(with: Self.honours), !spaced(v.stamp).isDisjoint(with: Self.honours) { s -= 1 }
            if !special.isEmpty, pattern.isEmpty, mark.isEmpty { s -= 4 }
            switch v.role {
            case "standard": s += 0.6
            case "error", "test", "oversized": s -= 3
            default: break
            }
            return v.variantID == usual ? s + 0.1 : s
        }
        let rated = all.map { (v: $0, score: score($0)) }.sorted { $0.score > $1.score }
        let best = rated[0]
        if all.count == 1, special.isEmpty { return .known(best.v.variantID) }
        guard best.score >= 0 else { return .open }
        // With the same words for two of them they differ only in small print, and the usual one stands for both.
        let next = rated.dropFirst().first { $0.v.name != best.v.name || $0.v.finish != best.v.finish || $0.v.edition != best.v.edition || $0.v.stamp != best.v.stamp }
        if let next, best.score - next.score < 0.5 { return .open }
        let editions = Set(all.compactMap(\.edition))
        if edition == nil, editions.contains("first_edition"), editions.contains("unlimited") { return .open }
        return .known(best.v.variantID)
    }

    /// Words in brackets that don't tell versions apart.
    private static let common: Set<String> = ["holo", "non", "pattern", "stamp", "stamped", "pokemon", "the", "of", "and", "card", "promo", "exclusive", "jp", "full", "art", "ball", "version", "edition"]
    /// Words that name something out of the ordinary. If no version answers to them, the ordinary one isn't it either.
    private static let telling: Set<String> = ["stamped", "stamp", "exclusive", "prerelease", "staff", "day", "league", "cosmos", "cracked", "ball", "pattern", "winner", "championships", "center", "gamestop"]
    /// Stamps only a few were given. Collectr says so.
    private static let honours: Set<String> = ["staff", "winner", "1st", "2nd", "3rd", "4th", "finalist", "semi", "quarter", "top", "champion"]
}
