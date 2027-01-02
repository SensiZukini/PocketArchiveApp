import Foundation

// A card can come in several versions, and a collection is complete when it has every one of them. Everything in the app that says
// what you have and what you need asks `Collected`: the marks on cards, the filters, every ring and every figure.

/// What sets a version of a card apart. A version can be several of these at once, like a stamped reverse holo from a deck.
enum VersionKind: Int, CaseIterable, Identifiable {
    // The numbers are kept in the settings: new ones go at the end.
    case nonHolo, holo, reverseHolo, pattern, unlimited, firstEdition, otherRun, stamped, promo, product, championship, oversized, misprint, test
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .nonHolo: "Non-holo"; case .holo: "Holo"; case .reverseHolo: "Reverse holo"; case .pattern: "Other foil patterns"
        case .unlimited: "Unlimited"; case .firstEdition: "1st Edition"; case .otherRun: "Other print runs"
        case .stamped: "Stamped"; case .promo: "Promos"; case .product: "Deck and product exclusives"; case .championship: "World Championship decks"
        case .oversized: "Oversized cards"; case .misprint: "Misprints"; case .test: "Test prints"
        }
    }
    var detail: String? {
        switch self {
        case .pattern: "Poké Ball, Master Ball, cosmos, cracked ice and others"
        case .otherRun: "Shadowless, 4th print, no rarity symbol"
        case .promo: "Promo sets, and versions from events, shops and magazines"
        case .product: "Sets of decks and boxes, and versions that only came in a product"
        default: nil
        }
    }
    static let groups: [(title: String, kinds: [VersionKind])] = [
        ("Finish", [.nonHolo, .holo, .reverseHolo, .pattern]), ("Print run", [.unlimited, .firstEdition, .otherRun]),
        ("Where it comes from", [.promo, .product, .championship]), ("Out of the ordinary", [.stamped, .oversized, .misprint, .test])
    ]
}

struct VersionKinds: OptionSet, Hashable {
    let rawValue: Int
    init(rawValue: Int) { self.rawValue = rawValue }
    init(_ kinds: VersionKind...) { self.init(rawValue: kinds.reduce(0) { $0 | 1 << $1.rawValue }) }

    /// From what the catalog has recorded. What it doesn't say is left open, not guessed.
    /// - Parameter origin: the category of where a version was handed out, if it only came from one place.
    init(role: String?, finish: String?, edition: String?, stamped: Bool, origin: String?, setType: String?, setName: String) {
        var all = VersionKinds()
        switch finish {
        case nil, "": break
        case "non_holo": all.insert(.init(.nonHolo))
        case "holo": all.insert(.init(.holo))
        case let f?: all.insert(f.contains("reverse") ? .init(.reverseHolo) : .init(.pattern))
        }
        switch edition {
        case nil, "": break
        case "unlimited": all.insert(.init(.unlimited))
        case let e?: all.insert(e.hasPrefix("first_edition") ? .init(.firstEdition) : .init(.otherRun))
        }
        if stamped { all.insert(.init(.stamped)) }
        switch origin {
        case nil, "", "test": break
        case "product_promotion": all.insert(.init(.product))
        default: all.insert(.init(.promo))
        }
        if Self.isChampionship(setName) { all.insert(.init(.championship)) } else {
            switch SetGroup(type: setType) {
            case .promos: all.insert(.init(.promo))
            case .decks, .boxes: all.insert(.init(.product))
            case .expansions, .more: break
            }
        }
        switch role {
        case "oversized": all.insert(.init(.oversized))
        case "error": all.insert(.init(.misprint))
        case "test": all.insert(.init(.test))
        default: break
        }
        self = all
    }
    /// Their sets are called things like "2004 World Championships Deck: Blaziken Tech".
    static func isChampionship(_ set: String) -> Bool { set.contains("World Championships") }
}

/// A version of a card, as far as collecting goes.
struct CardVersion: Identifiable, Hashable {
    let cardID: String
    /// Empty for a card of which the catalog documents no version: then the card itself is what one collects.
    let variantID: String
    let name: String
    let kinds: VersionKinds
    /// Its own picture, if there is one that is known to show it.
    var imageID: String? = nil
    var id: String { Holding.key(cardID, variantID) }
}

/// Which versions count: all of them, but for the kinds you left out.
struct Counting: Equatable {
    static let key = "leftOutVersions"
    var leftOut = VersionKinds()
    func counts(_ kinds: VersionKinds) -> Bool { kinds.isDisjoint(with: leftOut) }
    subscript(_ kind: VersionKind) -> Bool {
        get { !leftOut.contains(.init(kind)) }
        set { if newValue { leftOut.remove(.init(kind)) } else { leftOut.insert(.init(kind)) } }
    }
}

/// How far along some cards are, counted in versions. More copies of the same version don't count again.
struct Tally: Hashable {
    var have = 0, total = 0
    /// The cards these are versions of, those of them you have, and those you have in every version.
    var cards = 0, started = 0, complete = 0
    /// Your copies whose version isn't known. They don't count until it is.
    var loose = 0
    /// Versions of these cards that don't count.
    var leftOut = 0

    var isComplete: Bool { total > 0 && have == total }
    var fraction: Double { total > 0 ? Double(have) / Double(total) : 0 }
    /// Never 100% as long as something is missing, and never 0% once there is something.
    var percent: String {
        let tenths = isComplete ? 1000 : have == 0 ? 0 : min(999, max(1, have * 1000 / max(total, 1)))
        return (Double(tenths) / 1000).formatted(.percent.precision(.fractionLength(0...1)))
    }

    mutating func add(_ s: CardStanding) {
        leftOut += s.leftOut
        guard s.total > 0 else { return }
        have += s.have; total += s.total; loose += s.loose
        cards += 1; started += s.have > 0 || s.loose > 0 ? 1 : 0; complete += s.have == s.total ? 1 : 0
    }
}

enum VersionMark: Hashable {
    case owned, missing
    /// Not known to be yours: you have a copy of the card, but nobody has said which version it is.
    case unclear
}

/// What you have of one card.
struct CardStanding: Equatable {
    /// The versions that count, in the order of the card's version picker, and your copies of each.
    let versions: [CardVersion], copies: [Int]
    /// Copies whose version isn't chosen, or isn't in the catalog.
    let loose: Int
    /// Versions that don't count.
    let leftOut: Int
    /// Whether you have the card at all, in whatever version.
    let isMine: Bool

    var total: Int { versions.count }
    var have: Int { copies.reduce(0) { $0 + ($1 > 0 ? 1 : 0) } }
    var missing: [CardVersion] { zip(versions, copies).filter { $1 == 0 }.map(\.0) }
    /// One for each version that counts.
    var marks: [VersionMark] { copies.map { $0 > 0 ? .owned : loose > 0 ? .unclear : .missing } }

    /// What is still missing of a card you have.
    var note: String? {
        if have == 0 { return loose > 0 ? "Version not chosen" : nil }
        let m = missing
        return m.isEmpty ? nil : m.count == 1 ? "Missing \(m[0].name)" : "Missing \(m.count) of \(total)"
    }
    /// All of it in words, for those who don't see the marks.
    var words: String {
        if total == 0 { return isMine ? "In collection, not counted" : "Not counted" }
        if have == 0 { return loose > 0 ? "In collection, version not chosen" : isMine ? "In collection, as a version you don't count" : "Not in collection" }
        if have == total { return total == 1 ? "In collection" : "In collection, all \(total) versions" }
        let names = missing.prefix(3).map(\.name).joined(separator: ", "), more = missing.count - 3
        return "In collection, \(have) of \(total) versions, missing \(names)" + (more > 0 ? " and \(more) more" : "")
    }
}

/// Have / need, for any page that lists cards.
enum OwnershipFilter: String, CaseIterable, Identifiable {
    case all, have, need, dupes
    var id: String { rawValue }
    var title: String { switch self { case .all: "All"; case .have: "Have"; case .need: "Need"; case .dupes: "Doubles" } }
}

/// A tile in a grid: a card with all of its versions, or one version of it.
struct CardEntry: Identifiable, Equatable {
    let card: Card
    var version: CardVersion? = nil
    /// For a card: what is still missing of it.
    var note: String? = nil
    /// For a version without a picture of its own: which one the card's picture shows. Another version's picture is only ever shown
    /// under its own name.
    var pictured: String? = nil
    var id: String { version?.id ?? card.id }
    /// What tells this tile from another of the same card.
    var label: String? { version.flatMap { $0.name.isEmpty ? nil : $0.name } ?? note }
}

/// What you have of the versions that count.
struct Collected: Equatable {
    var owned = Owned()
    var counting = Counting()
    var catalog: CatalogStore?
    static func == (a: Collected, b: Collected) -> Bool { a.catalog === b.catalog && a.counting == b.counting && a.owned == b.owned }

    func copies(_ v: CardVersion) -> Int { (v.variantID.isEmpty ? owned.copies[v.cardID] : owned.versions[v.id]) ?? 0 }

    func standing(_ card: String) -> CardStanding { standing(card, catalog?.versions(card) ?? []) }
    private func standing(_ card: String, _ all: [CardVersion]) -> CardStanding {
        let mine = owned.copies[card] ?? 0
        let counted = counting.leftOut.isEmpty ? all : all.filter { counting.counts($0.kinds) }
        return CardStanding(versions: counted, copies: counted.map(copies), loose: mine == 0 ? 0 : mine - all.reduce(0) { $0 + copies($1) },
                            leftOut: all.count - counted.count, isMine: mine > 0)
    }

    func tally(_ cards: [Card]) -> Tally { look(at: cards, for: nil).tally }

    /// What a page of cards shows under one of its filters, and how far along all of its cards are.
    /// A card of which you have some versions is among both those you have and those you need.
    func look(at cards: [Card], for filter: OwnershipFilter?) -> (entries: [CardEntry], tally: Tally) {
        let known = catalog?.versions(of: cards.map(\.id)) ?? [:]
        var out: [CardEntry] = [], tally = Tally()
        for c in cards {
            let all = known[c.id] ?? [], s = standing(c.id, all)
            tally.add(s)
            guard s.total > 0 else { continue }
            func one(_ v: CardVersion) -> CardEntry {
                let shows = v.imageID == nil && c.imageExact ? all.first { $0.variantID == c.imageVariant ?? c.defaultVariant } ?? all.first : nil
                return CardEntry(card: c, version: v, pictured: shows == v ? nil : shows?.name)
            }
            switch filter {
            case nil: break
            case .all: out.append(CardEntry(card: c))
            case .have: if s.have > 0 || s.loose > 0 { out.append(CardEntry(card: c, note: s.note)) }
            case .need: out += s.missing.map(one)
            case .dupes: out += zip(s.versions, s.copies).filter { $1 > 1 }.map { one($0.0) }
            }
        }
        return (out, tally)
    }

    /// The same in words: what stands over the cards.
    static func summary(_ filter: OwnershipFilter, _ shown: [CardEntry], _ t: Tally) -> String {
        switch filter {
        case .all: return t.total == t.cards ? cardCount(t.cards) : "\(plural(t.total, "version")) of \(cardCount(t.cards))"
        case .have:
            let open = t.started - t.complete
            return cardCount(t.started) + (open > 0 ? ", \(open == t.started ? "all" : "\(open)") with versions missing" : "")
        case .need: return shown.isEmpty ? "" : "\(plural(shown.count, "version")) to find, of \(cardCount(t.cards - t.complete))"
        case .dupes: return shown.isEmpty ? "" : "\(plural(shown.count, "version")) more than once"
        }
    }
}
