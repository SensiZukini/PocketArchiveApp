import SwiftUI
import SwiftData

struct PokedexView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    var body: some View {
        let all = model.catalog?.allSpecies() ?? []
        let shown = query.isEmpty ? all : all.filter {
            $0.nameEN.localizedCaseInsensitiveContains(query) || $0.nameJA.contains(query) || String($0.dex) == query
        }
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 12) {
                ForEach(shown) { s in
                    NavigationLink(value: Route.species(s.dex)) {
                        VStack(spacing: 6) {
                            SpeciesThumb(dex: s.dex).frame(width: 64, height: 64)
                            Text(s.nameEN).font(.caption.weight(.semibold)).lineLimit(1)
                            Text(String(format: "#%04d", s.dex)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity).surface(padding: 10)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("species-\(s.dex)")
                }
            }
            .padding(16)
        }
        .searchable(text: $query, prompt: "Name, 名前 or number")
        .navigationTitle("Pokédex")
    }
}

struct SpeciesView: View {
    let dex: Int
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.theme) private var theme
    @Query private var holdings: [Holding]
    @State private var filter = SpeciesFilter.all
    @State private var createdBinder: String?

    enum SpeciesFilter: String, CaseIterable, Identifiable { case all = "All", have = "Have", need = "Need", dupes = "Dupes"; var id: String { rawValue } }

    var body: some View {
        if let catalog = model.catalog, let s = catalog.species(dex) {
            let cards = catalog.cards(species: dex, scope: model.scope)
            let counts = Dictionary(grouping: holdings, by: \.cardID).mapValues { $0.reduce(0) { $0 + $1.quantity } }
            let shown = cards.filter {
                switch filter {
                case .all: true
                case .have: (counts[$0.id] ?? 0) > 0
                case .need: (counts[$0.id] ?? 0) == 0
                case .dupes: (counts[$0.id] ?? 0) > 1
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top, spacing: 16) {
                        CatalogImage(url: catalog.speciesArtURL(s), absence: catalog.isFixture ? .fixture : .notPublished, maxPixel: 400)
                            .aspectRatio(1, contentMode: .fit).frame(width: 130)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(String(format: "#%04d", s.dex)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Text(s.nameEN).font(.displayTitle)
                            Text(s.nameJA).font(.title3).foregroundStyle(.secondary)
                            Text(s.types.map(\.capitalized).joined(separator: " / ")).font(.callout)
                            if let h = s.heightDM, let w = s.weightHG {
                                Text("\(Double(h) / 10, specifier: "%.1f") m · \(Double(w) / 10, specifier: "%.1f") kg").font(.caption)
                            }
                        }
                    }
                    let fam = catalog.evolutions(of: s).filter { $0.dex != s.dex }
                    if !fam.isEmpty {
                        ScrollView(.horizontal) {
                            HStack { ForEach(fam) { f in NavigationLink(value: Route.species(f.dex)) { Text(f.nameEN).frame(minHeight: 44) }.buttonStyle(.bordered) } }
                        }
                        .accessibilityLabel("Evolution family")
                    }
                    HStack(spacing: 10) {
                        StatTile(value: "\(cards.count)", label: "cards", symbol: "rectangle.portrait.on.rectangle.portrait")
                        StatTile(value: "\(cards.filter { (counts[$0.id] ?? 0) > 0 }.count)", label: "owned", symbol: "checkmark.circle")
                        StatTile(value: "\(Set(cards.compactMap(\.paintingID)).count)", label: "artworks", symbol: "photo.on.rectangle")
                    }
                    HStack {
                        Button { makeMasterList(s, cards) } label: { Label("Master Set list", systemImage: "list.bullet").frame(maxWidth: .infinity, minHeight: 44) }
                        Menu {
                            Button("Unique Artwork") { createdBinder = makeBinder(s, cards, mode: .artwork) }
                            Button("Every Printing") { createdBinder = makeBinder(s, cards, mode: .printing) }
                        } label: { Label("Create binder", systemImage: "book.closed").frame(maxWidth: .infinity, minHeight: 44) }
                    }
                    .buttonStyle(.bordered)
                    if model.gates.isOpen(.cameos) {
                        NavigationLink(value: Route.cameos(dex)) { Label("Cameo cards", systemImage: "eye") }
                    }
                    if let b = createdBinder { Label("Created binder “\(b)” in Binders", systemImage: "checkmark").font(.caption) }
                    ScopePicker()
                    Picker("Filter", selection: $filter) { ForEach(SpeciesFilter.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: theme.density.gridMin), spacing: theme.density.spacing)], spacing: theme.density.spacing) {
                        ForEach(shown) { c in
                            NavigationLink(value: Route.card(c.id)) { CardTile(card: c, catalog: catalog, owned: (counts[c.id] ?? 0) > 0) }.buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle(s.nameEN).navigationBarTitleDisplayMode(.inline)
        } else {
            EmptyStateView(symbol: "questionmark", title: "Species not found", message: "#\(dex)")
        }
    }

    func makeMasterList(_ s: Species, _ cards: [Card]) {
        let l = UserList(name: "\(s.nameEN) master set", kind: .masterSet, parameter: String(s.dex))
        l.cardIDs = cards.map(\.id)
        context.insert(l)
        createdBinder = nil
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

struct PrintingExplorerView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    var body: some View {
        let results = model.catalog?.search(query, scope: model.scope, limit: 60) ?? []
        List {
            Section { Text("Find a card, then see every documented printing, edition and finish of the same artwork across English and Japanese.").font(.caption) }
            ForEach(results) { c in
                NavigationLink { PrintingFamilyView(card: c) } label: {
                    VStack(alignment: .leading) { CardTitle(card: c); Text(c.id).font(.caption2.monospaced()).foregroundStyle(.secondary) }
                }
            }
        }
        .searchable(text: $query, prompt: "Card name or number")
        .navigationTitle("Printing explorer")
    }
}

struct PrintingFamilyView: View {
    let card: Card
    @Environment(AppModel.self) private var model
    var body: some View {
        let family = card.paintingID.flatMap { model.catalog?.cards(painting: $0) } ?? [card]
        List(family) { c in
            Section {
                ForEach(model.catalog?.variants(card: c.id) ?? []) { v in
                    HStack { Text(v.name); Spacer(); Text(v.finishLabel).font(.caption).foregroundStyle(.secondary) }
                }
            } header: {
                NavigationLink(value: Route.card(c.id)) { HStack { LanguageBadge(language: c.language); Text("\(c.title) · \(model.catalog?.set(c.setID)?.englishName ?? "") \(c.number ?? "")") } }
            }
        }
        .navigationTitle("Printings")
    }
}

struct FinishGuideView: View {
    struct Item: Identifiable { let title: String; let symbol: String; let text: String; var id: String { title } }
    let items: [Item] = [
        Item(title: "Non-holo", symbol: "square", text: "No foil. The standard finish for commons and uncommons."),
        Item(title: "Holo", symbol: "sparkles", text: "Foil in the artwork box only. A different variant from reverse holo."),
        Item(title: "Reverse holo", symbol: "sparkles.rectangle.stack", text: "Foil everywhere except the artwork. Never interchangeable with holo."),
        Item(title: "Cosmos / cracked ice / other patterns", symbol: "circle.hexagongrid", text: "Named foil patterns, each documented as its own variant where the catalog lists it."),
        Item(title: "1st Edition", symbol: "1.circle", text: "Early print run marked with the 1st Edition stamp (English vintage)."),
        Item(title: "Shadowless", symbol: "square.dashed", text: "Early Base Set print without the drop shadow on the art box."),
        Item(title: "Stamps", symbol: "seal", text: "Promo, prerelease, event and staff stamps. Each documented stamp is a separate variant."),
        Item(title: "Jumbo", symbol: "rectangle.expand.vertical", text: "Oversized cards. Shown only where the catalog documents them."),
        Item(title: "Errors", symbol: "exclamationmark.triangle", text: "Documented misprints and corrected versions; never inferred."),
    ]
    @Environment(AppModel.self) private var model
    @State private var a: String?
    @State private var b: String?

    var body: some View {
        let finishes = model.catalog?.vocabulary("finish") ?? []
        if finishes.isEmpty {
            List(items) { i in
                VStack(alignment: .leading, spacing: 4) {
                    Label(i.title, systemImage: i.symbol).font(.headline)
                    Text(i.text).font(.callout).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }
            .navigationTitle("Finish guide")
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Every foil and finish the catalog documents, with how to tell it apart. Holo and reverse holo are always separate variants.")
                        .font(.callout).foregroundStyle(.secondary)
                    SectionHeader(title: "Compare two finishes")
                    HStack(alignment: .top, spacing: 12) {
                        column(finishes, $a)
                        column(finishes, $b)
                    }
                    SectionHeader(title: "All finishes")
                    ForEach(finishes) { f in
                        NavigationLink { FinishCardsView(id: f.id, label: f.entry.label, tell: f.entry.tell) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(f.entry.label).font(.subheadline.weight(.semibold))
                                if let t = f.entry.tell { Text(t).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                        Divider()
                    }
                }
                .padding(16)
            }
            .navigationTitle("Finishes")
            .task { a = a ?? finishes.first { $0.id == "holo" }?.id; b = b ?? finishes.first { $0.id == "reverse_holo" }?.id }
        }
    }

    func column(_ finishes: [VocabItem], _ sel: Binding<String?>) -> some View {
        let f = finishes.first { $0.id == sel.wrappedValue }
        let examples = sel.wrappedValue.map { model.catalog?.cards(variantField: "finish", value: $0, scope: model.scope, limit: 2) ?? [] } ?? []
        return VStack(alignment: .leading, spacing: 8) {
            Menu {
                ForEach(finishes) { x in Button(x.entry.label) { sel.wrappedValue = x.id } }
            } label: {
                HStack { Text(f?.entry.label ?? "Choose").font(.subheadline.weight(.semibold)).lineLimit(1); Image(systemName: "chevron.down").font(.caption) }
                    .frame(maxWidth: .infinity, minHeight: 40).background(Color.primary.opacity(0.06), in: Capsule())
            }
            if let t = f?.entry.tell { Text(t).font(.caption).foregroundStyle(.secondary) }
            if let catalog = model.catalog {
                ForEach(examples) { c in
                    NavigationLink(value: Route.card(c.id)) { CardTile(card: c, catalog: catalog) }.buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
    }
}

struct FinishCardsView: View {
    let id: String
    let label: String
    let tell: String?
    @Environment(AppModel.self) private var model
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let tell { Text(tell).font(.callout).foregroundStyle(.secondary) }
                ScopePicker()
                CardGrid(cards: model.catalog?.cards(variantField: "finish", value: id, scope: model.scope, limit: 120) ?? [])
            }
            .padding(16)
        }
        .navigationTitle(label)
    }
}

struct CardShowView: View {
    @Query(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }, sort: \WishlistEntry.priority) private var wants: [WishlistEntry]
    @Environment(AppModel.self) private var model
    var body: some View {
        List(wants) { w in
            HStack(spacing: 12) {
                if let id = w.cardID, let catalog = model.catalog, let c = catalog.card(id) {
                    CatalogImage(url: c.imageExact ? catalog.imageURL(c.imageID) : nil, absence: catalog.isFixture ? .fixture : .notPublished, maxPixel: 240).frame(width: 64)
                }
                Text(String(repeating: "★", count: max(1, 4 - w.priority))).accessibilityLabel("Priority \(w.priority)")
                VStack(alignment: .leading) {
                    Text(w.displayName).font(.title3.weight(.semibold))
                    Text([w.variantID, w.languageLimit?.uppercased(), "min \(w.minCondition.rawValue)", w.targetPrice.map { "≤ \($0.formatted()) \(w.currency)" }]
                        .compactMap { $0 }.joined(separator: " · ")).font(.callout)
                }
            }
            .frame(minHeight: 56)
        }
        .overlay { if wants.isEmpty { EmptyStateView(symbol: "star", title: "No wants yet", message: "Wishlist cards to see them here at a show.") } }
        .navigationTitle("Card-show mode")
    }
}

struct AboutView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        List {
            Section("What this is") {
                Text("Pocket Archive is an unofficial fan project for collectors of physical Pokémon cards in English and Japanese. It is not produced, endorsed or supported by The Pokémon Company, Nintendo, Creatures, GAME FREAK or Wizards of the Coast.")
            }
            Section("Sources & credits") {
                Text("Card data: CardCorpus (cardcorpus.com), CC BY 4.0. Version \(model.catalog?.meta["source_version"] ?? "–").")
                Text("Card pictures: CardCorpus image mirror and its Hugging Face picture dataset. No licence to the pictures is granted; they are © The Pokémon Company, Nintendo, Creatures, GAME FREAK, Wizards of the Coast and the artists. Used on your device only for identifying cards.")
                Text("Species height, weight and evolution: PokéAPI (BSD 3-Clause data).")
                Text("Official Japanese card database (pokemon-card.com): reference search links only.")
                Text("Cameos: TCGdex cards-database (MIT), community-documented.")
                Text("Market prices: prices.cardcorpus.com (TCGplayer USD, Cardmarket EUR), fetched live with only the public set id; nothing about you is sent.")
                Text("Artwork tags, palettes and similarity: computed on your PC with the SigLIP ViT-B/16 image model (Apache 2.0) from the card pictures.")
            }
            Section("Why Pokémon TCG Pocket is excluded") {
                Text("Pocket is a digital game. This archive covers physical cards only, and digital sets are excluded by their series and set metadata, never by the word “Pocket”. The Japanese physical game is ポケモンカードゲーム.")
            }
            Section("Scope") {
                Text("The catalog reflects a pinned CardCorpus snapshot. That is a verified inventory of that snapshot, not proof that every card ever printed is included. Sections whose complete scope could not be verified are left out of this build entirely.")
            }
        }
        .navigationTitle("About")
        .accessibilityIdentifier("about")
    }
}
