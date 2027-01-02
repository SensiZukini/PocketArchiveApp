import Foundation

/// What a card prints: HP, abilities, attacks, trainer text, rules, weakness, flavour text. Packs since 2026-12-23 carry it.
struct CardText: Decodable, Equatable {
    struct Ability: Decodable, Equatable { let label: String?; let name: String; let text: String }
    struct Attack: Decodable, Equatable { let label: String?; let cost: [String]; let name: String; let damage: String; let text: String }
    struct Rule: Decodable, Equatable { let label: String?; let text: String }
    struct Matchup: Decodable, Equatable { let type: String; let value: String }

    var hp: Int?                 // its own column in the catalog
    let kind: String             // pokemon, trainer, energy
    let subtype: String?         // Supporter, Item, Basic Energy
    let stage: String?
    let evolvesFrom: String?
    let level: Int?
    let types: [String]?
    let markers: [String]?       // Team Rocket, Tera, TAG TEAM
    let abilities: [Ability]?
    let attacks: [Attack]?
    let effect: [String]?        // trainer and energy cards, one paragraph each
    let rules: [Rule]?
    let weakness: [Matchup]?
    let resistance: [Matchup]?
    let retreat: Int?
    let flavor: String?

    /// "Stage 2 · Evolves from Charmeleon · LV. 76"
    var headline: String {
        [stage ?? subtype, evolvesFrom.map { "Evolves from \($0)" }, level.map { "LV. \($0)" }].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Card text with its energy signs, "Attach a {Fire} Energy", cut into words and signs.
enum CardTextPiece: Equatable {
    case words(String), energy(Energy)

    var spoken: String { switch self { case .words(let w): w; case .energy(let e): e.printedName } }

    static func pieces(_ raw: String) -> [CardTextPiece] {
        var out: [CardTextPiece] = [], words = "", rest = Substring(raw)
        while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
            words += rest[..<open]
            let name = String(rest[rest.index(after: open)..<close])
            if let e = Energy(printed: name) {
                if !words.isEmpty { out.append(.words(words)); words = "" }
                out.append(.energy(e))
            } else { words += name }
            rest = rest[rest.index(after: close)...]
        }
        words += rest
        if !words.isEmpty { out.append(.words(words)) }
        return out
    }
}

extension Energy {
    /// The energy types as cards and the card text name them.
    init?(printed name: String) {
        switch name {
        case "Fire", "R": self = .fire
        case "Water", "W": self = .water
        case "Grass", "G": self = .grass
        case "Lightning", "L": self = .electric
        case "Psychic", "P": self = .psychic
        case "Fighting", "F": self = .fighting
        case "Darkness", "D": self = .dark
        case "Metal", "M": self = .steel
        case "Fairy", "Y": self = .fairy
        case "Dragon", "N": self = .dragon
        case "Colorless", "C": self = .normal
        default: return nil
        }
    }
    /// The TCG's own word for it, for VoiceOver.
    var printedName: String {
        switch self { case .electric: "Lightning"; case .dark: "Darkness"; case .steel: "Metal"; case .normal: "Colorless"; default: title }
    }
}

/// One card's text in one language, and how sure the source is of it.
struct PrintedText: Identifiable, Equatable {
    let cardID: String           // a Japanese card can also show the text of its English print
    let language: CatalogLanguage
    let text: CardText
    let checked: Bool            // read off the card's picture, not only copied from a card list
    var id: String { cardID }
}

extension CatalogStore {
    /// The hit points on a card, where the pack knows them.
    func hp(_ card: Card) -> Int? {
        guard once("has-card-text", { hasTable("card_text") }) else { return nil }
        return (try? db.query("SELECT hp FROM card_text WHERE card_id=?", [.text(card.id)]) { $0.int(0) })?.first ?? nil
    }

    /// The card's text, English first. A Japanese card adds the text of the same card's English print, where there is one.
    /// Whether anything is known about what the card prints, without reading it.
    func hasText(_ card: Card) -> Bool {
        guard once("has-card-text", { hasTable("card_text") }) else { return false }
        return !((try? db.query("SELECT 1 FROM card_text WHERE card_id=?1 UNION ALL SELECT 1 FROM card_links l JOIN card_text t ON t.card_id=l.other_id WHERE l.card_id=?1 AND l.kind='counterpart' LIMIT 1", [.text(card.id)]) { _ in 1 }) ?? []).isEmpty
    }

    func printedText(_ card: Card) -> [PrintedText] {
        guard once("has-card-text", { hasTable("card_text") }) else { return [] }
        var ids: [(String, CatalogLanguage)] = [(card.id, card.language)]
        if card.language == .ja {
            let english = (try? db.query("""
                SELECT l.other_id FROM card_links l JOIN card_text t ON t.card_id=l.other_id JOIN cards c ON c.id=l.other_id
                WHERE l.card_id=? AND l.kind='counterpart' AND c.language='en' ORDER BY c.released_sort LIMIT 1
                """, [.text(card.id)]) { $0.text(0) })?.first
            if let english { ids.insert((english, .en), at: 0) }
        }
        return ids.compactMap { id, language in
            (try? db.query("SELECT hp, checked, body FROM card_text WHERE card_id=?", [.text(id)]) { r -> PrintedText? in
                guard var t = try? JSONDecoder().decode(CardText.self, from: Data(r.text(2).utf8)) else { return nil }
                t.hp = r.int(0)
                return PrintedText(cardID: id, language: language, text: t, checked: r.text(1) != "source")
            })?.first ?? nil
        }
    }
}
