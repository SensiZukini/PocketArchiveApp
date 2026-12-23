import SwiftUI
import SwiftData

struct CardDetailView: View {
    let cardID: String
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.theme) private var theme
    @Query private var holdings: [Holding]
    @Query private var wishes: [WishlistEntry]
    @State private var tab = DetailTab.card
    @State private var zoom = false
    @State private var addVariant: CardVariant?
    @State private var reportOpen = false
    @State private var compareOpen = false
    @State private var offerFulfil: WishlistEntry?

    enum DetailTab: String, CaseIterable, Identifiable { case card = "Card", price = "Price", collection = "Collection"; var id: String { rawValue } }

    var body: some View {
        if let catalog = model.catalog, let card = catalog.card(cardID) {
            let variants = catalog.variants(card: cardID)
            let set = catalog.set(card.setID)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text([card.language.label, set?.englishName, card.number].compactMap { $0 }.joined(separator: " › "))
                        .font(.caption).foregroundStyle(.secondary).accessibilityLabel("Breadcrumb")
                    Button { zoom = true } label: {
                        CatalogImage(url: card.imageExact ? catalog.imageURL(card.imageID) : nil,
                                     absence: catalog.isFixture ? .fixture : .notPublished, maxPixel: 960, cornerRadius: 14)
                            .shadow(color: theme.shadow.opacity(1.4), radius: 18, y: 10)
                            .frame(maxWidth: 300).frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.plain).accessibilityLabel("Zoom card image")
                    ProvenanceCaption(card: card, variants: variants, isFixture: catalog.isFixture)
                    CardTitle(card: card, large: true)
                    NameProvenance(card: card)
                    Picker("Section", selection: $tab) { ForEach(DetailTab.allCases) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.segmented).accessibilityIdentifier("detail-tabs")
                    switch tab {
                    case .card: CardFacts(card: card, set: set, catalog: catalog)
                    case .price: MarketPanel(card: card, variants: variants, pricesOpen: model.gates.isOpen(.prices))
                    case .collection: CollectionPanel(card: card)
                    }
                    VariantTable(card: card, variants: variants, holdings: holdings) { addVariant = $0 }
                    CardDiscovery(card: card)
                    MarketLinks(card: card, setName: set?.englishName ?? "")
                    ActionRow(card: card, onCompare: { compareOpen = true }, onReport: { reportOpen = true })
                }
                .padding(16)
            }
            .navigationTitle(card.title).navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(isPresented: $zoom) {
                ZoomView(url: card.imageExact ? catalog.imageURL(card.imageID) : nil)
            }
            .sheet(item: $addVariant) { v in
                AddHoldingSheet(card: card, variant: v) { holding in offerFulfil = WishMatcher.match(holding, in: wishes, catalog: catalog) }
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
            EmptyStateView(symbol: "questionmark.square", title: "Card not found", message: cardID)
        }
    }
}

struct ProvenanceCaption: View {
    let card: Card
    let variants: [CardVariant]
    let isFixture: Bool
    var body: some View {
        let pictured = variants.first { $0.variantID == card.imageVariant }?.name
        Group {
            if isFixture { Text("Test data: card images are never included in the fixture.") }
            else if card.imageExact { Text("Image: CardCorpus picture of this card\(pictured.map { " (\($0))" } ?? ""). © its rights holders.") }
            else { Text("No image of this exact card is published by the source; no substitute is shown.") }
        }
        .font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        .multilineTextAlignment(.center)
    }
}

struct NameProvenance: View {
    let card: Card
    var body: some View {
        if card.language == .ja {
            Text("English name from the CardCorpus reviewed mapping (englishName). Japanese printed name shown beneath.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct CardFacts: View {
    let card: Card
    let set: CardSet?
    let catalog: CatalogStore
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            fact("Set", set?.englishName)
            fact("Number", card.number)
            fact("Rarity", card.rarity)
            fact("Type", card.cardType?.capitalized)
            fact("Illustrator", card.credit)
            fact("Released", set?.released)
            fact("Card ID", card.id)
            if let p = card.paintingID {
                let siblings = catalog.cards(painting: p).filter { $0.id != card.id }
                if !siblings.isEmpty {
                    Text("Same artwork (\(siblings.count) other printings)").font(.subheadline.weight(.semibold)).padding(.top, 6)
                    ScrollView(.horizontal) {
                        HStack(spacing: 10) {
                            ForEach(siblings.prefix(30)) { s in
                                NavigationLink(value: Route.card(s.id)) { CardTile(card: s, catalog: catalog).frame(width: 110) }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
    }
    @ViewBuilder func fact(_ k: String, _ v: String?) -> some View {
        if let v, !v.isEmpty {
            HStack(alignment: .firstTextBaseline) {
                Text(k).font(.caption).foregroundStyle(.secondary).frame(width: 90, alignment: .leading)
                Text(v).font(.callout).textSelection(.enabled)
            }
        }
    }
}

struct CollectionPanel: View {
    let card: Card
    @Query private var holdings: [Holding]
    init(card: Card) {
        self.card = card
        let id = card.id
        _holdings = Query(filter: #Predicate<Holding> { $0.cardID == id }, sort: \Holding.createdAt)
    }
    var body: some View {
        if holdings.isEmpty {
            Text("You don't own a copy yet. Use Add in the variant table.").font(.callout).foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(holdings) { h in
                    NavigationLink { HoldingEditor(holding: h).screenBackground() } label: {
                        HStack {
                            Text("\(h.quantity)×").monospacedDigit()
                            Text(h.variantID ?? "Variant not chosen").font(.callout)
                            Spacer()
                            Text(h.condition.rawValue).font(.caption)
                        }
                        .frame(minHeight: 44)
                    }
                }
            }
        }
    }
}

struct VariantTable: View {
    let card: Card
    let variants: [CardVariant]
    let holdings: [Holding]
    let onAdd: (CardVariant) -> Void
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Documented variants", subtitle: "Only variants the catalog documents. Holo and reverse holo are separate.")
                .padding(.bottom, 8)
            ForEach(variants) { v in
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(v.name).font(.callout.weight(.medium))
                        Text([v.editionLabel, v.finishLabel, v.stamp, v.distribution].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    let q = holdings.quantity(card: card.id, variant: v.variantID)
                    if q > 0 { Label("\(q)", systemImage: "checkmark.circle.fill").font(.caption).accessibilityLabel("You own \(q)") }
                    Button { onAdd(v) } label: { Image(systemName: "plus.circle").font(.title3) }
                        .hitTarget().accessibilityLabel("Add \(v.name) to collection")
                        .accessibilityIdentifier("add-\(v.variantID)")
                }
                .padding(.vertical, 6)
                Divider()
            }
        }
    }
}

struct MarketLinks: View {
    let card: Card
    let setName: String
    @Environment(AppModel.self) private var model
    var catalog: CatalogStore? { model.catalog }
    var body: some View {
        let q = "\(card.language == .ja ? card.name : card.englishName) \(card.number ?? "") \(setName)"
        let enc = q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        VStack(alignment: .leading, spacing: 6) {
            if let ids = catalog?.marketIDs(card: card.id, variant: card.defaultVariant), ids.tcgplayer != nil || ids.cardmarket != nil {
                SectionHeader(title: "Product pages", subtitle: "The marketplace's own page for this exact card, from CardCorpus product ids.")
                HStack {
                    if let t = ids.tcgplayer { link("TCGplayer", "https://www.tcgplayer.com/product/\(t)", symbol: "cart") }
                    if let m = ids.cardmarket { link("Cardmarket", "https://www.cardmarket.com/en/Pokemon/Products?idProduct=\(m)", symbol: "cart") }
                }
                .padding(.bottom, 6)
            }
            SectionHeader(title: "Marketplace searches", subtitle: "These open a search, not an exact product page. Results may include other printings.")
            HStack {
                link("TCGplayer search", "https://www.tcgplayer.com/search/pokemon/product?q=\(enc)")
                link("eBay search", "https://www.ebay.com/sch/i.html?_nkw=\(enc)")
            }
            if card.language == .ja {
                HStack {
                    link("Mercari search", "https://jp.mercari.com/search?keyword=\(enc)")
                    link("Yahoo Auctions search", "https://auctions.yahoo.co.jp/search/search?p=\(enc)")
                }
                link("Official card database search (pokemon-card.com)", "https://www.pokemon-card.com/card-search/index.php?keyword=\(card.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")")
            }
        }
    }
    func link(_ title: String, _ url: String, symbol: String = "magnifyingglass") -> some View {
        Link(destination: URL(string: url) ?? URL(string: "https://example.invalid")!) {
            Label(title, systemImage: symbol).font(.caption).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
    }
}

struct ActionRow: View {
    let card: Card
    let onCompare: () -> Void
    let onReport: () -> Void
    @Environment(\.modelContext) private var context
    @State private var listPicker = false
    @State private var binderPicker = false
    @State private var wished = false
    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Button { context.insert(WishlistEntry(printing: card.id, variantID: nil, name: card.title)); wished = true } label: {
                    Label(wished ? "Wishlisted" : "Wishlist this printing", systemImage: wished ? "star.fill" : "star").frame(maxWidth: .infinity, minHeight: 44)
                }
                .accessibilityIdentifier("wishlist-printing")
                if let p = card.paintingID {
                    Button { context.insert(WishlistEntry(artwork: p, language: nil, name: card.title + " (any printing)", sampleCardID: card.id)); wished = true } label: {
                        Label("Wishlist artwork", systemImage: "paintpalette").frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }
            HStack {
                Button { listPicker = true } label: { Label("Add to list", systemImage: "text.badge.plus").frame(maxWidth: .infinity, minHeight: 44) }
                Button { binderPicker = true } label: { Label("Add to binder", systemImage: "book.closed").frame(maxWidth: .infinity, minHeight: 44) }
            }
            HStack {
                Button(action: onCompare) { Label("Compare printings", systemImage: "rectangle.split.2x1").frame(maxWidth: .infinity, minHeight: 44) }
                Button(action: onReport) { Label("Report wrong image", systemImage: "exclamationmark.bubble").frame(maxWidth: .infinity, minHeight: 44) }
            }
        }
        .buttonStyle(.bordered).font(.caption)
        .sheet(isPresented: $listPicker) { AddToListSheet(cardID: card.id) }
        .sheet(isPresented: $binderPicker) { AddToBinderSheet(ref: PocketRef(kind: .printing, cardID: card.id, variantID: card.defaultVariant)) }
    }
}

struct ZoomView: View {
    let url: URL?
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            CatalogImage(url: url, maxPixel: 1400).scaleEffect(scale)
                .gesture(MagnificationGesture().onChanged { scale = max(1, min($0, 5)) })
                .padding()
            Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title).foregroundStyle(.white) }
                .hitTarget().accessibilityLabel("Close").padding()
        }
    }
}

struct ReportImageSheet: View {
    let card: Card
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var reason = "Image shows a different printing"
    var body: some View {
        PaperNavigationStack {
            Form {
                Section("What's wrong?") {
                    Picker("Reason", selection: $reason) {
                        ForEach(["Image shows a different printing", "Wrong language", "Wrong set or number", "Image damaged or cropped", "Other"], id: \.self) { Text($0) }
                    }
                }
                Section { Text("Saved on this device in Image review. Nothing is sent anywhere.").font(.caption) }
            }
            .navigationTitle("Report wrong image")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { context.insert(ImageReport(cardID: card.id, variantID: card.imageVariant, imageID: card.imageID, reason: reason)); dismiss() }
                }
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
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
