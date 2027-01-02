import Foundation

// What the illustrations themselves look like: where the picture sits on a card, its colors, what it shows, and which
// ones look nearly the same. One entry per illustration, however often it was printed. Made by pipeline/build_artwork.py
// from the pictures alone: never from the card's frame, type or name.

/// Where the illustration sits on a card, as fractions of the card's width and height.
struct Crop: Hashable {
    let x: Double, y: Double, w: Double, h: Double
    /// Width by height as you see it: a card is 63 by 88.
    var aspect: Double { (w * 63) / (h * 88) }
    var rect: CGRect { CGRect(x: x, y: y, width: w, height: h) }
}

struct Art: Identifiable, Hashable {
    let id: Int
    let key: String             // the painting's id, or "c:" and the card's id where the source names no painting
    let card: Card              // the printing that stands for it, in a language that was asked for
    let look: Int               // illustrations that look nearly the same share this number
    let dex: Int                // the first Pokémon on it; 0 for none
    let light: Double, vivid: Double   // 0...1 each
    let printings: Int
    let kind: ArtQuery.Kind     // never .all
    let crop: Crop?             // where the illustration sits on `card`; nil where it can't be cut out cleanly
    var match = 1.0             // how strongly it has what was asked for
    var sure = true             // false: the image model was less certain about what was asked for
}

struct ArtScene: Identifiable, Hashable {
    let id: String
    let group: String
    let label: String
    /// Share of the sure ones that clearly show it, from looking at samples; 1 where every single one was looked at.
    let precision: Double?
    var count = 0
    var cover: String?          // a card that shows it well
}

/// The colors artwork can be found by. The names match COLORS in pipeline/compute_artwork.py.
enum NamedColor: String, CaseIterable, Identifiable, Codable {
    case red, orange, yellow, lime, green, teal, sky, blue, purple, lilac, pink, brown, cream, white, gray, black
    var id: String { rawValue }
    var title: String { switch self { case .gray: "Gray"; case .sky: "Sky blue"; case .lime: "Fresh green"; default: rawValue.capitalized } }
    var hex: String {
        switch self {
        case .red: "DB2E2E"; case .orange: "F28A21"; case .yellow: "F7D333"; case .lime: "A4CF4A"
        case .green: "2F9E49"; case .teal: "1F9E9E"; case .sky: "6FBDF2"; case .blue: "2E66D9"
        case .purple: "7446B8"; case .lilac: "BFA8E6"; case .pink: "F27FB2"; case .brown: "80543A"
        case .cream: "F1E3C2"; case .white: "F6F6F8"; case .gray: "8C8F96"; case .black: "1B1B20"
        }
    }
}

/// What artwork is asked for by. Everything in it has to apply.
struct ArtQuery: Hashable, Codable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case all, pokemon, people, places, items, energy
        var id: String { rawValue }
        var title: String {
            switch self { case .all: "All artwork"; case .pokemon: "Pokémon"; case .people: "People"; case .places: "Places"; case .items: "Items and tools"; case .energy: "Energy cards" }
        }
    }
    /// How the colors come across as a whole, whichever they are.
    enum Tone: String, Codable, CaseIterable, Identifiable {
        case pastel, vivid, dark
        var id: String { rawValue }
        var title: String { switch self { case .pastel: "Soft and light"; case .vivid: "Vivid"; case .dark: "Dark" } }
    }
    var scenes: [String] = []
    var colors: [String] = []
    var kind = Kind.all
    var tone: Tone? = nil
    var isEmpty: Bool { self == ArtQuery() }
}

extension ArtQuery {
    /// From plain names: colors by their name, everything else is a scene.
    init(names: [String]) { self.init(scenes: names.filter { NamedColor(rawValue: $0) == nil }, colors: names.filter { NamedColor(rawValue: $0) != nil }) }

    /// "Beach, blue and vivid". `scene` gives a scene its name.
    func title(_ scene: (String) -> String?) -> String {
        var parts = scenes.map { scene($0) ?? $0.capitalized }
        parts += colors.compactMap { NamedColor(rawValue: $0)?.title }
        if let tone { parts.append(tone.title) }
        if kind != .all || parts.isEmpty { parts.append(kind.title) }
        return parts.enumerated().map { $0 == 0 ? $1 : $1.prefix(1).lowercased() + $1.dropFirst() }.formatted(.list(type: .and, width: .narrow))
    }
}

enum ArtOrder: String, CaseIterable, Identifiable {
    case varied, best, newest, oldest
    var id: String { rawValue }
    var title: String { switch self { case .varied: "Varied"; case .best: "Strongest match first"; case .newest: "Newest first"; case .oldest: "Oldest first" } }
}

extension CatalogStore {
    private static let artCols = "c.id, c.set_id, c.language, c.name, c.english_name, c.number, c.rarity, c.card_type, c.credit, c.painting_id, c.default_variant, c.image_id, c.image_variant, c.image_exact, a.id, a.key, a.look, a.dex, a.light, a.vivid, a.printings, a.kind, w.x, w.y, w.w, w.h"
    /// One row per artwork: the card that stands for it, and where its illustration sits on that card.
    private func artRows(_ scope: LanguageScope, _ joins: String = "", from: String = "arts") -> String { "FROM \(from) a\(joins) JOIN cards c ON c.id=\(standIn(scope)) LEFT JOIN art_crops w ON w.card=c.id" }

    private func mapArt(_ r: SQLiteDB.Row) -> Art {
        Art(id: r.int(14) ?? 0, key: r.text(15),
            card: Card(id: r.text(0), setID: r.text(1), language: CatalogLanguage(rawValue: r.text(2)) ?? .en, name: r.text(3), englishName: r.text(4),
                       number: r.string(5), rarity: r.string(6), cardType: r.string(7), credit: Self.credit(r.string(8)), paintingID: r.string(9),
                       defaultVariant: r.string(10), imageID: r.string(11), imageVariant: r.string(12), imageExact: r.int(13) == 1),
            look: r.int(16) ?? 0, dex: r.int(17) ?? 0, light: Double(r.int(18) ?? 50) / 100, vivid: Double(r.int(19) ?? 30) / 100, printings: max(1, r.int(20) ?? 1),
            kind: ArtQuery.Kind(rawValue: r.text(21)) ?? .pokemon, crop: Self.crop(r, 22))
    }
    private static func crop(_ r: SQLiteDB.Row, _ i: Int32) -> Crop? {
        guard let x = r.int(i), let y = r.int(i + 1), let w = r.int(i + 2), let h = r.int(i + 3) else { return nil }
        return Crop(x: Double(x) / 1000, y: Double(y) / 1000, w: Double(w) / 1000, h: Double(h) / 1000)
    }

    /// The printing that stands for an artwork in the chosen language.
    private func standIn(_ scope: LanguageScope) -> String { switch scope { case .en: "a.en"; case .ja: "a.ja"; case .both: "COALESCE(a.en, a.ja)" } }

    // MARK: One artwork

    func art(key: String, scope: LanguageScope = .both) -> Art? {
        guard knowsArtwork else { return nil }
        return try? db.query("SELECT \(Self.artCols) \(artRows(scope)) WHERE a.key=?", [.text(key)], map: mapArt).first
    }
    func arts(keys: [String]) -> [Art] {
        guard knowsArtwork, !keys.isEmpty else { return [] }
        var out: [Art] = []
        for i in stride(from: 0, to: keys.count, by: 500) {
            let chunk = keys[i..<min(i + 500, keys.count)]
            let marks = chunk.map { _ in "?" }.joined(separator: ",")
            out += (try? db.query("SELECT \(Self.artCols) \(artRows(.both)) WHERE a.key IN (\(marks))", chunk.map { .text($0) }, map: mapArt)) ?? []
        }
        let order = Dictionary(keys.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return out.sorted { (order[$0.key] ?? 0) < (order[$1.key] ?? 0) }
    }
    static func artKey(_ card: Card) -> String { card.paintingID ?? "c:" + card.id }

    /// Where this card's illustration sits, when it can be shown without any of the card's words.
    func crop(_ card: Card) -> Crop? {
        guard knowsArtwork, card.imageExact else { return nil }
        return (try? db.query("SELECT x, y, w, h FROM art_crops WHERE card=?", [.text(card.id)]) { Self.crop($0, 0) })?.first ?? nil
    }

    /// The illustration's own colors, biggest first.
    func colors(of card: Card) -> [PaletteSwatch] {
        guard knowsArtwork, let text = (try? db.query("SELECT palette FROM arts WHERE key=?", [.text(Self.artKey(card))]) { $0.string(0) })?.first ?? nil else { return palette(card: card.id) }
        return Self.swatches(text)
    }
    /// The colors that carry the illustration, by name, strongest first.
    func mainColors(of card: Card) -> [NamedColor] {
        let names = knowsArtwork ? (try? db.query("SELECT k.color FROM arts a JOIN art_colors k ON k.art=a.id WHERE a.key=? AND k.main=1 ORDER BY k.share DESC", [.text(Self.artKey(card))]) { $0.text(0) }) ?? []
            : (try? db.query("SELECT color FROM card_colors WHERE card_id=? ORDER BY weight DESC", [.text(card.id)]) { $0.text(0) }) ?? []
        return names.compactMap(NamedColor.init(rawValue:))
    }
    /// "RRGGBB:34 …" as written by build_artwork.py.
    static func swatches(_ text: String) -> [PaletteSwatch] {
        text.split(separator: " ").compactMap { p in
            let q = p.split(separator: ":")
            return q.count == 2 ? PaletteSwatch(hex: String(q[0]), weight: (Double(q[1]) ?? 0) / 100) : nil
        }
    }

    /// Artworks that look like this one, nearest first; never a printing of the same one.
    func lookalikes(of card: Card, scope: LanguageScope = .both, limit: Int = 12) -> [Art] {
        guard knowsArtwork, let text = (try? db.query("SELECT near FROM arts WHERE key=?", [.text(Self.artKey(card))]) { $0.string(0) })?.first ?? nil else {
            return similar(to: card.id, limit: limit).compactMap { art(key: Self.artKey($0), scope: scope) }
        }
        let ids = text.split(separator: " ").compactMap { Int($0) }
        guard !ids.isEmpty else { return [] }
        let found = (try? db.query("SELECT \(Self.artCols) \(artRows(scope)) WHERE a.id IN (\(ids.map(String.init).joined(separator: ",")))", map: mapArt)) ?? []
        let order = Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        return Array(found.sorted { (order[$0.id] ?? 0) < (order[$1.id] ?? 0) }.prefix(limit))
    }

    /// One card out of many, another each day. One whose illustration can be cut out if there is any, otherwise one with a picture.
    func sample(of what: String, day: Int, scope: LanguageScope, _ ids: () -> [String]) -> Card? {
        once("sample \(what) \(day) \(scope.rawValue)") {
            let all = Array(Set(ids())).sorted()
            guard !all.isEmpty else { return nil }
            let start = day &* 7919 % all.count, some = (0..<min(all.count, 120)).map { all[(start + $0 * 37) % all.count] }
            let shown = cards(ids: some).filter { $0.imageExact && scope.languages.contains($0.language) }
            return shown.first { crop($0) != nil } ?? shown.first
        }
    }
    /// The cards a table of the catalog is about.
    func cardIDs(in table: String) -> [String] { (try? db.query("SELECT DISTINCT card_id FROM \(table)") { $0.text(0) }) ?? [] }

    // MARK: Scenes and colors

    /// The cards on the covers of all scenes and colors, by scene group and color name. Reads no artworks, so Home can ask for it.
    func artCovers(_ scope: LanguageScope) -> (scenes: [(group: String, card: String)], colors: [(name: String, card: String)]) {
        guard knowsArtwork else { return ([], []) }
        return once("art covers \(scope.rawValue)") {
            func read(_ sql: String) -> [(String, String)] {
                ((try? db.query(sql) { r in (r.text(0), scope == .ja ? r.string(2) : r.string(1) ?? r.string(2)) }) ?? []).compactMap { name, card in card.map { (name, $0) } }
            }
            return (read("SELECT grp, cover_en, cover_ja FROM art_scenes ORDER BY sort"), read("SELECT color, cover_en, cover_ja FROM art_color_info ORDER BY color"))
        }
    }
    /// Counts everything once ahead of time, so that the first look at the scenes and colors doesn't have to wait for it.
    func prepareArtwork(_ scope: LanguageScope) { _ = artScenes(scope); _ = artColors(scope) }

    /// Every scene on offer, with how many artworks the installed pack can show of it for sure in the chosen language.
    func artScenes(_ scope: LanguageScope) -> [ArtScene] {
        guard knowsArtwork else { return [] }
        return once("art scenes \(scope.rawValue)") {
            let counts = Dictionary((try? db.query("SELECT t.tag, COUNT(*) FROM art_tags t JOIN arts a ON a.id=t.art JOIN cards c ON c.id=\(standIn(scope)) WHERE t.sure=1 AND c.image_exact=1 AND a.kind!='energy' GROUP BY t.tag") { ($0.text(0), $0.int(1) ?? 0) }) ?? [],
                                    uniquingKeysWith: { a, _ in a })
            return ((try? db.query("SELECT tag, grp, label, precision, cover_en, cover_ja FROM art_scenes ORDER BY sort") { r in
                ArtScene(id: r.text(0), group: r.text(1), label: r.text(2), precision: r.double(3), count: counts[r.text(0)] ?? 0,
                         cover: scope == .ja ? r.string(5) : r.string(4) ?? r.string(5))
            }) ?? []).filter { $0.count > 0 }
        }
    }
    /// What the illustration shows, surest first.
    func artScenes(of card: Card) -> [ArtScene] {
        guard knowsArtwork else { return [] }
        return (try? db.query("""
            SELECT i.tag, i.grp, i.label, i.precision FROM arts a JOIN art_tags t ON t.art=a.id JOIN art_scenes i ON i.tag=t.tag
            WHERE a.key=? AND t.sure=1 ORDER BY i.sort
            """, [.text(Self.artKey(card))]) { ArtScene(id: $0.text(0), group: $0.text(1), label: $0.text(2), precision: $0.double(3)) }) ?? []
    }
    func artColors(_ scope: LanguageScope) -> [(color: NamedColor, count: Int, cover: String?)] {
        guard knowsArtwork else { return [] }
        return once("art colors \(scope.rawValue)") {
            let counts = Dictionary((try? db.query("SELECT k.color, COUNT(*) FROM art_colors k JOIN arts a ON a.id=k.art JOIN cards c ON c.id=\(standIn(scope)) WHERE k.main=1 AND c.image_exact=1 AND a.kind!='energy' GROUP BY k.color") { ($0.text(0), $0.int(1) ?? 0) }) ?? [],
                                    uniquingKeysWith: { a, _ in a })
            let covers = Dictionary((try? db.query("SELECT color, cover_en, cover_ja FROM art_color_info") { ($0.text(0), scope == .ja ? $0.string(2) : $0.string(1) ?? $0.string(2)) }) ?? [], uniquingKeysWith: { a, _ in a })
            return NamedColor.allCases.compactMap { c in counts[c.rawValue].map { (c, $0, covers[c.rawValue] ?? nil) } }
        }
    }

    /// The rows that have everything asked for, how strongly each does, and whether for sure.
    private func asked(_ q: ArtQuery, _ scope: LanguageScope, _ wider: Bool) -> (rows: String, strength: String, certain: String, params: [SQLiteDB.Value]) {
        var joins = "", match: [String] = [], sure: [String] = [], params: [SQLiteDB.Value] = []
        for (i, s) in q.scenes.enumerated() {
            joins += " JOIN art_tags t\(i) ON t\(i).art=a.id AND t\(i).tag=?\(wider ? "" : " AND t\(i).sure=1")"
            params.append(.text(s)); match.append("t\(i).score"); sure.append("t\(i).sure")
        }
        for (i, c) in q.colors.enumerated() {
            // One color alone has to carry the picture; two or more together each have to be clearly there.
            joins += " JOIN art_colors k\(i) ON k\(i).art=a.id AND k\(i).color=?\(q.colors.count == 1 ? " AND k\(i).main=1" : "")"
            params.append(.text(c)); match.append("k\(i).share")
        }
        var kind = q.kind == .all ? "AND a.kind!='energy'" : "AND a.kind='\(q.kind.rawValue)'"
        switch q.tone {
        case .pastel?: kind += " AND a.light>=72 AND a.vivid<42"
        case .vivid?: kind += " AND a.vivid>=50"
        case .dark?: kind += " AND a.light<50"
        case nil: break
        }
        return ("\(artRows(scope, joins)) WHERE c.image_exact=1 \(kind)", match.isEmpty ? "1.0" : match.joined(separator: "*"), sure.isEmpty ? "1" : sure.joined(separator: "*"), params)
    }

    /// All artworks that have everything asked for, strongest match first. `wider` adds the ones the image model was less sure about.
    func arts(_ q: ArtQuery, scope: LanguageScope, wider: Bool = false) -> [Art] {
        guard knowsArtwork else { return [] }
        let ask = asked(q, scope, wider)
        return (try? db.query("SELECT \(Self.artCols), \(ask.strength) strength, \(ask.certain) certain \(ask.rows) ORDER BY certain DESC, strength DESC, a.id", ask.params) { r in
            var a = mapArt(r); a.match = r.double(26) ?? 1; a.sure = r.int(27) != 0; return a
        }) ?? []
    }
    /// How many of them there are.
    func count(_ q: ArtQuery, scope: LanguageScope, wider: Bool = false) -> Int {
        guard knowsArtwork else { return 0 }
        let ask = asked(q, scope, wider)
        return (try? db.query("SELECT COUNT(*) \(ask.rows)", ask.params) { $0.int(0) ?? 0 })?.first ?? 0
    }

    /// How many artworks a language has, and how many of them can be shown without any of the card's words.
    func artCount(_ scope: LanguageScope) -> (all: Int, clean: Int) {
        guard knowsArtwork else { return (0, 0) }
        return once("art count \(scope.rawValue)") {
            (try? db.query("SELECT COUNT(*), COUNT(w.card) \(artRows(scope)) WHERE c.image_exact=1 AND a.kind!='energy'") { ($0.int(0) ?? 0, $0.int(1) ?? 0) })?.first ?? (0, 0)
        }
    }

    /// The Pokémon artworks that stand on the most cards.
    func mostPrinted(_ scope: LanguageScope, limit: Int = 24) -> [Art] {
        guard knowsArtwork else { return [] }
        return once("most printed \(scope.rawValue) \(limit)") {
            // The few that are shown are chosen before their cards are looked up, which takes a fraction of the time.
            let few = "(SELECT * FROM arts a WHERE kind='pokemon' AND \(standIn(scope)) IS NOT NULL ORDER BY printings DESC, id LIMIT ?)"
            return (try? db.query("SELECT \(Self.artCols) \(artRows(scope, from: few)) ORDER BY a.printings DESC, a.id", [.int(limit)], map: mapArt)) ?? []
        }
    }

    /// Every printing of some artworks, in the languages asked for, each artwork's together.
    func printings(of arts: [Art], scope: LanguageScope) -> [Card] {
        var out: [Card] = []
        for i in stride(from: 0, to: arts.count, by: 500) {
            let chunk = arts[i..<min(i + 500, arts.count)]
            let marks = chunk.map { _ in "?" }.joined(separator: ",")
            out += cardsWhere("WHERE c.painting_id IN (\(marks))", chunk.map { .text($0.key) })
        }
        let byArt = Dictionary(grouping: out.filter { scope.includes($0.language) }) { $0.paintingID ?? "" }
        return arts.flatMap { byArt[$0.key] ?? [$0.card] }
    }
}

/// An order without runs: the same Pokémon, illustrator or look doesn't come back within a few places, nor one drawing of
/// an item right after another, while strong matches still come early. The same input always gives the same order, so a page looks the same when you return.
enum Variety {
    static func order(_ arts: [Art], apart: Int = 9, reach: Int = 90) -> [Art] {
        guard arts.count > 2 else { return arts }
        // Everything that is compared is a number, so the whole catalog takes no time either.
        var numbers: [String: Int] = [:]
        func number(_ s: String) -> Int {
            if let n = numbers[s] { return n }
            numbers[s] = numbers.count + 1
            return numbers.count
        }
        let looks = arts.map(\.look), who = arts.map { $0.dex != 0 ? $0.dex : -number($0.card.title) }
        let artist = arts.map { $0.card.credit.map(number) ?? 0 }, set = arts.map { number($0.card.setID) }, item = arts.map { $0.kind == .items }
        var next = 0, held: [Int] = [], out: [Int] = [], shown = Set<Int>()
        out.reserveCapacity(arts.count); held.reserveCapacity(reach)
        while out.count < arts.count {
            while held.count < reach, next < arts.count { held.append(next); next += 1 }
            // The first one that differs in everything; failing that, the one that repeats least.
            var best = 0, least = Int.max
            for (i, a) in held.enumerated() {
                var cost = looks[a] != 0 && shown.contains(looks[a]) ? 6 : 0   // a near-copy of one already shown goes to the back
                for d in 0..<min(apart, out.count) where cost < least {
                    let r = out[out.count - 1 - d], near = d < 3 ? 2 : 1
                    if who[a] == who[r] { cost += 4 * near }
                    if d < 5 && artist[a] != 0 && artist[a] == artist[r] { cost += near }
                    if d < 3 && set[a] == set[r] { cost += 1 }
                    if item[a] && item[r] { cost += 1 }
                }
                if cost < least { least = cost; best = i; if cost == 0 { break } }
            }
            let a = held.remove(at: best)
            if looks[a] != 0 { shown.insert(looks[a]) }
            out.append(a)
        }
        return out.map { arts[$0] }
    }

    static func sorted(_ arts: [Art], by order: ArtOrder, released: (Card) -> String) -> [Art] {
        switch order {
        case .varied: return Variety.order(arts.filter(\.sure)) + Variety.order(arts.filter { !$0.sure })
        case .best: return arts
        case .newest, .oldest:
            let dated = arts.map { ($0, released($0.card)) }
            return dated.sorted { a, b in a.1 == b.1 ? a.0.id < b.0.id : (order == .newest ? a.1 > b.1 : a.1 < b.1) }.map(\.0)
        }
    }
}

extension Sequence<Card> {
    /// A few of these cards to stand for all of them: the first ones, each with another artwork. One without a picture, or an
    /// Energy card, only where there is nothing else.
    func faces(_ most: Int = 3) -> [Card] {
        var seen = Set<String>(), out: [Card] = [], rest: [Card] = []
        for c in self {
            if c.imageExact && c.cardType != "energy" {
                if seen.insert(CatalogStore.artKey(c)).inserted { out.append(c) }
                if out.count == most { return out }
            } else if rest.count < 60 { rest.append(c) }
        }
        for c in rest.filter(\.imageExact) + rest.filter({ !$0.imageExact }) where out.count < most && seen.insert(CatalogStore.artKey(c)).inserted { out.append(c) }
        return out
    }
}
