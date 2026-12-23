#if DEBUG
import Foundation
import SwiftData

/// Made-up copies, binders and lists for screenshots. Debug builds only, and only in an in-memory store.
@MainActor enum DemoCollection {
    static func fill(_ context: ModelContext, from c: CatalogStore) {
        guard ((try? context.fetchCount(FetchDescriptor<Holding>())) ?? 0) == 0 else { return }
        let day: TimeInterval = 86_400
        func hold(_ card: Card, _ n: Int, _ when: Int) {
            let h = Holding(cardID: card.id, variantID: card.defaultVariant ?? c.variants(card: card.id).first?.variantID, condition: n % 7 == 0 ? .lp : .nm, quantity: n % 9 == 0 ? 3 : 1)
            h.createdAt = Date(timeIntervalSinceNow: -Double(when) * day); h.updatedAt = h.createdAt
            if n % 3 == 0 { h.purchasePrice = Double(4 + n * 7 % 90); h.purchaseDate = h.createdAt }
            if n % 5 == 0 { h.storageLocation = "Blue binder" }
            if n % 11 == 0 { h.gradingCompany = "PSA"; h.grade = "9" }
            context.insert(h)
        }
        let base = c.cards(inSet: "english/base-set"), modern = c.cards(inSet: "english/scarlet-violet-151"), ja = c.cards(inSet: "japanese/pokemon-card-151")
        for (n, card) in base.enumerated() where n % 5 != 3 { hold(card, n, 200 - n) }
        for (n, card) in modern.enumerated() where n % 3 == 0 || n > 180 { hold(card, n, max(1, 160 - n / 2)) }
        for (n, card) in ja.enumerated() where n % 6 == 1 { hold(card, n, 30 + n / 3) }

        for (n, card) in modern.filter({ $0.isFullArt }).enumerated() where n % 3 == 1 && n < 24 {
            let w = WishlistEntry(printing: card.id, variantID: card.defaultVariant, name: card.title)
            w.priority = n / 3 % 3 + 1; w.targetPrice = n % 2 == 0 ? Double(20 + n * 5) : nil
            context.insert(w)
        }
        func binder(_ name: String, _ cards: [Card], columns: Int = 3, rows: Int = 3) {
            let b = Binder(name: name, mode: .printing)
            b.layout = BinderEngine.build(refs: cards.map { PocketRef(kind: .printing, cardID: $0.id, variantID: $0.defaultVariant) }, columns: columns, rows: rows)
            context.insert(b)
        }
        binder("Charizard", c.cards(species: 6, scope: .both))
        binder("151 illustration rares", modern.filter { $0.isFullArt })
        binder("Base Set holos", base.filter { $0.rarity == "Holo Rare" })
        binder("Eevee and friends", [133, 134, 135, 136].flatMap { c.cards(species: $0, scope: .both) }, columns: 2, rows: 2)

        let trades = UserList(name: "Up for trade", kind: .manual); trades.cardIDs = modern.enumerated().filter { $0.offset % 17 == 0 }.map(\.element.id)
        let pikachu = UserList(name: "Every Pikachu", kind: .species, parameter: "25")
        context.insert(trades); context.insert(pikachu)
        for (n, card) in modern.prefix(4).enumerated() { let e = ActivityEvent(kind: "add", summary: "Added \(card.title)", cardID: card.id); e.date = Date(timeIntervalSinceNow: -Double(n) * day); context.insert(e) }
        let p = UserProfile(); p.name = "Robin"; p.bio = "Base Set holos and anything with a Charizard on it."
        context.insert(p)
        try? context.save()
    }
}
#endif
