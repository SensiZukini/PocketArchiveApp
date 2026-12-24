import SwiftUI
import SwiftData

/// One card. The picture comes first and lights the page; then what you can do with it, what it's worth, which versions
/// exist, the facts, and where its artwork leads.
struct CardDetailView: View {
    let cardID: String
    @Environment(AppModel.self) private var model
    @Query private var holdings: [Holding]
    @Query private var wishes: [WishlistEntry]
    @State private var viewing = false
    @State private var addVariant: CardVariant?
    @State private var reportOpen = false
    @State private var compareOpen = false
    @State private var offerFulfil: WishlistEntry?
    @State private var prices: [String: [MarketPrice]]?
    @State private var added = 0

    var body: some View {
        if let catalog = model.catalog, let card = catalog.card(cardID) {
            let variants = catalog.variants(card: cardID)
            let set = catalog.set(card.setID)
            PageColumn(light: .card(card, catalog, height: 560), spacing: 32) {
                VStack(alignment: .leading, spacing: 22) {
                    HeldCard(card: card, foil: Foil(finish: (variants.first { $0.variantID == card.imageVariant ?? card.defaultVariant } ?? variants.first)?.finish)) { viewing = true }
                    CardHeading(card: card, set: set)
                    CardActions(card: card, variants: variants, owned: holdings.filter { $0.cardID == cardID }.reduce(0) { $0 + $1.quantity },
                                onAdd: { addVariant = $0 }, onCompare: { compareOpen = true })
                }
                CopiesPanel(card: card, variants: variants)
                if let d = catalog.cardDescription(card.id), !d.isEmpty { ExpandableText(text: d, lines: 4) }
                CardTextPanel(card: card)
                MarketPanel(card: card, variants: variants, pricesOpen: model.gates.isOpen(.prices), prices: $prices)
                VariantTable(card: card, variants: variants, holdings: holdings, prices: prices ?? [:]) { addVariant = $0 }
                CardFacts(card: card, set: set, catalog: catalog)
                CardDiscovery(card: card)
                MarketLinks(card: card, setName: set?.englishName ?? "")
                ProvenanceCaption(card: card, variants: variants, isFixture: catalog.isFixture)
            }
            .navigationTitle(card.title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Menu {
                    Button("Compare printings", systemImage: "rectangle.split.2x1") { compareOpen = true }
                    Button("Report wrong image", systemImage: "exclamationmark.bubble") { reportOpen = true }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("More")
            }
            .sensoryFeedback(.success, trigger: added)
            .fullScreenCover(isPresented: $viewing) { CardViewer(card: card, foil: Foil(finish: (variants.first { $0.variantID == card.imageVariant ?? card.defaultVariant } ?? variants.first)?.finish)) }
            .sheet(item: $addVariant) { v in
                AddHoldingSheet(card: card, variant: v, variants: variants) { holding in
                    added += 1
                    offerFulfil = WishMatcher.match(holding, in: wishes, catalog: catalog)
                }
            }
            .sheet(isPresented: $reportOpen) { ReportImageSheet(card: card) }
            .sheet(isPresented: $compareOpen) { PaperNavigationStack { CompareView(left: card).routeDestinations() } }
            .alert(item: $offerFulfil) { w in
                Alert(title: Text("Mark wishlist target fulfilled?"),
                      message: Text("\(w.displayName) matches what you just added. Nothing changes unless you confirm."),
                      primaryButton: .default(Text("Mark fulfilled")) { w.setState(.fulfilled, note: "Matched an added copy") },
                      secondaryButton: .cancel(Text("Not now")))
            }
        } else {
            EmptyStateView(symbol: "questionmark", title: "Card not found", message: cardID)
        }
    }
}

// MARK: The picture

/// The card at the top of its page. It leans as the phone leans, and foil finishes catch the light. Tap to pick it up.
struct HeldCard: View {
    let card: Card
    let foil: Foil
    let open: () -> Void
    @State private var tilt = CardTilt()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Button(action: open) {
            CardPicture(card: card, maxPixel: 1100, explains: true)
                .overlay { FoilSheen(foil: foil, fullArt: card.isFullArt, x: tilt.x, y: tilt.y).clipShape(CardShape()) }
                .compositingGroup()
                .rotation3DEffect(.degrees(tilt.x * 11), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
                .rotation3DEffect(.degrees(tilt.y * -9), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
                .shadow(color: .black.opacity(0.32), radius: 22, x: -tilt.x * 10, y: 14 + tilt.y * 6)
                .containerRelativeFrame(.horizontal) { w, _ in min(320, w * 0.72) }
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.pressable)
        .padding(.top, 10)
        .accessibilityLabel("Look at the card closely")
        .onAppear { if !reduceMotion { tilt.start() } }
        .onDisappear { tilt.stop() }
        .onChange(of: phase) { _, p in if p == .active && !reduceMotion { tilt.start() } else { tilt.stop() } }
    }
}

/// The card alone in a dark room: drag to tilt it, pinch or double-tap to come closer, drag to move around when close.
struct CardViewer: View {
    let card: Card
    let foil: Foil
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var tilt = CardTilt()
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero

    var body: some View {
        ZStack {
            Color(hex: "0B0A12").ignoresSafeArea()
            if let catalog = model.catalog {
                LinearGradient(colors: catalog.glow(of: card), startPoint: .topLeading, endPoint: .bottomTrailing)
                    .blur(radius: 120, opaque: true).opacity(0.45).ignoresSafeArea()
            }
            CardPicture(card: card, maxPixel: 1800, explains: true)
                .overlay { FoilSheen(foil: foil, fullArt: card.isFullArt, x: tilt.x, y: tilt.y).clipShape(CardShape()) }
                .compositingGroup()
                .rotation3DEffect(.degrees(tilt.x * 24), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                .rotation3DEffect(.degrees(tilt.y * -20), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                .shadow(color: .black.opacity(0.5), radius: 30, x: -tilt.x * 18, y: 20)
                .padding(.horizontal, 26)
                .scaleEffect(scale).offset(offset)
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2)
            .onChanged { d in
                if scale > 1.02 { offset = CGSize(width: baseOffset.width + d.translation.width, height: baseOffset.height + d.translation.height) }
                else { withAnimation(.interactiveSpring) { tilt.drag(d.translation, in: 320) } }
            }
            .onEnded { _ in
                if scale > 1.02 { baseOffset = offset } else { withAnimation(.spring(duration: 0.6, bounce: 0.45)) { tilt.settle() } }
            })
        .simultaneousGesture(MagnifyGesture()
            .onChanged { scale = max(1, min(baseScale * $0.magnification, 6)) }
            .onEnded { _ in baseScale = scale; if scale <= 1.02 { reset() } })
        .onTapGesture(count: 2) { if scale > 1.02 { reset() } else { withAnimation(.snappy) { scale = 2.4; baseScale = 2.4 } } }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).foregroundStyle(.white).frame(width: 44, height: 44).background(.white.opacity(0.16), in: Circle()) }
                .accessibilityLabel("Close").padding(16)
        }
        .overlay(alignment: .bottom) {
            Text(scale > 1.02 ? "Drag to move around. Double-tap to step back." : "Drag to tilt. Pinch or double-tap to come closer.")
                .font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.65)).padding(.bottom, 12)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityAction(.escape) { dismiss() }
    }
    private func reset() { withAnimation(.snappy) { scale = 1; baseScale = 1; offset = .zero; baseOffset = .zero } }
}

// MARK: Name and actions

private struct CardHeading: View {
    let card: Card
    let set: CardSet?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            CardTitle(card: card, large: true)
            HStack(spacing: 7) {
                if let r = card.rarity { RarityMark(rarity: r) }
                Text([card.number, card.rarity].compactMap { $0 }.joined(separator: "  ·  ")).font(.subheadline.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            if let set {
                NavigationLink(value: Route.set(set.id)) {
                    HStack(spacing: 6) {
                        Text(set.englishName).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if card.language == .ja { LanguageBadge(language: .ja) }
                        Image(systemName: "chevron.right").font(.caption.weight(.bold))
                    }
                    .frame(minHeight: 32).contentShape(Rectangle())
                }
                .accessibilityLabel("Set: \(set.englishName), \(card.language.label)")
            }
        }
    }
}

/// Add, then the four other things people do with a card.
struct CardActions: View {
    let card: Card
    let variants: [CardVariant]
    let owned: Int
    let onAdd: (CardVariant) -> Void
    let onCompare: () -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.theme) private var theme
    @Query(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }) private var wanted: [WishlistEntry]
    @State private var listPicker = false
    @State private var binderPicker = false

    var body: some View {
        let printingWish = wanted.first { $0.kind == .printing && $0.cardID == card.id }
        let artWish = card.paintingID.flatMap { p in wanted.first { $0.kind == .artwork && $0.paintingID == p } }
        VStack(spacing: 18) {
            if let v = variants.first(where: { $0.variantID == card.defaultVariant }) ?? variants.first {
                Button { onAdd(v) } label: {
                    HStack(spacing: 8) {
                        Label(owned > 0 ? "Add another copy" : "Add to collection", systemImage: "plus")
                        if owned > 0 { OwnedSeal(count: owned) }
                    }
                }
                .buttonStyle(.pill).accessibilityIdentifier("add-to-collection")
            }
            HStack(alignment: .top) {
                Menu {
                    if let w = printingWish { Button("Remove this printing", systemImage: "star.slash", role: .destructive) { context.delete(w) } }
                    else {
                        Button("This exact printing", systemImage: "star") { context.insert(WishlistEntry(printing: card.id, variantID: nil, name: card.title)) }
                            .accessibilityIdentifier("wishlist-printing")
                    }
                    if let p = card.paintingID {
                        if let w = artWish { Button("Remove any printing of this artwork", systemImage: "star.slash", role: .destructive) { context.delete(w) } }
                        else {
                            Button("Any printing of this artwork", systemImage: "paintpalette") {
                                context.insert(WishlistEntry(artwork: p, language: nil, name: card.title + " (any printing)", sampleCardID: card.id))
                            }
                        }
                    }
                } label: { QuickActionLabel(title: printingWish != nil || artWish != nil ? "Wanted" : "Wishlist", symbol: "star", on: printingWish != nil || artWish != nil) }
                .accessibilityIdentifier("wishlist-menu")
                Button { binderPicker = true } label: { QuickActionLabel(title: "Binder", symbol: "book.closed") }.accessibilityLabel("Add to binder")
                Button { listPicker = true } label: { QuickActionLabel(title: "List", symbol: "list.bullet.rectangle") }.accessibilityLabel("Add to list")
                Button(action: onCompare) { QuickActionLabel(title: "Compare", symbol: "rectangle.split.2x1") }.accessibilityLabel("Compare printings")
            }
            .buttonStyle(.pressable)
        }
        .sensoryFeedback(.selection, trigger: wanted.count)
        .sheet(isPresented: $listPicker) { AddToListSheet(cardID: card.id) }
        .sheet(isPresented: $binderPicker) { AddToBinderSheet(ref: PocketRef(kind: .printing, cardID: card.id, variantID: card.defaultVariant)) }
    }
}

/// The copies you own. Nothing at all when you have none: the button above already says what to do.
struct CopiesPanel: View {
    let card: Card
    let variants: [CardVariant]
    @Query private var holdings: [Holding]
    init(card: Card, variants: [CardVariant]) {
        self.card = card; self.variants = variants
        let id = card.id
        _holdings = Query(filter: #Predicate<Holding> { $0.cardID == id }, sort: \Holding.createdAt)
    }
    var body: some View {
        if !holdings.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "Your copies")
                RowPanel {
                    ForEach(holdings) { h in
                        NavigationLink(value: Screen.holding(h)) {
                            HStack(spacing: 13) {
                                OwnedSeal(count: h.quantity, size: 26).frame(width: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(variants.first { $0.variantID == h.variantID }?.name ?? h.variantID ?? "Version not chosen").font(.body.weight(.medium))
                                    Text([h.gradingCompany.isEmpty ? h.condition.title : "\(h.gradingCompany) \(h.grade)", h.storageLocation].filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 6)
                                ChevronMark()
                            }
                            .padding(.horizontal, 16).padding(.vertical, 10).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if h != holdings.last { RowDivider() }
                    }
                }
            }
        }
    }
}

// MARK: Versions and facts

/// Every documented version of the card, with a diagram of its foil, today's price when there is one, and a button to add it.
struct VariantTable: View {
    let card: Card
    let variants: [CardVariant]
    let holdings: [Holding]
    var prices: [String: [MarketPrice]] = [:]
    let onAdd: (CardVariant) -> Void
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Versions", subtitle: "The ones the catalog documents. The coloured part is where each shines.")
            RowPanel {
                ForEach(variants) { v in
                    let q = holdings.quantity(card: card.id, variant: v.variantID)
                    HStack(spacing: 13) {
                        FoilSwatch(foil: Foil(finish: v.finish), width: 30).overlay(alignment: .bottomTrailing) { if q > 0 { OwnedSeal(count: q, size: 17).offset(x: 6, y: 4) } }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(v.name).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                            Text([v.editionLabel, v.finishLabel, v.stamp, v.distribution].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 4)
                        if let p = prices[v.variantID]?.first(where: { $0.price != nil }) { Text(p.formatted(p.price)).font(.subheadline.weight(.semibold).monospacedDigit()) }
                        Button { onAdd(v) } label: {
                            Image(systemName: "plus").font(.subheadline.weight(.bold)).frame(width: 34, height: 34).background(theme.well, in: Circle())
                        }
                        .buttonStyle(.pressable).hitTarget()
                        .accessibilityLabel("Add \(v.name) to collection").accessibilityIdentifier("add-\(v.variantID)")
                    }
                    .padding(.leading, 16).padding(.trailing, 10).padding(.vertical, 9)
                    if v != variants.last { RowDivider(inset: 59) }
                }
            }
        }
    }
}

struct CardFacts: View {
    let card: Card
    let set: CardSet?
    let catalog: CatalogStore
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Details")
            RowPanel {
                ForEach(Array(facts.enumerated()), id: \.offset) { i, f in
                    if i > 0 { RowDivider(inset: 16) }
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(f.0).font(.subheadline).foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Text(f.1).font(.subheadline.weight(.medium)).multilineTextAlignment(.trailing).textSelection(.enabled)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 11)
                    .accessibilityElement(children: .combine)
                }
            }
            if model.gates.isOpen(.pokedex) {
                let species = catalog.species(ofCard: card.id)
                if !species.isEmpty {
                    FlowLayout(spacing: 8) {
                        ForEach(species) { s in NavigationLink(value: Route.species(s.dex)) { Chip(title: "\(s.nameEN) in the Pokédex", energy: s.energy) }.buttonStyle(.pressable) }
                    }
                }
            }
        }
        if let p = card.paintingID {
            let siblings = catalog.cards(painting: p).filter { $0.id != card.id }
            if !siblings.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Same artwork", subtitle: "\(plural(siblings.count, "other printing"))")
                    CardStrip(cards: Array(siblings.prefix(30)))
                }
            }
        }
    }
    private var facts: [(String, String)] {
        [("Set", set?.englishName), ("Series", set?.eraName), ("Number", card.number), ("Rarity", card.rarity), ("Type", card.cardType == "pokemon" ? "Pokémon" : card.cardType?.asLabel),
         ("Illustrator", card.credit), ("Released", set.map { longDate($0.released) }), ("Language", card.language.label), ("Catalog ID", card.id)]
            .compactMap { k, v in v.flatMap { $0.isEmpty ? nil : (k, $0) } }
    }
}

struct ProvenanceCaption: View {
    let card: Card
    let variants: [CardVariant]
    let isFixture: Bool
    var body: some View {
        let pictured = variants.first { $0.variantID == card.imageVariant }?.name
        VStack(alignment: .leading, spacing: 6) {
            if isFixture { Note("Test data: card images are never included in the fixture.") }
            else if card.imageExact { Note("Picture: CardCorpus image of this card\(pictured.map { " (\($0))" } ?? ""). © its rights holders.") }
            else { Note("No picture of this exact card is published by the source, and no substitute is shown.") }
            if card.language == .ja { Note("English name from the CardCorpus reviewed mapping. The Japanese name is the one printed on the card.") }
        }
    }
}

// MARK: Marketplaces

struct MarketLinks: View {
    let card: Card
    let setName: String
    @Environment(AppModel.self) private var model

    private struct Site: Identifiable { let name: String; let detail: String; let url: String; var id: String { url } }

    var body: some View {
        let enc = PriceService.queryValue("\(card.language == .ja ? card.name : card.englishName) \(card.number ?? "") \(setName)")
        let sites = sites(enc)
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Find one", subtitle: "Product pages are for this exact card. Searches may include other printings.")
            RowPanel {
                ForEach(sites) { s in
                    Link(destination: URL(string: s.url) ?? URL(string: "https://example.invalid")!) {
                        HStack {
                            Text(s.name).font(.body.weight(.medium)).foregroundStyle(.primary)
                            Spacer()
                            Text(s.detail).font(.footnote).foregroundStyle(.secondary)
                            Image(systemName: "arrow.up.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 16).frame(minHeight: 50).contentShape(Rectangle())
                    }
                    if s.id != sites.last?.id { RowDivider(inset: 16) }
                }
            }
        }
    }

    private func sites(_ enc: String) -> [Site] {
        var out: [Site] = []
        let ids = model.catalog?.marketIDs(card: card.id, variant: card.defaultVariant)
        if let t = ids?.tcgplayer { out.append(Site(name: "TCGplayer", detail: "Product page", url: "https://www.tcgplayer.com/product/\(t)")) }
        if let m = ids?.cardmarket { out.append(Site(name: "Cardmarket", detail: "Product page", url: "https://www.cardmarket.com/en/Pokemon/Products?idProduct=\(m)")) }
        out.append(Site(name: "TCGplayer", detail: "Search", url: "https://www.tcgplayer.com/search/pokemon/product?q=\(enc)"))
        out.append(Site(name: "eBay", detail: "Recently sold", url: "https://www.ebay.com/sch/i.html?_nkw=\(enc)&LH_Sold=1&LH_Complete=1&_sop=13"))
        out.append(Site(name: "eBay", detail: "For sale", url: "https://www.ebay.com/sch/i.html?_nkw=\(enc)"))
        if card.language == .ja {
            out.append(Site(name: "Mercari", detail: "Search", url: "https://jp.mercari.com/search?keyword=\(enc)"))
            out.append(Site(name: "Yahoo Auctions", detail: "Search", url: "https://auctions.yahoo.co.jp/search/search?p=\(enc)"))
            out.append(Site(name: "pokemon-card.com", detail: "Official database search",
                            url: "https://www.pokemon-card.com/card-search/index.php?keyword=\(card.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")"))
        }
        return out
    }
}

struct ReportImageSheet: View {
    let card: Card
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @State private var reason = "Image shows a different printing"
    var body: some View {
        PaperNavigationStack {
            Form {
                Section {
                    Picker("What's wrong?", selection: $reason) {
                        ForEach(["Image shows a different printing", "Wrong language", "Wrong set or number", "Image damaged or cropped", "Other"], id: \.self) { Text($0) }
                    }
                    .pickerStyle(.inline)
                } footer: { Text("Saved on this device in Image review. Nothing is sent anywhere.") }
                .listRowBackground(theme.surface)
            }
            .tint(theme.accent)
            .navigationTitle("Report wrong image").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { context.insert(ImageReport(cardID: card.id, variantID: card.imageVariant, imageID: card.imageID, reason: reason)); dismiss() }
                }
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

enum WishMatcher {
    /// Offers (never auto-applies) fulfilment. A regular holo never fulfils a reverse-holo target.
    static func match(_ h: Holding, in wishes: [WishlistEntry], catalog: CatalogStore) -> WishlistEntry? {
        wishes.first { w in
            guard w.state == .wanted, h.condition.rank <= w.minCondition.rank else { return false }
            switch w.kind {
            case .printing:
                return w.cardID == h.cardID && (w.variantID == nil || w.variantID == h.variantID)
            case .artwork:
                guard let card = catalog.card(h.cardID), let p = w.paintingID, card.paintingID == p else { return false }
                return w.languageLimit == nil || w.languageLimit == card.language.rawValue
            }
        }
    }
}
