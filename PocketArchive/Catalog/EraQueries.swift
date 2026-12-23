import Foundation

/// A series of sets as its own language released it. English and Japanese eras differ in number, names and dates, so
/// the groups come from the catalog, never from one list applied to both.
struct Era: Identifiable, Hashable {
    let id: String
    let name: String            // as the catalog names it: "スカーレット＆バイオレット", "DPt"
    let language: CatalogLanguage
    let setCount: Int
    let cardCount: Int
    let firstRelease: String?
    let lastRelease: String?

    /// English first, like everywhere else in the app.
    var title: String { EraBook.englishNames[id] ?? name }
    var subtitle: String? { title == name ? nil : name }
    var years: String? {
        guard let a = firstRelease?.prefix(4), a.count == 4 else { return nil }
        guard let b = lastRelease?.prefix(4), b.count == 4, a != b else { return String(a) }
        return "\(a)–\(b)"
    }
    /// Sets the source files under no era. They keep a page of their own instead of disappearing.
    static func otherID(_ l: CatalogLanguage) -> String { "\(l.catalog)/other-sets" }
}

/// What a kind of set is called on an era's page, in the order the groups appear. Everything the catalog holds fits one.
enum SetGroup: String, CaseIterable, Identifiable {
    case expansions = "Expansions", promos = "Promos and prizes", decks = "Decks", boxes = "Boxes", more = "Tie-ins and more"
    var id: String { rawValue }
    init(type: String?) {
        switch type {
        case "expansion", "special_expansion": self = .expansions
        case "promo", "prize": self = .promos
        case "deck": self = .decks
        case "box": self = .boxes
        default: self = .more
        }
    }
}

extension CatalogStore {
    /// Every era of a language, oldest first. Together they hold every set of that language.
    func eras(_ lang: CatalogLanguage) -> [Era] {
        once("eras \(lang.rawValue)") {
            (try? db.query("""
                SELECT era_id, era_name, COUNT(*), SUM(COALESCE(card_count, 0)), MIN(NULLIF(released, '')), MAX(NULLIF(released, '')), MIN(sort) s
                FROM sets WHERE language=? GROUP BY era_id ORDER BY era_id IS NULL, s
                """, [.text(lang.rawValue)]) { r in
                Era(id: r.string(0) ?? Era.otherID(lang), name: r.string(0) == nil ? "Other sets" : r.text(1), language: lang,
                    setCount: r.int(2) ?? 0, cardCount: r.int(3) ?? 0, firstRelease: r.string(4), lastRelease: r.string(5))
            }) ?? []
        }
    }

    func era(_ id: String) -> Era? { CatalogLanguage.allCases.flatMap { eras($0) }.first { $0.id == id } }

    /// An era's sets, oldest first.
    func sets(era id: String) -> [CardSet] {
        if let lang = CatalogLanguage.allCases.first(where: { Era.otherID($0) == id }) { return sets(language: lang).filter { $0.eraID == nil } }
        return (try? db.query("SELECT \(Self.setCols) FROM sets WHERE era_id=? ORDER BY sort", [.text(id)], map: mapSet)) ?? []
    }

    /// The official logo that stands for an era, or the two of its twin opening sets: chosen in EraBook, or, for an era
    /// this build doesn't know yet, the logo of its first expansion. Always pictures from the installed pack.
    func eraLogoURLs(_ id: String) -> [URL] {
        let chosen = (EraBook.logoSets[id] ?? []).compactMap { setLogoURL($0) }
        if !chosen.isEmpty { return chosen }
        let all = sets(era: id)
        for s in all.filter({ SetGroup(type: $0.type) == .expansions }) + all { if let url = setLogoURL(s.id) { return [url] } }
        return []
    }

    /// The card whose colours light an era's tile and page: the best one of its newest expansion that has pictures.
    func eraCard(_ id: String) -> Card? {
        let found: [Card] = once("era card \(id)") {
            let all = Array(sets(era: id).reversed())
            for s in all.filter({ SetGroup(type: $0.type) == .expansions }) + all {
                if let c = highlights(set: s.id, limit: 1).first { return [c] }
            }
            return []
        }
        return found.first
    }

    /// The sets the source publishes a logo for.
    func setsWithLogo() -> Set<String> {
        guard !isFixture else { return [] }
        return once("sets with a logo") { Set((try? db.query("SELECT set_id FROM set_info WHERE logo_file IS NOT NULL") { $0.text(0) }) ?? []) }
    }
}
