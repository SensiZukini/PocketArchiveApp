import SwiftUI
import SwiftData

/// Adaptive grid of catalog cards, each opening its detail page.
struct CardGrid: View {
    let cards: [Card]
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Query private var holdings: [Holding]
    var body: some View {
        if let catalog = model.catalog {
            let owned = Set(holdings.map(\.cardID))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: theme.density.gridMin), spacing: theme.density.spacing)], spacing: theme.density.spacing + 4) {
                ForEach(cards) { c in
                    NavigationLink(value: Route.card(c.id)) { CardTile(card: c, catalog: catalog, owned: owned.contains(c.id)) }.buttonStyle(.plain)
                }
            }
        }
    }
}

/// Small horizontally scrolling strip of card tiles (card detail sections, home carousels).
struct CardStrip: View {
    let cards: [Card]
    var width: CGFloat = 112
    @Environment(AppModel.self) private var model
    var body: some View {
        if let catalog = model.catalog {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(cards) { c in
                        NavigationLink(value: Route.card(c.id)) { CardTile(card: c, catalog: catalog).frame(width: width) }.buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 6).padding(.horizontal, 2)
            }
        }
    }
}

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

struct ArtistDirectoryView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var artists: [ArtistInfo] = []
    var body: some View {
        let shown = query.isEmpty ? artists : artists.filter { $0.name.localizedCaseInsensitiveContains(query) }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ScopePicker()
                Text("\(artists.count) illustrators, ordered by credited cards").font(.caption).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(shown) { a in
                        NavigationLink(value: Route.artist(a.id)) { ArtistTile(artist: a) }.buttonStyle(.plain)
                            .accessibilityIdentifier("artist-\(a.id)")
                    }
                }
            }
            .padding(16)
        }
        .searchable(text: $query, prompt: "Illustrator name")
        .navigationTitle("Artists")
        .task(id: model.scope) { artists = model.catalog?.artistDirectory(scope: model.scope) ?? [] }
    }
}

struct ArtistTile: View {
    let artist: ArtistInfo
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        let cover = artist.coverCardID.flatMap { model.catalog?.card($0) }
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                theme.tint
                if let c = cover, let catalog = model.catalog {
                    CatalogImage(url: c.imageExact ? catalog.imageURL(c.imageID) : nil, absence: catalog.isFixture ? .fixture : .notPublished, maxPixel: 300, cornerRadius: 0)
                        .scaleEffect(1.6, anchor: UnitPoint(x: 0.5, y: 0.3))   // show the illustration window, not the frame
                }
            }
            .frame(height: 92).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            Text(artist.name).font(.subheadline.weight(.semibold)).lineLimit(1)
            Text("\(artist.cardCount) cards" + ([artist.firstYear, artist.lastYear].compactMap { $0 }.isEmpty ? "" : " · \(artist.firstYear ?? "")–\(artist.lastYear ?? "")"))
                .font(.caption).foregroundStyle(.secondary)
        }
        .surface(padding: 10)
    }
}

struct ArtistView: View {
    let artistID: String
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query private var holdings: [Holding]
    @State private var created: String?
    var body: some View {
        if let catalog = model.catalog, let a = catalog.artist(artistID) {
            let cards = catalog.cards(artist: artistID, scope: model.scope)
            let owned = Set(holdings.map(\.cardID))
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Illustrator").font(.eyebrow).foregroundStyle(.secondary).textCase(.uppercase)
                    Text(a.name).font(.displayTitle)
                    HStack(spacing: 10) {
                        StatTile(value: "\(cards.count)", label: "cards credited", symbol: "paintbrush.pointed")
                        StatTile(value: "\(cards.filter { owned.contains($0.id) }.count)", label: "in your collection", symbol: "checkmark.circle")
                        StatTile(value: [a.firstYear, a.lastYear].compactMap { $0 }.joined(separator: "–"), label: "active years", symbol: "calendar")
                    }
                    MasterSetButtons(name: a.name, cards: cards, source: .init(kind: .artist, parameter: artistID, languages: model.scope.languages.map(\.rawValue)), created: $created)
                    ScopePicker()
                    CardGrid(cards: cards)
                }
                .padding(16)
            }
            .navigationTitle(a.name).navigationBarTitleDisplayMode(.inline)
        } else {
            EmptyStateView(symbol: "person.crop.square", title: "Artist not found", message: artistID)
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
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Button { created = make(.printing) } label: { Label("Master set binder", systemImage: "square.grid.3x3.fill").frame(maxWidth: .infinity, minHeight: 44) }
                    .buttonStyle(.borderedProminent).accessibilityIdentifier("make-master-set")
                Button { created = make(.artwork) } label: { Label("Illustration set", systemImage: "photo.stack").frame(maxWidth: .infinity, minHeight: 44) }
                    .buttonStyle(.bordered).accessibilityIdentifier("make-illustration-set")
            }
            .font(.subheadline.weight(.semibold))
            if let created { Label("Created “\(created)” in Binders", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.secondary) }
        }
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
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var rows: [CameoSpecies] = []
    var body: some View {
        let shown = query.isEmpty ? rows : rows.filter { $0.name.localizedCaseInsensitiveContains(query) || String($0.dex) == query }
        List {
            Section {
                Text("Pokémon that appear in the background of another card's artwork. Documented by the TCGdex community and carried to every printing of the same artwork. Not every cameo in the hobby is documented yet.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ForEach(shown) { r in
                NavigationLink(value: Route.cameos(r.dex)) {
                    HStack(spacing: 12) {
                        SpeciesThumb(dex: r.dex).frame(width: 40, height: 40)
                        VStack(alignment: .leading) {
                            Text(r.name).font(.body.weight(.medium))
                            Text(String(format: "#%04d", r.dex)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(r.cardCount)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("cameo-\(r.dex)")
            }
        }
        .searchable(text: $query, prompt: "Pokémon or number")
        .navigationTitle("Cameos")
        .task(id: model.scope) { rows = model.catalog?.cameoSpecies(scope: model.scope) ?? [] }
    }
}

struct SpeciesThumb: View {
    let dex: Int
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        let s = model.catalog?.species(dex)
        ZStack {
            Circle().fill(theme.tint)
            if let s, let url = model.catalog?.speciesArtURL(s) { CatalogImage(url: url, maxPixel: 120, cornerRadius: 0).aspectRatio(1, contentMode: .fit).padding(3) }
            else { Text(String((s?.nameEN ?? "?").prefix(1))).font(.headline).foregroundStyle(.secondary) }
        }
    }
}

struct CameoCardsView: View {
    let dex: Int
    @Environment(AppModel.self) private var model
    @State private var created: String?
    var body: some View {
        let name = model.catalog?.species(dex)?.nameEN ?? "#\(dex)"
        let cards = model.catalog?.cameoCards(dex: dex, scope: model.scope) ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("\(cards.count) cards where \(name) appears in another Pokémon's artwork.").font(.callout).foregroundStyle(.secondary)
                MasterSetButtons(name: "\(name) cameos", cards: cards, source: .init(kind: .cards, parameter: "cameo:\(dex)", languages: model.scope.languages.map(\.rawValue)), created: $created)
                ScopePicker()
                CardGrid(cards: cards)
            }
            .padding(16)
        }
        .navigationTitle("\(name) cameos")
    }
}

// MARK: Connecting cards (printed in pieces)

struct ConnectingIndexView: View {
    @Environment(AppModel.self) private var model
    @State private var groups: [PieceGroup] = []
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Cards designed to sit side by side and form one larger picture: LEGEND, V-UNION and others. Every group listed is complete.")
                    .font(.callout).foregroundStyle(.secondary)
                ScopePicker()
                if groups.isEmpty { EmptyStateView(symbol: "puzzlepiece", title: "No connecting cards", message: "None in this language scope of the installed catalog.") }
                ForEach(groups) { g in
                    NavigationLink(value: Route.connecting(g.id)) { PieceGroupRow(group: g) }.buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .navigationTitle("Connecting cards")
        .task(id: model.scope) { groups = model.catalog?.pieceGroups(scope: model.scope) ?? [] }
    }
}

struct PieceGroupRow: View {
    let group: PieceGroup
    @Environment(AppModel.self) private var model
    var body: some View {
        let cards = model.catalog?.cards(ids: group.cardIDs) ?? []
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 0) {
                ForEach(cards) { c in
                    CatalogImage(url: c.imageExact ? model.catalog?.imageURL(c.imageID) : nil, absence: model.catalog?.isFixture == true ? .fixture : .notPublished, maxPixel: 240, cornerRadius: 4)
                }
            }
            Text(cards.first?.title ?? group.id).font(.subheadline.weight(.semibold))
            Text("\(group.format.replacingOccurrences(of: "_", with: " ").capitalized) · \(cards.count) pieces").font(.caption).foregroundStyle(.secondary)
        }
        .surface(padding: 12)
    }
}

struct ConnectingGroupView: View {
    let groupKey: String
    @Environment(AppModel.self) private var model
    @State private var created: String?
    var body: some View {
        let ids = (try? model.catalog?.db.query("SELECT card_id FROM pieces WHERE group_key=? ORDER BY position", [.text(groupKey)]) { $0.text(0) }) ?? []
        let cards = model.catalog?.cards(ids: ids) ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 0) {
                    ForEach(cards) { c in
                        NavigationLink(value: Route.card(c.id)) {
                            CatalogImage(url: c.imageExact ? model.catalog?.imageURL(c.imageID) : nil, absence: model.catalog?.isFixture == true ? .fixture : .notPublished, maxPixel: 600, cornerRadius: 4)
                        }
                    }
                }
                Text("Pieces in printed order, left to right.").font(.caption).foregroundStyle(.secondary)
                MasterSetButtons(name: cards.first?.title ?? "Connecting", cards: cards, source: .init(kind: .cards, parameter: "pieces:\(groupKey)", languages: []), created: $created)
                CardGrid(cards: cards)
            }
            .padding(16)
        }
        .navigationTitle(cards.first?.title ?? "Connecting cards")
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
                          ("counterpart", "Other-language counterparts"), ("parallel", "Parallel versions")]
                .map { k in LinkGroup(id: k.0, title: k.1, links: links.filter { $0.kind == k.0 }) }.filter { !$0.links.isEmpty }
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(alignment: .top, spacing: 14) {
                        CatalogImage(url: card.imageExact ? catalog.imageURL(card.imageID) : nil, absence: catalog.isFixture ? .fixture : .notPublished, maxPixel: 400, cornerRadius: 10).frame(width: 120)
                        VStack(alignment: .leading, spacing: 6) {
                            CardTitle(card: card, large: false)
                            Text(catalog.set(card.setID)?.englishName ?? "").font(.caption).foregroundStyle(.secondary)
                            Text("Links come from CardCorpus painting records: the same artwork printed again, in another language, or as a parallel.").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    if links.isEmpty { EmptyStateView(symbol: "point.3.connected.trianglepath.dotted", title: "No relatives", message: "This artwork has no documented reprints, counterparts or parallels.") }
                    ForEach(groups) { grp in
                        let ls = grp.links
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeader(title: grp.title, subtitle: "\(ls.count) cards")
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: 12) {
                                    ForEach(ls, id: \.otherID) { l in
                                        if let c = catalog.card(l.otherID) {
                                            NavigationLink(value: Route.card(c.id)) {
                                                VStack(alignment: .leading, spacing: 4) {
                                                    CardTile(card: c, catalog: catalog)
                                                    if !l.differs.isEmpty {
                                                        Text("Differs: " + l.differs.joined(separator: ", ")).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                                                    }
                                                }
                                                .frame(width: 112)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                                .padding(.vertical, 6)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("Family tree").navigationBarTitleDisplayMode(.inline)
        } else {
            EmptyStateView(symbol: "questionmark.square", title: "Card not found", message: cardID)
        }
    }
}

// MARK: Visual discovery

struct DiscoverView: View {
    @Environment(AppModel.self) private var model
    @State private var trail: [Card] = []
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Start anywhere and follow artwork that looks alike. Similarity is measured on the illustration only, by an image model, and never links two printings of the same artwork.")
                    .font(.callout).foregroundStyle(.secondary)
                if let current = trail.last, let catalog = model.catalog {
                    HStack(alignment: .top, spacing: 14) {
                        NavigationLink(value: Route.card(current.id)) {
                            CatalogImage(url: current.imageExact ? catalog.imageURL(current.imageID) : nil, absence: catalog.isFixture ? .fixture : .notPublished, maxPixel: 600, cornerRadius: 12).frame(width: 150)
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            CardTitle(card: current)
                            Text(current.credit ?? "").font(.caption).foregroundStyle(.secondary)
                            Text("Step \(trail.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            HStack {
                                if trail.count > 1 { Button("Back") { trail.removeLast() }.buttonStyle(.bordered) }
                                Button("Shuffle") { restart() }.buttonStyle(.bordered)
                            }
                        }
                    }
                    SectionHeader(title: "Looks like this", subtitle: "Tap one to keep exploring")
                    let next = catalog.similar(to: current.id)
                    if next.isEmpty { Text("No similar artwork recorded for this card.").font(.callout).foregroundStyle(.secondary) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 14) {
                        ForEach(next) { c in
                            Button { trail.append(c) } label: { CardTile(card: c, catalog: catalog) }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle("Visual discovery")
        .task { if trail.isEmpty { restart() } }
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

struct PaletteExplorerView: View {
    @Environment(AppModel.self) private var model
    @State private var color = NamedColor.blue
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Find artwork by its dominant colours. Palettes are measured from the illustration of each card picture.").font(.callout).foregroundStyle(.secondary)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 10) {
                    ForEach(NamedColor.allCases) { c in
                        Button { color = c } label: {
                            Circle().fill(c.color).frame(height: 40)
                                .overlay(Circle().stroke(Color.primary.opacity(0.15)))
                                .overlay { if color == c { Image(systemName: "checkmark").font(.headline).foregroundStyle(c == .white || c == .yellow ? Color.black : Color.white) } }
                        }
                        .accessibilityLabel(c.rawValue.capitalized).accessibilityIdentifier("color-\(c.rawValue)")
                        .accessibilityAddTraits(color == c ? .isSelected : [])
                    }
                }
                ScopePicker()
                CardGrid(cards: model.catalog?.cards(color: color.rawValue, scope: model.scope) ?? [])
            }
            .padding(16)
        }
        .navigationTitle("Colour palette")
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
        .frame(height: 22).clipShape(Capsule())
        .accessibilityLabel("Colour palette of the artwork")
    }
}

extension Color {
    init(hex: String) {
        let v = UInt32(hex, radix: 16) ?? 0
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}

struct ArtworkExplorerView: View {
    @Environment(AppModel.self) private var model
    @State private var tag: String?
    var body: some View {
        let tags = model.catalog?.tags() ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Browse illustrations by scene, weather, time of day, mood and style. Tags are assigned by an image model; only tags whose accuracy was hand-checked at 80% or better are offered.")
                    .font(.callout).foregroundStyle(.secondary)
                ForEach(Array(Set(tags.map(\.group))).sorted(), id: \.self) { group in
                    let ts = tags.filter { $0.group == group }
                    Text(group.capitalized).font(.eyebrow).foregroundStyle(.secondary).textCase(.uppercase)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(ts) { t in
                                Button { tag = t.id } label: { Chip(title: t.label, selected: tag == t.id) }.buttonStyle(.plain)
                                    .accessibilityIdentifier("tag-\(t.id)")
                            }
                        }
                    }
                }
                if tags.isEmpty { EmptyStateView(symbol: "tag", title: "No reviewed tags", message: "This catalog has no tags that passed review.") }
                if let tag {
                    if let t = tags.first(where: { $0.id == tag }), let p = t.precision {
                        Text("Hand-checked precision: \(Int(p * 100))%").font(.caption).foregroundStyle(.secondary)
                    }
                    ScopePicker()
                    CardGrid(cards: model.catalog?.cards(tag: tag, scope: model.scope) ?? [])
                }
            }
            .padding(16)
        }
        .navigationTitle("Artwork explorer")
        .task { if tag == nil { tag = tags.first?.id } }
    }
}
