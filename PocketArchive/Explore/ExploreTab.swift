import SwiftUI
import SwiftData

enum ExploreDest: Hashable {
    case catalog(CatalogLanguage), pokedex, printingExplorer, finishGuide, cardShow, about, search
}

struct ExploreTab: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.explorePath) {
            ExploreHome()
                .navigationDestination(for: ExploreDest.self) { d in
                    Group { switch d {
                    case .catalog(let l): CatalogSetsView(language: l)
                    case .pokedex: PokedexView()
                    case .printingExplorer: PrintingExplorerView()
                    case .finishGuide: FinishGuideView()
                    case .cardShow: CardShowView()
                    case .about: AboutView()
                    case .search: SearchView()
                    } }
                    .screenBackground()
                }
                .routeDestinations()
        }
    }
}

struct ExploreHome: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Query private var holdings: [Holding]

    var body: some View {
        let entries = ExploreEntry.visible(model.gates)
        ScrollView {
            VStack(alignment: .leading, spacing: 34) {
                if model.gates.isOpen(.catalog), let catalog = model.catalog {
                    let day = Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0
                    VStack(alignment: .leading, spacing: 22) {
                        SearchPrompt()
                        let featured = catalog.featured(scope: model.scope, day: day)
                        if !featured.isEmpty { Showcase(cards: featured).id(featured.first?.id).zIndex(-1) }   // its light reaches up behind the search field
                    }
                    let started = catalog.progress(owned: Set(holdings.map(\.cardID))).filter { model.scope.includes($0.set.language) }
                    if !started.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: "Sets in progress")
                            Carousel { ForEach(started.prefix(12)) { p in SetProgressTile(progress: p).containerRelativeFrame(.horizontal) { w, _ in w * 0.82 } } }
                        }
                    }
                    let latest = catalog.latestSets(scope: model.scope)
                    if !latest.isEmpty {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: "Latest sets")
                            Carousel { ForEach(latest) { s in SetTile(set: s).frame(width: 172) } }
                        }
                    }
                    Browse(entries: entries, day: day)
                } else {
                    CatalogMissingCard()
                }
                EntryRows(title: "For collectors", entries: entries.filter { [.printingExplorer, .finishGuide, .cardShow, .museum, .about].contains($0) })
            }
            .padding(.horizontal, Metrics.margin).padding(.top, 6).padding(.bottom, 28)
        }
        .tint(theme.accent)
        .navigationTitle("Explore").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { Lettering("Pocket Archive", .section).fixedSize().accessibilityAddTraits(.isHeader) }
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 0, height: 0).accessibilityHidden(true) }
            if model.gates.isOpen(.catalog) { ToolbarItem(placement: .topBarTrailing) { ScopeButton() } }
        }
    }
}

/// The language choice as a plain navigation-bar item.
struct ScopeButton: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        Menu {
            Picker("Language", selection: $model.scope) {
                Text("English").tag(LanguageScope.en)
                Text("Japanese").tag(LanguageScope.ja)
                Text("English and Japanese").tag(LanguageScope.both)
            }
        } label: {
            HStack(spacing: 3) { Text(model.scope.label); Image(systemName: "chevron.up.chevron.down").imageScale(.small) }.font(.subheadline.weight(.semibold))
        }
        .accessibilityLabel("Language: \(model.scope.label)")
        .accessibilityIdentifier("scope-button")
    }
}

private struct SearchPrompt: View {
    @Environment(\.theme) private var theme
    var body: some View {
        NavigationLink(value: ExploreDest.search) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.body.weight(.semibold))
                Text("Card name, 名前 or number")
                Spacer()
            }
            .foregroundStyle(.secondary).padding(.horizontal, 16).frame(minHeight: 50)
            .background(theme.surface.opacity(theme.isDark ? 0.8 : 0.9), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("explore-search")
    }
}

/// Today's cards, one at a time. The page takes its light from whichever card is in the middle.
private struct Showcase: View {
    let cards: [Card]
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var current: String?

    var body: some View {
        let card = cards.first { $0.id == current } ?? cards[0]
        VStack(spacing: 18) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(cards) { c in
                        NavigationLink(value: Route.card(c.id)) {
                            CardPicture(card: c, maxPixel: 900).shadow(color: .black.opacity(0.28), radius: 16, y: 10).modifier(CardZoomSource(id: c.id))
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(c.title)
                        .containerRelativeFrame(.horizontal)
                        .scrollTransition(.interactive.threshold(.centered), axis: .horizontal) { [reduceMotion] v, phase in
                            v.scaleEffect(1 - abs(phase.value) * 0.13)
                                .rotation3DEffect(.degrees(reduceMotion ? 0 : phase.value * -16), axis: (x: 0, y: 1, z: 0))
                                .opacity(1 - abs(phase.value) * 0.3)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $current)
            .safeAreaPadding(.horizontal, 74)
            .scrollClipDisabled()
            .padding(.horizontal, -Metrics.margin)

            VStack(spacing: 3) {
                Lettering(card.title, .title).lineLimit(1).minimumScaleFactor(0.7)
                Text([model.catalog?.set(card.setID)?.englishName, card.credit.map { "Art by \($0)" }].compactMap { $0 }.joined(separator: "  ·  "))
                    .font(.footnote.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                HStack(spacing: 6) {
                    ForEach(cards) { c in Capsule().fill(Color.primary.opacity(c.id == card.id ? 0.8 : 0.2)).frame(width: c.id == card.id ? 16 : 6, height: 6) }
                }
                .padding(.top, 10).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity)
            .animation(.snappy(duration: 0.25), value: card.id)
        }
        .background(alignment: .top) {
            if let catalog = model.catalog {
                Backdrop(light: .card(card, catalog, height: 540)).padding(.horizontal, -Metrics.margin).padding(.top, -140)
            }
        }
    }
}

/// Ways into the catalog, then ways in through the artwork.
private struct Browse: View {
    let entries: [ExploreEntry]
    let day: Int
    @Environment(AppModel.self) private var model

    var body: some View {
        let shelves = entries.filter { $0 == .catalogEN || $0 == .catalogJA }
        let art = entries.filter { [.artists, .palette, .artwork, .discover, .cameos, .connectingArt].contains($0) }
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "The catalog")
            if !shelves.isEmpty {
                HStack(spacing: 12) {
                    ForEach(shelves) { e in
                        e.link { LanguageShelf(language: e == .catalogEN ? .en : .ja) }.buttonStyle(.pressable).accessibilityIdentifier("explore-\(e.rawValue)")
                    }
                }
            }
            if entries.contains(.pokedex) {
                ExploreEntry.pokedex.link { PokedexShelf(day: day) }.buttonStyle(.pressable).accessibilityIdentifier("explore-pokedex")
            }
        }
        if !art.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "Through the artwork")
                Carousel(spacing: 12) {
                    ForEach(art) { e in e.link { ArtTile(entry: e) }.buttonStyle(.pressable).accessibilityIdentifier("explore-\(e.rawValue)") }
                }
            }
        }
    }
}

private struct LanguageShelf: View {
    let language: CatalogLanguage
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        let scope: LanguageScope = language == .en ? .en : .ja
        let newest = model.catalog?.latestSets(scope: scope, limit: 1).first
        let cards = newest.flatMap { model.catalog?.highlights(set: $0.id, limit: 2) } ?? []
        VStack(alignment: .leading, spacing: 2) {
            Lettering(language.label, .section).lineLimit(1).minimumScaleFactor(0.6)
            Text(plural(model.catalog?.sets(language: language).count ?? 0, "set")).font(.footnote.weight(.medium)).opacity(0.85)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .padding(16)
        .background(alignment: .bottomTrailing) {
            ZStack {
                ForEach(Array(cards.enumerated()), id: \.element.id) { i, c in
                    CardPicture(card: c, maxPixel: 260).frame(width: 82).rotationEffect(.degrees(i == 0 ? 9 : -7))
                        .offset(x: i == 0 ? 8 : -46, y: i == 0 ? 44 : 56).shadow(color: .black.opacity(0.3), radius: 6, y: 3).zIndex(i == 0 ? 1 : 0)
                }
            }
        }
        .background((language == .en ? Energy.water : Energy.fire).field)
        .clipShape(RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct PokedexShelf: View {
    let day: Int
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Query private var holdings: [Holding]
    var body: some View {
        let all = model.catalog?.allSpecies() ?? []
        let have = model.catalog?.species(ownedCards: Set(holdings.map(\.cardID))).count ?? 0
        let picks = all.isEmpty ? [] : (0..<4).map { all[(day * 37 + $0 * 211) % all.count] }
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Lettering("Pokédex", .section)
                Text(have > 0 ? "\(have) of \(all.count.formatted()) collected" : "\(all.count.formatted()) Pokémon").font(.footnote.weight(.medium)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack(spacing: -10) { ForEach(picks) { s in SpeciesThumb(species: s, size: 50) } }.accessibilityHidden(true)
        }
        .padding(16)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct ArtTile: View {
    let entry: ExploreEntry
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Image(systemName: entry.symbol).font(.system(size: 24, weight: .semibold)).frame(height: 30)
            Spacer(minLength: 0)
            Lettering(entry.title, .row).lineLimit(1).minimumScaleFactor(0.8)
            Text(entry.detail).font(.caption).opacity(0.85).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
        }
        .foregroundStyle(.white)
        .padding(14).frame(width: 148, height: 158, alignment: .topLeading)
        .background {
            entry.energy.field.overlay(alignment: .topTrailing) {
                Image(systemName: entry.symbol).font(.system(size: 104, weight: .bold)).foregroundStyle(.white.opacity(0.12)).offset(x: 26, y: 4)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct EntryRows: View {
    let title: String
    let entries: [ExploreEntry]
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: title)
            RowPanel {
                ForEach(entries) { e in
                    e.link { RowLabel(title: e.title, detail: e.detail, symbol: e.symbol, energy: e.energy) }
                        .buttonStyle(.plain).accessibilityIdentifier("explore-\(e.rawValue)")
                    if e != entries.last { RowDivider() }
                }
            }
        }
    }
}

extension ExploreEntry {
    @ViewBuilder func link<L: View>(@ViewBuilder label: () -> L) -> some View {
        switch self {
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

    var title: String {
        switch self {
        case .search: "Search"; case .catalogEN: "English sets"; case .catalogJA: "Japanese sets"; case .pokedex: "Pokédex"
        case .artists: "Artists"; case .cameos: "Cameos"; case .connectingArt: "Connecting cards"; case .museum: "History museum"
        case .palette: "By colour"; case .artwork: "By scene"; case .discover: "Look-alikes"
        case .printingExplorer: "Printings"; case .finishGuide: "Finishes"; case .cardShow: "Card-show mode"; case .about: "About and sources"
        }
    }
    var detail: String {
        switch self {
        case .search: ""; case .catalogEN: "Series, sets and every card"; case .catalogJA: "ポケモンカードゲーム"
        case .pokedex: "1,025 species and their cards"; case .artists: "Every illustrator and their work"
        case .cameos: "Pokémon hiding in the background"; case .connectingArt: "Cards that form one picture"
        case .museum: "Timeline, releases and errors"; case .palette: "Art in the colour you pick"; case .artwork: "Places, weather and mood"
        case .discover: "Follow art that looks similar"; case .printingExplorer: "Every edition of an artwork"
        case .finishGuide: "Tell holo from reverse holo"; case .cardShow: "Your wants, readable at a table"; case .about: "Where the data comes from"
        }
    }
    var symbol: String {
        switch self {
        case .search: "magnifyingglass"; case .catalogEN: "books.vertical.fill"; case .catalogJA: "character.book.closed.fill.ja"
        case .pokedex: "circle.grid.cross.fill"; case .artists: "paintbrush.pointed.fill"; case .cameos: "eye.fill"
        case .connectingArt: "puzzlepiece.fill"; case .museum: "building.columns.fill"; case .palette: "paintpalette.fill"
        case .artwork: "photo.artframe"; case .discover: "sparkle.magnifyingglass"; case .printingExplorer: "square.on.square.fill"
        case .finishGuide: "sparkles"; case .cardShow: "star.fill"; case .about: "info"
        }
    }
    var energy: Energy {
        switch self {
        case .search, .about: .normal; case .catalogEN: .water; case .catalogJA: .fire; case .pokedex: .fire
        case .artists: .psychic; case .palette: .dragon; case .artwork: .grass; case .discover: .ghost; case .cameos: .fighting
        case .connectingArt: .ice; case .museum: .ground; case .printingExplorer: .flying; case .finishGuide: .psychic; case .cardShow: .electric
        }
    }
}

// MARK: Sets on a shelf

/// A set as a tile: its logo, or a hand of its best cards when it has none.
struct SetTile: View {
    let set: CardSet
    var have = 0
    var total = 0
    @Environment(AppModel.self) private var model
    var body: some View {
        NavigationLink(value: Route.set(set.id)) {
            VStack(alignment: .leading, spacing: 10) {
                SetMark(setID: set.id) { CardFan(cards: model.catalog?.highlights(set: set.id) ?? [], width: 54) }
                    .frame(maxWidth: .infinity).frame(height: 88)
                VStack(alignment: .leading, spacing: 2) {
                    Lettering(set.englishName, .card).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
                    HStack(spacing: 5) {
                        Text([String(set.released.prefix(4)), set.cardCount.map(cardCount)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.65)
                        Spacer(minLength: 0)
                        if set.language == .ja { LanguageBadge(language: .ja) }
                    }
                }
                if have > 0 {
                    HStack(spacing: 8) {
                        ProgressTrack(value: Double(have) / Double(max(total, 1)), height: 6)
                        Text("\(have)/\(total)").font(.caption2.weight(.semibold).monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
            .surface(padding: 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("set-\(set.id)")
    }
}

/// A set you have started: how far along, and which cards show it off.
struct SetProgressTile: View {
    let progress: SetProgress
    @Environment(AppModel.self) private var model
    var body: some View {
        NavigationLink(value: Route.set(progress.id)) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    Lettering(progress.set.englishName, .row).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Text("\(progress.have)").font(.number.monospacedDigit()) + Text(" of \(progress.total)").font(.footnote.monospacedDigit()).foregroundColor(.secondary)
                    ProgressTrack(value: progress.fraction)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                CardFan(cards: model.catalog?.highlights(set: progress.id) ?? [], width: 58)
            }
            .surface(padding: 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
    }
}

/// First launch: no catalog yet. Says what to do, in order.
struct CatalogMissingCard: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PocketFan(symbol: "shippingbox.fill", width: 92).frame(maxWidth: .infinity).padding(.top, 10)
            VStack(alignment: .leading, spacing: 8) {
                Lettering("Bring in your catalog", .title)
                Text("Card data and pictures come in a catalog pack you build on your computer. Your collection, binders and lists work without it.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 12) {
                step(1, "Build the pack on your computer")
                step(2, "Copy the .papack file to this iPhone")
                step(3, "Choose it in Data status")
            }
            if let e = model.catalogError { Text(e).font(.footnote).foregroundStyle(.red) }
            NavigationLink("Install catalog pack", value: Route.dataStatus).buttonStyle(.pill).accessibilityIdentifier("install-pack")
        }
    }
    func step(_ n: Int, _ text: String) -> some View {
        HStack(spacing: 12) {
            Text("\(n)").font(.system(.subheadline, design: .rounded).weight(.bold)).frame(width: 28, height: 28).background(Color.primary.opacity(0.08), in: Circle())
            Text(text).font(.callout.weight(.medium))
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Catalog browsing: one page per language, sets grouped by series

struct CatalogSetsView: View {
    let language: CatalogLanguage
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @AppStorage("setsNewestFirst") private var newestFirst = true
    @Query private var holdings: [Holding]
    @State private var query = ""

    struct Series: Identifiable { let id: String; let name: String; let sets: [CardSet] }

    var body: some View {
        let progress = Dictionary((model.catalog?.progress(owned: Set(holdings.map(\.cardID))) ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let groups = series()
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(groups) { g in
                        SectionHeader(title: g.name, subtitle: [CatalogStore.years(g.sets), plural(g.sets.count, "set")].compactMap { $0 }.joined(separator: " · "))
                            .padding(.top, g.id == groups.first?.id ? 10 : 20).id(g.id)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12, alignment: .top), GridItem(.flexible(), alignment: .top)], spacing: 12) {
                            ForEach(g.sets) { s in SetTile(set: s, have: progress[s.id]?.have ?? 0, total: progress[s.id]?.total ?? 0) }
                        }
                    }
                    if groups.isEmpty { EmptyStateView(symbol: "magnifyingglass", title: "No set by that name", message: "Try part of the name, or the set code printed on the card.") }
                }
                .padding(.horizontal, Metrics.margin).padding(.bottom, 28)
            }
            .tint(theme.accent)
            .safeAreaInset(edge: .top, spacing: 0) {
                if groups.count > 1 && query.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(groups) { g in
                                Button { withAnimation(.snappy) { proxy.scrollTo(g.id, anchor: .top) } } label: { Chip(title: g.name) }
                                    .buttonStyle(.pressable).accessibilityIdentifier("series-\(g.id)")
                            }
                        }
                        .padding(.horizontal, Metrics.margin).padding(.vertical, 8)
                    }
                    .background(theme.paper.opacity(0.94))
                    .accessibilityLabel("Jump to a series")
                }
            }
        }
        .scrollDismissesKeyboard(.immediately)
        .searchable(text: $query, prompt: "Set name or code")
        .navigationTitle(language == .en ? "English catalog" : "Japanese catalog")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Picker("Order", selection: $newestFirst) { Text("Newest first").tag(true); Text("Oldest first").tag(false) }
            } label: { Image(systemName: "arrow.up.arrow.down") }
            .accessibilityLabel("Order")
        }
        .accessibilityIdentifier("set-shelf")
    }

    private func series() -> [Series] {
        guard let catalog = model.catalog else { return [] }
        let q = query.trimmingCharacters(in: .whitespaces)
        let sets = catalog.sets(language: language).filter {
            q.isEmpty || $0.englishName.localizedCaseInsensitiveContains(q) || $0.name.localizedCaseInsensitiveContains(q) || ($0.code ?? "").localizedCaseInsensitiveContains(q)
        }
        let names = Dictionary(catalog.eras(language).map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        var order: [String] = [], byEra: [String: [CardSet]] = [:]
        for s in sets {
            let k = s.eraID ?? "other"
            if byEra[k] == nil { order.append(k) }
            byEra[k, default: []].append(s)
        }
        let out = order.map { k in Series(id: k, name: names[k] ?? "Other sets", sets: newestFirst ? (byEra[k] ?? []).reversed() : (byEra[k] ?? [])) }
        return newestFirst ? out.reversed() : out
    }
}

struct SetGridView: View {
    let setID: String
    @Environment(AppModel.self) private var model
    @Query private var holdings: [Holding]
    @State private var created: String?

    var body: some View {
        if let catalog = model.catalog, let set = catalog.set(setID) {
            let owned = holdings.countByCard
            let all = catalog.cards(inSet: setID)
            let best = catalog.highlights(set: setID)
            PageColumn(light: best.first.map { PageLight.card($0, catalog, height: 420) }) {
                VStack(alignment: .leading, spacing: 16) {
                    CardFan(cards: best, width: 112).frame(maxWidth: .infinity).padding(.top, 10)
                    VStack(alignment: .leading, spacing: 4) {
                        // The set's own logo is its title; the name in the bar above says it in words.
                        SetMark(setID: setID, logoOnly: true) { Lettering(set.englishName, .hero).lineLimit(3).minimumScaleFactor(0.7) }
                            .frame(maxHeight: 96, alignment: .leading)
                            .accessibilityElement(children: .ignore).accessibilityLabel(set.englishName).accessibilityAddTraits(.isHeader)
                        if set.language == .ja && set.name != set.englishName { Text(set.name).font(.title3.weight(.medium)).foregroundStyle(.secondary) }
                        Text([set.eraName, longDate(set.released), set.code].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary).padding(.top, 2)
                    }
                    if let d = catalog.setDescription(setID), !d.isEmpty { ExpandableText(text: d, lines: 2) }
                    ProgressRow(title: "Collected", have: all.filter { owned[$0.id] != nil }.count, total: all.count).surface()
                    MasterSetButtons(name: set.englishName, cards: all, source: .init(kind: .set, parameter: setID, languages: [set.language.rawValue]), created: $created)
                }
                FilteredCards(cards: all, scoped: false)
            }
            .navigationTitle(set.englishName).navigationBarTitleDisplayMode(.inline)
            .toolbar { GridMenu(album: true) }
            .accessibilityIdentifier("set-grid")
        } else {
            EmptyStateView(symbol: "questionmark", title: "Set not found", message: setID)
        }
    }
}

// MARK: Search

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var focused = true
    @State private var results: [Card] = []
    @State private var species: [Species] = []
    @State private var sets: [CardSet] = []
    @AppStorage("recentSearches") private var recents = ""

    var body: some View {
        PageColumn(spacing: 24) {
            if query.isEmpty {
                recentList
            } else {
                if !species.isEmpty || !sets.isEmpty {
                    Carousel(spacing: 8) {
                        ForEach(species) { s in NavigationLink(value: Route.species(s.dex)) { Chip(title: s.nameEN, energy: s.energy) }.buttonStyle(.pressable) }
                        ForEach(sets) { s in NavigationLink(value: Route.set(s.id)) { Chip(title: s.englishName, symbol: "books.vertical") }.buttonStyle(.pressable) }
                    }
                }
                HStack {
                    Text(results.count >= 200 ? "First 200 cards" : cardCount(results.count)).font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                    ScopePicker()
                }
                if results.isEmpty {
                    EmptyStateView(symbol: "magnifyingglass", title: "No matches", message: "Try the English or Japanese name, or the number printed on the card.")
                } else {
                    CardGrid(cards: results)
                }
            }
        }
        .searchable(text: $query, isPresented: $focused, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, 名前, or number")
        .autocorrectionDisabled()
        .onSubmit(of: .search) { remember(query) }
        .task(id: query + model.scope.rawValue) {
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            results = model.catalog?.search(query, scope: model.scope) ?? []
            let q = query.trimmingCharacters(in: .whitespaces)
            guard q.count >= 2 else { species = []; sets = []; return }
            species = model.gates.isOpen(.pokedex) ? Array((model.catalog?.allSpecies() ?? []).filter { $0.nameEN.localizedCaseInsensitiveContains(q) || $0.nameJA.contains(q) }.prefix(6)) : []
            sets = Array(model.scope.languages.flatMap { model.catalog?.sets(language: $0) ?? [] }.filter { $0.englishName.localizedCaseInsensitiveContains(q) || $0.name.contains(q) }.prefix(6))
        }
        .navigationTitle("Search").navigationBarTitleDisplayMode(.inline)
        .toolbar { GridMenu() }
    }

    @ViewBuilder private var recentList: some View {
        let list = recents.split(separator: "\n").map(String.init)
        if list.isEmpty {
            EmptyStateView(symbol: "magnifyingglass", title: "Find a card", message: "Search by English or Japanese name, or by collector number, such as 4/102.")
        } else {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "Recent searches") { Button("Clear") { recents = "" }.font(.subheadline.weight(.semibold)) }
                FlowLayout(spacing: 8) { ForEach(list, id: \.self) { q in Button { query = q } label: { Chip(title: q, symbol: "clock") }.buttonStyle(.pressable) } }
            }
        }
    }

    private func remember(_ q: String) {
        let t = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        recents = ([t] + recents.split(separator: "\n").map(String.init).filter { $0 != t }).prefix(8).joined(separator: "\n")
    }
}
