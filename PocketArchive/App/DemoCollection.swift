#if DEBUG
import Foundation
import SwiftData

/// Made-up copies, binders and lists for screenshots. Debug builds only, and only in an in-memory store.
@MainActor enum DemoCollection {
    /// A clean start for a demo run that writes to the real store. Nothing of a real phone can be lost this way.
    static func wipe() {
        #if targetEnvironment(simulator)
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        for name in ["PocketArchive.store", "PocketArchive.store-shm", "PocketArchive.store-wal", "Scans", "Spreads"] { try? FileManager.default.removeItem(at: support.appendingPathComponent(name)) }
        #endif
    }

    /// `pile`: as much as someone may have after many years, for `SpeedTour`.
    static func fill(_ context: ModelContext, from c: CatalogStore, pile: Bool = false) {
        guard ((try? context.fetchCount(FetchDescriptor<Holding>())) ?? 0) == 0 else { return }
        let day: TimeInterval = 86_400
        // Two portfolios. The other cards are in none.
        let vintage = Portfolio(name: "Vintage"), japanese = Portfolio(name: "From Japan")
        vintage.createdAt = Date(timeIntervalSinceNow: -200 * day); japanese.createdAt = Date(timeIntervalSinceNow: -30 * day)
        context.insert(vintage); context.insert(japanese)
        func hold(_ card: Card, _ n: Int, _ when: Int) {
            let h = Holding(cardID: card.id, variantID: card.defaultVariant ?? c.variants(card: card.id).first?.variantID, condition: n % 7 == 0 ? .lp : .nm, quantity: n % 9 == 0 ? 3 : 1)
            h.createdAt = Date(timeIntervalSinceNow: -Double(when) * day); h.updatedAt = h.createdAt
            if n % 3 == 0 { h.purchasePrice = Double(4 + n * 7 % 90); h.purchaseDate = h.createdAt }
            if n % 5 == 0 { h.storageLocation = "Blue binder" }
            if n % 11 == 0 { h.gradingCompany = "PSA"; h.grade = "9" }
            h.portfolioID = card.setID == "english/base-set" ? vintage.id : card.setID == "japanese/pokemon-card-151" ? japanese.id : nil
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
        // Wished for long ago, and in the collection since.
        if base.count > 5 { let w = WishlistEntry(printing: base[5].id, variantID: nil, name: base[5].title); w.createdAt = Date(timeIntervalSinceNow: -300 * day); context.insert(w) }
        func binder(_ name: String, _ cards: [Card], columns: Int = 3, rows: Int = 3) {
            let b = Binder(name: name, mode: .printing)
            b.layout = BinderEngine.build(refs: cards.map { PocketRef(kind: .printing, cardID: $0.id, variantID: $0.defaultVariant) }, columns: columns, rows: rows)
            context.insert(b)
        }
        binder("Charizard", c.cards(species: 6, scope: .both))
        binder("151 illustration rares", modern.filter { $0.isFullArt })
        binder("Base Set holos", base.filter { $0.rarity == "Holo Rare" })
        binder("Eevee and friends", [133, 134, 135, 136].flatMap { c.cards(species: $0, scope: .both) }, columns: 2, rows: 2)
        binder("Pikachu wall", Array(c.cards(species: 25, scope: .both).prefix(24)), columns: 4, rows: 4)   // larger than A4 and Letter

        let trades = UserList(name: "Up for trade", kind: .manual); trades.cardIDs = modern.enumerated().filter { $0.offset % 17 == 0 }.map(\.element.id)
        let pikachu = UserList(name: "Every Pikachu", kind: .species, parameter: "25")
        context.insert(trades); context.insert(pikachu)
        // Artworks chosen earlier: most of them known by now, two still a secret, one passed over.
        for (n, art) in c.arts(ArtQuery(kind: .pokemon), scope: .both).enumerated().filter({ $0.offset % 37 == 5 }).prefix(15).map({ ($0.offset, $0.element) }) {
            let secret = n == 5 || n == 42, pick = ArtPick(artKey: art.key, cardID: art.card.id, state: n == 79 ? .skipped : .saved, blind: secret || n % 2 == 0)
            if !secret { pick.revealedAt = Date() }
            pick.decidedAt = Date(timeIntervalSinceNow: -Double(n) * 3_600)
            context.insert(pick)
        }
        for (n, card) in modern.prefix(4).enumerated() { let e = ActivityEvent(kind: "add", summary: "Added \(card.title)", cardID: card.id); e.date = Date(timeIntervalSinceNow: -Double(n) * day); context.insert(e) }
        let p = UserProfile(); p.name = "Robin"; p.bio = "Base Set holos and anything with a Charizard on it."
        context.insert(p)
        if pile {
            var cards: [Card] = []
            for set in CatalogLanguage.allCases.flatMap(c.sets(language:)) where cards.count < 9_000 { cards += c.cards(inSet: set.id) }
            for (n, card) in cards.enumerated() {
                if n % 3 == 0 { hold(card, n, n / 5) }
                if n % 30 == 1 { context.insert(WishlistEntry(printing: card.id, variantID: card.defaultVariant, name: card.title)) }
                if n % 15 == 2 { let e = ActivityEvent(kind: "add", summary: "Added \(card.title)", cardID: card.id); e.date = Date(timeIntervalSinceNow: -Double(n) * 3_600); context.insert(e) }
            }
            let long = UserList(name: "A thousand cards", kind: .manual); long.cardIDs = cards.enumerated().filter { $0.offset % 9 == 4 }.map(\.element.id); context.insert(long)
            for k in 0..<20 { let l = UserList(name: "List \(k + 1)", kind: .manual); l.cardIDs = cards.dropFirst(k * 60).prefix(40).map(\.id); context.insert(l) }
            binder("A hundred pages", Array(cards.prefix(900)))
            for k in 0..<11 { binder("Binder \(k + 1)", Array(cards.dropFirst(900 + k * 160).prefix(160))) }
        }
        try? context.save()
    }
}
#endif
