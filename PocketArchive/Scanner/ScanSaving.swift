import Foundation
import SwiftData

extension ModelContext {
    /// Changes and saves as one piece. When any of it fails, nothing of it stays behind to be stored by the next save.
    /// What was edited before is saved first, so taking this back doesn't touch it.
    func inOnePiece<T>(saving: (ModelContext) throws -> Void = { try $0.save() }, _ change: () throws -> T) throws -> T {
        try save()
        do { let out = try change(); try saving(self); return out } catch { rollback(); throw error }
    }
}

/// What scanned cards become in the collection. A record gets the id of its scan. So a scan can't be counted twice: not by trying
/// again after a failure, and not when the app was closed after saving and before the scans had left the basket.
struct ScanRecords {
    var holdings: [Holding] = []
    var notes: [ActivityEvent] = []

    /// Puts them into the store, the last one last. Saving is up to the caller.
    static func make(_ scans: [(item: ScanItem, count: Int)], place: String = "", portfolio: UUID?, catalog: CatalogStore, in context: ModelContext) throws -> ScanRecords {
        let ids = scans.map(\.item.id)
        let here = Set(try context.fetch(FetchDescriptor<Holding>(predicate: #Predicate<Holding> { ids.contains($0.id) })).map(\.id))
        var out = ScanRecords()
        for (item, n) in scans where !here.contains(item.id) {
            guard let card = catalog.card(item.cardID) else { continue }
            let h = Holding(cardID: item.cardID, variantID: item.variantID, condition: item.condition, quantity: n)
            h.id = item.id
            if let l = item.otherLanguage, let name = CardLanguage.names[l] { h.notes = "Printed in \(name)" }
            h.storageLocation = place; h.portfolioID = portfolio
            let version = catalog.variants(card: item.cardID).first { $0.variantID == item.variantID }?.name
            let note = ActivityEvent(kind: "add", summary: "Added \(n)× \(card.title)\(version.map { " (\($0))" } ?? "")", cardID: card.id)
            context.insert(h); context.insert(note)
            out.holdings.append(h); out.notes.append(note)
        }
        return out
    }
    func delete(from context: ModelContext) {
        for h in holdings { context.delete(h) }
        for n in notes { context.delete(n) }
    }
}

extension ScanBasket {
    /// The scans for where scans go now. A card this catalog doesn't have can't be recorded, as after a change of the pack:
    /// its scan waits here, with its photo, until the user finds the card or removes the scan.
    func sorted(_ catalog: CatalogStore?) -> (known: [ScanItem], unknown: [ScanItem]) {
        let all = current.map { ($0, catalog?.card($0.cardID) != nil) }
        return (all.filter(\.1).map(\.0), all.filter { !$0.1 }.map(\.0))
    }

    /// Adds the scans to the collection, all of them or none, and says how many cards that were. Only saved ones leave the basket.
    func addCurrent(to context: ModelContext, portfolio: UUID?, catalog: CatalogStore, saving: (ModelContext) throws -> Void = { try $0.save() }) throws -> Int {
        let known = sorted(catalog).known
        guard !known.isEmpty else { return 0 }
        _ = try context.inOnePiece(saving: saving) {
            try ScanRecords.make(known.reversed().map { ($0, $0.quantity) }, portfolio: portfolio, catalog: catalog, in: context)   // the last one scanned is the last one added
        }
        takeOut(Set(known.map(\.id)))
        return known.reduce(0) { $0 + $1.quantity }
    }

    /// Scans that joined the collection just before the app was closed are done with.
    func forget(saved ids: Set<UUID>) {
        let done = Set(items.map(\.id)).intersection(ids)
        if !done.isEmpty { takeOut(done) }
    }

    // MARK: Into a binder

    /// Scans that went into a binder, and all it takes to undo that.
    struct Placed {
        let binder: Binder, before: BinderLayout, plan: ScanPlan, taken: Taking
        /// Copies the collection doesn't have.
        let missing: [(item: ScanItem, count: Int)]
        var records = ScanRecords()
    }

    /// Changes the binder as planned, and with `record` puts the missing copies into the collection as well: all of it or nothing.
    func place(_ p: ScanPlacing, missing: [(item: ScanItem, count: Int)], record: Bool, portfolio: UUID?, catalog: CatalogStore, in context: ModelContext,
               saving: (ModelContext) throws -> Void = { try $0.save() }) throws -> Placed {
        let records: ScanRecords
        do {
            records = try context.inOnePiece(saving: saving) {
                if p.plan.layout != p.before { p.binder.layout = p.plan.layout }
                return record ? try ScanRecords.make(missing, place: p.binder.name, portfolio: portfolio, catalog: catalog, in: context) : ScanRecords()
            }
        } catch { if p.binder.layout != p.before { p.binder.layout = p.before }; throw error }
        return Placed(binder: p.binder, before: p.before, plan: p.plan, taken: takeOut(Set(p.plan.steps.map(\.copy.item))), missing: missing, records: records)
    }

    /// Takes the cards out of the binder and the collection again, and the scans are back. If that can't be saved, all stays as it is.
    func undo(_ d: Placed, in context: ModelContext, saving: (ModelContext) throws -> Void = { try $0.save() }) throws {
        let now = d.binder.layout
        putBack(d.taken)   // first: should the app end in between, they are not lost, and `forget` knows the ones still recorded
        do {
            try context.inOnePiece(saving: saving) {
                if now == d.plan.layout, now != d.before { d.binder.layout = d.before }
                d.records.delete(from: context)
            }
        } catch {
            if d.binder.layout != now { d.binder.layout = now }
            takeOut(Set(d.taken.items.map(\.item.id)))
            throw error
        }
    }
}
