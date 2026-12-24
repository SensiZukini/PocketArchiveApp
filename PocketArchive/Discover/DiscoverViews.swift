import SwiftUI
import SwiftData

struct PageView: View {
    let page: Page
    var body: some View {
        switch page {
        case .artists: ArtistDirectoryView()
        case .cameos: CameoIndexView()
        case .connecting: ConnectingIndexView()
        case .museum: MuseumView()
        case .palette: ArtExplorer(way: .colors)
        case .artwork: ArtExplorer(way: .scenes)
        case .discover: LookalikesView()
        case .stats: StatsView()
        case .eras: ErasView()
        }
    }
}

// MARK: Artists

struct ArtistsTab: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.artistsPath) { ArtistDirectoryView().routeDestinations() }
    }
}

/// Every illustrator in the catalog. One of them is in the spotlight each day.
struct ArtistDirectoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("artistSort") private var sortRaw = Sorting.cards.rawValue
    @State private var query = ""
    @State private var artists: [ArtistInfo] = []
    @State private var spotlight: (artist: ArtistInfo, cards: [Card])?
    @State private var loaded = false

    enum Sorting: String, CaseIterable, Identifiable {
        case cards, name, recent
        var id: String { rawValue }
        var title: String { switch self { case .cards: "Most cards"; case .name: "Name"; case .recent: "Newest work" } }
    }

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let shown = ordered(q.isEmpty ? artists : artists.filter { $0.name.localizedCaseInsensitiveContains(q) })
        PageColumn(light: q.isEmpty ? model.catalog.flatMap { c in spotlight?.cards.first.map { PageLight.card($0, c, height: 420) } } : nil, spacing: 24) {
            if q.isEmpty, let s = spotlight {
                NavigationLink(value: Route.artist(s.artist.id)) {
                    HStack(spacing: 28) {
                        CardFan(cards: s.cards, width: 70).padding(.leading, 12)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("In the spotlight today").font(.eyebrow).foregroundStyle(.secondary)
                            Lettering(s.artist.name, .title).lineLimit(2).minimumScaleFactor(0.6).multilineTextAlignment(.leading)
                            Text([cardCount(s.artist.cardCount), s.artist.years].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .surface(padding: 16).contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityElement(children: .combine).accessibilityIdentifier("spotlight-artist")
            }
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Text(plural(shown.count, "illustrator")).font(.subheadline.weight(.medium)).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 0)
                    ScopePicker()
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 12) {
                    ForEach(shown) { a in
                        NavigationLink(value: Route.artist(a.id)) { ArtistTile(artist: a) }.buttonStyle(.pressable)
                            .accessibilityIdentifier("artist-\(a.id)")
                    }
                }
            }
            if loaded && shown.isEmpty { EmptyStateView(symbol: "paintbrush.pointed.fill", title: "No illustrator found", message: "Try part of the name, or another language.") }
        }
        .searchable(text: $query, prompt: "Illustrator name")
        .navigationTitle("Artists").navigationBarTitleDisplayMode(.large)
        .toolbar {
            Menu {
                Picker("Order", selection: $sortRaw) { ForEach(Sorting.allCases) { Text($0.title).tag($0.rawValue) } }
            } label: { Image(systemName: "arrow.up.arrow.down") }
            .accessibilityLabel("Order").accessibilityIdentifier("order-artists")
        }
        .task(id: [model.scope.rawValue, model.catalog?.meta["built_at"] ?? ""]) { load() }   // the tab outlives a newly installed pack
    }

    private func load() {
        guard let catalog = model.catalog else { return }
        artists = catalog.artistDirectory(scope: model.scope)
        // Someone with a body of work to look through; another person every day.
        let known = artists.filter { $0.cardCount >= 12 && $0.coverCardID != nil }
        let day = Calendar.current.ordinality(of: .day, in: .era, for: .now) ?? 0
        spotlight = (known.isEmpty ? nil : known[(day * 37) % known.count]).map { a in
            (artist: a, cards: Array(catalog.cards(artist: a.id, scope: model.scope).filter(\.imageExact).reversed().prefix(3)))
        }
        loaded = true
    }

    private func ordered(_ list: [ArtistInfo]) -> [ArtistInfo] {
        switch Sorting(rawValue: sortRaw) ?? .cards {
        case .cards: list   // the catalog's own order
        case .name: list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .recent: list.sorted { ($0.lastYear ?? "", $0.cardCount) > ($1.lastYear ?? "", $1.cardCount) }
        }
    }
}

/// An illustrator, shown by the painted part of one of their cards.
struct ArtistTile: View {
    let artist: ArtistInfo
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        let cover = artist.coverCardID.flatMap { model.catalog?.card($0) }
        VStack(alignment: .leading, spacing: 2) {
            GeometryReader { g in
                if let c = cover {
                    // The illustration window of the card, edge to edge, not its frame.
                    let w = g.size.width * 1.2
                    CardPicture(card: c, maxPixel: 480).frame(width: w, height: w * 88 / 63).offset(x: -g.size.width * 0.1, y: -w * 88 / 63 * 0.115)
                } else { Energy.psychic.field }
            }
            .frame(height: 104).clipped()
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).padding(.bottom, 8)
            Lettering(artist.name, .card).lineLimit(1)
            Text(([cardCount(artist.cardCount)] + [artist.years].compactMap { $0 }).joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .surface(padding: 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct ArtistView: View {
    let artistID: String
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        if let catalog = model.catalog, let a = catalog.artist(artistID) {
            let cards = catalog.cards(artist: artistID, scope: model.scope)
            let cover = a.coverCardID.flatMap { catalog.card($0) } ?? cards.first
            PageColumn(light: cover.map { PageLight.card($0, catalog, height: 420) }) {
                VStack(alignment: .leading, spacing: 18) {
                    let beside = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14)) : AnyLayout(HStackLayout(spacing: 18))
                    beside {
                        CardFan(cards: Array(([cover].compactMap { $0 } + cards.filter { $0.id != cover?.id && $0.imageExact == (cover?.imageExact ?? false) }).prefix(3)), width: 82)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Illustrator").font(.eyebrow).foregroundStyle(.secondary)
                            Lettering(a.name, .title).lineLimit(3).minimumScaleFactor(0.6)
                            if let years = a.years { Text(years).font(.subheadline).foregroundStyle(.secondary) }
                        }
                    }
                    .padding(.top, 6)
                    CollectedPanel(name: a.name, cards: cards, source: .init(kind: .artist, parameter: artistID, languages: model.scope.languages.map(\.rawValue)))
                }
                FilteredCards(cards: cards)
            }
            .navigationTitle(a.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { GridMenu(album: true) }
        } else {
            EmptyStateView(symbol: "paintbrush.pointed.fill", title: "Artist not found", message: artistID)
        }
    }
}

/// How many of these cards are in the collection, and what to make of them: a binder with a pocket for every printing, or
/// for every artwork.
struct CollectedPanel: View {
    let name: String
    let cards: [Card]
    let source: BinderSource
    /// A Pokémon can have a master set list too.
    var species: Int? = nil
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query private var holdings: [Holding]
    @State private var made: String?
    @State private var binder: Binder?

    var body: some View {
        if !cards.isEmpty {
            let owned = holdings.countByCard, have = cards.filter { owned[$0.id] != nil }.count
            VStack(alignment: .leading, spacing: 12) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) { count(have); Spacer(minLength: 0); menu }
                    VStack(alignment: .leading, spacing: 12) { count(have); menu }
                }
                if let made { MadeNote(text: made, binder: binder) }
            }
            .surface(padding: 14)
            .animation(.snappy, value: made)
            .sensoryFeedback(.success, trigger: made) { _, new in new != nil }
        }
    }

    private func count(_ have: Int) -> some View {
        HStack(spacing: 12) {
            ProgressRing(value: Double(have) / Double(max(cards.count, 1)))
            VStack(alignment: .leading, spacing: 0) {
                Text("\(have) of \(cards.count)").font(.headline.monospacedDigit())
                Text("collected").font(.footnote).foregroundStyle(.secondary)
            }
            .fixedSize()
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("\(have) of \(cardCount(cards.count)) collected")
    }

    private var menu: some View {
        Menu {
            Button("Every printing", systemImage: "square.stack.3d.up") { make(.printing) }
            Button("One per artwork", systemImage: "photo") { make(.artwork) }
            if let species {
                Section("Or a list") {
                    Button("Master set", systemImage: "list.bullet.rectangle") {
                        let l = UserList(name: "\(name) master set", kind: .masterSet, parameter: String(species))
                        l.cardIDs = cards.map(\.id)
                        context.insert(l)
                        binder = nil; made = "Created “\(l.name)” in Lists"
                    }
                }
            }
        } label: { Chip(title: "Create binder", symbol: "book.closed.fill", onPanel: true).fixedSize() }
        .buttonStyle(.pressable).accessibilityLabel("Create binder").accessibilityIdentifier("create-binder-of-these")
    }

    private func make(_ mode: BinderMode) {
        guard let catalog = model.catalog else { return }
        let b = Binder(name: "\(name) \(mode == .printing ? "master set" : "artwork")", mode: mode)
        b.source = source
        b.layout = BinderEngine.build(refs: BinderTargets.refs(cards: cards, mode: mode, binder: b, catalog: catalog, ownedKeys: Set(holdings.map(\.targetKey))))
        context.insert(b)
        binder = b; made = "Created “\(b.name)”"
    }
}

// MARK: Cameos

struct CameoIndexView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var rows: [CameoSpecies] = []
    @State private var loaded = false
    var body: some View {
        let shown = query.isEmpty ? rows : rows.filter { $0.name.localizedCaseInsensitiveContains(query) || String($0.dex) == query }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                ExpandableText(text: "Pokémon that appear in the background of another card's artwork. Documented by the TCGdex community and carried to every printing of the same artwork. Not every cameo in the hobby is documented yet.", lines: 2)
                HStack { Text(plural(rows.count, "Pokémon", "Pokémon")).font(.subheadline).foregroundStyle(.secondary); Spacer(); ScopePicker() }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                    ForEach(shown) { r in
                        NavigationLink(value: Route.cameos(r.dex)) {
                            HStack(spacing: 11) {
                                if let s = model.catalog?.species(r.dex) { SpeciesThumb(species: s, size: 46) }
                                VStack(alignment: .leading, spacing: 1) {
                                    Lettering(r.name, .card).lineLimit(1).minimumScaleFactor(0.75)
                                    Text(cardCount(r.cardCount)).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .surface(padding: 11).contentShape(Rectangle())
                            .accessibilityElement(children: .combine)
                        }
                        .buttonStyle(.pressable).accessibilityIdentifier("cameo-\(r.dex)")
                    }
                }
                if loaded && shown.isEmpty { EmptyStateView(symbol: "eye.fill", title: "No cameos found", message: "None recorded for that Pokémon in this language.") }
            }
            .padding(.horizontal, Metrics.margin).padding(.top, 8).padding(.bottom, 28)
        }
        .tint(theme.accent)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Pokémon or number")
        .navigationTitle("Cameos").navigationBarTitleDisplayMode(.inline)
        .task(id: model.scope) { rows = model.catalog?.cameoSpecies(scope: model.scope) ?? []; loaded = true }
    }
}

struct CameoCardsView: View {
    let dex: Int
    @Environment(AppModel.self) private var model
    var body: some View {
        let species = model.catalog?.species(dex)
        let name = species?.nameEN ?? "#\(dex)"
        let cards = model.catalog?.cameoCards(dex: dex, scope: model.scope) ?? []
        PageColumn(light: species.map { PageLight(colors: $0.energy.glow, height: 340) }) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 16) {
                    if let species { SpeciesThumb(species: species, size: 76) }
                    VStack(alignment: .leading, spacing: 3) {
                        Lettering("\(name) in the background", .title).lineLimit(3).minimumScaleFactor(0.7)
                        Text("\(cardCount(cards.count)) where it shows up in another Pokémon's artwork").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                CollectedPanel(name: "\(name) cameos", cards: cards, source: .init(kind: .cards, parameter: "cameo:\(dex)", languages: model.scope.languages.map(\.rawValue)))
            }
            FilteredCards(cards: cards)
        }
        .navigationTitle("\(name) cameos").navigationBarTitleDisplayMode(.inline)
        .toolbar { GridMenu(album: true) }
    }
}

// MARK: Connecting cards (printed in pieces)

struct ConnectingIndexView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    @State private var groups: [PieceGroup] = []
    @State private var loaded = false
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top, spacing: 12) {
                    Text("Cards designed to sit side by side and form one larger picture: LEGEND, V-UNION and others. Every group listed is complete.")
                        .font(.callout).foregroundStyle(.secondary)
                    ScopePicker()
                }
                if loaded && groups.isEmpty { EmptyStateView(symbol: "puzzlepiece.fill", title: "No connecting cards", message: "None in this language in the installed catalog.") }
                ForEach(groups) { g in NavigationLink(value: Route.connecting(g.id)) { PieceGroupRow(group: g) }.buttonStyle(.pressable) }
            }
            .padding(.horizontal, Metrics.margin).padding(.top, 8).padding(.bottom, 28)
        }
        .tint(theme.accent)
        .navigationTitle("Connecting cards").navigationBarTitleDisplayMode(.inline)
        .task(id: model.scope) { groups = model.catalog?.pieceGroups(scope: model.scope) ?? []; loaded = true }
    }
}

/// Pieces laid together the way their picture was printed: two halves side by side, four quarters two by two.
struct PieceGrid: View {
    let cards: [Card]
    var maxPixel: CGFloat = 420
    var opens = false
    var body: some View {
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(Array(stride(from: 0, to: cards.count, by: 2)), id: \.self) { i in
                GridRow {
                    ForEach(cards[i..<min(i + 2, cards.count)]) { c in
                        if opens { NavigationLink(value: Route.card(c.id)) { CardPicture(card: c, maxPixel: maxPixel) }.buttonStyle(.pressable).accessibilityLabel(c.title) }
                        else { CardPicture(card: c, maxPixel: maxPixel) }
                    }
                }
            }
        }
    }
}

struct PieceGroupRow: View {
    let group: PieceGroup
    @Environment(AppModel.self) private var model
    var body: some View {
        let cards = model.catalog?.cards(ids: group.cardIDs) ?? []
        VStack(alignment: .leading, spacing: 10) {
            PieceGrid(cards: cards, maxPixel: 420).frame(maxHeight: 230).frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 2) {
                Lettering(cards.first?.title ?? group.id, .row)
                Text("\(group.format.asLabel) · \(plural(cards.count, "piece"))").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(padding: 14)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct ConnectingGroupView: View {
    let groupKey: String
    @Environment(AppModel.self) private var model
    var body: some View {
        let ids = (try? model.catalog?.db.query("SELECT card_id FROM pieces WHERE group_key=? ORDER BY position", [.text(groupKey)]) { $0.text(0) }) ?? []
        let cards = model.catalog?.cards(ids: ids) ?? []
        PageColumn(light: model.catalog.flatMap { c in cards.first.map { PageLight.card($0, c, height: 420) } }) {
            VStack(alignment: .leading, spacing: 14) {
                PieceGrid(cards: cards, maxPixel: 900, opens: true).frame(maxWidth: .infinity).shadow(color: .black.opacity(0.25), radius: 14, y: 8).padding(.top, 8)
                Lettering(cards.first?.title ?? "Connecting cards", .title)
                Note(cards.count > 2 ? "The \(cards.count) pieces as they lie on the table: two above, two below." : "The two halves side by side. Turn them a quarter to see the picture upright, the way it is played.")
                CollectedPanel(name: cards.first?.title ?? "Connecting", cards: cards, source: .init(kind: .cards, parameter: "pieces:\(groupKey)", languages: []))
            }
            CardGrid(cards: cards, album: true)
        }
        .navigationTitle(cards.first?.title ?? "Connecting cards").navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: Same artwork

/// Every card that carries one illustration, sorted by what each is to the card you came from.
struct SameArtworkView: View {
    let cardID: String
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        if let catalog = model.catalog, let card = catalog.card(cardID) {
            let all = catalog.printings(like: card, documented: model.gates.isOpen(.familyTree))
            let groups = Dictionary(grouping: all, by: \.kind).sorted { $0.key.rawValue < $1.key.rawValue }
            PageColumn(light: .card(card, catalog, height: 420), spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    ArtFrame(card: card, maxPixel: 1100, radius: 18).frame(maxWidth: .infinity).frame(maxHeight: 250)
                    VStack(alignment: .leading, spacing: 2) {
                        Lettering(card.title, .title).lineLimit(2).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader).pageHeading()
                        Text(all.isEmpty ? "No other card is known to carry this illustration." : "\(cardCount(all.count + 1)) carry this one illustration. Each is listed by what it is to \([catalog.set(card.setID)?.englishName, card.number].compactMap { $0 }.joined(separator: " ")).")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                ForEach(groups, id: \.key) { kind, list in
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: kind.title(list.count), subtitle: kind.meaning)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: typeSize.isAccessibilitySize ? 1 : 3), spacing: 16) {
                            ForEach(list) { PrintingTile(printing: $0) }
                        }
                    }
                }
                if !all.isEmpty { Note("Documented by CardCorpus, which records which cards share a painting. Illustrations that only look alike are never listed here.") }
            }
            .pageTitle("Same artwork")
        } else {
            EmptyStateView(symbol: "questionmark", title: "Card not found", message: cardID)
        }
    }
}

extension Printing.Kind {
    func title(_ n: Int) -> String {
        switch self {
        case .original: "The original"; case .reprint: n == 1 ? "Reprint" : "Reprints"; case .parallel: "Parallel versions"
        case .counterpart: "In other languages"; case .same: "Also with this artwork"
        }
    }
    var meaning: String {
        switch self {
        case .original: "Where this artwork was printed first"
        case .reprint: "The artwork printed again, in a later set or product"
        case .parallel: "A version of the same card with another finish, stamp or border"
        case .counterpart: "The same card for another language"
        case .same: "Same illustration, but how they relate isn't documented"
        }
    }
}

// MARK: Look-alikes

/// One artwork leads to the next: choose any that looks like it and go on from there.
struct LookalikesView: View {
    /// The card to start from; otherwise a different one each time.
    var start: String? = nil
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var trail: [Art] = []
    @State private var loaded = false
    var body: some View {
        ScrollViewReader { proxy in
            PageColumn(light: model.catalog.flatMap { c in trail.last.map { PageLight.card($0.card, c, height: 460) } }, spacing: 18) {
                if let art = trail.last, let catalog = model.catalog {
                    VStack(spacing: 12) {
                        NavigationLink(value: Route.card(art.card.id)) {
                            ArtFrame(card: art.card, crop: art.crop, maxPixel: 1000, radius: 20).shadow(color: .black.opacity(0.26), radius: 14, y: 8).frame(maxWidth: .infinity).frame(maxHeight: 270)
                        }
                        .buttonStyle(.pressable).accessibilityLabel("Open \(art.card.title)")
                        .id(art.key).transition(.scale(scale: 0.92).combined(with: .opacity))
                        VStack(spacing: 1) {
                            Lettering(art.card.title, .section).lineLimit(1).minimumScaleFactor(0.7)
                            if let c = art.card.credit { Text("Art by \(c)").font(.footnote).foregroundStyle(.secondary) }
                        }
                        HStack(spacing: 10) { PickButton(card: art.card); NavigationLink(value: Route.card(art.card.id)) { Text("Open card") }.buttonStyle(.softPill) }
                    }
                    .id("top")
                    if trail.count > 1 {
                        Carousel(spacing: 8) {
                            ForEach(Array(trail.enumerated()), id: \.offset) { i, a in
                                Button { withAnimation(.snappy) { trail = Array(trail.prefix(i + 1)) } } label: {
                                    ArtFill(card: a.card, maxPixel: 180).frame(width: 52, height: 44).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.ink, lineWidth: i == trail.count - 1 ? 2 : 0).padding(-3))
                                }
                                .buttonStyle(.pressable).accessibilityLabel("Back to step \(i + 1), \(a.card.title)")
                            }
                        }
                    }
                    let next = catalog.lookalikes(of: art.card, scope: model.scope, limit: 14)
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "Looks like this", subtitle: "Tap one to go on from there")
                        if next.isEmpty { Note("Nothing in this language looks enough like it.") }
                        ArtWall(arts: next) { a in
                            Button { withAnimation(.snappy) { trail.append(a); proxy.scrollTo("top", anchor: .top) } } label: { ArtTile(art: a) }.buttonStyle(.pressable).accessibilityHint("Shows what looks like this one")
                        }
                    }
                    Note("Matched on the illustration alone by an image model. It isn't an official connection, and two printings of one artwork are never matched to each other.")
                } else if loaded {
                    EmptyStateView(symbol: "sparkle.magnifyingglass", title: "Nothing to follow yet", message: "This catalog has no look-alikes in the chosen language.")
                }
            }
        }
        .sensoryFeedback(.selection, trigger: trail.count)
        .navigationTitle("Look-alikes").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button { withAnimation(.snappy) { restart() } } label: { Image(systemName: "shuffle") }.accessibilityLabel("Start somewhere else") }
        .task {
            if trail.isEmpty {
                if let start, let card = model.catalog?.card(start), let art = model.catalog?.art(key: CatalogStore.artKey(card)) { trail = [art] } else { restart() }
            }
            loaded = true
        }
    }
    private func restart() {
        guard let c = model.catalog else { return }
        let pool = c.featured(scope: model.scope, day: Int.random(in: 0..<100_000), count: 20)
        trail = pool.lazy.compactMap { c.art(key: CatalogStore.artKey($0), scope: model.scope) }.first { !c.lookalikes(of: $0.card, scope: model.scope, limit: 1).isEmpty }.map { [$0] } ?? []
    }
}

// MARK: Colors

extension NamedColor {
    var color: Color { Color(hex: hex) }
    /// Words and signs on top of the color.
    var ink: Color { [.yellow, .lime, .sky, .lilac, .pink, .cream, .white].contains(self) ? Color(hex: "14121F") : .white }
}
