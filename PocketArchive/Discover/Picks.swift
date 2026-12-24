import SwiftUI
import SwiftData

// Artworks you saved, blind or while browsing. A pick stands for the illustration, not for one printing of it.

enum Picks {
    /// Saves an artwork you can see the card of, or takes it out again. A skipped one is saved after all.
    @MainActor static func toggle(_ card: Card, in context: ModelContext) {
        let key = CatalogStore.artKey(card)
        let have = (try? context.fetch(FetchDescriptor<ArtPick>(predicate: #Predicate<ArtPick> { $0.artKey == key }))) ?? []
        if let saved = have.first(where: { $0.state == .saved }) { context.delete(saved) }
        else if let p = have.first { p.state = .saved; p.revealedAt = p.revealedAt ?? Date() }
        else { context.insert(ArtPick(artKey: key, cardID: card.id, state: .saved, blind: false)) }
    }

    /// The artworks behind some picks, in the same order.
    static func arts(_ picks: [ArtPick], _ catalog: CatalogStore?) -> [Art] {
        guard let catalog else { return [] }
        let known = Dictionary(catalog.arts(keys: picks.map(\.artKey)).map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        return picks.enumerated().compactMap { i, p in
            known[p.artKey] ?? catalog.card(p.cardID).map { Art(id: -1 - i, key: p.artKey, card: $0, look: 0, dex: 0, light: 0.5, vivid: 0.3, printings: 1, kind: .pokemon, crop: catalog.crop($0)) }
        }
    }

    /// The pockets for some picks: any printing of the artwork fills one.
    static func refs(_ cards: [Card]) -> [PocketRef] {
        cards.map { c in c.paintingID.map { PocketRef(kind: .artwork, cardID: c.id, paintingID: $0) } ?? PocketRef(kind: .printing, cardID: c.id, variantID: c.defaultVariant) }
    }
}

/// The heart that keeps an artwork.
struct PickButton: View {
    let card: Card
    @Query private var picks: [ArtPick]
    @Environment(\.modelContext) private var context
    init(card: Card) {
        self.card = card
        let key = CatalogStore.artKey(card)
        _picks = Query(filter: #Predicate<ArtPick> { $0.artKey == key && $0.stateRaw == "saved" })
    }
    var body: some View {
        let on = !picks.isEmpty
        Button { Picks.toggle(card, in: context) } label: {
            Label(on ? "Saved" : "Save artwork", systemImage: on ? "heart.fill" : "heart").foregroundStyle(on ? Picks.tint : Color.primary).frame(maxWidth: .infinity)
        }
        .buttonStyle(PillStyle(kind: .soft, fills: true))
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityLabel(on ? "Saved to your art picks" : "Save to your art picks").accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("save-artwork")
    }
}
extension Picks { static let tint = Color(hex: "E0457B") }

/// What a long press on an artwork offers, wherever it is shown.
struct ArtMenu: View {
    let card: Card
    let picked: Bool
    @Binding var listing: Card?
    @Binding var pocketing: Card?
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var model
    var body: some View {
        Button(picked ? "Remove from art picks" : "Save to art picks", systemImage: picked ? "heart.slash" : "heart") { Picks.toggle(card, in: context) }
        Button("Add to list…", systemImage: "list.bullet.rectangle") { listing = card }
        Button("Add to binder…", systemImage: "book.closed") { pocketing = card }
        if model.gates.isOpen(.visualSimilarity) { Button("Follow look-alikes", systemImage: "sparkle.magnifyingglass") { model.open(.lookalikes(card.id)) } }
    }
}

private struct ArtSheets: ViewModifier {
    @Binding var listing: Card?
    @Binding var pocketing: Card?
    func body(content: Content) -> some View {
        content
            .sheet(item: $listing) { AddToListSheet(cardID: $0.id) }
            .sheet(item: $pocketing) { AddToBinderSheet(ref: Picks.refs([$0])[0]) }
    }
}
extension View {
    /// The sheets `ArtMenu` opens.
    func artSheets(listing: Binding<Card?>, pocketing: Binding<Card?>) -> some View { modifier(ArtSheets(listing: listing, pocketing: pocketing)) }
}

// MARK: Your art picks

/// Every artwork you saved or skipped, and what you can make of them.
struct PicksView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @Query(sort: \ArtPick.decidedAt, order: .reverse) private var picks: [ArtPick]
    @Query private var holdings: [Holding]
    @State private var showing = ArtPickState.saved
    @State private var composing: BinderSeed?
    @State private var listing: Card?
    @State private var pocketing: Card?
    @State private var asking: ArtPick?
    @State private var made: String?
    @State private var binder: Binder?

    var body: some View {
        let saved = picks.filter { $0.state == .saved }, skipped = picks.filter { $0.state == .skipped }
        let secret = saved.filter(\.isSecret), open = saved.filter { !$0.isSecret }
        PageColumn(spacing: 18) {
            if let made { MadeNote(text: made, binder: binder) }
            if saved.isEmpty && skipped.isEmpty {
                EmptyStateView(symbol: "heart.fill", title: "Nothing picked yet", message: "Save artwork with the heart on a card's page, or choose blind: ten pictures, no names, no prices.",
                               action: model.catalog?.knowsArtwork == true ? "Open the blind gallery" : nil) { model.open(.blind(ArtQuery())) }
            } else {
                if !skipped.isEmpty {
                    SegmentBar(selection: $showing, segments: [Segment(value: .saved, title: "Saved (\(saved.count))"), Segment(value: .skipped, title: "Skipped (\(skipped.count))")])
                }
                if showing == .saved || skipped.isEmpty {
                    if !secret.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Still secret", subtitle: "Tap one to turn it over") {
                                if secret.count > 1 { Button("Reveal all \(secret.count)") { withAnimation(.snappy) { secret.forEach { $0.revealedAt = Date() } } }.font(.subheadline.weight(.semibold)).hitTarget().accessibilityIdentifier("reveal-all") }
                            }
                            RevealGrid(picks: secret)
                        }
                    }
                    if !open.isEmpty {
                        if !secret.isEmpty { SectionHeader(title: "Revealed") }
                        wall(open)
                    }
                    if saved.isEmpty { EmptyStateView(symbol: "heart.fill", title: "Nothing saved", message: "What you skipped is under Skipped.") }
                } else {
                    Text("Tap one to save it after all, or to let it come up again.").font(.footnote).foregroundStyle(.secondary)
                    ArtWall(arts: Picks.arts(skipped, model.catalog)) { a in
                        Button { asking = skipped.first { $0.artKey == a.key } } label: { ArtTile(art: a, named: false) }.buttonStyle(.pressable).accessibilityLabel("Skipped artwork")
                    }
                }
            }
        }
        .navigationTitle("Art picks").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.catalog?.knowsArtwork == true { NavigationLink(value: Route.blind(ArtQuery())) { Image(systemName: "eye.slash") }.accessibilityLabel("Choose blind") }
            if !open.isEmpty {
                Menu {
                    Button("Design a spread", systemImage: "book.pages") { composing = BinderSeed(title: "Art picks", cards: Picks.arts(open, model.catalog).map(\.card)) }
                    Button("Make a binder", systemImage: "book.closed") { binder(open) }
                    Button("Make a list", systemImage: "list.bullet.rectangle") { list(open) }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("Use these picks").accessibilityIdentifier("picks-menu")
            }
        }
        .confirmationDialog("Skipped artwork", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .hidden, presenting: asking) { p in
            Button("Save after all") { withAnimation { p.state = .saved; p.decidedAt = Date() } }
            Button("Let it come up again") { withAnimation { context.delete(p) } }
            Button("Open its card") { model.open(.card(p.cardID)) }
        }
        .artSheets(listing: $listing, pocketing: $pocketing)
        .spreadComposer($composing)
        .accessibilityIdentifier("art-picks")
    }

    private func wall(_ open: [ArtPick]) -> some View {
        let copies = holdings.countByCard
        return ArtWall(arts: Picks.arts(open, model.catalog)) { a in
            NavigationLink(value: Route.card(a.card.id)) { ArtTile(art: a, owned: copies[a.card.id] ?? 0) }.buttonStyle(.pressable)
                .contextMenu { ArtMenu(card: a.card, picked: true, listing: $listing, pocketing: $pocketing) }
        }
    }

    private func binder(_ open: [ArtPick]) {
        let b = Binder(name: name("Art picks", among: (try? context.fetch(FetchDescriptor<Binder>()))?.map(\.name) ?? []), mode: .artwork)
        b.layout = BinderEngine.build(refs: Picks.refs(Picks.arts(open, model.catalog).map(\.card)))
        context.insert(b)
        withAnimation { binder = b; made = "Created “\(b.name)”" }
    }
    private func list(_ open: [ArtPick]) {
        let l = UserList(name: name("Art picks", among: (try? context.fetch(FetchDescriptor<UserList>()))?.map(\.name) ?? []), kind: .manual)
        l.cardIDs = Picks.arts(open, model.catalog).map(\.card.id)
        context.insert(l)
        withAnimation { binder = nil; made = "Created “\(l.name)” in Lists" }
    }
    private func name(_ base: String, among used: [String]) -> String {
        used.contains(base) ? (2...).lazy.map { "\(base) \($0)" }.first { !used.contains($0) }! : base
    }
}
