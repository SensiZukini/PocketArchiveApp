import Foundation

// Discovery data added by pipeline/enrich_catalog.py. Every query returns empty on an older catalog
// that lacks the tables, so an un-updated pack degrades to "not available" instead of crashing.

struct ArtistInfo: Identifiable, Hashable {
    let id: String
    let name: String
    let cardCount: Int
    let firstYear: String?
    let lastYear: String?
    let coverCardID: String?
    var years: String? {
        guard let f = firstYear else { return lastYear }
        if let l = lastYear, l != f { return "\(f)–\(l)" }
        return f
    }
}

struct CameoSpecies: Identifiable, Hashable { var id: Int { dex }; let dex: Int; let name: String; let cardCount: Int }

struct PieceGroup: Identifiable, Hashable {
    let id: String          // group key
    let format: String
    let cardIDs: [String]   // in position order
    /// The format as it is printed on the cards.
    var label: String { switch format { case "legend": "LEGEND"; case "v_union": "V-UNION"; default: format.asLabel } }
}

struct CardLink: Hashable { let kind: String; let otherID: String; let differs: [String] }

/// Another card with the same illustration, and what the source documents about how the two belong together.
struct Printing: Identifiable, Hashable {
    enum Kind: Int {
        case original, reprint, parallel, counterpart, same
        init(_ link: String) {
            switch link { case "reprint_of": self = .original; case "reprint": self = .reprint; case "parallel": self = .parallel; case "counterpart": self = .counterpart; default: self = .same }
        }
    }
    let card: Card
    let kind: Kind
    let differs: [String]
    let sameArtwork: Bool
    var id: String { card.id }
    var label: String {
        switch kind {
        case .original: "Original printing"; case .reprint: "Reprint"; case .parallel: "Parallel version"
        case .counterpart: "\(card.language.label) print"; case .same: "Same artwork"
        }
    }
    /// "Differs in rarity mark and number", as documented; nil where nothing is.
    var differsText: String? {
        differs.isEmpty ? nil : "Differs in " + differs.map { $0.replacingOccurrences(of: "_", with: " ") }.formatted(.list(type: .and))
    }
}

struct Distribution: Identifiable, Hashable {
    let id: String
    let name: String
    let category: String
    let seriesID: String?
    let description: String?
    let firstSort: String?
    let cardCount: Int
    var year: String? { firstSort.map { String($0.prefix(4)) } }
}

struct CuratedCollection: Identifiable, Hashable { let id: String; let title: String; let description: String; let coverage: String; let count: Int }
struct CollectionItem: Identifiable, Hashable { var id: String { cardID + "#" + (variantID ?? "") + section }; let section: String; let cardID: String; let variantID: String?; let note: String? }
struct Tag: Identifiable, Hashable { let id: String; let group: String; let label: String; let precision: Double?; let cardCount: Int }
struct PaletteSwatch: Hashable { let hex: String; let weight: Double }
struct VocabEntry: Hashable { let label: String; let tell: String? }
struct MarketIDs: Hashable { let tcgplayer: Int?; let cardmarket: Int? }
struct VocabItem: Identifiable, Hashable { let id: String; let entry: VocabEntry }
struct CategoryCount: Identifiable, Hashable { let id: String; let label: String; let count: Int }
struct ErrorCard: Identifiable, Hashable { var id: String { card.id }; let card: Card; let errors: [String] }
struct YearCount: Identifiable, Hashable { var id: String { year }; let year: String; let sets: Int; let cards: Int }

extension CatalogStore {
    private func langsSQL(_ scope: LanguageScope) -> String { scope.languages.map { "'\($0.rawValue)'" }.joined(separator: ",") }
    private static let discoveryCols = "c.id, c.set_id, c.language, c.name, c.english_name, c.number, c.rarity, c.card_type, c.credit, c.painting_id, c.default_variant, c.image_id, c.image_variant, c.image_exact"

    func hasTable(_ name: String) -> Bool {
        ((try? db.query("SELECT 1 FROM sqlite_master WHERE type='table' AND name=?", [.text(name)]) { _ in 1 }) ?? []).isEmpty == false
    }

    /// Cards by a SQL fragment selecting card ids (`ids` must yield one column named id-compatible), keeping `order`.
    func cardsWhere(_ sqlTail: String, _ params: [SQLiteDB.Value]) -> [Card] {
        (try? db.query("SELECT \(Self.discoveryCols) FROM cards c JOIN sets s ON s.id=c.set_id \(sqlTail)", params) { r in
            Card(id: r.text(0), setID: r.text(1), language: CatalogLanguage(rawValue: r.text(2)) ?? .en, name: r.text(3), englishName: r.text(4),
                 number: r.string(5), rarity: r.string(6), cardType: r.string(7), credit: r.string(8), paintingID: r.string(9),
                 defaultVariant: r.string(10), imageID: r.string(11), imageVariant: r.string(12), imageExact: r.int(13) == 1)
        }) ?? []
    }

    // MARK: Featured / home
    /// A stable daily selection of showcase cards with exact pictures (rare illustration-type rarities first).
    func featured(scope: LanguageScope, day: Int, count: Int = 8) -> [Card] {
        once("featured \(scope.rawValue) \(day) \(count)") { cardsWhere("""
            WHERE c.image_exact=1 AND s.language IN (\(langsSQL(scope))) AND (c.rarity LIKE '%Illustration%' OR c.rarity LIKE '%Secret%' OR c.rarity LIKE '%Special Art%' OR c.rarity LIKE '%Hyper%')
            ORDER BY ((c.rowid + ?) * 1103515245) % 2147483647 LIMIT ?
            """, [.int(day), .int(count)]) }
    }

    func latestSets(scope: LanguageScope, limit: Int = 12) -> [CardSet] {
        let ids = (try? db.query("SELECT id FROM sets WHERE language IN (\(langsSQL(scope))) AND released != '' ORDER BY released DESC LIMIT ?", [.int(limit)]) { $0.text(0) }) ?? []
        return ids.compactMap { set($0) }
    }

    // MARK: Set marks and info
    func setLogoURL(_ setID: String) -> URL? {
        guard let url = markURL(setID, column: "logo_file") else { return nil }
        let holder = EraBook.logoHolder(of: setID, file: url.deletingPathExtension().lastPathComponent)
        return holder == setID ? url : markURL(holder, column: "logo_file")
    }
    func setSymbolURL(_ setID: String) -> URL? { markURL(setID, column: "symbol_file") }
    private func markURL(_ setID: String, column: String) -> URL? {
        guard !isFixture, let rel = (try? db.query("SELECT \(column) FROM set_info WHERE set_id=?", [.text(setID)]) { $0.string(0) })?.first ?? nil else { return nil }
        return rootURL.appendingPathComponent(rel)
    }
    func setDescription(_ setID: String) -> String? {
        (try? db.query("SELECT description FROM set_info WHERE set_id=?", [.text(setID)]) { $0.string(0) })?.first ?? nil
    }

    // MARK: Artists
    func artistDirectory(scope: LanguageScope) -> [ArtistInfo] {
        once("artists \(scope.rawValue)") { (try? db.query("""
            SELECT a.id, a.name, COUNT(*), MIN(c.released_sort), MAX(c.released_sort),
                   (SELECT c2.id FROM card_artists x JOIN cards c2 ON c2.id=x.card_id JOIN sets s2 ON s2.id=c2.set_id
                    WHERE x.artist_id=a.id AND c2.image_exact=1 AND s2.language IN (\(langsSQL(scope))) ORDER BY c2.released_sort DESC LIMIT 1)
            FROM artists a JOIN card_artists ca ON ca.artist_id=a.id JOIN cards c ON c.id=ca.card_id JOIN sets s ON s.id=c.set_id
            WHERE s.language IN (\(langsSQL(scope))) GROUP BY a.id ORDER BY COUNT(*) DESC
            """) { ArtistInfo(id: $0.text(0), name: $0.text(1), cardCount: $0.int(2) ?? 0, firstYear: $0.string(3).map { String($0.prefix(4)) },
                              lastYear: $0.string(4).map { String($0.prefix(4)) }, coverCardID: $0.string(5)) }) ?? [] }
    }
    func artist(_ id: String) -> ArtistInfo? {
        (try? db.query("SELECT a.id, a.name, i.card_count, i.first_sort, i.last_sort, i.cover_card FROM artists a LEFT JOIN artist_info i ON i.id=a.id WHERE a.id=?", [.text(id)]) {
            ArtistInfo(id: $0.text(0), name: $0.text(1), cardCount: $0.int(2) ?? 0, firstYear: $0.string(3).map { String($0.prefix(4)) },
                       lastYear: $0.string(4).map { String($0.prefix(4)) }, coverCardID: $0.string(5))
        })?.first
    }
    func artists(ofCard id: String) -> [ArtistInfo] {
        (try? db.query("SELECT a.id, a.name FROM card_artists ca JOIN artists a ON a.id=ca.artist_id WHERE ca.card_id=?", [.text(id)]) {
            ArtistInfo(id: $0.text(0), name: $0.text(1), cardCount: 0, firstYear: nil, lastYear: nil, coverCardID: nil)
        }) ?? []
    }

    // MARK: Cameos
    func cameoSpecies(scope: LanguageScope) -> [CameoSpecies] {
        (try? db.query("""
            SELECT m.dex, sp.name_en, COUNT(DISTINCT m.card_id) FROM cameos m JOIN species sp ON sp.dex=m.dex
            JOIN cards c ON c.id=m.card_id JOIN sets s ON s.id=c.set_id WHERE s.language IN (\(langsSQL(scope)))
            GROUP BY m.dex ORDER BY m.dex
            """) { CameoSpecies(dex: $0.int(0) ?? 0, name: $0.text(1), cardCount: $0.int(2) ?? 0) }) ?? []
    }
    func cameoCards(dex: Int, scope: LanguageScope) -> [Card] {
        cardsWhere("JOIN cameos m ON m.card_id=c.id WHERE m.dex=? AND s.language IN (\(langsSQL(scope))) ORDER BY c.released_sort", [.int(dex)])
    }
    func cameos(onCard id: String) -> [Species] {
        let dexes = (try? db.query("SELECT dex FROM cameos WHERE card_id=? ORDER BY dex", [.text(id)]) { $0.int(0) ?? 0 }) ?? []
        return dexes.compactMap { species($0) }
    }

    // MARK: Connecting (cards printed in pieces)
    func pieceGroups(scope: LanguageScope) -> [PieceGroup] {
        let rows = (try? db.query("""
            SELECT p.group_key, p.format, p.card_id FROM pieces p JOIN cards c ON c.id=p.card_id JOIN sets s ON s.id=c.set_id
            WHERE s.language IN (\(langsSQL(scope))) ORDER BY c.released_sort, p.group_key, p.position
            """) { ($0.text(0), $0.text(1), $0.text(2)) }) ?? []
        var order: [String] = []; var map: [String: PieceGroup] = [:]
        for (k, f, c) in rows {
            if map[k] == nil { order.append(k); map[k] = PieceGroup(id: k, format: f, cardIDs: []) }
            map[k] = PieceGroup(id: k, format: f, cardIDs: map[k]!.cardIDs + [c])
        }
        return order.compactMap { map[$0] }
    }
    func pieceGroup(containing cardID: String) -> PieceGroup? {
        guard let key = (try? db.query("SELECT group_key, format FROM pieces WHERE card_id=?", [.text(cardID)]) { ($0.text(0), $0.text(1)) })?.first else { return nil }
        let ids = (try? db.query("SELECT card_id FROM pieces WHERE group_key=? ORDER BY position", [.text(key.0)]) { $0.text(0) }) ?? []
        return PieceGroup(id: key.0, format: key.1, cardIDs: ids)
    }

    // MARK: Family tree
    func links(card id: String) -> [CardLink] {
        (try? db.query("SELECT kind, other_id, differs FROM card_links WHERE card_id=?", [.text(id)]) {
            CardLink(kind: $0.text(0), otherID: $0.text(1), differs: ($0.string(2) ?? "").split(separator: ",").map(String.init))
        }) ?? []
    }

    /// Every other card with exactly this illustration, and how each relates to this one: the original first, then by date.
    func printings(like card: Card, documented: Bool = true) -> [Printing] {
        var kinds: [String: CardLink] = [:]
        for l in documented ? links(card: card.id) : [] where kinds[l.otherID].map({ Printing.Kind($0.kind).rawValue > Printing.Kind(l.kind).rawValue }) ?? true { kinds[l.otherID] = l }
        var others = card.paintingID.map { cardsWhere("WHERE c.painting_id=? ORDER BY c.released_sort, s.language, c.sort", [.text($0)]) } ?? []
        let known = Set(others.map(\.id))
        others += cards(ids: kinds.keys.filter { !known.contains($0) }.sorted())
        return others.filter { $0.id != card.id }.map { c in
            Printing(card: c, kind: kinds[c.id].map { Printing.Kind($0.kind) } ?? .same, differs: kinds[c.id]?.differs ?? [], sameArtwork: c.paintingID != nil && c.paintingID == card.paintingID)
        }
        .enumerated().sorted { ($0.element.kind.rawValue, $0.offset) < ($1.element.kind.rawValue, $1.offset) }.map(\.element)
    }

    // MARK: History museum
    func distributions(category: String? = nil, series: String? = nil) -> [Distribution] {
        var conds: [String] = []; var p: [SQLiteDB.Value] = []
        if let category { conds.append("d.category=?"); p.append(.text(category)) }
        if let series { conds.append("d.series_id=?"); p.append(.text(series)) }
        let w = conds.isEmpty ? "" : "WHERE " + conds.joined(separator: " AND ")
        return (try? db.query("""
            SELECT d.id, d.name, d.category, d.series_id, d.description, d.first_sort,
                   (SELECT COUNT(DISTINCT card_id) FROM variant_distributions v WHERE v.distribution_id=d.id)
            FROM distributions d \(w) ORDER BY d.first_sort DESC
            """, p) { Distribution(id: $0.text(0), name: $0.text(1), category: $0.text(2), seriesID: $0.string(3), description: $0.string(4),
                                  firstSort: $0.string(5), cardCount: $0.int(6) ?? 0) }) ?? []
    }
    func distribution(_ id: String) -> Distribution? { distributions().first { $0.id == id } }
    func distributionCategories() -> [CategoryCount] {
        (try? db.query("SELECT d.category, COALESCE(v.label, d.category), COUNT(*) FROM distributions d LEFT JOIN vocab v ON v.kind='distribution' AND v.id=d.category GROUP BY d.category ORDER BY COUNT(*) DESC") {
            CategoryCount(id: $0.text(0), label: $0.text(1), count: $0.int(2) ?? 0)
        }) ?? []
    }
    func distributionCards(_ id: String) -> [Card] {
        cardsWhere("WHERE c.id IN (SELECT card_id FROM variant_distributions WHERE distribution_id=?) ORDER BY c.released_sort", [.text(id)])
    }
    func distributions(ofCard id: String) -> [Distribution] {
        let ids = (try? db.query("SELECT DISTINCT distribution_id FROM variant_distributions WHERE card_id=?", [.text(id)]) { $0.text(0) }) ?? []
        let all = distributions()
        return ids.compactMap { i in all.first { $0.id == i } }
    }
    func curatedCollections() -> [CuratedCollection] {
        (try? db.query("SELECT c.id, c.title, c.description, c.coverage, (SELECT COUNT(*) FROM collection_items i WHERE i.collection_id=c.id) FROM collections c ORDER BY c.sort") {
            CuratedCollection(id: $0.text(0), title: $0.text(1), description: $0.text(2), coverage: $0.text(3), count: $0.int(4) ?? 0)
        }) ?? []
    }
    func collectionItems(_ id: String) -> [CollectionItem] {
        (try? db.query("SELECT section, card_id, variant_id, note FROM collection_items WHERE collection_id=? ORDER BY sort", [.text(id)]) {
            CollectionItem(section: $0.text(0), cardID: $0.text(1), variantID: $0.string(2), note: $0.string(3))
        }) ?? []
    }
    func timeline(scope: LanguageScope) -> [YearCount] {
        (try? db.query("""
            SELECT SUBSTR(s.released,1,4) y, COUNT(DISTINCT s.id), SUM(s.card_count) FROM sets s
            WHERE s.language IN (\(langsSQL(scope))) AND LENGTH(s.released) >= 4 GROUP BY y ORDER BY y
            """) { YearCount(year: $0.text(0), sets: $0.int(1) ?? 0, cards: $0.int(2) ?? 0) }) ?? []
    }
    func sets(year: String, scope: LanguageScope) -> [CardSet] {
        let ids = (try? db.query("SELECT id FROM sets WHERE SUBSTR(released,1,4)=? AND language IN (\(langsSQL(scope))) ORDER BY released", [.text(year)]) { $0.text(0) }) ?? []
        return ids.compactMap { set($0) }
    }
    func errorCards(scope: LanguageScope) -> [ErrorCard] {
        let rows = (try? db.query("SELECT card_id, error_states FROM card_info WHERE error_states IS NOT NULL") { ($0.text(0), $0.text(1)) }) ?? []
        let errs = Dictionary(rows, uniquingKeysWith: { a, _ in a })
        return cards(ids: Array(errs.keys)).filter { scope.includes($0.language) }
            .map { ErrorCard(card: $0, errors: (errs[$0.id] ?? "").split(separator: ",").map { vocab("errorState", String($0))?.label ?? String($0) }) }
    }
    func cardDescription(_ id: String) -> String? {
        (try? db.query("SELECT description FROM card_info WHERE card_id=?", [.text(id)]) { $0.string(0) })?.first ?? nil
    }

    // MARK: Vocabulary
    func vocab(_ kind: String, _ id: String) -> VocabEntry? {
        (try? db.query("SELECT label, tell FROM vocab WHERE kind=? AND id=?", [.text(kind), .text(id)]) { VocabEntry(label: $0.text(0), tell: $0.string(1)) })?.first
    }
    func vocabulary(_ kind: String) -> [VocabItem] {
        (try? db.query("SELECT id, label, tell FROM vocab WHERE kind=? ORDER BY label", [.text(kind)]) { VocabItem(id: $0.text(0), entry: VocabEntry(label: $0.text(1), tell: $0.string(2))) }) ?? []
    }
    /// Cards that have a variant with this finish/stamp value, for the finish comparison.
    func cards(variantField field: String, value: String, scope: LanguageScope, limit: Int = 60) -> [Card] {
        guard ["finish", "stamp", "edition"].contains(field) else { return [] }
        return cardsWhere("WHERE c.image_exact=1 AND s.language IN (\(langsSQL(scope))) AND c.id IN (SELECT card_id FROM variants WHERE \(field)=?) ORDER BY c.released_sort DESC LIMIT ?", [.text(value), .int(limit)])
    }

    // MARK: Markets
    func marketIDs(card: String, variant: String?) -> MarketIDs? {
        (try? db.query("SELECT tcgplayer, cardmarket FROM market_ids WHERE card_id=? AND (variant_id=? OR ? IS NULL) LIMIT 1",
                       [.text(card), variant.map { .text($0) } ?? .null, variant.map { .text($0) } ?? .null]) { MarketIDs(tcgplayer: $0.int(0), cardmarket: $0.int(1)) })?.first
    }

    // MARK: Visual discovery
    func similar(to id: String, limit: Int = 12) -> [Card] {
        cardsWhere("JOIN similar x ON x.other_id=c.id WHERE x.card_id=? ORDER BY x.rank LIMIT ?", [.text(id), .int(limit)])
    }
    func palette(card id: String) -> [PaletteSwatch] {
        (try? db.query("SELECT rgb, weight FROM palettes WHERE card_id=? ORDER BY rank", [.text(id)]) { PaletteSwatch(hex: $0.text(0), weight: $0.double(1) ?? 0) }) ?? []
    }
    func cards(color: String, scope: LanguageScope, limit: Int = 120) -> [Card] {
        cardsWhere("JOIN card_colors k ON k.card_id=c.id WHERE k.color=? AND s.language IN (\(langsSQL(scope))) ORDER BY k.weight DESC LIMIT ?", [.text(color), .int(limit)])
    }
    func tags() -> [Tag] {
        (try? db.query("SELECT t.tag, t.grp, t.label, t.precision, (SELECT COUNT(*) FROM card_tags x WHERE x.tag=t.tag) FROM tag_info t WHERE t.reviewed=1 ORDER BY t.grp, t.label") {
            Tag(id: $0.text(0), group: $0.text(1), label: $0.text(2), precision: $0.double(3), cardCount: $0.int(4) ?? 0)
        }) ?? []
    }
    func cards(tag: String, scope: LanguageScope, limit: Int = 150) -> [Card] {
        cardsWhere("JOIN card_tags t ON t.card_id=c.id WHERE t.tag=? AND s.language IN (\(langsSQL(scope))) ORDER BY t.score DESC LIMIT ?", [.text(tag), .int(limit)])
    }
    func tags(card id: String) -> [Tag] {
        (try? db.query("SELECT t.tag, i.grp, i.label, i.precision FROM card_tags t JOIN tag_info i ON i.tag=t.tag WHERE t.card_id=? AND i.reviewed=1 ORDER BY t.score DESC", [.text(id)]) {
            Tag(id: $0.text(0), group: $0.text(1), label: $0.text(2), precision: $0.double(3), cardCount: 0)
        }) ?? []
    }

    // MARK: Master sets and statistics
    func cardCount(set id: String) -> Int {
        (try? db.query("SELECT COUNT(*) FROM cards WHERE set_id=?", [.text(id)]) { $0.int(0) ?? 0 })?.first ?? 0
    }
    func setIDs(ofCards ids: [String]) -> [String: String] {
        Dictionary(cards(ids: ids).map { ($0.id, $0.setID) }, uniquingKeysWith: { a, _ in a })
    }
}
