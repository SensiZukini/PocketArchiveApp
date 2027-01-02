import Foundation

/// Read-only access to the installed catalog (or the bundled fixture in UI-test mode).
final class CatalogStore: @unchecked Sendable {
    let db: SQLiteDB
    let rootURL: URL          // folder holding catalog.sqlite and images/
    let isFixture: Bool
    let meta: [String: String]
    let energyCache = NSCache<NSString, NSString>()   // card id -> type that colors it (Energy.swift)
    /// What is known about the illustrations (ArtStore.swift): from the catalog itself, or else from the file that comes with the app.
    private(set) var knowsArtwork = false

    init(root: URL, artwork: URL? = Bundle.main.url(forResource: "artwork", withExtension: "sqlite")) throws {
        rootURL = root
        db = try SQLiteDB(readOnly: root.appendingPathComponent("catalog.sqlite"))
        let pairs = try db.query("SELECT key, value FROM meta") { ($0.text(0), $0.text(1)) }
        meta = Dictionary(pairs, uniquingKeysWith: { a, _ in a })
        isFixture = meta["fixture"] == "1"
        knowsArtwork = hasTable("arts")
        if !knowsArtwork, let artwork { knowsArtwork = (try? db.attach(artwork, as: "artwork")) != nil }
    }

    // MARK: Kept answers
    let progressLock = NSLock()
    var lastProgress: (owned: Owned, counting: Counting, sets: [SetProgress])?   // VersionQueries.swift
    let versionLock = NSLock()
    var knownVersions: [String: [CardVersion]] = [:], knownSets: [String: [KindCount]] = [:]   // VersionQueries.swift
    private let keptLock = NSLock()
    private var kept: [String: Any] = [:]
    /// An open catalog never changes, so the answer to a query over all of its cards is worked out once.
    func once<T>(_ key: String, _ make: () -> T) -> T {
        // First whether there is an answer at all: a missing one, read as an optional `T`, would count as the answer "nothing".
        keptLock.lock(); let known = kept[key]; keptLock.unlock()
        if let known, let hit = known as? T { return hit }
        let made = make()
        keptLock.lock(); kept[key] = made; keptLock.unlock()
        return made
    }

    // MARK: Gates
    func gates() -> [Gate] {
        (try? db.query("SELECT section, enabled, reason, evidence FROM gates ORDER BY section") {
            Gate(section: $0.text(0), enabled: $0.int(1) == 1, reason: $0.text(2), evidence: $0.text(3))
        }) ?? []
    }

    // MARK: Sets (eras: EraQueries.swift)
    static let setCols = "id, language, name, english_name, era_id, era_name, type, printed_total, card_count, released, code"
    func mapSet(_ r: SQLiteDB.Row) -> CardSet {
        CardSet(id: r.text(0), language: CatalogLanguage(rawValue: r.text(1)) ?? .en, name: r.text(2), englishName: r.text(3),
                eraID: r.string(4), eraName: r.string(5), type: r.string(6), printedTotal: r.int(7), cardCount: r.int(8),
                released: r.text(9), code: r.string(10))
    }

    func sets(language: CatalogLanguage) -> [CardSet] {
        (try? db.query("SELECT \(Self.setCols) FROM sets WHERE language=? ORDER BY sort", [.text(language.rawValue)], map: mapSet)) ?? []
    }

    func set(_ id: String) -> CardSet? {
        try? db.query("SELECT \(Self.setCols) FROM sets WHERE id=?", [.text(id)], map: mapSet).first
    }

    /// A set in a few letters: its code, or its English name where it has none.
    func setMark(_ id: String) -> String? {
        once("set-marks") {
            Dictionary((try? db.query("SELECT id, COALESCE(NULLIF(code, ''), english_name) FROM sets") { ($0.text(0), $0.text(1)) }) ?? [], uniquingKeysWith: { a, _ in a })
        }[id]
    }
    /// The same for a card whose name is still a secret: a set called "Trainer Kit Pikachu" would tell it, so its era stands in.
    func secretMark(_ card: Card) -> String? {
        guard let mark = setMark(card.setID) else { return nil }
        let words = card.title.components(separatedBy: CharacterSet.letters.inverted).filter { $0.count > 3 }
        return words.contains { mark.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil } ? set(card.setID)?.eraName : mark
    }
    /// Which card it is, short: "BS · 4/102".
    func place(_ card: Card, secret: Bool = false) -> String {
        [secret ? secretMark(card) : setMark(card.setID), card.number].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Cards
    /// Credits in the catalog that aren't to count as illustrators (the owner's decision of January 2, 2027): four handles, each with
    /// one promotional card. The cards stay.
    static let notIllustrators: Set<String> = ["11_natto", "konoha_miqo", "nijimaarc", "yuta2924"]
    static let notIllustratorsSQL = notIllustrators.sorted().map { "'\($0)'" }.joined(separator: ",")
    /// Who a card says painted it.
    static func credit(_ name: String?) -> String? { name.flatMap { notIllustrators.contains($0) ? nil : $0 } }

    private static let cardCols = "c.id, c.set_id, c.language, c.name, c.english_name, c.number, c.rarity, c.card_type, c.credit, c.painting_id, c.default_variant, c.image_id, c.image_variant, c.image_exact"
    private func mapCard(_ r: SQLiteDB.Row) -> Card {
        Card(id: r.text(0), setID: r.text(1), language: CatalogLanguage(rawValue: r.text(2)) ?? .en, name: r.text(3), englishName: r.text(4),
             number: r.string(5), rarity: r.string(6), cardType: r.string(7), credit: Self.credit(r.string(8)), paintingID: r.string(9),
             defaultVariant: r.string(10), imageID: r.string(11), imageVariant: r.string(12), imageExact: r.int(13) == 1)
    }

    func cards(inSet id: String, limit: Int = 2000, offset: Int = 0) -> [Card] {
        (try? db.query("SELECT \(Self.cardCols) FROM cards c WHERE c.set_id=? ORDER BY c.sort LIMIT ? OFFSET ?",
                       [.text(id), .int(limit), .int(offset)], map: mapCard)) ?? []
    }

    func card(_ id: String) -> Card? { cards(ids: [id]).first }

    private let shelfLock = NSLock()
    private var shelf: [String: Card] = [:]
    static let shelfRoom = 20_000

    /// Cards by their id, in the order asked for, each once. They are remembered: a page with a whole collection on it asks for
    /// the same thousands every time it is drawn.
    func cards(ids: [String]) -> [Card] {
        guard !ids.isEmpty else { return [] }
        var found: [String: Card] = [:], missing: [String] = [], order: [String] = [], seen = Set<String>()
        shelfLock.lock()
        for id in ids where seen.insert(id).inserted {
            order.append(id)
            if let c = shelf[id] { found[id] = c } else { missing.append(id) }
        }
        shelfLock.unlock()
        if !missing.isEmpty {
            var fresh: [Card] = []
            for i in stride(from: 0, to: missing.count, by: 500) {
                let chunk = missing[i..<min(i + 500, missing.count)]
                let marks = Array(repeating: "?", count: chunk.count).joined(separator: ",")
                fresh += (try? db.query("SELECT \(Self.cardCols) FROM cards c WHERE c.id IN (\(marks))", chunk.map { .text($0) }, map: mapCard)) ?? []
            }
            for c in fresh { found[c.id] = c }
            shelfLock.lock()
            if shelf.count + fresh.count > Self.shelfRoom { shelf = [:] }
            for c in fresh { shelf[c.id] = c }
            shelfLock.unlock()
        }
        return order.compactMap { found[$0] }
    }

    func cards(species dex: Int, scope: LanguageScope) -> [Card] {
        let langs = scope.languages.map { "'\($0.rawValue)'" }.joined(separator: ",")
        return (try? db.query("""
            SELECT \(Self.cardCols) FROM card_species cs JOIN cards c ON c.id=cs.card_id JOIN sets s ON s.id=c.set_id
            WHERE cs.dex=? AND s.language IN (\(langs)) ORDER BY c.released_sort
            """, [.int(dex)], map: mapCard)) ?? []
    }

    func cards(artist: String, scope: LanguageScope) -> [Card] {
        let langs = scope.languages.map { "'\($0.rawValue)'" }.joined(separator: ",")
        return (try? db.query("""
            SELECT \(Self.cardCols) FROM card_artists ca JOIN cards c ON c.id=ca.card_id JOIN sets s ON s.id=c.set_id
            WHERE ca.artist_id=? AND s.language IN (\(langs)) ORDER BY c.released_sort
            """, [.text(artist)], map: mapCard)) ?? []
    }

    /// Every card sharing a verified painting id (same artwork), across languages.
    func cards(painting: String) -> [Card] {
        (try? db.query("SELECT \(Self.cardCols) FROM cards c WHERE c.painting_id=? ORDER BY c.released_sort", [.text(painting)], map: mapCard)) ?? []
    }

    /// Painting ids of the given cards (artwork-mode ownership: any printing of the artwork counts).
    func paintingIDs(cardIDs: Set<String>) -> Set<String> {
        var out = Set<String>()
        let ids = Array(cardIDs)
        for i in stride(from: 0, to: ids.count, by: 500) {   // stay under SQLite's bound-parameter limit
            let chunk = ids[i..<min(i + 500, ids.count)]
            let marks = chunk.map { _ in "?" }.joined(separator: ",")
            let rows = (try? db.query("SELECT DISTINCT painting_id FROM cards WHERE painting_id IS NOT NULL AND id IN (\(marks))",
                                      chunk.map { .text($0) }) { $0.string(0) }) ?? []
            out.formUnion(rows.compactMap { $0 })
        }
        return out
    }

    /// Cards of a query that names its tables: "cards c JOIN …".
    func read(_ from: String, _ values: [SQLiteDB.Value]) -> [Card] {
        (try? db.query("SELECT \(Self.cardCols) FROM \(from)", values, map: mapCard)) ?? []
    }

    // MARK: Variants
    func variants(card id: String) -> [CardVariant] {
        (try? db.query("SELECT card_id, id, name, role, finish, edition, stamp, distribution, tell, image_id, image_exact FROM variants WHERE card_id=? ORDER BY sort, id",
                       [.text(id)]) {
            CardVariant(cardID: $0.text(0), variantID: $0.text(1), name: $0.text(2), role: $0.string(3), finish: $0.string(4),
                        edition: $0.string(5), stamp: $0.string(6), distribution: $0.string(7), tell: $0.string(8),
                        imageID: $0.string(9), imageExact: $0.int(10) == 1)
        }) ?? []
    }

    // MARK: Species
    private func mapSpecies(_ r: SQLiteDB.Row) -> Species {
        Species(dex: r.int(0) ?? 0, nameEN: r.text(1), nameJA: r.text(2), generation: r.int(3), category: r.string(4),
                types: r.text(5).split(separator: ",").map(String.init), familyID: r.string(6), evolvesFrom: r.int(7),
                heightDM: r.int(8), weightHG: r.int(9), artwork: r.string(10))
    }
    private static let speciesCols = "dex, name_en, name_ja, generation, category, types, family_id, evolves_from, height_dm, weight_hg, artwork"

    func allSpecies() -> [Species] {
        once("species") { (try? db.query("SELECT \(Self.speciesCols) FROM species ORDER BY dex", map: mapSpecies)) ?? [] }
    }
    func species(_ dex: Int) -> Species? {
        try? db.query("SELECT \(Self.speciesCols) FROM species WHERE dex=?", [.int(dex)], map: mapSpecies).first
    }
    func evolutions(of s: Species) -> [Species] {
        (try? db.query("SELECT \(Self.speciesCols) FROM species WHERE family_id=? ORDER BY dex", [.text(s.familyID ?? "")], map: mapSpecies)) ?? []
    }

    // MARK: Artists
    func artists(scope: LanguageScope) -> [Artist] {
        let langs = scope.languages.map { "'\($0.rawValue)'" }.joined(separator: ",")
        return (try? db.query("""
            SELECT a.id, a.name, COUNT(*) n FROM artists a JOIN card_artists ca ON ca.artist_id=a.id JOIN cards c ON c.id=ca.card_id
            JOIN sets s ON s.id=c.set_id WHERE s.language IN (\(langs)) AND a.name NOT IN (\(Self.notIllustratorsSQL)) GROUP BY a.id ORDER BY a.name COLLATE NOCASE
            """) { Artist(id: $0.text(0), name: $0.text(1), cardCount: $0.int(2) ?? 0) }) ?? []
    }

    // MARK: Images
    func imageURL(_ id: String?) -> URL? {
        guard let id, !isFixture else { return nil }
        guard let rel = try? db.query("SELECT file FROM images WHERE image_id=?", [.text(id)], map: { $0.text(0) }).first else { return nil }
        return rootURL.appendingPathComponent(rel)
    }
    func pictureChecksum(_ id: String) -> String? { (try? db.query("SELECT sha256 FROM images WHERE image_id=?", [.text(id)]) { $0.text(0) })?.first }
    /// Every picture the catalog has a file for, with its size.
    func pictureSizes() -> [String: Int] {
        Dictionary((try? db.query("SELECT image_id, bytes FROM images") { ($0.text(0), $0.int(1) ?? 0) }) ?? [], uniquingKeysWith: { a, _ in a })
    }
    /// The pictures of these cards, each version's own among them.
    func pictures(ofCards ids: Set<String>) -> Set<String> {
        var out = Set<String>(), all = Array(ids)[...]
        while !all.isEmpty {
            let some = all.prefix(400).map { SQLiteDB.Value.text($0) }, marks = Array(repeating: "?", count: some.count).joined(separator: ",")
            all = all.dropFirst(400)
            let sql = "SELECT image_id FROM cards WHERE image_exact=1 AND id IN (\(marks)) UNION SELECT image_id FROM variants WHERE image_exact=1 AND card_id IN (\(marks))"
            out.formUnion(((try? db.query(sql, some + some) { $0.string(0) }) ?? []).compactMap { $0 })
        }
        return out
    }
    func speciesArtURL(_ s: Species) -> URL? {
        guard let a = s.artwork, !isFixture else { return nil }
        return rootURL.appendingPathComponent(a)
    }

    struct ImageHealth { let cards: Int; let cardsExact: Int; let variants: Int; let variantsExact: Int; let variantsNoSource: Int; let variantsBorrowed: Int }
    func imageHealth() -> ImageHealth {
        let c = (try? db.query("SELECT COUNT(*), SUM(image_exact) FROM cards") { ($0.int(0) ?? 0, $0.int(1) ?? 0) }.first) ?? (0, 0)
        let v = (try? db.query("SELECT COUNT(*), SUM(image_exact) FROM variants") { ($0.int(0) ?? 0, $0.int(1) ?? 0) }.first) ?? (0, 0)
        let counts = (meta["counts"]).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Int] } ?? [:]
        return ImageHealth(cards: c.0, cardsExact: c.1, variants: v.0, variantsExact: v.1,
                           variantsNoSource: counts["variants_no_source_image"] ?? 0, variantsBorrowed: counts["variants_borrowed"] ?? 0)
    }
}
