import Foundation
import SwiftData

/// What becomes of a Collectr export: which card each row is, where each portfolio goes, and what of it isn't here yet.
struct CollectrPlan {
    /// Where the cards of a portfolio go.
    enum Goal: String, CaseIterable, Identifiable {
        case collection, listed, wishlist, nowhere
        var id: String { rawValue }
        var title: String {
            switch self {
            case .collection: "Collection"
            case .listed: "Collection and a list"
            case .wishlist: "Wishlist"
            case .nowhere: "Leave out"
            }
        }
    }

    struct Item: Identifiable {
        let row: CollectrRow
        /// The cards it may be, the likeliest first.
        var options: [String] = []
        /// The card it is, once that is certain or you chose it.
        var cardID: String?
        /// Nil as long as it isn't known.
        var variantID: String?
        /// Of a language or game the catalog doesn't have.
        var foreign = false
        var leftOut = false
        var id: Int { row.id }
        var state: State { leftOut ? .leftOut : cardID != nil ? .known : options.isEmpty ? .missing : .open }
        enum State { case known, open, missing, leftOut }
    }

    struct Portfolio: Identifiable {
        let name: String
        var goal: Goal
        /// Copies, or wishes.
        let count: Int
        var id: String { name }
    }

    var items: [Item]
    var portfolios: [Portfolio]
    /// Leaves out the copies that are in the collection already, so the same file can be read again after every export.
    var onlyMissing = true

    // MARK: Reading

    /// Looks every row up. This takes a second or two for a large collection, so not on the main thread.
    init(_ rows: [CollectrRow], catalog: CatalogStore) {
        let cards = rows.filter(\.isPokemon), matcher = CollectrMatcher(catalog, for: cards)
        items = rows.map { row in
            guard row.isPokemon else { return Item(row: row, foreign: true) }
            let m = matcher.find(row)
            var i = Item(row: row, options: m.cards, foreign: m.foreign)
            if m.sure, let id = m.cards.first { i.cardID = id; i.variantID = Self.version(id, row, catalog) }
            return i
        }
        var names: [String] = []
        for r in rows where !names.contains(r.portfolio) { names.append(r.portfolio) }
        let count = { (n: String) in rows.reduce(0) { $0 + ($1.portfolio == n ? max($1.quantity, 1) : 0) } }
        let largest = names.filter { !CollectrRow.namesWishes($0) }.max { count($0) < count($1) }
        // The largest is the collection itself. The others are about something, such as a set, and stay together as a list.
        portfolios = names.map { Portfolio(name: $0, goal: CollectrRow.namesWishes($0) ? .wishlist : $0 == largest ? .collection : .listed, count: count($0)) }
    }

    private static func version(_ card: String, _ row: CollectrRow, _ catalog: CatalogStore) -> String? {
        guard case .known(let v) = CollectrMatcher.version(catalog.variants(card: card), usual: catalog.card(card)?.defaultVariant, row: row) else { return nil }
        return v
    }

    // MARK: Your decisions

    /// Without a version it is read from the row again.
    mutating func choose(_ card: String, version: String? = nil, for id: Int, catalog: CatalogStore) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].cardID = card; items[i].leftOut = false
        items[i].variantID = version ?? Self.version(card, items[i].row, catalog)
        if !items[i].options.contains(card) { items[i].options.insert(card, at: 0) }
    }
    mutating func setVersion(_ v: String?, for id: Int) { if let i = items.firstIndex(where: { $0.id == id }) { items[i].variantID = v } }
    mutating func leaveOut(_ out: Bool, _ id: Int) { if let i = items.firstIndex(where: { $0.id == id }) { items[i].leftOut = out } }

    func goal(of item: Item) -> Goal {
        let g = portfolios.first { $0.name == item.row.portfolio }?.goal ?? .collection
        return g != .nowhere && item.row.isWatched ? .wishlist : g
    }

    // MARK: What is new

    /// A card you have, or wish for.
    struct Have { let card: String, version: String?, count: Int }

    /// How many copies of each row aren't here yet, by row.
    func newCopies(have: [Have]) -> [Int: Int] {
        var left: [String: [String: Int]] = [:]
        if onlyMissing { for h in have { left[h.card, default: [:]][h.version ?? "", default: 0] += h.count } }
        var out: [Int: Int] = [:]
        let mine = items.filter { $0.state == .known && [.collection, .listed].contains(goal(of: $0)) }
        for i in mine { out[i.id] = i.row.quantity }
        // First copies of the same version, then those of which one side doesn't know it.
        for exact in [true, false] {
            for i in mine {
                guard let card = i.cardID, let want = out[i.id], want > 0, let versions = left[card] else { continue }
                let own = i.variantID ?? ""
                for v in versions.keys.sorted() where exact ? v == own : (own.isEmpty || v.isEmpty) {
                    let taken = min(left[card]?[v] ?? 0, out[i.id] ?? 0)
                    left[card]?[v, default: 0] -= taken; out[i.id, default: 0] -= taken
                }
            }
        }
        return out.filter { $0.value > 0 }
    }

    /// The rows that become wishes: one for each card, unless you wish for it already.
    func newWishes(have: [Have]) -> [Int] {
        var wished = Set(have.map { Holding.key($0.card, $0.version) }), cards = Set(have.map(\.card))
        return items.filter { i in
            guard i.state == .known, goal(of: i) == .wishlist, let card = i.cardID else { return false }
            if i.variantID == nil && cards.contains(card) || wished.contains(Holding.key(card, nil)) { return false }
            cards.insert(card)
            return wished.insert(Holding.key(card, i.variantID)).inserted
        }.map(\.id)
    }

    // MARK: Saving

    struct Saved {
        var copies = 0, wishes = 0, lists: [String] = []
        /// Entries whose version isn't known yet.
        var unsorted = 0
        /// What was made, so it can be taken back.
        fileprivate(set) var records: [any PersistentModel] = []
        fileprivate var longer: [(list: UserList, added: Set<String>)] = []
        /// Takes the cards off the lists that were there before. The records are for the app to take out.
        @MainActor func shortenLists() { for l in longer where l.list.modelContext != nil { l.list.cardIDs.removeAll { l.added.contains($0) } } }
    }

    @MainActor func save(in context: ModelContext, catalog: CatalogStore, now: Date = Date(), calendar: Calendar = .current) throws -> Saved {
        let holdings = try context.fetch(FetchDescriptor<Holding>()), wishes = try context.fetch(FetchDescriptor<WishlistEntry>())
        let copies = newCopies(have: holdings.map { Have(card: $0.cardID, version: $0.variantID, count: $0.quantity) })
        let wished = Set(newWishes(have: Self.wished(wishes)))
        var saved = Saved()
        for (n, i) in items.enumerated() {
            guard let card = i.cardID, !i.leftOut else { continue }
            let at = Self.moment(i.row, n, of: items.count, now: now, calendar: calendar)
            if let count = copies[i.id] {
                let h = Holding(cardID: card, variantID: i.variantID, condition: i.row.conditionHere, quantity: count)
                if let g = i.row.graded { h.gradingCompany = g.company; h.grade = g.grade }
                if let paid = i.row.paid { h.purchasePrice = paid; h.purchaseDate = i.row.added == nil ? nil : at }
                h.notes = notes(i); h.createdAt = at; h.updatedAt = at
                context.insert(h); saved.records.append(h); saved.copies += count
                if i.variantID == nil { saved.unsorted += 1 }
            } else if wished.contains(i.id) {
                let w = WishlistEntry(printing: card, variantID: i.variantID, name: catalog.card(card)?.title ?? i.row.name)
                w.quantity = max(i.row.quantity, 1); w.notes = notes(i); w.createdAt = at
                context.insert(w); saved.records.append(w); saved.wishes += 1
            }
        }
        let lists = try context.fetch(FetchDescriptor<UserList>())
        for p in portfolios where p.goal == .listed {
            var seen = Set<String>()
            let cards = items.filter { $0.row.portfolio == p.name && $0.state == .known && goal(of: $0) == .listed }.compactMap(\.cardID).filter { seen.insert($0).inserted }
            guard !cards.isEmpty else { continue }
            if let l = lists.first(where: { $0.holdsCards && $0.name == p.name }) {
                let new = cards.filter { !l.cardIDs.contains($0) }
                guard !new.isEmpty else { continue }
                saved.longer.append((l, Set(new))); l.cardIDs += new
            } else {
                let l = UserList(name: p.name.free(among: lists.map(\.name)), kind: .manual)
                l.cardIDs = cards; context.insert(l); saved.records.append(l)
            }
            saved.lists.append(p.name)
        }
        if saved.copies > 0 {
            let e = ActivityEvent(kind: "add", summary: "Brought \(saved.copies == 1 ? "1 card" : "\(saved.copies) cards") over from Collectr")
            context.insert(e); saved.records.append(e)
        }
        do { try context.save() } catch { context.rollback(); throw error }
        return saved
    }

    static func wished(_ all: [WishlistEntry]) -> [Have] {
        all.compactMap { w in w.kind == .printing ? w.cardID.map { Have(card: $0, version: w.variantID, count: 1) } : nil }
    }

    /// The day a card was added in Collectr. The first in the file is the latest of its day, and no two have the same moment.
    private static func moment(_ row: CollectrRow, _ n: Int, of all: Int, now: Date, calendar: Calendar) -> Date {
        let ago = now.addingTimeInterval(-Double(n))
        guard var day = row.added else { return ago }
        day.hour = 12
        guard let noon = calendar.date(from: day) else { return ago }
        let at = noon.addingTimeInterval(Double((all - n) % 36_000))
        return at > now ? ago : at
    }

    /// Your notes, your own price, and what the name says that the version doesn't.
    private func notes(_ i: Item) -> String {
        var out = i.row.notes.isEmpty ? [] : [i.row.notes]
        if let p = i.row.ownPrice { out.append("Your price in Collectr: \(p == p.rounded() ? "\(Int(p))" : "\(p)")") }
        if i.variantID == nil || i.options.isEmpty { out.append("In Collectr: \([i.row.name, i.row.set, i.row.variance].filter { !$0.isEmpty }.joined(separator: ", "))") }
        return out.joined(separator: "\n")
    }
}
