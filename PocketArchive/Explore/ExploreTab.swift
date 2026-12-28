import SwiftUI
import SwiftData

enum ExploreDest: Hashable {
    case catalog(CatalogLanguage), printingExplorer, finishGuide, cardShow, about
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
                    case .printingExplorer: PrintingExplorerView()
                    case .finishGuide: FinishGuideView()
                    case .cardShow: CardShowView()
                    case .about: AboutView()
                    } }
                    .screenBackground()
                }
                .routeDestinations()
        }
    }
}

/// Home begins with finding a card (search, scan) and with your own collection. Then come today's cards and the ways to browse.
struct ExploreHome: View {
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(AppModel.self) private var model
    @Environment(\.ownedCopies) private var copies
    @Query(filter: #Predicate<ArtPick> { $0.stateRaw == "saved" }) private var picks: [ArtPick]
    /// The language whose eras are on show. Set once by hand it stays; until then it follows the card-language setting.
    @AppStorage("browseLanguage") private var browse = ""
    private var language: CatalogLanguage { CatalogLanguage(rawValue: browse) ?? (model.scope == .ja ? .ja : .en) }
    @ScaledMetric(relativeTo: .subheadline) private var nameSize: CGFloat = LetteringStyle.card.size

    var body: some View {
        let entries = ExploreEntry.visible(model.gates).filter { $0 != .blind || model.catalog?.knowsArtwork == true }, large = typeSize.isAccessibilitySize
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                if model.gates.isOpen(.catalog), let catalog = model.catalog {
                    let day = Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0
                    let started = catalog.progress(owned: Set(copies.keys))
                    VStack(alignment: .leading, spacing: 18) {
                        SearchPrompt()
                        MyShelf(progress: started)
                        let featured = catalog.featured(scope: model.scope, day: day)
                        if !featured.isEmpty { Showcase(cards: featured).id(featured.first?.id).zIndex(-1) }   // its light reaches up behind the search field
                    }
                    ArtDoors(entries: entries, day: day, picks: picks.count)
                    if !started.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "Sets in progress")
                            // Beside its logo a name has about 105 points on an iPhone this app is made for.
                            let shown = started.prefix(12), lines = min(2, LetterWidths.names(nameSize).lines(shown.map(\.set.englishName), at: large ? 150 : 100))
                            Carousel(spacing: 12) { ForEach(shown) { p in SetProgressTile(progress: p, nameLines: lines).containerRelativeFrame(.horizontal) { w, _ in w * (large ? 0.88 : 0.66) } } }
                        }
                    }
                    BrowseSets(language: Binding(get: { language }, set: { browse = $0.rawValue }))
                } else {
                    CatalogMissingCard()
                }
                CollectorTools(entries: entries.filter { [.printingExplorer, .finishGuide, .cardShow, .museum, .about].contains($0) })
            }
            .padding(.horizontal, Metrics.margin).padding(.top, 6).padding(.bottom, 28).pageWide()
        }
        .tint(theme.accent)
        .task(id: model.scope) {
            try? await Task.sleep(for: .seconds(1))   // the page itself first
            guard !Task.isCancelled, let c = model.catalog else { return }
            let scope = model.scope
            await Task.detached(priority: .utility) { c.prepareArtwork(scope) }.value
        }
        .navigationTitle("Home").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) { Lettering("Pocket Archive", .section).fixedSize().accessibilityAddTraits(.isHeader) }
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 0, height: 0).accessibilityHidden(true) }
        }
    }
}

/// Eras and new sets of one language, a shelf each. Everything else about sets is one tap further.
private struct BrowseSets: View {
    @Binding var language: CatalogLanguage
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .caption) private var scaled: CGFloat = 156
    @ScaledMetric(relativeTo: .subheadline) private var nameSize: CGFloat = LetteringStyle.card.size
    /// As wide as the names of eras and sets need, and never so wide that the next one is out of sight.
    private var wide: CGFloat { min(scaled, 280) }
    var body: some View {
        let eras = Array((model.catalog?.eras(language) ?? []).reversed())   // newest first
        let latest = model.catalog?.latestSets(scope: language == .en ? .en : .ja) ?? []
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Browse sets") {
                NavigationLink("All sets", value: ExploreDest.catalog(language)).font(.subheadline.weight(.semibold)).hitTarget().accessibilityIdentifier("all-sets")
            }
            SegmentBar(selection: $language, segments: CatalogLanguage.allCases.map { Segment(value: $0, title: $0.label) })
            shelf("Eras", "All \(eras.count)", Route.page(.eras), "all-eras")
            Carousel(spacing: 12) { ForEach(eras) { EraTile(era: $0).frame(width: wide) } }.id("eras \(language.rawValue)")
            if !latest.isEmpty {
                Text("New sets").font(.eyebrow).foregroundStyle(.quiet).padding(.top, 6).accessibilityAddTraits(.isHeader)
                let lines = max(2, LetterWidths.names(nameSize).lines(latest.map(\.englishName), at: wide - 24))
                Carousel(spacing: 12) { ForEach(latest) { SetTile(set: $0, logoHeight: 58, nameLines: lines).frame(width: wide) } }.id("new \(language.rawValue)")
            }
        }
    }
    private func shelf(_ title: String, _ more: String, _ route: Route, _ id: String) -> some View {
        HStack {
            Text(title).font(.eyebrow).foregroundStyle(.quiet).accessibilityAddTraits(.isHeader)
            Spacer()
            NavigationLink(value: route) { HStack(spacing: 4) { Text(more); ChevronMark() }.font(.footnote.weight(.semibold)) }.hitTarget().accessibilityLabel("All eras").accessibilityIdentifier(id)
        }
        .padding(.top, 2)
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
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(spacing: 10) {
            field
            if model.gates.isOpen(.scanner) { ScanCardsButton() }
        }
    }
    private var field: some View {
        NavigationLink(value: Route.search) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").font(.body.weight(.semibold))
                Text("Card name, set or number")
                Spacer()
            }
            .foregroundStyle(.quiet).padding(.horizontal, 16).frame(minHeight: 50)
            .background(theme.surface, in: ButtonShape())
            .contentShape(ButtonShape())
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier("explore-search")
    }
}

/// Opens the scanner; beside the search field, as another way to say which card. Cards still waiting to be added show as a count.
struct ScanCardsButton: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var body: some View {
        Button { model.scan() } label: {
            Image(systemName: "camera.viewfinder").font(.system(size: 21, weight: .semibold)).foregroundStyle(theme.onInk)
                .frame(width: 50, height: 50).background(theme.ink, in: ButtonShape())
                .overlay(alignment: .topTrailing) {
                    if model.basket.count > 0 {
                        Text("\(model.basket.count)").font(.system(size: 11, weight: .heavy, design: .rounded)).foregroundStyle(Color(hex: "14121F"))
                            .padding(.horizontal, 5).frame(minWidth: 20, minHeight: 20).background(theme.gold, in: Capsule()).offset(x: 3, y: -3)
                    }
                }
                .contentShape(ButtonShape())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Scan cards").accessibilityValue(model.basket.count > 0 ? "\(cardCount(model.basket.count)) waiting" : "")
        .accessibilityIdentifier("scan-cards")
    }
}

/// Today's cards, three in view. The page takes its light from whichever card is in the middle.
private struct Showcase: View {
    let cards: [Card]
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var current: String?

    var body: some View {
        let card = cards.first { $0.id == current } ?? cards[0]
        VStack(spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(cards) { c in
                        NavigationLink(value: Route.card(c.id)) {
                            CardPicture(card: c, maxPixel: 640).shadow(color: .black.opacity(0.26), radius: 12, y: 8).modifier(CardZoomSource(id: c.id))
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel(c.title)
                        .containerRelativeFrame(.horizontal)
                        .scrollTransition(.interactive.threshold(.centered), axis: .horizontal) { [reduceMotion] v, phase in
                            v.scaleEffect(1 - abs(phase.value) * 0.16)
                                .rotation3DEffect(.degrees(reduceMotion ? 0 : phase.value * -18), axis: (x: 0, y: 1, z: 0))
                                .opacity(1 - abs(phase.value) * 0.35)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $current)
            .safeAreaPadding(.horizontal, 116)
            .scrollClipDisabled()
            .padding(.horizontal, -Metrics.margin)

            VStack(spacing: 2) {
                Lettering(card.title, .section).fits(downTo: 0.7)
                Text([model.catalog?.set(card.setID)?.englishName, card.credit.map { "Art by \($0)" }].compactMap { $0 }.joined(separator: "  ·  "))
                    .font(.footnote.weight(.medium)).foregroundStyle(.quiet).fits(typeSize.isAccessibilitySize ? 2 : 1, downTo: 0.8).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .animation(.snappy(duration: 0.25), value: card.id)
        }
        .background(alignment: .top) {
            if theme.glow > 0, let catalog = model.catalog {
                Backdrop(light: .card(card, catalog, height: 480)).padding(.horizontal, -Metrics.margin).padding(.top, -140)
            }
        }
    }
}

/// The ways in through the artwork, each shown by an artwork you would find behind it. A different one every day.
private struct ArtDoors: View {
    let entries: [ExploreEntry]
    let day: Int
    let picks: Int
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let doors: [ExploreEntry] = [.blind, .artwork, .palette, .cameos, .connectingArt, .discover].filter(entries.contains)
        if !doors.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Discover by artwork") {
                    if picks > 0 {
                        NavigationLink(value: Route.picks) { Label("\(picks) saved", systemImage: "heart.fill") }.font(.subheadline.weight(.semibold)).hitTarget()
                            .accessibilityLabel("Your art picks, \(picks) saved").accessibilityIdentifier("open-picks")
                    }
                }
                LongGrid(items: doors, columns: typeSize.isAccessibilitySize ? 1 : typeSize >= .xxLarge ? 2 : 3, spacing: 10, about: 96) { e in
                    e.link { PictureTile(title: e.title, symbol: e.symbol, card: cover(e), energy: e.energy) }
                        .buttonStyle(.pressable).accessibilityHint(e.detail).accessibilityIdentifier("explore-\(e.rawValue)")
                }
            }
        }
    }

    private func cover(_ e: ExploreEntry) -> Card? {
        guard let c = model.catalog, c.knowsArtwork else { return nil }
        func pick(_ ids: [String]) -> Card? { ids.isEmpty ? nil : c.card(ids[day % ids.count]) }
        switch e {
        case .artwork: return pick(c.artCovers(model.scope).scenes.filter { $0.group != "look" }.map(\.card))
        case .palette: return pick(c.artCovers(model.scope).colors.filter { !["gray", "white", "black", "brown"].contains($0.name) }.map(\.card))
        case .cameos: return c.sample("SELECT DISTINCT card_id FROM cameos", day: day, scope: model.scope)
        case .connectingArt: return c.sample("SELECT DISTINCT card_id FROM pieces", day: day, scope: model.scope)
        case .discover: return c.featured(scope: model.scope, day: day, count: 8).last
        default: return nil   // the blind gallery shows nothing beforehand
        }
    }
}

/// Reference pages and tools, small and side by side.
private struct CollectorTools: View {
    let entries: [ExploreEntry]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "For collectors")
            TilePairs(items: entries) { e in
                e.link { SymbolTile(title: e.title, symbol: e.symbol) }
                    .buttonStyle(.pressable).accessibilityHint(e.detail).accessibilityIdentifier("explore-\(e.rawValue)")
            }
        }
    }
}

extension ExploreEntry {
    @ViewBuilder func link<L: View>(@ViewBuilder label: () -> L) -> some View {
        switch self {
        case .cameos: NavigationLink(value: Route.page(.cameos), label: label)
        case .connectingArt: NavigationLink(value: Route.page(.connecting), label: label)
        case .blind: NavigationLink(value: Route.blind(ArtQuery()), label: label)
        case .museum: NavigationLink(value: Route.page(.museum), label: label)
        case .palette: NavigationLink(value: Route.page(.palette), label: label)
        case .artwork: NavigationLink(value: Route.page(.artwork), label: label)
        case .discover: NavigationLink(value: Route.page(.discover), label: label)
        case .search, .eras: NavigationLink(value: Route.search, label: label)   // both are drawn on the home page itself
        case .printingExplorer: NavigationLink(value: ExploreDest.printingExplorer, label: label)
        case .finishGuide: NavigationLink(value: ExploreDest.finishGuide, label: label)
        case .cardShow: NavigationLink(value: ExploreDest.cardShow, label: label)
        case .about: NavigationLink(value: ExploreDest.about, label: label)
        }
    }

    var title: String {
        switch self {
        case .search: "Search"; case .eras: "Eras"; case .cameos: "Hidden Pokémon"; case .connectingArt: "Connecting cards"; case .museum: "History museum"
        case .palette: "By color"; case .artwork: "By scene"; case .discover: "Look-alikes"; case .blind: "Blind gallery"
        case .printingExplorer: "Printings"; case .finishGuide: "Finishes"; case .cardShow: "Card-show mode"; case .about: "About and sources"
        }
    }
    var detail: String {
        switch self {
        case .search, .eras: ""
        case .cameos: "Pokémon hiding in the background"; case .connectingArt: "Cards that form one picture"
        case .museum: "Timeline, releases and errors"; case .palette: "Art in the color you pick"; case .artwork: "Places, weather and mood"
        case .discover: "Follow art that looks similar"; case .blind: "Choose by the art alone"; case .printingExplorer: "Every edition of an artwork"
        case .finishGuide: "Tell holo from reverse holo"; case .cardShow: "Your wants, readable at a table"; case .about: "Where the data comes from"
        }
    }
    var symbol: String {
        switch self {
        case .search: "magnifyingglass"; case .eras: "books.vertical.fill"; case .cameos: "eye.fill"
        case .connectingArt: "puzzlepiece.fill"; case .museum: "building.columns.fill"; case .palette: "paintpalette.fill"
        case .artwork: "photo.artframe"; case .discover: "sparkle.magnifyingglass"; case .blind: "eye.slash.fill"; case .printingExplorer: "square.on.square.fill"
        case .finishGuide: "sparkles"; case .cardShow: "star.fill"; case .about: "info"
        }
    }
    var energy: Energy {
        switch self {
        case .search, .eras, .about: .normal; case .palette: .dragon; case .artwork: .grass; case .discover: .ghost; case .cameos: .fighting; case .blind: .psychic
        case .connectingArt: .ice; case .museum: .ground; case .printingExplorer: .flying; case .finishGuide: .psychic; case .cardShow: .electric
        }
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
                Text("Card data and pictures come in a catalog pack: one file, or several numbered parts. Your collection, binders and lists work without it.")
                    .font(.callout).foregroundStyle(.quiet)
            }
            VStack(alignment: .leading, spacing: 12) {
                step(1, "Save the pack's .papack files to this iPhone")
                step(2, "Open Data status and choose them")
                step(3, "Browse every card, even offline")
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

// MARK: Every set of a language on one page, searchable by name or code

struct CatalogSetsView: View {
    let language: CatalogLanguage
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @AppStorage("setsNewestFirst") private var newestFirst = true
    @Environment(\.ownedCopies) private var copies
    @State private var query = ""

    struct Series: Identifiable { let id: String; let name: String; let sets: [CardSet] }

    var body: some View {
        let progress = Dictionary((model.catalog?.progress(owned: Set(copies.keys)) ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let groups = series()
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {   // the grids in it only have what is near the screen
                    ForEach(groups) { g in
                        SectionHeader(title: g.name, subtitle: [CatalogStore.years(g.sets), plural(g.sets.count, "set")].compactMap { $0 }.joined(separator: " · "))
                            .padding(.top, g.id == groups.first?.id ? 10 : 20).id(g.id)
                        SetGrid(sets: g.sets, progress: progress)
                    }
                    if groups.isEmpty { EmptyStateView(symbol: "magnifyingglass", title: "No set by that name", message: "Try part of the name, or the set code printed on the card.") }
                }
                .padding(.horizontal, Metrics.margin).padding(.bottom, 28).id(pageStart).pageWide()
            }
            .tint(theme.accent)
            .startsOver(query, proxy)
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
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Set name or code")
        .navigationTitle("All \(language.label) sets")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { SetOrderMenu(newestFirst: $newestFirst) }
        .accessibilityIdentifier("set-shelf")
    }

    private func series() -> [Series] {
        guard let catalog = model.catalog else { return [] }
        let typed = Typed(query), sets = catalog.sets(language: language).filter { typed.fits($0.englishName, $0.name, $0.code ?? "") }
        let byEra = Dictionary(grouping: sets) { $0.eraID ?? Era.otherID(language) }
        let out = catalog.eras(language).compactMap { e in byEra[e.id].map { Series(id: e.id, name: e.title, sets: newestFirst ? $0.reversed() : $0) } }
        return newestFirst ? out.reversed() : out
    }
}

struct SetGridView: View {
    let setID: String
    @Environment(AppModel.self) private var model

    var body: some View {
        if let catalog = model.catalog, let set = catalog.set(setID) {
            let all = catalog.cards(inSet: setID)
            PageColumn(light: catalog.highlights(set: setID, limit: 1).first.map { PageLight.card($0, catalog, height: 420) }) {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(spacing: 10) {
                        // The set's own logo is its title; the name in the bar above says it in words.
                        SetLogo(set: set, height: 104, maxPixel: 1000, name: .title).padding(.horizontal, 12).padding(.top, 4)
                            .accessibilityElement(children: .ignore).accessibilityLabel(set.englishName).accessibilityAddTraits(.isHeader)
                        if set.language == .ja && set.name != set.englishName { Text(set.name).font(.title3.weight(.medium)).multilineTextAlignment(.center) }
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) { facts(set); era(set, catalog) }
                            VStack(spacing: 8) { facts(set); era(set, catalog) }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    if let d = catalog.setDescription(setID), !d.isEmpty { ExpandableText(text: d, lines: 2) }
                    CollectedPanel(name: set.englishName, cards: all, source: .init(kind: .set, parameter: setID, languages: [set.language.rawValue]))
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

    private func facts(_ set: CardSet) -> some View {
        Text([longDate(set.released), set.code].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.quiet)
    }
    @ViewBuilder private func era(_ set: CardSet, _ catalog: CatalogStore) -> some View {
        if let era = catalog.era(set.eraID ?? Era.otherID(set.language)) {
            NavigationLink(value: Route.era(era.id)) { Chip(title: era.title, symbol: "square.stack.fill") }.buttonStyle(.pressable)
                .accessibilityLabel("Era: \(era.title)").accessibilityIdentifier("open-era")
        }
    }
}

// MARK: Search

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var focused = true
    @State private var results: [Card] = []
    @State private var places: [Place] = []
    @State private var answered = false
    @AppStorage("recentSearches") private var recents = ""

    var body: some View {
        PageColumn(spacing: 24, about: query) {
            if query.allSatisfy(\.isWhitespace) {
                recentList
            } else if answered {   // until then it isn't known whether there is nothing
                if !places.isEmpty {
                    Carousel(spacing: 8) {
                        ForEach(places) { p in
                            NavigationLink(value: p.route) { Chip(title: p.title, symbol: p.energy == nil ? "books.vertical" : nil, energy: p.energy) }
                                .buttonStyle(.pressable).accessibilityIdentifier("place-\(p.id)")
                        }
                    }
                }
                HStack {
                    Text(results.count >= CatalogStore.mostFound ? "First \(cardCount(results.count)). Add a set or number." : cardCount(results.count)).font(.subheadline).foregroundStyle(.quiet)
                    Spacer()
                    ScopePicker()
                }
                if results.isEmpty {
                    EmptyStateView(symbol: "magnifyingglass", title: "No matches", message: "Try the English or Japanese name, the set, or the number printed on the card.")
                } else {
                    CardGrid(cards: results)
                }
            }
        }
        .searchable(text: $query, isPresented: $focused, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, set or number")
        .autocorrectionDisabled()
        .onSubmit(of: .search) { remember(query) }
        .onDisappear { if answered && !(results.isEmpty && places.isEmpty) { remember(query) } }   // it led somewhere, with or without the search key
        .task(id: query + model.scope.rawValue) {
            guard !query.allSatisfy(\.isWhitespace) else { answered = false; return }
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled, let catalog = model.catalog else { return }
            let q = query, scope = model.scope, pokedex = model.gates.isOpen(.pokedex)
            let found = await Task.detached(priority: .userInitiated) { (catalog.search(q, scope: scope), Self.places(q, catalog, scope, pokedex: pokedex)) }.value
            guard !Task.isCancelled else { return }
            (results, places) = found; answered = true
        }
        .navigationTitle("Search").navigationBarTitleDisplayMode(.inline)
        .toolbar { GridMenu() }
    }

    /// The page of a Pokémon or a set.
    private struct Place: Identifiable { let id: String, title: String, route: Route, energy: Energy?, rank: Int }

    /// The pages that go by what was typed: what is called exactly this, then what begins with it, then the rest.
    /// Of several words that aren't a name together, such as “pikachu 151”, the pages that go by one of them.
    nonisolated private static func places(_ text: String, _ catalog: CatalogStore, _ scope: LanguageScope, pokedex: Bool) -> [Place] {
        func named(_ typed: Typed) -> [Place] {
            func rank(_ names: [String]) -> Int {
                let names = names.map { Typed($0).text }
                return names.contains(typed.text) ? 0 : names.contains { $0.hasPrefix(typed.text) } ? 1 : 2
            }
            let pokemon = (pokedex ? catalog.allSpecies() : []).filter { typed.fits($0.nameEN, $0.nameJA) }
            let sets = scope.languages.flatMap(catalog.sets(language:)).filter { typed.fits($0.englishName, $0.name) || $0.code?.lowercased() == typed.text }
            return pokemon.map { Place(id: "\($0.dex)", title: $0.nameEN, route: .species($0.dex), energy: $0.energy, rank: rank([$0.nameEN, $0.nameJA])) }
                + sets.map { Place(id: $0.id, title: $0.englishName + (scope == .both && $0.language == .ja ? " · JP" : ""), route: .set($0.id), energy: nil,
                                   rank: rank([$0.englishName, $0.name, $0.code ?? ""])) }
        }
        let typed = Typed(text)
        guard typed.text.count >= 2 else { return [] }
        var found = named(typed), seen = Set<String>()
        if found.isEmpty && typed.words.count > 1 { found = typed.words.filter { $0.count >= 3 }.flatMap { named(Typed($0)) } }
        return found.enumerated().sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }.map(\.element).filter { seen.insert($0.id).inserted }
    }

    @ViewBuilder private var recentList: some View {
        let list = recents.split(separator: "\n").map(String.init)
        if list.isEmpty {
            EmptyStateView(symbol: "magnifyingglass", title: "Find a card", message: "Search by name, set or number, or by some of each: “pikachu 151”. The code in the corner of a newer card works too: “OBF 125”.")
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
        let before = recents.split(separator: "\n").map(String.init).filter { $0 != t }
        recents = ([t] + before.prefix(7)).joined(separator: "\n")
    }
}
