import SwiftUI
import SwiftData

// MARK: Pokédex

struct PokedexTab: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.pokedexPath) { PokedexView().routeDestinations() }
    }
}

struct PokedexView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query private var holdings: [Holding]
    @State private var query = ""
    @State private var region = 0            // 0 = every region, else the generation
    @State private var type: Energy?
    @State private var collectedOnly = false

    static let regions = [(1, "Kanto"), (2, "Johto"), (3, "Hoenn"), (4, "Sinnoh"), (5, "Unova"), (6, "Kalos"), (7, "Alola"), (8, "Galar"), (9, "Paldea")]

    var body: some View {
        let all = model.catalog?.allSpecies() ?? []
        let have = model.catalog?.species(ownedCards: Set(holdings.map(\.cardID))) ?? []
        let q = query.trimmingCharacters(in: .whitespaces)
        let shown = all.filter { s in
            (q.isEmpty || s.nameEN.localizedCaseInsensitiveContains(q) || s.nameJA.contains(q) || String(s.dex) == q)
                && (region == 0 || s.generation == region) && (type == nil || s.energies.contains(type!)) && (!collectedOnly || have.contains(s.dex))
        }
        let inRegion = region == 0 ? all : all.filter { $0.generation == region }
        PageColumn(spacing: 20) {
            VStack(alignment: .leading, spacing: 18) {
                if q.isEmpty {   // while searching, the matches come first
                    ProgressRow(title: region == 0 ? "Collected" : "Collected in \(Self.regions.first { $0.0 == region }?.1 ?? "")",
                                have: inRegion.filter { have.contains($0.dex) }.count, total: inRegion.count).surface()
                }
                Carousel(spacing: 8) {
                    Button { region = 0 } label: { Chip(title: "All regions", selected: region == 0) }.buttonStyle(.pressable)
                    ForEach(Self.regions, id: \.0) { r in
                        Button { region = r.0 } label: { Chip(title: r.1, selected: region == r.0) }.buttonStyle(.pressable)
                    }
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: typeSize.isAccessibilitySize ? 2 : 3), spacing: 10) {
                ForEach(shown) { s in
                    NavigationLink(value: Route.species(s.dex)) { SpeciesTile(species: s, collected: have.contains(s.dex)) }
                        .buttonStyle(.pressable).accessibilityIdentifier("species-\(s.dex)")
                }
            }
            if shown.isEmpty {
                EmptyStateView(symbol: "magnifyingglass", title: "No Pokémon match", message: "Clear a filter to see more of the Pokédex.", action: "Clear filters") {
                    query = ""; region = 0; type = nil; collectedOnly = false
                }
            }
        }
        .searchable(text: $query, prompt: "Name, 名前 or number")
        .navigationTitle("Pokédex").navigationBarTitleDisplayMode(.large)
        .toolbar {
            Menu {
                Toggle("Only collected", systemImage: "checkmark.seal", isOn: $collectedOnly)
                Picker("Type", selection: $type) {
                    Text("Every type").tag(Energy?.none)
                    ForEach(Energy.types) { t in Label(t.title, systemImage: t.symbol).tag(Optional(t)) }
                }
            } label: { Image(systemName: type == nil && !collectedOnly ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") }
            .accessibilityLabel("Filter")
        }
        .sensoryFeedback(.selection, trigger: region)
    }
}

/// A Pokémon on its type's color.
struct SpeciesTile: View {
    let species: Species
    var collected = false
    @Environment(AppModel.self) private var model
    var body: some View {
        let url = model.catalog?.speciesArtURL(species)
        VStack(spacing: 4) {
            HStack {
                Text(String(format: "%04d", species.dex)).font(.system(.caption2, design: .rounded).weight(.bold)).opacity(0.8)
                Spacer(minLength: 0)
                if collected { OwnedMark() }
            }
            .frame(height: 18)
            ZStack {
                if url != nil { FreeImage(url: url, maxPixel: 260).shadow(color: .black.opacity(0.25), radius: 5, y: 3) }
                else { Image(systemName: species.energy.symbol).font(.system(size: 34, weight: .bold)).opacity(0.9) }
            }
            .frame(height: 66)
            Lettering(species.nameEN, .card).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(.white)
        .padding(10).frame(maxWidth: .infinity)
        .background(species.energy.field, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(species.nameEN), number \(species.dex)\(collected ? ", collected" : "")")
    }
}

private struct OwnedMark: View {
    @Environment(\.theme) private var theme
    var body: some View {
        Image(systemName: "checkmark").font(.system(size: 9, weight: .black)).foregroundStyle(Color(hex: "2A1C00"))
            .frame(width: 18, height: 18).background(theme.gold, in: Circle())
    }
}

/// Round portrait of a Pokémon: its art on its type's color, or the type's orb when the pack has no art.
struct SpeciesThumb: View {
    let species: Species
    var size: CGFloat = 44
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        Group {
            if let url = model.catalog?.speciesArtURL(species) {
                Circle().fill(species.energy.field).overlay { FreeImage(url: url, maxPixel: 180).padding(size * 0.08) }
            } else {
                EnergyOrb(energy: species.energy, size: size)
            }
        }
        .frame(width: size, height: size)
        .overlay(Circle().strokeBorder(theme.surface, lineWidth: 2).padding(-1))
        .accessibilityHidden(true)
    }
}

// MARK: One Pokémon

struct SpeciesView: View {
    let dex: Int
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query private var holdings: [Holding]
    @State private var made: String?

    var body: some View {
        if let catalog = model.catalog, let s = catalog.species(dex) {
            let cards = catalog.cards(species: dex, scope: model.scope)
            let owned = holdings.countByCard
            PageColumn(light: PageLight(colors: s.energy.glow, height: 420)) {
                VStack(alignment: .leading, spacing: 20) {
                    portrait(s, catalog)
                    HStack(spacing: 18) { ForEach(s.energies) { EnergyLabel(energy: $0) } }
                    if let h = s.heightDM, let w = s.weightHG {
                        StatRow([(String(format: "%.1f m", Double(h) / 10), "height"), (String(format: "%.1f kg", Double(w) / 10), "weight"),
                                 ("\(Set(cards.compactMap(\.paintingID)).count)", "artworks")])
                    }
                }
                let family = catalog.evolutions(of: s)
                if family.count > 1 { EvolutionLine(family: family, current: dex) }
                VStack(alignment: .leading, spacing: 18) {
                    ProgressRow(title: "Cards collected", have: cards.filter { owned[$0.id] != nil }.count, total: cards.count).surface()
                    HStack(alignment: .top) {
                        Menu {
                            Button("Unique Artwork") { made = "Created binder “\(makeBinder(s, cards, mode: .artwork))” in Binders" }
                            Button("Every Printing") { made = "Created binder “\(makeBinder(s, cards, mode: .printing))” in Binders" }
                        } label: { QuickActionLabel(title: "Create binder", symbol: "book.closed") }
                        .accessibilityLabel("Create binder")
                        Button { makeMasterList(s, cards) } label: { QuickActionLabel(title: "Master set list", symbol: "list.bullet.rectangle") }
                            .buttonStyle(.pressable)
                        if model.gates.isOpen(.cameos) {
                            NavigationLink(value: Route.cameos(dex)) { QuickActionLabel(title: "Cameos", symbol: "eye") }.buttonStyle(.pressable)
                        }
                    }
                    if let made { MadeNote(text: made) }
                }
                .animation(.snappy, value: made)
                .sensoryFeedback(.success, trigger: made) { _, new in new != nil }
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Every card")
                    FilteredCards(cards: cards, filters: OwnershipFilter.allCases)
                }
            }
            .navigationTitle(s.nameEN).navigationBarTitleDisplayMode(.inline)
            .toolbar { GridMenu(album: true) }
        } else {
            EmptyStateView(symbol: "questionmark", title: "Species not found", message: "#\(dex)")
        }
    }

    private func portrait(_ s: Species, _ catalog: CatalogStore) -> some View {
        let url = catalog.speciesArtURL(s)
        return VStack(alignment: .leading, spacing: 2) {
            ZStack {
                if url != nil { FreeImage(url: url, maxPixel: 900).shadow(color: .black.opacity(0.22), radius: 14, y: 10) }
                else { EnergyOrb(energy: s.energy, size: 124).shadow(color: .black.opacity(0.18), radius: 14, y: 8) }
            }
            .frame(height: 176).frame(maxWidth: .infinity)
            Text(String(format: "#%04d", s.dex)).font(.system(.subheadline, design: .rounded).weight(.bold)).foregroundStyle(.secondary)
            Lettering(s.nameEN, .hero).lineLimit(1).minimumScaleFactor(0.6)
            Text([s.nameJA, s.category].compactMap { $0 }.joined(separator: "  ·  ")).font(.title3.weight(.medium)).foregroundStyle(.secondary)
        }
    }

    func makeMasterList(_ s: Species, _ cards: [Card]) {
        let l = UserList(name: "\(s.nameEN) master set", kind: .masterSet, parameter: String(s.dex))
        l.cardIDs = cards.map(\.id)
        context.insert(l)
        made = "Created list “\(l.name)” in Profile, Lists"
    }

    func makeBinder(_ s: Species, _ cards: [Card], mode: BinderMode) -> String {
        guard let catalog = model.catalog else { return "" }
        let name = "\(s.nameEN) – \(mode.title)"
        let b = Binder(name: name, mode: mode)
        b.source = BinderSource(kind: .species, parameter: String(s.dex), languages: model.scope.languages.map(\.rawValue))
        let owned = Set(holdings.map(\.targetKey))
        b.layout = BinderEngine.build(refs: BinderTargets.refs(cards: cards, mode: mode, binder: b, catalog: catalog, ownedKeys: owned))
        context.insert(b)
        return name
    }
}

private struct EvolutionLine: View {
    let family: [Species]
    let current: Int
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Evolution family")
            Carousel(spacing: 18) {
                ForEach(family) { f in
                    let here = f.dex == current
                    NavigationLink(value: Route.species(f.dex)) {
                        VStack(spacing: 7) {
                            SpeciesThumb(species: f, size: 64)
                                .overlay(Circle().strokeBorder(theme.ink, lineWidth: here ? 2.5 : 0).padding(-5))
                            Text(f.nameEN).font(.footnote.weight(here ? .bold : .medium)).foregroundStyle(.primary)
                        }
                        .padding(.top, 5)
                    }
                    .buttonStyle(.pressable).disabled(here)
                    .accessibilityAddTraits(here ? .isSelected : [])
                }
            }
        }
    }
}

// MARK: Printings of one artwork

struct PrintingExplorerView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    var body: some View {
        let results = model.catalog?.search(query, scope: model.scope, limit: 60) ?? []
        PageColumn(spacing: 18) {
            if results.isEmpty {
                EmptyStateView(symbol: query.isEmpty ? "square.on.square.fill" : "magnifyingglass", title: query.isEmpty ? "One artwork, many cards" : "No matches",
                               message: query.isEmpty ? "Find a card to see every documented printing, edition and finish of its artwork, in English and Japanese."
                                                      : "Try the English or Japanese name, or the number printed on the card.")
            } else {
                RowPanel(long: true) {
                    ForEach(results) { c in
                        NavigationLink(value: Screen.printings(c)) { CardRow(card: c) }.buttonStyle(.plain)
                        if c != results.last { RowDivider(inset: 74) }
                    }
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Card name or number")
        .navigationTitle("Printings").navigationBarTitleDisplayMode(.inline)
        .toolbar { ScopeButton() }
    }
}

/// A card as a row: picture, names, where it is from.
struct CardRow<Trailing: View>: View {
    let card: Card
    var detail: String?
    let trailing: Trailing
    @Environment(AppModel.self) private var model
    init(card: Card, detail: String? = nil, @ViewBuilder trailing: () -> Trailing) { self.card = card; self.detail = detail; self.trailing = trailing() }
    var body: some View {
        HStack(spacing: 13) {
            CardPicture(card: card, maxPixel: 160).frame(width: 45)
            VStack(alignment: .leading, spacing: 2) {
                Lettering(card.title, .row).lineLimit(2).multilineTextAlignment(.leading)
                if let ja = card.subtitle { Text(ja).font(.caption).foregroundStyle(.secondary) }
                HStack(spacing: 5) {
                    if detail == nil, let r = card.rarity { RarityMark(rarity: r) }
                    Text(detail ?? [model.catalog?.set(card.setID)?.englishName, card.number].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 6)
            trailing
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
extension CardRow where Trailing == ChevronMark {
    init(card: Card, detail: String? = nil) { self.init(card: card, detail: detail) { ChevronMark() } }
}
struct ChevronMark: View {
    var body: some View { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true) }
}

struct PrintingFamilyView: View {
    let card: Card
    @Environment(AppModel.self) private var model
    var body: some View {
        let family = card.paintingID.flatMap { model.catalog?.cards(painting: $0) } ?? [card]
        PageColumn(light: model.catalog.map { PageLight.card(card, $0, height: 380) }, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Lettering(card.title, .hero).lineLimit(2).minimumScaleFactor(0.7)
                Text("\(plural(family.count, "card")) with this artwork").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(family) { c in
                RowPanel {
                    NavigationLink(value: Route.card(c.id)) { CardRow(card: c) }.buttonStyle(.plain)
                    ForEach(model.catalog?.variants(card: c.id) ?? []) { v in
                        RowDivider(inset: 74)
                        HStack(spacing: 13) {
                            FoilSwatch(foil: Foil(finish: v.finish), width: 22).frame(width: 45)
                            Text(v.name).font(.subheadline)
                            Spacer()
                            Text(v.finishLabel).font(.footnote).foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .navigationTitle("Printings").navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: Finishes

struct FinishGuideView: View {
    struct Item: Identifiable { let title: String; let finish: String?; let symbol: String; let text: String; var id: String { title } }
    let items: [Item] = [
        Item(title: "Non-holo", finish: "non_holo", symbol: "square", text: "No foil. The standard finish for commons and uncommons."),
        Item(title: "Holo", finish: "holo", symbol: "sparkles", text: "Foil in the artwork box only. A different variant from reverse holo."),
        Item(title: "Reverse holo", finish: "reverse_holo", symbol: "sparkles.rectangle.stack", text: "Foil everywhere except the artwork. Never interchangeable with holo."),
        Item(title: "Cosmos, cracked ice and other patterns", finish: "cosmos_holo", symbol: "circle.hexagongrid", text: "Named foil patterns, each documented as its own variant where the catalog lists it."),
        Item(title: "1st Edition", finish: nil, symbol: "1.circle.fill", text: "Early print run marked with the 1st Edition stamp (English vintage)."),
        Item(title: "Shadowless", finish: nil, symbol: "square.dashed", text: "Early Base Set print without the drop shadow on the art box."),
        Item(title: "Stamps", finish: nil, symbol: "seal.fill", text: "Promo, prerelease, event and staff stamps. Each documented stamp is a separate variant."),
        Item(title: "Jumbo", finish: nil, symbol: "rectangle.expand.vertical", text: "Oversized cards. Shown only where the catalog documents them."),
        Item(title: "Errors", finish: nil, symbol: "exclamationmark.triangle.fill", text: "Documented misprints and corrected versions; never inferred."),
    ]
    @Environment(AppModel.self) private var model
    @State private var a: String?
    @State private var b: String?

    var body: some View {
        let finishes = model.catalog?.vocabulary("finish") ?? []
        PageColumn {
            if finishes.isEmpty {
                RowPanel {
                    ForEach(items) { i in
                        row(i.title, i.text) {
                            if let f = i.finish { FoilSwatch(foil: Foil(finish: f), width: 34) } else { Image(systemName: i.symbol).font(.title3.weight(.semibold)).frame(width: 34) }
                        }
                        if i.id != items.last?.id { RowDivider(inset: 66) }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Side by side", subtitle: "The colored part is where the card shines.")
                    HStack(alignment: .top, spacing: 12) { FinishColumn(finishes: finishes, selection: $a); FinishColumn(finishes: finishes, selection: $b) }
                }
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Every finish", subtitle: "All the foils the catalog documents. Holo and reverse holo are always separate variants.")
                    RowPanel {
                        ForEach(finishes) { f in
                            NavigationLink(value: Screen.finish(f)) {
                                row(f.entry.label, f.entry.tell) { FoilSwatch(foil: Foil(finish: f.id), width: 34) }
                            }
                            .buttonStyle(.plain)
                            if f != finishes.last { RowDivider(inset: 66) }
                        }
                    }
                }
            }
        }
        .navigationTitle(finishes.isEmpty ? "Finish guide" : "Finishes").navigationBarTitleDisplayMode(.inline)
        .task { a = a ?? finishes.first { $0.id == "holo" }?.id; b = b ?? finishes.first { $0.id == "reverse_holo" }?.id }
    }

    func row<S: View>(_ title: String, _ text: String?, @ViewBuilder swatch: () -> S) -> some View {
        HStack(spacing: 14) {
            swatch()
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(.primary)
                if let text { Text(text).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 11).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct FinishColumn: View {
    let finishes: [VocabItem]
    @Binding var selection: String?
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let f = finishes.first { $0.id == selection }
        let examples = selection.map { model.catalog?.cards(variantField: "finish", value: $0, scope: model.scope, limit: 2) ?? [] } ?? []
        VStack(alignment: .leading, spacing: 12) {
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion)) { t in
                FoilSwatch(foil: Foil(finish: selection), width: 104, phase: reduceMotion ? 0.35 : 0.5 + 0.5 * sin(t.date.timeIntervalSinceReferenceDate * 0.9))
            }
            .frame(maxWidth: .infinity)
            Menu {
                Picker("Finish", selection: $selection) { ForEach(finishes) { x in Text(x.entry.label).tag(Optional(x.id)) } }
            } label: {
                HStack { Text(f?.entry.label ?? "Choose").lineLimit(1).minimumScaleFactor(0.8); Spacer(minLength: 2); Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(.secondary) }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    .padding(.horizontal, 14).frame(minHeight: 44).background(Color.primary.opacity(0.07), in: Capsule())
            }
            if let t = f?.entry.tell { Text(t).font(.footnote).foregroundStyle(.secondary) }
            ForEach(examples) { c in CardButton(card: c) }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .surface(padding: 14)
    }
}

struct FinishCardsView: View {
    let id: String
    let label: String
    let tell: String?
    @Environment(AppModel.self) private var model
    var body: some View {
        PageColumn {
            HStack(alignment: .center, spacing: 16) {
                FoilSwatch(foil: Foil(finish: id), width: 74)
                VStack(alignment: .leading, spacing: 5) {
                    Lettering(label, .title)
                    if let tell { Text(tell).font(.callout).foregroundStyle(.secondary) }
                }
            }
            FilteredCards(cards: model.catalog?.cards(variantField: "finish", value: id, scope: model.scope, limit: 120) ?? [])
        }
        .navigationTitle(label).navigationBarTitleDisplayMode(.inline)
        .toolbar { GridMenu(album: true) }
    }
}

// MARK: Card-show mode

/// The wishlist, sized to be read at arm's length across a dealer's table.
struct CardShowView: View {
    @Query(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }, sort: \WishlistEntry.priority) private var wants: [WishlistEntry]
    @Environment(AppModel.self) private var model

    /// "Shadowless · EN · LP or better": the version by its name, not its catalog code.
    private func terms(_ w: WishlistEntry) -> String {
        var parts: [String] = []
        if let id = w.variantID {
            let known = w.cardID.flatMap { model.catalog?.variants(card: $0).first { $0.variantID == id } }
            parts.append(known?.name ?? id.asLabel)
        }
        if let l = w.languageLimit { parts.append(l.uppercased()) }
        parts.append("\(w.minCondition.rawValue) or better")
        return parts.joined(separator: " · ")
    }

    var body: some View {
        PageColumn(spacing: 14) {
            if wants.isEmpty {
                EmptyStateView(symbol: "star.fill", title: "No wants yet", message: "Cards on your wishlist appear here in large type, with your minimum condition and top price.")
            }
            ForEach(wants) { w in
                HStack(alignment: .top, spacing: 16) {
                    if let id = w.cardID, let c = model.catalog?.card(id) { CardPicture(card: c, maxPixel: 320).frame(width: 92) }
                    VStack(alignment: .leading, spacing: 6) {
                        PriorityStars(priority: w.priority)
                        Lettering(w.displayName, .section)
                        Text(terms(w)).font(.body)
                        if let p = w.targetPrice { Text("Up to \(p.formatted(.currency(code: w.currency)))").font(.number) }
                    }
                    Spacer(minLength: 0)
                }
                .surface(padding: 14)
                .accessibilityElement(children: .combine)
            }
        }
        .navigationTitle("Card-show mode").navigationBarTitleDisplayMode(.inline)
    }
}

/// Three stars for high, one for low.
struct PriorityStars: View {
    let priority: Int
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...3, id: \.self) { i in Image(systemName: i <= 4 - priority ? "star.fill" : "star").foregroundStyle(i <= 4 - priority ? theme.gold : Color.primary.opacity(0.25)) }
        }
        .font(.footnote.weight(.semibold))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Priority \(priority == 1 ? "high" : priority == 2 ? "medium" : "low")")
    }
}

// MARK: About

struct AboutView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        PageColumn(spacing: 26) {
            block("What this is", ["Pocket Archive is an unofficial fan project for collectors of physical Pokémon cards in English and Japanese. It is not produced, endorsed or supported by The Pokémon Company, Nintendo, Creatures, GAME FREAK or Wizards of the Coast."])
            block("Sources and credits", [
                "Card data: CardCorpus (cardcorpus.com), CC BY 4.0. Version \(model.catalog?.meta["source_version"] ?? "–").",
                "Card pictures: CardCorpus image mirror and its Hugging Face picture dataset. No license to the pictures is granted; they are © The Pokémon Company, Nintendo, Creatures, GAME FREAK, Wizards of the Coast and the artists. Used on your device only for identifying cards.",
                "Species height, weight and evolution: PokéAPI (BSD 3-Clause data).",
                "Official Japanese card database (pokemon-card.com): reference search links only.",
                "Cameos: TCGdex cards-database (MIT), community-documented.",
                "Market prices: prices.cardcorpus.com (TCGplayer USD, Cardmarket EUR), renewed once a day with only the public ids of the sets; nothing about you is sent.",
                "Scenes and similar artwork: worked out from the card pictures with the SigLIP 2 So400m image model (Apache 2.0), then checked on samples. Colors are measured on the illustrations.",
            ])
            block("Why Pokémon TCG Pocket is excluded", ["Pocket is a digital game. This archive covers physical cards only, and digital sets are excluded by their series and set metadata, never by the word “Pocket”. The Japanese physical game is ポケモンカードゲーム."])
            block("Scope", ["The catalog reflects a pinned CardCorpus snapshot. That is a verified inventory of that snapshot, not proof that every card ever printed is included. Sections whose complete scope could not be verified are left out of this build entirely."])
        }
        .navigationTitle("About").navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("about")
    }

    func block(_ title: String, _ paragraphs: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title)
            ForEach(paragraphs, id: \.self) { Text($0).font(.callout).foregroundStyle(.primary.opacity(0.82)).fixedSize(horizontal: false, vertical: true) }
        }
    }
}
