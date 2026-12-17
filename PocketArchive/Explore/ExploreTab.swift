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
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Pocket Archive").font(.displayTitle)
                    Text("English and Japanese physical cards").font(.callout).foregroundStyle(.secondary)
                }
                if model.gates.isOpen(.catalog) {
                    ScopePicker()
                    NavigationLink(value: ExploreDest.search) {
                        Label("Search cards by English name, Japanese name or number", systemImage: "magnifyingglass")
                            .font(.callout).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.horizontal, 12)
                            .background(theme.surface, in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(theme.hairline))
                    }
                    .accessibilityIdentifier("explore-search")
                } else {
                    CatalogMissingCard()
                }
                let entries = ExploreEntry.visible(model.gates).filter { $0 != .search }
                VStack(spacing: 0) {
                    ForEach(entries) { e in
                        NavigationLink(value: destination(e)) { ExploreRow(entry: e) }
                            .accessibilityIdentifier("explore-\(e.rawValue)")
                        if e != entries.last { Divider().padding(.leading, 52) }
                    }
                }
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(theme.hairline))
            }
            .padding(20)
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    func destination(_ e: ExploreEntry) -> ExploreDest {
        switch e {
        case .search: .search
        case .catalogEN: .catalog(.en)
        case .catalogJA: .catalog(.ja)
        case .pokedex: .pokedex
        case .printingExplorer: .printingExplorer
        case .finishGuide: .finishGuide
        case .cardShow: .cardShow
        case .connectingArt: .about   // gated off in this build; never visible
        case .about: .about
        }
    }
}

struct ExploreRow: View {
    let entry: ExploreEntry
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).frame(width: 24).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(.primary)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14).frame(minHeight: 56)
        .contentShape(Rectangle())
    }
    var title: String {
        switch entry {
        case .search: "Search"; case .catalogEN: "English catalog"; case .catalogJA: "Japanese catalog"
        case .pokedex: "Pokédex"; case .printingExplorer: "Printing explorer"; case .finishGuide: "Finish guide"
        case .cardShow: "Card-show mode"; case .connectingArt: "Connecting art"; case .about: "About the catalog & sources"
        }
    }
    var detail: String {
        switch entry {
        case .search: ""; case .catalogEN: "Series, sets and every card"; case .catalogJA: "ポケモンカードゲーム: series and sets"
        case .pokedex: "All 1,025 species and their cards"; case .printingExplorer: "Every printing, edition and finish of a card"
        case .finishGuide: "Holo, reverse holo, stamps, editions"; case .cardShow: "Your wants at a glance"
        case .connectingArt: ""; case .about: "Sources, credits, scope"
        }
    }
    var symbol: String {
        switch entry {
        case .search: "magnifyingglass"; case .catalogEN, .catalogJA: "books.vertical"; case .pokedex: "circle.grid.cross"
        case .printingExplorer: "square.on.square"; case .finishGuide: "sparkles"; case .cardShow: "tablecells"
        case .connectingArt: "puzzlepiece"; case .about: "info.circle"
        }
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
            NavigationLink(value: Route.set(s.id)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.englishName).font(.cardTitle)
                    if s.language == .ja && s.name != s.englishName { Text(s.name).font(.caption).foregroundStyle(.secondary) }
                    Text([s.released, s.cardCount.map { "\($0) cards" }, s.code].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .frame(minHeight: 44, alignment: .leading)
            }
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

    var body: some View {
        if let catalog = model.catalog, let set = catalog.set(setID) {
            let owned = Set(holdings.map(\.cardID))
            let cards = catalog.cards(inSet: setID).filter { filter.matches(owned.contains($0.id)) }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("\(set.language.label) › \(set.eraName ?? "")").font(.caption).foregroundStyle(.secondary)
                    if set.language == .ja && set.name != set.englishName { Text(set.name).font(.title3).foregroundStyle(.secondary) }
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
            .navigationTitle(set.englishName)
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
