import Foundation
import SwiftData

/// What becomes of a Collectr export: which card each row is, where each portfolio goes, and what of it isn't here yet.
struct CollectrPlan {
    /// Where the cards of a portfolio in Collectr go: into one of the same name, one you have, just the collection, or somewhere else.
    enum Goal: Hashable {
        case own, into(UUID), collection, wishlist, nowhere
        var isOwned: Bool { self != .wishlist && self != .nowhere }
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

    /// A portfolio in Collectr.
    struct Group: Identifiable {
        let name: String
        var goal: Goal
        /// Copies, or wishes.
        let count: Int
        /// The identity of the portfolio that is made for it here.
        let fresh = UUID()
        var id: String { name }
        var title: String { name.typed(or: "Collectr") }
    }

    var items: [Item]
    var groups: [Group]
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
        groups = names.map { Group(name: $0, goal: CollectrRow.namesWishes($0) ? .wishlist : $0.isEmpty ? .collection : .own, count: count($0)) }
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
        let g = groups.first { $0.name == item.row.portfolio }?.goal ?? .collection
        return g != .nowhere && item.row.isWatched ? .wishlist : g
    }

    // MARK: What is new

    /// A card you have, or wish for.
    struct Have { let card: String, version: String?, count: Int; var portfolio: UUID? = nil }
    /// What a file adds to what is here.
    struct Change: Equatable {
        /// Copies that aren't here yet, by row.
        var new: [Int: Int] = [:]
        /// Copies that are here and in no portfolio, and go into the one the file has them in.
        var sorted: [Sorted] = []
        struct Sorted: Equatable { let have: Int, row: Int, count: Int }
        var newCopies: Int { new.values.reduce(0, +) }
        var sortedCopies: Int { sorted.reduce(0) { $0 + $1.count } }
    }

    /// The portfolio here that the cards of one in the file go into. One that has yet to be made has its identity already.
    func portfolio(of group: Group, here: [PortfolioName]) -> UUID? {
        switch group.goal {
        case .own: here.first { $0.name == group.title }?.id ?? group.fresh
        case .into(let id): id
        default: nil
        }
    }

    /// Finds each copy of the file among those that are here, wherever they are by now: one you have moved since isn't added again.
    func change(have: [Have], here: [PortfolioName] = []) -> Change {
        var out = Change(), left = have.map(\.count), byCard: [String: [Int]] = [:]
        if onlyMissing { for (n, h) in have.enumerated() { byCard[h.card, default: []].append(n) } }
        let homes = Dictionary(groups.map { ($0.name, portfolio(of: $0, here: here)) }, uniquingKeysWith: { a, _ in a })
        let mine = items.filter { $0.state == .known && goal(of: $0).isOwned }
        for i in mine { out.new[i.id] = i.row.quantity }
        // First copies of the same version, then those of which one side doesn't know it. In each case the ones in the right portfolio
        // come first, then those in none, then the others.
        for exact in [true, false] {
            for place in 0...2 {
                for i in mine {
                    guard let card = i.cardID, let want = out.new[i.id], want > 0, let candidates = byCard[card] else { continue }
                    let own = i.variantID, home = homes[i.row.portfolio] ?? nil
                    for n in candidates where left[n] > 0 {
                        let h = have[n]
                        guard exact ? h.version == own : (own == nil || h.version == nil) && h.version != own else { continue }
                        guard place == 0 ? h.portfolio == home : place == 1 ? h.portfolio == nil : true else { continue }
                        let taken = min(left[n], out.new[i.id] ?? 0)
                        guard taken > 0 else { break }
                        left[n] -= taken; out.new[i.id, default: 0] -= taken
                        if home != nil && h.portfolio == nil { out.sorted.append(.init(have: n, row: i.id, count: taken)) }
                    }
                }
            }
        }
        out.new = out.new.filter { $0.value > 0 }
        return out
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
        var copies = 0, wishes = 0
        /// Copies that were here already and went into a portfolio.
        var sorted = 0
        /// The portfolios something went into.
        var portfolios: [PortfolioName] = []
        /// Entries whose version isn't known yet.
        var unsorted = 0
        /// What was made, so it can be taken back.
        fileprivate(set) var records: [any PersistentModel] = []
        /// Copies that were in no portfolio, and those that a part was taken from.
        fileprivate var moved: [Holding] = [], parted: [(whole: Holding, count: Int)] = []
        /// Takes copies out of their portfolios that were here before. The records are for the app to take out.
        @MainActor func unsort() {
            for h in moved where h.modelContext != nil { h.portfolioID = nil }
            for p in parted where p.whole.modelContext != nil { p.whole.quantity += p.count }
        }
    }

    @MainActor func save(in context: ModelContext, catalog: CatalogStore, now: Date = Date(), calendar: Calendar = .current) throws -> Saved {
        let holdings = try context.fetch(FetchDescriptor<Holding>()), wishes = try context.fetch(FetchDescriptor<WishlistEntry>())
        let here = try context.fetch(FetchDescriptor<Portfolio>(sortBy: [SortDescriptor(\.createdAt)])).map { PortfolioName(id: $0.id, name: $0.name) }
        let change = change(have: holdings.map(Self.have), here: here)
        let wished = Set(newWishes(have: Self.wished(wishes)))
        let homes = Dictionary(groups.map { ($0.name, portfolio(of: $0, here: here)) }, uniquingKeysWith: { a, _ in a })
        var saved = Saved(), used = Set<UUID>()
        for (n, i) in items.enumerated() {
            guard let card = i.cardID, !i.leftOut else { continue }
            let at = Self.moment(i.row, n, of: items.count, now: now, calendar: calendar)
            if let count = change.new[i.id] {
                let h = Holding(cardID: card, variantID: i.variantID, condition: i.row.conditionHere, quantity: count)
                if let g = i.row.graded { h.gradingCompany = g.company; h.grade = g.grade }
                if let paid = i.row.paid { h.purchasePrice = paid; h.purchaseDate = i.row.added == nil ? nil : at }
                h.notes = notes(i); h.createdAt = at; h.updatedAt = at
                if let p = homes[i.row.portfolio] ?? nil { h.portfolioID = p; used.insert(p) }
                context.insert(h); saved.records.append(h); saved.copies += count
                if i.variantID == nil { saved.unsorted += 1 }
            } else if wished.contains(i.id) {
                let w = WishlistEntry(printing: card, variantID: i.variantID, name: catalog.card(card)?.title ?? i.row.name)
                w.quantity = max(i.row.quantity, 1); w.notes = notes(i); w.createdAt = at
                context.insert(w); saved.records.append(w); saved.wishes += 1
            }
        }
        let source = Dictionary(items.map { ($0.id, $0.row.portfolio) }, uniquingKeysWith: { a, _ in a })
        for s in change.sorted {
            guard let p = source[s.row].flatMap({ homes[$0] ?? nil }) else { continue }
            let h = holdings[s.have]
            if s.count < h.quantity {   // some of these copies are in another portfolio, or not in the file
                var part = BackupService.HoldingDTO(h)
                part.id = nil   // these are other copies than the ones that stay
                part.quantity = s.count; part.portfolio = p
                h.quantity -= s.count
                let x = part.record
                context.insert(x); saved.records.append(x); saved.parted.append((h, s.count))
            } else { h.portfolioID = p; saved.moved.append(h) }
            used.insert(p); saved.sorted += s.count
        }
        for (n, g) in groups.enumerated() {
            guard let id = portfolio(of: g, here: here), used.contains(id), !saved.portfolios.contains(where: { $0.id == id }) else { continue }
            let old = here.first { $0.id == id }
            saved.portfolios.append(old ?? PortfolioName(id: id, name: g.title))
            if old == nil {
                let p = Portfolio(name: g.title); p.id = id; p.createdAt = now.addingTimeInterval(Double(n) / 1_000)   // in the order of the file
                context.insert(p); saved.records.append(p)
            }
        }
        if saved.copies > 0 {
            let e = ActivityEvent(kind: "add", summary: "Brought \(saved.copies == 1 ? "1 card" : "\(saved.copies) cards") over from Collectr")
            context.insert(e); saved.records.append(e)
        }
        do { try context.save() } catch { context.rollback(); throw error }
        return saved
    }

    static func have(_ h: Holding) -> Have { Have(card: h.cardID, version: h.variantID, count: h.quantity, portfolio: h.portfolioID) }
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
