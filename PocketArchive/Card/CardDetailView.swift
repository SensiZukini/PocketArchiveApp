import SwiftUI
import SwiftData

/// One card. Its picture hangs beside a label that says what it is and what it goes for; below that everything follows the
/// version you choose. The rest is sorted by the question it answers: what it's worth, where its artwork leads, what is
/// printed on it, and its data.
struct CardDetailView: View {
    let cardID: String
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Kept private var holdings: [Holding]
    @Kept private var wishes: [WishlistEntry]
    @State private var chosen: String?
    @State private var tab = CardTab.value
    @State private var viewing = false
    @State private var adding: CardVariant?
    @State private var reportOpen = false
    @State private var compareOpen = false
    @State private var offerFulfil: WishlistEntry?
    @State private var cameTrue: WishlistEntry?
    @State private var prices: [String: [MarketPrice]]?
    @State private var history: PriceHistory?
    @State private var added = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.owned) private var owned

    /// - Parameter version: the one to begin with. Without it, the one the catalog begins with.
    init(cardID: String, version: String? = nil) {
        self.cardID = cardID
        _chosen = State(initialValue: version)
        _holdings = Kept(filter: #Predicate<Holding> { $0.cardID == cardID }, sort: \Holding.createdAt)
    }

    enum CardTab: String, CaseIterable {
        case value, artwork, text, details
        var title: String { switch self { case .value: "Value"; case .artwork: "Artwork"; case .text: "Card text"; case .details: "Details" } }
    }

    var body: some View {
        if let catalog = model.catalog, let card = catalog.card(cardID) {
            let variants = catalog.variants(card: cardID)
            let version = variants.first { $0.variantID == chosen ?? card.defaultVariant } ?? variants.first
            let pictured = variants.first { $0.variantID == card.imageVariant ?? card.defaultVariant } ?? variants.first
            let set = catalog.set(card.setID)
            let tabs = CardTab.allCases.filter { $0 != .text || catalog.hasText(card) }
            TabbedPage(light: .card(card, catalog, height: 500), tab: $tab, segments: tabs.map { Segment(value: $0, title: $0.title) }) {
                CardPlate(card: card, set: set, version: version, pictured: pictured, versions: variants.count, prices: prices, still: viewing) { viewing = true }
                if !typeSize.isAccessibilitySize { CardHeading(card: card) }   // with large text it comes right under the picture
                VersionPicker(card: card, variants: variants, holdings: holdings, chosen: version?.variantID) { chosen = $0 }
                CardActions(card: card, version: version, variants: variants, owned: owned.versions[Holding.key(cardID, version?.variantID)] ?? 0) { adding = version }
            } content: { tab in
                switch tab {
                case .value:
                    if OnlineSource.prices.isBuiltIn() { MarketPanel(version: version, single: variants.count < 2, pricesOpen: model.gates.isOpen(.prices), switchedOff: model.pricesAreOff, prices: prices, history: history) }
                    CopiesPanel(variants: variants, holdings: holdings)
                    if variants.count > 1 { VersionTable(variants: variants, holdings: holdings, prices: prices ?? [:], chosen: version?.variantID, choose: { chosen = $0 }, onAdd: { adding = $0 }) }
                    MarketLinks(card: card, version: version, setName: set?.englishName ?? "")
                case .artwork:
                    CardArtwork(card: card) { compareOpen = true }
                case .text:
                    CardTextPanel(card: card)
                case .details:
                    CardFacts(card: card, set: set, version: version, catalog: catalog)
                    ProvenanceCaption(card: card, variants: variants, isFixture: catalog.isFixture)
                }
            }
            .pageTitle(card.title)
            .toolbar {
                Menu {
                    Button("Compare printings", systemImage: "rectangle.split.2x1") { compareOpen = true }
                    Button("Report wrong image", systemImage: "exclamationmark.bubble") { reportOpen = true }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("More")
            }
            .sensoryFeedback(.success, trigger: added)
            .sensoryFeedback(.selection, trigger: chosen)
            .task(id: "\(cardID) \(model.gates.isOpen(.prices))") {
                guard model.gates.isOpen(.prices) else { prices = nil; history = nil; return }
                prices = await PriceService.shared.prices(card: cardID)
                history = await PriceService.shared.history(card: cardID)
            }
            .fullScreenCover(isPresented: $viewing) {
                CardViewer(card: card, versions: PicturedVersion.all(of: card, variants), shown: PicturedVersion.shown(for: version, of: card, variants))
            }
            .sheet(item: $adding, onDismiss: { offerFulfil = cameTrue; cameTrue = nil }) { v in   // asked while the sheet still closes, the question would get lost
                AddHoldingSheet(card: card, variant: v, variants: variants) { holding in
                    added += 1
                    cameTrue = WishMatcher.match(holding, in: wishes, catalog: catalog) { (try? context.fetch(FetchDescriptor<Holding>())) ?? [] }
                }
            }
            .sheet(isPresented: $reportOpen) { ReportImageSheet(card: card) }
            .sheet(isPresented: $compareOpen) { PaperNavigationStack { CompareView(left: card).routeDestinations() } }
            .alert(item: $offerFulfil) { w in
                Alert(title: Text("Mark as found?"),
                      message: Text("“\(w.displayName)” is on your wishlist, and the copy you just added is what you were looking for."),
                      primaryButton: .default(Text("Mark as found")) { w.setState(.fulfilled, note: "Matched an added copy") },
                      secondaryButton: .cancel(Text("Not now")))
            }
        } else {
            EmptyStateView(symbol: "questionmark", title: "Card not found", message: cardID)
        }
    }
}

// MARK: The picture and its label

/// The card, and beside it what a gallery would put on the wall: where it's from, its number, who drew it, what it goes for.
private struct CardPlate: View {
    let card: Card
    let set: CardSet?
    let version: CardVariant?
    let pictured: CardVariant?
    let versions: Int
    let prices: [String: [MarketPrice]]?
    let still: Bool
    let open: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // A version with a picture of its own shows it. Another version's picture is only ever shown under its own name.
        let own = version.flatMap { $0.imageExact ? $0.imageID : nil }
        let held = HeldCard(card: card, imageID: own, still: still, open: open)
        let label = CardLabel(card: card, set: set, version: version, versions: versions, prices: prices,
                              shows: own == nil && card.imageExact && version != pictured ? pictured?.name : nil)
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 18) { held.frame(maxWidth: 260).frame(maxWidth: .infinity); CardHeading(card: card); label }.padding(.top, 8)
        } else {
            HStack(alignment: .top, spacing: 18) {
                held.containerRelativeFrame(.horizontal) { w, _ in min(260, w * 0.535) }
                label.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .fixedSize(horizontal: false, vertical: true).padding(.top, 8)
        }
    }
}

private struct CardLabel: View {
    let card: Card
    let set: CardSet?
    let version: CardVariant?
    let versions: Int
    let prices: [String: [MarketPrice]]?
    /// The version in the picture, when it isn't the chosen one.
    let shows: String?
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let set {
                NavigationLink(value: Route.set(set.id)) {
                    VStack(alignment: .leading, spacing: 6) {
                        SetMark(set: set, height: 48, alignment: .leading).padding(.trailing, 6)
                        (Text(set.englishName) + Text("\u{00A0}") + Text(Image(systemName: "chevron.right")).font(.caption2.weight(.bold)).foregroundStyle(.quiet))
                            .font(.footnote.weight(.semibold)).fits(3, downTo: 0.85).multilineTextAlignment(.leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityElement(children: .ignore).accessibilityLabel("Set: \(set.englishName), \(card.language.label)").accessibilityAddTraits(.isButton)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if let n = card.number { Text(n).font(.system(.subheadline, design: .rounded).weight(.bold)).monospacedDigit() }
                    if card.language == .ja { LanguageBadge(language: .ja) }
                }
                if let r = card.rarity {
                    HStack(alignment: .firstTextBaseline, spacing: 5) { RarityMark(rarity: r).accessibilityHidden(true); Text(Self.plain(r)).font(.caption).foregroundStyle(.quiet).lineLimit(2) }
                }
            }
            if let artist = card.credit {
                let known = model.gates.isOpen(.artists) ? model.catalog?.artists(ofCard: card.id).first : nil
                let line = (Text("Art by ").foregroundStyle(.quiet) + Text(artist).fontWeight(.semibold)).font(.caption).lineLimit(2).multilineTextAlignment(.leading)
                if let known { NavigationLink(value: Route.artist(known.id)) { line.contentShape(Rectangle()) }.buttonStyle(.pressable) } else { line }
            }
            if let shows { Label("Picture: \(shows)", systemImage: "photo").font(.caption2).foregroundStyle(.quiet).labelStyle(.titleAndIcon).lineLimit(2) }
            Spacer(minLength: 0)
            if model.gates.isOpen(.prices) { price }
        }
    }

    @ViewBuilder private var price: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let prices {
                if let v = version?.variantID, let p = MarketPrice.main(prices[v] ?? []) {
                    Text(p.formatted(p.price)).font(.system(.title2, design: .rounded).weight(.bold)).fits(downTo: 0.6)
                    Text(p.source + (versions > 1 ? ", this version" : "")).font(.caption).foregroundStyle(.quiet).lineLimit(2)
                } else {
                    Text("No price").font(.system(.headline, design: .rounded))
                    Text(versions > 1 ? "for this version" : "listed today").font(.caption).foregroundStyle(.quiet)
                }
            } else {
                ProgressView().controlSize(.small).frame(minHeight: 40)
            }
        }
        .accessibilityElement(children: .combine).accessibilityIdentifier("price-now")
    }

    /// "Art Rare (AR)" without the code, which the mark in front already shows.
    static func plain(_ rarity: String) -> String {
        guard rarity.hasSuffix(")"), let open = rarity.lastIndex(of: "(") else { return rarity }
        return rarity[..<open].trimmingCharacters(in: .whitespaces)
    }
}

/// The card at the top of its page. It leans as the phone leans, and nothing lies over its picture. Tap to pick it up.
struct HeldCard: View {
    let card: Card
    /// The chosen version's own picture; the card's main one without it.
    var imageID: String? = nil
    /// Something covers it: nobody sees it lean.
    var still = false
    let open: () -> Void
    @State private var tilt = CardTilt()
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Button(action: open) {
            Group {
                if let imageID { CatalogImage(url: model.catalog?.imageURL(imageID), maxPixel: 900, card: card, explains: true, keeps: true) }
                else { CatalogImage(url: card.imageExact ? model.catalog?.imageURL(card.imageID) : nil, absence: model.catalog?.isFixture == true ? .fixture : .notPublished,
                                    maxPixel: 900, card: card, explains: true, keeps: true) }
            }
            .compositingGroup()
            .rotation3DEffect(.degrees(tilt.x * 11), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .rotation3DEffect(.degrees(tilt.y * -9), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
            .shadow(color: .black.opacity(0.32), radius: 18, x: -tilt.x * 10, y: 12 + tilt.y * 6)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Look at the card closely").accessibilityIdentifier("open-viewer")
        .onAppear { if !reduceMotion { tilt.start() } }
        .onDisappear { tilt.stop() }
        .onChange(of: phase == .active && !still) { _, seen in if seen && !reduceMotion { tilt.start() } else { tilt.stop() } }
    }
}

// MARK: Name, version and actions

private struct CardHeading: View {
    let card: Card
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ViewThatFits(in: .horizontal) {
                Lettering(card.title, .hero).lineLimit(1)
                Lettering(card.title, .title).lineLimit(1)
                Lettering(card.title, .title).fits(3, downTo: 0.75)
            }
            if let ja = card.subtitle { Text(ja).font(.title3.weight(.medium)).foregroundStyle(.quiet).lineLimit(2) }
        }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
        .pageHeading()
    }
}

/// The versions the catalog documents for this card. What you pick here decides the picture, the price, the links and what gets added.
struct VersionPicker: View {
    let card: Card
    let variants: [CardVariant]
    let holdings: [Holding]
    let chosen: String?
    let choose: (String) -> Void
    var body: some View {
        if variants.count > 1 {
            ScrollViewReader { proxy in
                Carousel(spacing: 8) {
                    ForEach(variants) { v in
                        Button { choose(v.variantID) } label: { chip(v, on: v.variantID == chosen) }
                            .buttonStyle(.pressable).accessibilityIdentifier("version-\(v.variantID)").id(v.variantID)
                    }
                }
                .onChange(of: chosen) { _, now in withAnimation(.snappy) { proxy.scrollTo(now, anchor: .center) } }
                .task { if chosen != variants.first?.variantID { proxy.scrollTo(chosen, anchor: .center) } }   // the page may begin with any of them
            }
            .accessibilityElement(children: .contain).accessibilityLabel("Version")
        } else if let v = variants.first {
            HStack(spacing: 8) {
                FoilSwatch(foil: Foil(finish: v.finish), width: 15)
                Text(v.name).fontWeight(.semibold)
                Text("The only version documented").foregroundStyle(.quiet)
            }
            .font(.footnote).fits(downTo: 0.8).accessibilityElement(children: .combine)
        }
    }

    private func chip(_ v: CardVariant, on: Bool) -> some View { VersionChip(name: v.name, foil: Foil(finish: v.finish), copies: holdings.filter { $0.variantID == v.variantID }.reduce(0) { $0 + $1.quantity }, selected: on) }
}

struct VersionChip: View {
    let name: String
    let foil: Foil
    let copies: Int
    let selected: Bool
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 7) {
            FoilSwatch(foil: foil, width: 14)
            Text(name).lineLimit(1)
            if copies > 0 { OwnedSeal(count: copies, size: 16).padding(.leading, 1) }
        }
        .font(.subheadline.weight(selected ? .semibold : .medium))
        .padding(.horizontal, 13).frame(minHeight: 40)
        .background(selected ? theme.ink : theme.surface, in: Capsule())
        .foregroundStyle(selected ? theme.onInk : Color.primary)
        .contentShape(Capsule())
        .accessibilityElement(children: .combine).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Everything you can do with the card, in one row.
struct CardActions: View {
    let card: Card
    let version: CardVariant?
    let variants: [CardVariant]
    /// Copies of the chosen version.
    let owned: Int
    let onAdd: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Kept(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }) private var wanted: [WishlistEntry]
    @State private var listPicker = false
    @State private var binderPicker = false

    var body: some View {
        let printingWish = wanted.first { $0.kind == .printing && $0.cardID == card.id }
        let artWish = card.paintingID.flatMap { p in wanted.first { $0.kind == .artwork && $0.paintingID == p } }
        let wishes = printingWish != nil || artWish != nil
        HStack(alignment: .top) {
            Button(action: onAdd) {
                QuickActionLabel(title: owned > 0 ? "Add another" : "Collection", symbol: "plus", solid: true)
                    .overlay(alignment: .top) { if owned > 0 { OwnedSeal(count: owned).offset(x: 20, y: -4) } }
            }
            .disabled(version == nil)
            .accessibilityLabel(owned > 0 ? "Add another copy of this version, \(owned) in your collection" : "Add to collection").accessibilityIdentifier("add-to-collection")
            Menu {
                if let w = printingWish { Button("Remove this card", systemImage: "star.slash", role: .destructive) { app.remove(w) } }
                else {
                    Button("This card", systemImage: "star") { context.insert(WishlistEntry(printing: card.id, variantID: nil, name: card.title)) }.accessibilityIdentifier("wishlist-printing")
                    if variants.count > 1, let version {
                        Button("Only as \(version.name)", systemImage: "star.square") { context.insert(WishlistEntry(printing: card.id, variantID: version.variantID, name: card.title)) }
                    }
                }
                if let p = card.paintingID {
                    if let w = artWish { Button("Remove any printing of this artwork", systemImage: "star.slash", role: .destructive) { app.remove(w) } }
                    else {
                        Button("Any printing of this artwork", systemImage: "paintpalette") {
                            context.insert(WishlistEntry(artwork: p, language: nil, name: card.title + " (any printing)", sampleCardID: card.id))
                        }
                    }
                }
            } label: { QuickActionLabel(title: wishes ? "Wanted" : "Wishlist", symbol: "star", on: wishes) }
            .accessibilityIdentifier("wishlist-menu")
            Button { binderPicker = true } label: { QuickActionLabel(title: "Binder", symbol: "book.closed") }.accessibilityLabel("Add to binder")
            Button { listPicker = true } label: { QuickActionLabel(title: "List", symbol: "list.bullet.rectangle") }.accessibilityLabel("Add to list")
        }
        .buttonStyle(.pressable)
        .sensoryFeedback(.selection, trigger: wanted.count)
        .sheet(isPresented: $listPicker) { AddToListSheet(cardID: card.id) }
        .sheet(isPresented: $binderPicker) { AddToBinderSheet(ref: PocketRef(kind: .printing, cardID: card.id, variantID: version?.variantID ?? card.defaultVariant)) }
    }
}

// MARK: The card's data

struct CardFacts: View {
    let card: Card
    let set: CardSet?
    let version: CardVariant?
    let catalog: CatalogStore
    @Environment(AppModel.self) private var model
    var body: some View {
        RowPanel {
            ForEach(Array(facts.enumerated()), id: \.offset) { i, f in
                if i > 0 { RowDivider(inset: 16) }
                HStack(alignment: .firstTextBaseline, spacing: 14) {
                    Text(f.0).font(.subheadline).foregroundStyle(.quiet)
                    Spacer(minLength: 8)
                    Text(f.1).font(.subheadline.weight(.medium)).multilineTextAlignment(.trailing).textSelection(.enabled)
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .accessibilityElement(children: .combine)
            }
        }
        let species = model.gates.isOpen(.pokedex) ? catalog.species(ofCard: card.id) : []
        let artists = model.gates.isOpen(.artists) ? catalog.artists(ofCard: card.id) : []
        let releases = model.gates.isOpen(.historyMuseum) ? catalog.distributions(ofCard: card.id) : []
        if !species.isEmpty || !artists.isEmpty {
            RowPanel {
                ForEach(species) { s in
                    NavigationLink(value: Route.species(s.dex)) { RowLabel(title: "More of \(s.nameEN)", detail: "Its evolutions and all its cards", symbol: s.energy.symbol) }.buttonStyle(.plain)
                    if s != species.last || !artists.isEmpty { RowDivider() }
                }
                ForEach(artists) { a in
                    NavigationLink(value: Route.artist(a.id)) { RowLabel(title: a.name, detail: "\(cardCount(a.cardCount)) illustrated", symbol: "paintbrush.pointed.fill") }.buttonStyle(.plain)
                    if a != artists.last { RowDivider() }
                }
            }
        }
        if !releases.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "How it was released", subtitle: "Where you could get it")
                RowPanel {
                    ForEach(releases) { d in
                        NavigationLink(value: Route.distribution(d.id)) {
                            RowLabel(title: d.name, detail: catalog.vocab("distribution", d.category)?.label ?? d.category, symbol: "shippingbox.fill")
                        }
                        .buttonStyle(.plain)
                        if d != releases.last { RowDivider() }
                    }
                }
            }
        }
        if let d = catalog.cardDescription(card.id), !d.isEmpty {
            VStack(alignment: .leading, spacing: 10) { SectionHeader(title: "About this card"); ExpandableText(text: d, lines: 4) }
        }
    }
    private var facts: [(String, String)] {
        let v = version.map { [$0.editionLabel, $0.finishLabel, $0.stamp, $0.distribution].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ") }
        return [("Set", set?.englishName), ("Series", set?.eraName), ("Number", card.number), ("Rarity", card.rarity), ("Type", card.cardType == "pokemon" ? "Pokémon" : card.cardType?.asLabel),
         ("Version", version?.name), ("Finish", v), ("Tell it by", version?.tell),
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
            else { Note("We couldn't find a picture of this exact card, so we don't show another one.") }
            if card.language == .ja { Note("The Japanese name is the one printed on the card.") }
        }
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
                    .pickerStyle(.inline).labelsHidden()
                } header: { Text("What's wrong?") } footer: { Text("Saved on this device in Image review. Nothing is sent anywhere.") }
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
