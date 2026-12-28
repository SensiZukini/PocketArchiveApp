import Foundation

// Cards whose pictures belong together. Which ones do was looked up and checked card by card; pipeline/build_connections.py writes the
// list, docs/CONNECTING_CARDS.md says what was left out and why.

/// A group of cards that belong together, as the list has it.
struct Connection: Decodable, Identifiable, Hashable {
    enum Section: String, Decodable, CaseIterable, Identifiable {
        case panorama, mosaic, scene, story, callback, theme, legend, vunion
        var id: String { rawValue }
        var title: String {
            switch self {
            case .panorama: "Panoramas and pairs"; case .mosaic: "Big mosaics"; case .scene: "Shared scenes"; case .story: "Evolutions and stories"
            case .callback: "Callbacks"; case .theme: "Matching artwork"; case .legend: "LEGEND"; case .vunion: "V-UNION"
            }
        }
        /// One of them.
        var single: String {
            switch self {
            case .panorama: "Panorama"; case .mosaic: "Mosaic"; case .scene: "Shared scene"; case .story: "Story"; case .callback: "Callback"; case .theme: "Matching artwork"
            case .legend: "LEGEND"; case .vunion: "V-UNION"
            }
        }
        var detail: String {
            switch self {
            case .panorama: "One picture running over two or three cards"; case .mosaic: "Four cards and more that make one big picture"
            case .scene: "The same place or moment, seen on several cards"; case .story: "Told from card to card, in order"
            case .callback: "A picture that looks back at an older card"; case .theme: "Drawn as a set, without a shared picture"
            case .legend: "One Pokémon card on two halves"; case .vunion: "One Pokémon on four cards"
            }
        }
    }
    /// What is known about how the cards lie: their pictures meet, they have places but the pictures don't meet, or parts are still unknown.
    enum Mark: String, Decodable { case joined, laid, parts, mosaic }

    let id: String
    let section: Section
    let title: String
    let text: String
    var marks: [Mark]? = nil
    /// The cards in rows, as printed in each language. A group that only exists with cards of both languages has `mixed` instead.
    var en: [[String]]? = nil
    var ja: [[String]]? = nil
    var mixed: [[String]]? = nil

    var joined: Bool { marks?.contains(.joined) == true }
    /// Each card has its place in rows and columns.
    var laid: Bool { joined || marks?.contains(.laid) == true }
    var incomplete: Bool { marks?.contains(.parts) == true }
    /// Every card it names, in any language.
    var cardIDs: [String] { [en, ja, mixed].compactMap { $0 }.flatMap { $0.flatMap { $0 } } }
    func isIn(_ s: Section) -> Bool { section == s || (s == .mosaic && marks?.contains(.mosaic) == true) }

    /// Its cards in a language, or in both: then rather in English.
    func choices(_ scope: LanguageScope) -> [[[String]]] {
        switch scope { case .en: [en].compactMap { $0 }; case .ja: [ja].compactMap { $0 }; case .both: [en, ja, mixed].compactMap { $0 } }
    }
}

enum Connections {
    static let all: [Connection] = Bundle.main.url(forResource: "connections", withExtension: "json").flatMap(read) ?? []
    static func read(_ file: URL) -> [Connection]? { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([Connection].self, from: $0) } }
}

/// A group with the cards themselves.
struct ConnectedCards: Identifiable, Hashable {
    let group: Connection
    let rows: [[Card]]
    let eras: [String]
    /// What a search looks through.
    let words: [String]
    var id: String { group.id }
    var cards: [Card] { rows.flatMap { $0 } }
    var artists: [String] { cards.compactMap(\.credit).reduce(into: []) { if !$0.contains($1) { $0.append($1) } } }

    static func == (a: Self, b: Self) -> Bool { a.group.id == b.group.id && a.rows == b.rows }
    func hash(into h: inout Hasher) { h.combine(group.id) }

    /// How many you have, in any printing with the same artwork.
    func have(_ owned: Owned) -> Int { cards.filter { owned.has($0) }.count }
}

extension Owned {
    /// Whether you have this card, or another printing of its artwork.
    func has(_ card: Card) -> Bool { copies[card.id] != nil || card.paintingID.map(artworks.contains) == true }
}

/// Which groups a page shows.
struct ConnectionFilter: Equatable {
    enum Size: String, CaseIterable, Identifiable {
        case any, two, three, more
        var id: String { rawValue }
        var title: String { switch self { case .any: "Any size"; case .two: "2 cards"; case .three: "3 cards"; case .more: "4 cards or more" } }
        func fits(_ n: Int) -> Bool { switch self { case .any: true; case .two: n == 2; case .three: n == 3; case .more: n > 3 } }
    }
    enum Have: String, CaseIterable, Identifiable {
        case any, complete, started, none
        var id: String { rawValue }
        var title: String { switch self { case .any: "Have or not"; case .complete: "Have them all"; case .started: "Have some"; case .none: "Have none" } }
        func fits(_ have: Int, of all: Int) -> Bool { switch self { case .any: true; case .complete: have == all; case .started: have > 0 && have < all; case .none: have == 0 } }
    }
    var size = Size.any
    var have = Have.any
    var artist: String? = nil
    var era: String? = nil
    /// Groups the catalog can't show in English.
    var onlyJapanese = false
    var isOn: Bool { self != ConnectionFilter() }

    func fits(_ g: ConnectedCards, _ owned: Owned) -> Bool {
        let n = g.cards.count
        return size.fits(n) && (have == .any || have.fits(g.have(owned), of: n)) && (artist == nil || g.artists.contains(artist ?? "")) && (era == nil || g.eras.contains(era ?? ""))
            && (!onlyJapanese || g.group.en == nil && g.group.mixed == nil)
    }
}

extension CatalogStore {
    /// The list that belongs to this catalog: its own, or the one that comes with the app. Cards printed in pieces that it doesn't have
    /// are added from the catalog.
    var connectionList: [Connection] {
        once("connection list") {
            let known = Connections.read(rootURL.appendingPathComponent("connections.json")) ?? Connections.all
            let there = Set(cards(ids: known.flatMap(\.cardIDs)).map(Self.artKey))
            let more = pieceGroups(scope: .both).compactMap { p -> Connection? in
                let cards = cards(ids: p.cardIDs)
                guard cards.count > 1, !cards.contains(where: { there.contains(Self.artKey($0)) }) else { return nil }
                let ids = cards.map(\.id), rows = stride(from: 0, to: ids.count, by: 2).map { Array(ids[$0..<min($0 + 2, ids.count)]) }
                let ja = cards[0].language == .ja
                return Connection(id: p.id, section: p.format == "legend" ? .legend : .vunion, title: cards[0].title, text: p.format == "legend" ? "One card, printed on two halves." : "One card, printed in \(cards.count) pieces.",
                                  marks: [.joined], en: ja ? nil : rows, ja: ja ? rows : nil)
            }
            return known + more
        }
    }

    /// Every group whose cards this catalog has in the language.
    func connections(_ scope: LanguageScope) -> [ConnectedCards] {
        once("connections \(scope.rawValue)") {
            let list = connectionList
            let found = Dictionary(cards(ids: list.flatMap(\.cardIDs)).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let sets = Dictionary((sets(language: .en) + sets(language: .ja)).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            return list.compactMap { g in
                for rows in g.choices(scope) {
                    let there = rows.map { $0.compactMap { found[$0] } }
                    if zip(rows, there).allSatisfy({ $0.count == $1.count }) { return Self.connected(g, there, sets) }
                }
                return nil
            }
        }
    }
    private static func connected(_ g: Connection, _ rows: [[Card]], _ sets: [String: CardSet]) -> ConnectedCards {
        let cards = rows.flatMap { $0 }, from = cards.compactMap { sets[$0.setID] }
        let words = [g.title, g.section.title] + cards.flatMap { [$0.title, $0.name, $0.number, $0.credit].compactMap { $0 } } + from.flatMap { [$0.englishName, $0.name] }
        return ConnectedCards(group: g, rows: rows, eras: from.compactMap(\.eraName).reduce(into: []) { if !$0.contains($1) { $0.append($1) } },
                              words: words.reduce(into: []) { if !$0.contains($1) { $0.append($1) } })
    }

    /// One group, in a language if it exists there. `key` may also be the name the catalog gives cards printed in pieces.
    func connection(_ key: String, _ scope: LanguageScope = .both) -> ConnectedCards? {
        func find(_ id: String) -> ConnectedCards? { connections(scope).first { $0.id == id } ?? connections(.both).first { $0.id == id } }
        if let hit = find(key) { return hit }
        let piece = (try? db.query("SELECT card_id FROM pieces WHERE group_key=? ORDER BY position LIMIT 1", [.text(key)]) { $0.text(0) })?.first
        return piece.flatMap { card($0) }.flatMap { connections(with: $0).first }
    }

    /// The groups a card is in, whichever printing of its artwork the list names. In the card's own language where they exist in it.
    func connections(with card: Card) -> [ConnectedCards] {
        let places: [String: [String]] = once("connection places") {
            let list = connectionList, found = Dictionary(cards(ids: list.flatMap(\.cardIDs)).map { ($0.id, Self.artKey($0)) }, uniquingKeysWith: { a, _ in a })
            var out: [String: [String]] = [:]
            for g in list { for key in Set(g.cardIDs.compactMap { found[$0] }) { out[key, default: []].append(g.id) } }
            return out
        }
        return (places[Self.artKey(card)] ?? []).compactMap { connection($0, card.language == .ja ? .ja : .en) }
    }
}
