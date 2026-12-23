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
        case .palette: PaletteExplorerView()
        case .artwork: ArtworkExplorerView()
        case .discover: DiscoverView()
        case .stats: StatsView()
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
    @Query private var holdings: [Holding]
    @State private var created: String?
    var body: some View {
        if let catalog = model.catalog, let a = catalog.artist(artistID) {
            let cards = catalog.cards(artist: artistID, scope: model.scope)
            let owned = holdings.countByCard
            let cover = a.coverCardID.flatMap { catalog.card($0) } ?? cards.first
            PageColumn(light: cover.map { PageLight.card($0, catalog, height: 420) }) {
                VStack(alignment: .leading, spacing: 18) {
                    CardFan(cards: Array(([cover].compactMap { $0 } + cards.filter { $0.id != cover?.id && $0.imageExact == (cover?.imageExact ?? false) }).prefix(3)), width: 108)
                        .frame(maxWidth: .infinity).padding(.top, 10)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Illustrator").font(.eyebrow).foregroundStyle(.secondary)
                        Lettering(a.name, .hero).lineLimit(2).minimumScaleFactor(0.6)
                    }
                    StatRow([("\(cards.count)", cards.count == 1 ? "card" : "cards"), ("\(cards.filter { owned[$0.id] != nil }.count)", "in your collection"), (a.years ?? "–", "active")])
                    MasterSetButtons(name: a.name, cards: cards, source: .init(kind: .artist, parameter: artistID, languages: model.scope.languages.map(\.rawValue)), created: $created)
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

/// "Master set" (every documented printing) and "Illustration master set" (one pocket per artwork) binders.
struct MasterSetButtons: View {
    let name: String
    let cards: [Card]
    let source: BinderSource
    @Binding var created: String?
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query private var holdings: [Holding]
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button { created = make(.printing) } label: { Label("Master set binder", systemImage: "book.closed.fill") }
                    .buttonStyle(.pill).accessibilityIdentifier("make-master-set")
                Button { created = make(.artwork) } label: { Label("One per artwork", systemImage: "photo.stack") }
                    .buttonStyle(.softPill).accessibilityIdentifier("make-illustration-set")
            }
            if let created { MadeNote(text: "Created “\(created)” in Binders") }
        }
        .animation(.snappy, value: created)
        .sensoryFeedback(.success, trigger: created) { _, new in new != nil }
    }
    func make(_ mode: BinderMode) -> String {
        guard let catalog = model.catalog else { return "" }
        let title = "\(name) – \(mode == .printing ? "Master set" : "Illustration master set")"
        let b = Binder(name: title, mode: mode)
        b.source = source
        b.layout = BinderEngine.build(refs: BinderTargets.refs(cards: cards, mode: mode, binder: b, catalog: catalog, ownedKeys: Set(holdings.map(\.targetKey))))
        context.insert(b)
        return title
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
    @State private var created: String?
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
                MasterSetButtons(name: "\(name) cameos", cards: cards, source: .init(kind: .cards, parameter: "cameo:\(dex)", languages: model.scope.languages.map(\.rawValue)), created: $created)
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

struct PieceGroupRow: View {
    let group: PieceGroup
    @Environment(AppModel.self) private var model
    var body: some View {
        let cards = model.catalog?.cards(ids: group.cardIDs) ?? []
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) { ForEach(cards) { c in CardPicture(card: c, maxPixel: 300) } }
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
    @State private var created: String?
    var body: some View {
        let ids = (try? model.catalog?.db.query("SELECT card_id FROM pieces WHERE group_key=? ORDER BY position", [.text(groupKey)]) { $0.text(0) }) ?? []
        let cards = model.catalog?.cards(ids: ids) ?? []
        PageColumn(light: model.catalog.flatMap { c in cards.first.map { PageLight.card($0, c, height: 420) } }) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 0) {
                    ForEach(cards) { c in
                        NavigationLink(value: Route.card(c.id)) { CardPicture(card: c, maxPixel: 700) }.buttonStyle(.pressable).accessibilityLabel(c.title)
                    }
                }
                .shadow(color: .black.opacity(0.25), radius: 14, y: 8).padding(.top, 8)
                Lettering(cards.first?.title ?? "Connecting cards", .title)
                Note("Pieces in printed order, left to right.")
                MasterSetButtons(name: cards.first?.title ?? "Connecting", cards: cards, source: .init(kind: .cards, parameter: "pieces:\(groupKey)", languages: []), created: $created)
            }
            CardGrid(cards: cards, album: true)
        }
        .navigationTitle(cards.first?.title ?? "Connecting cards").navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: Family tree

struct LinkGroup: Identifiable { let id: String; let title: String; let links: [CardLink] }

struct FamilyTreeView: View {
    let cardID: String
    @Environment(AppModel.self) private var model
    var body: some View {
        if let catalog = model.catalog, let card = catalog.card(cardID) {
            let links = catalog.links(card: cardID)
            let groups = [("reprint_of", "Original printing"), ("reprint", "Reprinted as"),
                          ("counterpart", "In other languages"), ("parallel", "Parallel versions")]
                .map { k in LinkGroup(id: k.0, title: k.1, links: links.filter { $0.kind == k.0 }) }.filter { !$0.links.isEmpty }
            PageColumn(light: .card(card, catalog, height: 420)) {
                HStack(alignment: .center, spacing: 18) {
                    CardPicture(card: card, maxPixel: 420).frame(width: 118).shadow(color: .black.opacity(0.25), radius: 10, y: 6)
                    VStack(alignment: .leading, spacing: 5) {
                        Lettering(card.title, .title).lineLimit(3).minimumScaleFactor(0.7)
                        if let ja = card.subtitle { Text(ja).font(.subheadline).foregroundStyle(.secondary) }
                        Text([catalog.set(card.setID)?.englishName, card.number].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 8)
                Note("Links come from CardCorpus painting records: the same artwork printed again, in another language, or as a parallel.")
                if links.isEmpty { EmptyStateView(symbol: "point.3.connected.trianglepath.dotted", title: "No relatives", message: "This artwork has no documented reprints, counterparts or parallels.") }
                ForEach(groups) { grp in
                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeader(title: grp.title, subtitle: cardCount(grp.links.count))
                        Carousel(spacing: 12) {
                            ForEach(grp.links, id: \.otherID) { l in
                                if let c = catalog.card(l.otherID) {
                                    VStack(alignment: .leading, spacing: 5) {
                                        CardButton(card: c)
                                        if !l.differs.isEmpty { Text("Differs: " + l.differs.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(3) }
                                    }
                                    .frame(width: 118)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Family tree").navigationBarTitleDisplayMode(.inline)
        } else {
            EmptyStateView(symbol: "questionmark", title: "Card not found", message: cardID)
        }
    }
}

// MARK: Visual discovery

/// Hop from picture to picture. The trail of cards you came through stays at the top.
struct DiscoverView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var trail: [Card] = []
    @State private var loaded = false
    var body: some View {
        let current = trail.last
        ScrollViewReader { proxy in
            PageColumn(light: model.catalog.flatMap { c in current.map { PageLight.card($0, c, height: 520) } }, spacing: 24) {
                if let current, let catalog = model.catalog {
                    VStack(spacing: 16) {
                        NavigationLink(value: Route.card(current.id)) {
                            CardPicture(card: current, maxPixel: 800).shadow(color: .black.opacity(0.28), radius: 16, y: 10)
                                .containerRelativeFrame(.horizontal) { w, _ in w * 0.56 }
                        }
                        .buttonStyle(.pressable).accessibilityLabel("Open \(current.title)")
                        .id(current.id).transition(.scale(scale: 0.9).combined(with: .opacity))
                        VStack(spacing: 2) {
                            Lettering(current.title, .title).lineLimit(1).minimumScaleFactor(0.7)
                            if let c = current.credit { Text("Art by \(c)").font(.subheadline).foregroundStyle(.secondary) }
                        }
                        HStack(spacing: 10) {
                            if trail.count > 1 { Button { withAnimation(.snappy) { _ = trail.removeLast() } } label: { Label("Back", systemImage: "arrow.uturn.backward") }.buttonStyle(PillStyle(kind: .soft, fills: false)) }
                            Button { withAnimation(.snappy) { restart() } } label: { Label("Start somewhere else", systemImage: "shuffle") }.buttonStyle(PillStyle(kind: .soft, fills: false))
                        }
                    }
                    .frame(maxWidth: .infinity).padding(.top, 8).id("top")
                    if trail.count > 1 {
                        Carousel(spacing: 8) {
                            ForEach(Array(trail.enumerated()), id: \.offset) { i, c in
                                Button { withAnimation(.snappy) { trail = Array(trail.prefix(i + 1)) } } label: {
                                    CardPicture(card: c, maxPixel: 140).frame(width: 42).overlay(CardShape(inset: -2).strokeBorder(theme.ink, lineWidth: i == trail.count - 1 ? 2 : 0))
                                }
                                .buttonStyle(.pressable).accessibilityLabel("Step \(i + 1), \(c.title)")
                            }
                        }
                    }
                    let next = catalog.similar(to: current.id)
                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeader(title: "Looks like this", subtitle: "Tap one to keep exploring")
                        if next.isEmpty { Note("No similar artwork recorded for this card.") }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3), spacing: 16) {
                            ForEach(next) { c in
                                Button { withAnimation(.snappy) { trail.append(c); proxy.scrollTo("top", anchor: .top) } } label: { CardTile(card: c) }.buttonStyle(.pressable)
                            }
                        }
                    }
                    Note("Similarity is measured on the illustration only, by an image model, and never links two printings of the same artwork.")
                } else if loaded {
                    EmptyStateView(symbol: "sparkle.magnifyingglass", title: "Nothing to follow yet", message: "This catalog has no look-alikes in the chosen language.")
                }
            }
        }
        .sensoryFeedback(.selection, trigger: trail.count)
        .navigationTitle("Visual discovery").navigationBarTitleDisplayMode(.inline)
        .task { if trail.isEmpty { restart() }; loaded = true }
    }
    func restart() {
        let day = Int.random(in: 0..<100_000)
        let pool = (model.catalog?.featured(scope: model.scope, day: day, count: 20) ?? []).filter { !(model.catalog?.similar(to: $0.id, limit: 1).isEmpty ?? true) }
        trail = pool.first.map { [$0] } ?? []
    }
}

/// Named colours match pipeline/enrich_catalog.py COLORS.
enum NamedColor: String, CaseIterable, Identifiable {
    case red, orange, yellow, green, teal, blue, purple, pink, brown, black, white, gray
    var id: String { rawValue }
    var color: Color {
        switch self {
        case .red: Color(red: 0.86, green: 0.18, blue: 0.18); case .orange: Color(red: 0.95, green: 0.55, blue: 0.13)
        case .yellow: Color(red: 0.97, green: 0.83, blue: 0.20); case .green: Color(red: 0.25, green: 0.65, blue: 0.30)
        case .teal: Color(red: 0.13, green: 0.62, blue: 0.62); case .blue: Color(red: 0.18, green: 0.40, blue: 0.85)
        case .purple: Color(red: 0.50, green: 0.30, blue: 0.75); case .pink: Color(red: 0.94, green: 0.50, blue: 0.70)
        case .brown: Color(red: 0.50, green: 0.33, blue: 0.20); case .black: Color(white: 0.1)
        case .white: Color(white: 0.96); case .gray: Color(white: 0.55)
        }
    }
}

/// Pick a colour; the page takes it on and shows the art painted in it.
struct PaletteExplorerView: View {
    @Environment(AppModel.self) private var model
    @State private var color = NamedColor.blue
    var body: some View {
        PageColumn(light: PageLight(colors: [color.color, color.color.opacity(0.7)], height: 420), spacing: 24) {
            Lettering("Art in \(color == .gray ? "grey" : color.rawValue)", .hero)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 12) {
                ForEach(NamedColor.allCases) { c in
                    Button { withAnimation(.snappy) { color = c } } label: {
                        Circle().fill(c.color).frame(height: 46)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.18), lineWidth: 1))
                            .overlay { if color == c { Image(systemName: "checkmark").font(.headline).foregroundStyle(c == .white || c == .yellow ? Color.black : Color.white) } }
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(c == .gray ? "Grey" : c.rawValue.capitalized).accessibilityIdentifier("color-\(c.rawValue)")
                    .accessibilityAddTraits(color == c ? .isSelected : [])
                }
            }
            FilteredCards(cards: model.catalog?.cards(color: color.rawValue, scope: model.scope) ?? [])
            Note("Palettes are measured from the illustration of each card picture.")
        }
        .sensoryFeedback(.selection, trigger: color)
        .navigationTitle("Colour palette").navigationBarTitleDisplayMode(.inline)
        .toolbar { GridMenu(album: true) }
    }
}

struct PaletteStrip: View {
    let swatches: [PaletteSwatch]
    var body: some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                ForEach(swatches, id: \.self) { s in
                    Rectangle().fill(Color(hex: s.hex)).frame(width: g.size.width * s.weight / max(swatches.reduce(0) { $0 + $1.weight }, 0.001))
                }
            }
        }
        .frame(height: 38).clipShape(Capsule())
        .accessibilityLabel("Colour palette of the artwork")
    }
}

struct ArtworkExplorerView: View {
    @Environment(AppModel.self) private var model
    @State private var tag: String?
    var body: some View {
        let tags = (model.catalog?.tags() ?? []).filter { $0.cardCount > 0 }
        PageColumn(spacing: 24) {
            if tags.isEmpty {
                EmptyStateView(symbol: "photo.artframe", title: "No reviewed tags", message: "This catalog has no tags that passed review.")
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Array(Set(tags.map(\.group))).sorted(), id: \.self) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(group.asLabel).font(.eyebrow).foregroundStyle(.secondary)
                            Carousel(spacing: 8) {
                                ForEach(tags.filter { $0.group == group }) { t in
                                    Button { tag = t.id } label: { Chip(title: t.label, selected: tag == t.id) }.buttonStyle(.pressable)
                                        .accessibilityIdentifier("tag-\(t.id)")
                                }
                            }
                        }
                    }
                }
                if let tag, let t = tags.first(where: { $0.id == tag }) {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeader(title: t.label, subtitle: t.precision.map { "Hand-checked precision: \(Int($0 * 100))%" })
                        FilteredCards(cards: model.catalog?.cards(tag: tag, scope: model.scope) ?? [])
                    }
                }
                Note("Tags are assigned by an image model. Only tags whose accuracy was hand-checked at 80% or better are offered.")
            }
        }
        .sensoryFeedback(.selection, trigger: tag)
        .navigationTitle("Artwork explorer").navigationBarTitleDisplayMode(.inline)
        .toolbar { GridMenu(album: true) }
        .task { if tag == nil { tag = tags.first?.id } }
    }
}
