import Foundation

/// Finds the cards of a Collectr export in the catalog. Collectr names sets and cards its own way, so a card is known by its name, number and
/// set together. What they don't settle is left to you: nothing is guessed silently.
final class CollectrMatcher {
    struct Match {
        /// What it may be, the likeliest first.
        var cards: [String] = []
        /// Whether the first one is it beyond doubt.
        var sure = false
        /// Printed in a language the catalog doesn't have.
        var foreign = false
    }

    private let catalog: CatalogStore
    private var words: [String: Int] = [:]
    private var sets: [(id: String, language: CatalogLanguage, names: [[Int]], parts: [[Int]], special: Bool)] = []
    private var cards: [Entry] = []
    private var byNumber: [String: [Int]] = [:], byName: [[Int]: [Int]] = [:]
    private var setScores: [String: [Double]] = [:]
    private struct Entry { let id: String, set: Int, name: [Int], number: String, total: String? }

    init(_ catalog: CatalogStore, for rows: [CollectrRow]) {
        self.catalog = catalog
        let asked = rows.map(Asked.init)
        var numbers = Set(asked.map(\.number)); numbers.formUnion(asked.map { "NO" + $0.number }); numbers.remove(""); numbers.remove("NO")
        let names = Set(asked.flatMap { [ids($0.name), ids($0.whole)] }.map(plain))
        for (id, language, name, english) in (try? catalog.db.query("SELECT id, language, name, english_name FROM sets", map: { ($0.text(0), $0.text(1), $0.text(2), $0.text(3)) })) ?? [] {
            let all = ([name, english].filter { !$0.isEmpty } + (Self.called[id] ?? []))
            sets.append((id, CatalogLanguage(rawValue: language) ?? .en, all.map { setWords($0) }, all.flatMap(Self.parts).map { setWords($0) }, Self.special.contains { id.contains($0) }))
        }
        let place = Dictionary(sets.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { a, _ in a })
        for (id, set, name, number, short) in (try? catalog.db.query("SELECT id, set_id, CASE WHEN english_name<>'' THEN english_name ELSE name END, number, number_short FROM cards ORDER BY released_sort, sort",
                                                                     map: { ($0.text(0), $0.text(1), $0.text(2), $0.text(3), $0.text(4)) })) ?? [] {
            guard let s = place[set] else { continue }
            let n = Self.number(number.isEmpty ? short : number), w = ids(Self.words(name, energy: true)), key = plain(w), i = cards.count
            guard numbers.contains(n.key) || names.contains(key) else { continue }
            cards.append(Entry(id: id, set: s, name: w, number: n.key, total: n.total))
            if numbers.contains(n.key) { byNumber[n.key, default: []].append(i) }
            if names.contains(key) { byName[key, default: []].append(i) }
        }
    }

    // MARK: One row

    /// What a row says about its card.
    struct Asked {
        let name: [String], whole: [String], hints: [String], number: String, total: String?, language: CatalogLanguage?, foreign: Bool
        init(_ r: CollectrRow) {
            let open = r.name.firstIndex { $0 == "(" || $0 == "[" } ?? r.name.endIndex
            var base = String(r.name[..<open]).trimmingCharacters(in: .whitespaces)
            // "Pikachu - 093", "Mega Absol Z ex - 030/078"
            if let dash = base.range(of: " - ", options: .backwards), !base[dash.upperBound...].contains(" "), base[dash.upperBound...].contains(where: \.isNumber) { base = String(base[..<dash.lowerBound]) }
            hints = r.name[open...].split { "()[]".contains($0) }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            name = CollectrMatcher.words(base, energy: true)
            whole = CollectrMatcher.words(([base] + hints.filter { !["JP", "CN"].contains($0) }).joined(separator: " "), energy: true)
            (number, total) = CollectrMatcher.number(r.number)
            let set = CollectrMatcher.words(r.set)
            language = hints.contains("JP") || set.contains("japanese") || set.contains("jp") ? .ja : nil
            foreign = hints.contains { ["CN", "KR", "TH", "ID"].contains($0) } || set.contains("chinese") || set.contains("korean")
        }
    }

    private struct Rated { let card: Int, score: Double, name: Double, number: Bool, total: Bool, dex: Bool, set: Double }

    func find(_ row: CollectrRow) -> Match {
        let a = Asked(row), base = ids(a.name), whole = ids(a.whole), inSets = scores(of: row.set)
        // The oldest Japanese cards have no number of their own, only that of the Pokémon.
        let old = a.language == .ja && a.total == nil && !a.number.isEmpty && a.number.allSatisfy(\.isNumber)
        var pool = Set(byName[plain(base)] ?? []).union(byName[plain(whole)] ?? [])
        if !a.number.isEmpty { pool.formUnion(byNumber[a.number] ?? []); if old { pool.formUnion(byNumber["NO" + a.number] ?? []) } }
        // A family of sets that Collectr has as one.
        if let family = ["world-championships-deck": "world championship", "prize-pack": "prize pack"].first(where: { row.set.plain.contains($0.value) })?.key {
            let own = pool.filter { sets[cards[$0].set].id.contains(family) }
            if !own.isEmpty { pool = own }
        }
        var rated: [Rated] = []
        for i in pool {
            let c = cards[i], s = sets[c.set]
            if let l = a.language, l != s.language { continue }
            let dex = old && c.number == "NO" + a.number, number = !a.number.isEmpty && (c.number == a.number || dex)
            var name = max(alike(base, c.name), alike(whole, c.name)), set = inSets[c.set]
            // “Meganium Neo Premium file 1”: the set stands in the name.
            if name < 0.95 || set < 0.5, [base, whole].contains(where: { names($0, c.name, in: s.names) }) { name = max(name, 0.95); set = max(set, 0.9) }
            guard number ? name >= 0.5 : name >= 0.95 else { continue }
            let total = number && (dex || (a.total != nil && a.total == c.total) || (a.total == nil && !old))
            var score = 3 * name + (whole != base && whole == c.name ? 0.5 : 0) + (dex ? 1 : number ? 3 : 0) + 2.5 * set
            if number { score += total ? 0.5 : (a.total != nil && c.total != nil) || old ? -1.5 : 0 }
            if a.language == nil, s.language != .en { score -= 1 }
            if s.special, set < 0.5 { score -= 1 }
            rated.append(Rated(card: i, score: score, name: name, number: number, total: total, dex: dex, set: set))
        }
        rated.sort { $0.score != $1.score ? $0.score > $1.score : $0.card < $1.card }
        guard let first = rated.first, !a.foreign else { return Match(foreign: a.foreign) }
        // Two cards of one name and number, one of them holo.
        var lead = first.score - (rated.dropFirst().first?.score ?? 0)
        if lead < 0.4 {
            let even = rated.prefix { first.score - $0.score < 0.4 }.prefix(6), shining = even.filter { Self.shines(row, catalog.variants(card: cards[$0.card].id)) }
            if even.count > 1, shining.count == 1, let one = shining.first, let i = rated.firstIndex(where: { $0.card == one.card }) {
                rated.swapAt(0, i); lead = one.score - (rated.dropFirst(even.count).first?.score ?? 0)
            }
        }
        let best = rated[0]
        let sure = !a.foreign && (
            (best.name >= 0.95 && best.number && ((best.total && !best.dex) || best.set >= 0.5) && lead >= 0.4)
                || (best.set >= 0.85 && best.number && best.total && lead >= 0.4)
                || (best.set >= 0.85 && best.name >= 0.95 && a.number.isEmpty && lead >= 0.9)
                // The only one in the set that has this very name.
                || (best.set == 1 && best.name >= 0.95 && (best.total || a.number.isEmpty) && lead > 0 && !rated.dropFirst().contains { $0.set == 1 && $0.name >= 0.95 && $0.number == best.number }))
        return Match(cards: rated.prefix { $0.score > best.score - 4 }.prefix(12).map { cards[$0.card].id }, sure: sure, foreign: a.foreign)
    }

    // MARK: Words

    /// The words of a name without capitals, accents and signs. Signs that Collectr spells out are spelled out here too.
    static func words(_ text: String, energy: Bool = false) -> [String] {
        var out: [String] = [], word = ""
        func end() { if !word.isEmpty { out.append(word); word = "" } }
        for u in text.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars {
            switch u {
            case "a"..."z", "0"..."9": word.unicodeScalars.append(u)
            case "'", "’", "‘", "`": continue
            case "δ": end(); out.append("delta")
            case "☆", "★": end(); out.append("star")
            case "◇": end(); out += ["prism", "star"]
            case "♀": end(); out.append("f")
            case "♂": end(); out.append("m")
            case let u where (0x300...0x36F).contains(u.value): continue
            default: if u.properties.isAlphabetic { word.unicodeScalars.append(u) } else { end() }
            }
        }
        end()
        if energy, out.contains("energy") { out = out.map { energies[$0] ?? $0 } }
        return out
    }
    /// The catalog writes an energy in a name as it is printed, by its letter.
    private static let energies = ["g": "grass", "r": "fire", "w": "water", "l": "lightning", "p": "psychic", "f": "fighting", "d": "darkness", "m": "metal", "y": "fairy", "n": "dragon", "c": "colorless"]

    /// "097/189" is 97 of 189, "TG05/TG30" is TG5 of TG30, "No. 136" is NO136.
    static func number(_ text: String) -> (key: String, total: String?) {
        let parts = text.uppercased().filter { !$0.isWhitespace && $0 != "." && $0 != "#" }.split(separator: "/", maxSplits: 1)
        func key(_ s: Substring) -> String {
            let letters = String(s.prefix { !$0.isNumber }), rest = String(s.dropFirst(letters.count).drop { $0 == "0" })
            let nought = letters.count < s.count && rest.first?.isNumber != true
            return letters + (nought ? "0" : "") + rest
        }
        return (parts.first.map(key) ?? "", parts.count > 1 ? key(parts[1]) : nil)
    }

    private func ids(_ all: [String]) -> [Int] {
        all.map { w in
            if let n = words[w] { return n }
            let n = words.count; words[w] = n
            if w.count == 4, let y = Int(w), (1996...2099).contains(y) { years.insert(n) }
            return n
        }
    }
    private var years = Set<Int>()
    private lazy var quiet = Set(ids(["delta", "species", "prism", "star", "and", "the"]))
    /// A name as it is looked for: its words in order of their numbers, without those only one side may have.
    private func plain(_ name: [Int]) -> [Int] { let w = name.filter { !quiet.contains($0) }; return (w.isEmpty ? name : w).sorted() }

    /// Whether a name is this card's followed by words of its set, and perhaps a year.
    private func names(_ asked: [Int], _ card: [Int], in set: [[Int]]) -> Bool {
        let rest = asked.filter { !card.contains($0) && !years.contains($0) }
        guard asked.count > card.count, card.allSatisfy(asked.contains), !rest.isEmpty else { return false }
        return set.contains { s in rest.allSatisfy(s.contains) && rest.contains { !lightWords.contains($0) } }
    }

    /// 1 for the same name, 0.95 if only a word like “delta species” differs, else by how many words they share.
    private func alike(_ a: [Int], _ b: [Int]) -> Double {
        if a == b { return 1 }
        let shared = a.reduce(0) { $0 + (b.contains($1) ? 1 : 0) }
        guard shared > 0 else { return 0 }
        if plain(a) == plain(b) { return 0.95 }
        let x = Set(a), y = Set(b)
        return 0.9 * 2 * Double(x.intersection(y).count) / Double(x.count + y.count)
    }

    // MARK: Sets

    /// The part before a colon or bracket and the one inside: “Leader's Stadium (Gym Heroes)” is known as both.
    private static func parts(_ name: String) -> [String] {
        let p = name.split { "():,".contains($0) }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.count > 3 }
        return p.count > 1 ? p : []
    }
    private static let light: Set<String> = ["the", "promo", "card", "set", "pokemon", "tcg", "series", "ex", "deck", "base", "of", "to"]
    private lazy var lightWords = Set(ids(Array(Self.light)))
    private func setWords(_ name: String) -> [Int] {
        ids(Self.words(name).compactMap { w -> String? in
            switch w {
            case "and", "japanese", "jp": nil
            case "promos", "promotional": "promo"
            case "cards": "card"
            case "decks": "deck"
            default: w
            }
        })
    }
    private func scores(of name: String) -> [Double] {
        if let s = setScores[name] { return s }
        let whole = setWords(name), some = Self.parts(name).map { setWords($0) }
        func weight(_ w: some Sequence<Int>) -> Double { w.reduce(0) { $0 + (lightWords.contains($1) ? 0.3 : 1) } }
        func same(_ a: [Int], _ b: [Int]) -> Double {
            let x = Set(a), y = Set(b), both = weight(x.intersection(y))
            return both == 0 ? 0 : 2 * both / (weight(x) + weight(y))
        }
        let out: [Double] = sets.map { s in
            var full = 0.0, partly = 0.0
            for n in s.names {
                full = max(full, same(whole, n))
                for q in some { partly = max(partly, same(q, n)) }
            }
            for n in s.parts {
                partly = max(partly, same(whole, n))
                for q in some { partly = max(partly, same(q, n)) }
            }
            return max(full, 0.9 * partly)
        }
        setScores[name] = out
        return out
    }

    /// Sets that hold cards of other sets once more, under their own numbers.
    private static let special = ["world-championships-deck", "prize-pack", "burger-king", "30th-celebration", "trick-or-trade"]

    /// Names Collectr has for sets that go by another one here. It calls old Japanese sets by the English one that came of them.
    private static let called: [String: [String]] = [
        "english/me-black-star-promos": ["Mega Evolution Promos", "ME: Mega Evolution Promo"],
        "english/sv-black-star-promos": ["Scarlet & Violet Promo", "SV: Scarlet & Violet Promo Cards"],
        "english/swsh-black-star-promos": ["Sword & Shield Promo", "SWSH: Sword & Shield Promo Cards"],
        "english/sm-black-star-promos": ["Sun & Moon Promo", "SM Promos"],
        "english/xy-black-star-promos": ["XY Promos"],
        "english/bw-black-star-promos": ["Black and White Promos"],
        "english/hgss-black-star-promos": ["HGSS Promos", "HeartGold SoulSilver Promos"],
        "english/dp-black-star-promos": ["Diamond and Pearl Promos"],
        "english/nintendo-black-star-promos": ["Nintendo Promos"],
        "english/wizards-black-star-promos": ["WoTC Promo"],
        "english/expedition-base-set": ["Expedition"],
        "english/miscellaneous-promos": ["Miscellaneous Cards & Products"],
        "english/scarlet-violet-151": ["SV: 151", "151"],
        "japanese/pokemon-card-151": ["Pokemon 151"],
        "japanese/expansion-pack-base-set": ["Base Set"],
        "japanese/pokemon-jungle": ["Jungle"],
        "japanese/mystery-of-the-fossils": ["Fossil"],
        "japanese/rocket-gang": ["Team Rocket"],
        "japanese/expedition-expansion": ["Expedition"],
        "japanese/the-town-on-no-map": ["Aquapolis"],
        "japanese/adv-expansion-pack": ["EX Ruby & Sapphire"],
        "japanese/miracle-of-the-desert": ["EX Sandstorm"],
        "japanese/rulers-of-the-heavens": ["EX Dragon"],
        "japanese/magma-vs-aqua-two-ambitions": ["EX Team Magma vs Team Aqua"],
        "japanese/undone-seal": ["EX Hidden Legends"],
        "japanese/flight-of-legends": ["EX FireRed & LeafGreen"],
        "japanese/rocket-gang-strikes-back": ["EX Team Rocket Returns"],
        "japanese/clash-of-the-blue-sky": ["EX Deoxys"],
        "japanese/golden-sky-silvery-ocean": ["EX Unseen Forces"],
        "japanese/holon-research-tower": ["EX Delta Species"],
        "japanese/mirage-forest": ["EX Legend Maker"],
        "japanese/holon-phantom": ["EX Holon Phantoms"],
        "japanese/miracle-crystal": ["EX Crystal Guardians"],
        "japanese/offense-and-defense-of-the-furthest-ends": ["EX Dragon Frontiers"],
        "japanese/world-champions-pack": ["EX Power Keepers"],
        "japanese/celadon-city-gym-deck": ["Tamamushi City Gym Deck"],
        "japanese/saffron-city-gym-deck": ["Yamabuki City Gym Deck"],
        "japanese/pewter-city-gym-deck": ["Nivi City Gym Deck"],
        "japanese/cerulean-city-gym-deck": ["Hanada City Gym Deck"],
        "japanese/vermilion-city-gym-deck": ["Kuchiba City Gym Deck"],
        "japanese/cinnabar-city-gym-deck": ["Guren City Gym Deck"],
        "japanese/miscellaneous-promos": ["Unnumbered Promos"],
    ]
}
