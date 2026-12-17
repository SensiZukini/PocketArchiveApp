import SwiftUI
import SwiftData

enum ExploreDest: Hashable {
    case catalog(CatalogLanguage), era(String, String), pokedex, printingExplorer, finishGuide, cardShow, about, search
}

struct ExploreTab: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.explorePath) {
            ExploreHome()
                .navigationDestination(for: ExploreDest.self) { d in
                    switch d {
                    case .catalog(let l): CatalogEraList(language: l)
                    case .era(let id, let name): EraSetList(eraID: id, eraName: name)
                    case .pokedex: PokedexView()
                    case .printingExplorer: PrintingExplorerView()
                    case .finishGuide: FinishGuideView()
                    case .cardShow: CardShowView()
                    case .about: AboutView()
                    case .search: SearchView()
                    }
                }
                .routeDestinations()
        }
    }
}

struct ExploreHome: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let entries = ExploreEntry.visible(model.gates).filter { $0 != .search && $0 != .about }
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Date.now.formatted(.dateTime.weekday(.wide).month().day())).font(.eyebrow).foregroundStyle(.secondary).textCase(.uppercase)
                    Text("Pocket Archive").font(.displayTitle)
                    Text("English and Japanese physical cards").font(.callout).foregroundStyle(.secondary)
                }
                if model.gates.isOpen(.catalog), let catalog = model.catalog {
                    NavigationLink(value: ExploreDest.search) {
                        HStack(spacing: 10) {
                            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                            Text("Search name, 名前 or number").foregroundStyle(.secondary)
                            Spacer()
                        }
                        .font(.body).padding(.horizontal, 16).frame(minHeight: 48)
                        .background(theme.surface, in: Capsule())
                        .overlay(Capsule().stroke(theme.hairline, lineWidth: 0.5))
                        .shadow(color: theme.shadow.opacity(0.6), radius: 10, y: 4)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("explore-search")
                    ScopePicker()
                    let day = Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0
                    let featured = catalog.featured(scope: model.scope, day: day)
                    if !featured.isEmpty {
                        CarouselSection<AnyView, Route>(title: "Today's showcase", subtitle: "Illustration rares, changing daily") {
                            AnyView(ForEach(featured) { c in
                                NavigationLink(value: Route.card(c.id)) { CardTile(card: c, catalog: catalog).frame(width: 150) }.buttonStyle(.plain)
                            })
                        }
                    }
                    let latest = catalog.latestSets(scope: model.scope)
                    if !latest.isEmpty {
                        CarouselSection<AnyView, Route>(title: "Latest sets") {
                            AnyView(ForEach(latest) { s in
                                NavigationLink(value: Route.set(s.id)) { SetCard(set: s) }.buttonStyle(.plain)
                            })
                        }
                    }
                } else {
                    CatalogMissingCard()
                }
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: "Explore")
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        ForEach(entries) { e in
                            link(e) { FeatureTile(title: e.title, detail: e.detail, symbol: e.symbol) }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("explore-\(e.rawValue)")
                        }
                    }
                }
                NavigationLink(value: ExploreDest.about) {
                    Label("About the catalog & sources", systemImage: "info.circle").font(.subheadline)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .accessibilityIdentifier("explore-about")
            }
            .padding(20)
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder func link<L: View>(_ e: ExploreEntry, @ViewBuilder label: () -> L) -> some View {
        switch e {
        case .artists: NavigationLink(value: Route.page(.artists), label: label)
        case .cameos: NavigationLink(value: Route.page(.cameos), label: label)
        case .connectingArt: NavigationLink(value: Route.page(.connecting), label: label)
        case .museum: NavigationLink(value: Route.page(.museum), label: label)
        case .palette: NavigationLink(value: Route.page(.palette), label: label)
        case .artwork: NavigationLink(value: Route.page(.artwork), label: label)
        case .discover: NavigationLink(value: Route.page(.discover), label: label)
        case .search: NavigationLink(value: ExploreDest.search, label: label)
        case .catalogEN: NavigationLink(value: ExploreDest.catalog(.en), label: label)
        case .catalogJA: NavigationLink(value: ExploreDest.catalog(.ja), label: label)
        case .pokedex: NavigationLink(value: ExploreDest.pokedex, label: label)
        case .printingExplorer: NavigationLink(value: ExploreDest.printingExplorer, label: label)
        case .finishGuide: NavigationLink(value: ExploreDest.finishGuide, label: label)
        case .cardShow: NavigationLink(value: ExploreDest.cardShow, label: label)
        case .about: NavigationLink(value: ExploreDest.about, label: label)
        }
    }
}

extension ExploreEntry {
    var title: String {
        switch self {
        case .search: "Search"; case .catalogEN: "English sets"; case .catalogJA: "Japanese sets"; case .pokedex: "Pokédex"
        case .artists: "Artists"; case .cameos: "Cameos"; case .connectingArt: "Connecting cards"; case .museum: "History museum"
        case .palette: "Colour palette"; case .artwork: "Artwork explorer"; case .discover: "Visual discovery"
        case .printingExplorer: "Printings"; case .finishGuide: "Finishes"; case .cardShow: "Card-show mode"; case .about: "About"
        }
    }
    var detail: String {
        switch self {
        case .search: ""; case .catalogEN: "Series, sets and every card"; case .catalogJA: "ポケモンカードゲーム"
        case .pokedex: "1,025 species and their cards"; case .artists: "Every illustrator and their work"
        case .cameos: "Pokémon hiding in the artwork"; case .connectingArt: "Cards that form one picture"
        case .museum: "Timeline, releases and errors"; case .palette: "Find art by colour"; case .artwork: "Scenes, weather and mood"
        case .discover: "Follow art that looks alike"; case .printingExplorer: "Every edition of an artwork"
        case .finishGuide: "Holo, reverse, stamps compared"; case .cardShow: "Your wants at a glance"; case .about: "Sources and credits"
        }
    }
    var symbol: String {
        switch self {
        case .search: "magnifyingglass"; case .catalogEN: "books.vertical.fill"; case .catalogJA: "character.book.closed.fill.ja"
        case .pokedex: "circle.grid.cross.fill"; case .artists: "paintbrush.pointed.fill"; case .cameos: "eye.fill"
        case .connectingArt: "puzzlepiece.fill"; case .museum: "building.columns.fill"; case .palette: "paintpalette.fill"
        case .artwork: "photo.artframe"; case .discover: "sparkle.magnifyingglass"; case .printingExplorer: "square.on.square"
        case .finishGuide: "sparkles"; case .cardShow: "tablecells.fill"; case .about: "info.circle"
        }
    }
}

struct SetCard: View {
    let set: CardSet
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.gates.isOpen(.setLogos) {
                SetMark(setID: set.id).frame(height: 54).frame(maxWidth: .infinity)
                    .background(theme.tint, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            Text(set.englishName).font(.subheadline.weight(.semibold)).lineLimit(2, reservesSpace: true)
            HStack { LanguageBadge(language: set.language); Text(set.released).font(.caption2).foregroundStyle(.secondary) }
        }
        .frame(width: 160)
        .surface(padding: 10)
    }
}

struct CatalogMissingCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("No catalog installed", systemImage: "shippingbox").font(.sectionTitle)
            Text("The card catalog and scans are not bundled in the app. Build a catalog pack on your computer, copy it to your iPhone, and import it here. Your collection, binders and lists work without it.")
                .font(.callout).foregroundStyle(.secondary)
            if let e = model.catalogError { Text(e).font(.caption).foregroundStyle(.red) }
            NavigationLink(value: Route.dataStatus) {
                Text("Install catalog pack").frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("install-pack")
        }
        .padding(16)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.hairline))
    }
}

// MARK: Catalog browsing: language -> series (era) -> sets -> grid. Text headings (logo gate closed).

struct CatalogEraList: View {
    let language: CatalogLanguage
    @Environment(AppModel.self) private var model
    var body: some View {
        let eras = model.catalog?.eras(language) ?? []
        List(eras) { era in
            NavigationLink(value: ExploreDest.era(era.id, era.name)) {
                HStack {
                    Text(era.name).font(.cardTitle)
                    Spacer()
                    Text("\(era.setCount) sets").font(.caption).foregroundStyle(.secondary)
                }
                .frame(minHeight: 44)
            }
        }
        .navigationTitle(language == .en ? "English catalog" : "Japanese catalog")
        .accessibilityIdentifier("era-list")
    }
}

struct EraSetList: View {
    let eraID: String
    let eraName: String
    @Environment(AppModel.self) private var model
    var body: some View {
        let sets = model.catalog?.sets(era: eraID) ?? []
        List(sets) { s in
            NavigationLink(value: Route.set(s.id)) { SetRow(set: s) }
        }
        .navigationTitle(eraName)
    }
}

struct SetGridView: View {
    let setID: String
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Query private var holdings: [Holding]
    @State private var filter = OwnershipFilter.all
    @State private var created: String?

    var body: some View {
        if let catalog = model.catalog, let set = catalog.set(setID) {
            let owned = Set(holdings.map(\.cardID))
            let all = catalog.cards(inSet: setID)
            let cards = all.filter { filter.matches(owned.contains($0.id)) }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    SetMark(setID: setID).frame(height: 70).frame(maxWidth: .infinity)
                    Text("\(set.language.label) › \(set.eraName ?? "")").font(.eyebrow).foregroundStyle(.secondary).textCase(.uppercase)
                    Text(set.englishName).font(.title.weight(.bold))
                    if set.language == .ja && set.name != set.englishName { Text(set.name).font(.title3).foregroundStyle(.secondary) }
                    Text([set.released, set.code, set.printedTotal.map { "\($0) printed" }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                    if let d = catalog.setDescription(setID), !d.isEmpty { Text(d).font(.callout).foregroundStyle(.secondary) }
                    ProgressRow(title: "Collected", have: all.filter { owned.contains($0.id) }.count, total: all.count).surface(padding: 14)
                    MasterSetButtons(name: set.englishName, cards: all, source: .init(kind: .set, parameter: setID, languages: [set.language.rawValue]), created: $created)
                    Picker("Show", selection: $filter) { ForEach(OwnershipFilter.allCases) { Text($0.title).tag($0) } }
                        .pickerStyle(.segmented)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: theme.density.gridMin), spacing: theme.density.spacing)],
                              spacing: theme.density.spacing) {
                        ForEach(cards) { c in
                            NavigationLink(value: Route.card(c.id)) { CardTile(card: c, catalog: catalog, owned: owned.contains(c.id)) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle(set.englishName).navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("set-grid")
        } else {
            EmptyStateView(symbol: "questionmark.folder", title: "Set not found", message: setID)
        }
    }
}

enum OwnershipFilter: String, CaseIterable, Identifiable {
    case all, have, need
    var id: String { rawValue }
    var title: String { switch self { case .all: "All"; case .have: "Have"; case .need: "Need" } }
    func matches(_ owned: Bool) -> Bool { self == .all || (self == .have) == owned }
}

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var query = ""
    @State private var results: [Card] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ScopePicker()
                if let catalog = model.catalog {
                    if results.isEmpty && !query.isEmpty {
                        EmptyStateView(symbol: "magnifyingglass", title: "No matches", message: "Try the English or Japanese name, or a card number.")
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: theme.density.gridMin), spacing: theme.density.spacing)], spacing: theme.density.spacing) {
                        ForEach(results) { c in
                            NavigationLink(value: Route.card(c.id)) { CardTile(card: c, catalog: catalog) }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(16)
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, 名前, or number")
        .task(id: query + model.scope.rawValue) {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            results = model.catalog?.search(query, scope: model.scope) ?? []
        }
        .navigationTitle("Search")
    }
}
