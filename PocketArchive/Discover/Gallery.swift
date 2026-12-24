import SwiftUI
import SwiftData

// Finding artwork by what it shows and by its colours. Every illustration appears once, however often it was printed; its
// printings are one switch away.

// MARK: The two ways in

struct ArtExplorer: View {
    enum Way: String, CaseIterable { case scenes, colors }
    @State var way: Way
    @Environment(AppModel.self) private var model
    @AppStorage("lastColors") private var lastColors = NamedColor.sky.rawValue
    @State private var words = ""

    var body: some View {
        let ways = Way.allCases.filter { model.gates.isOpen($0 == .scenes ? .artworkExplorer : .paletteSearch) }
        Group {
            if model.catalog?.knowsArtwork != true {
                PageColumn { EmptyStateView(symbol: "photo.artframe", title: "Nothing to browse yet", message: "The installed catalog doesn't know what its illustrations show.") }
            } else {
                TabbedPage(tab: $way, segments: ways.map { Segment(value: $0, title: $0 == .scenes ? "Scenes" : "Colours") }, showsTabs: ways.count > 1) {
                } content: { way in
                    switch way {
                    case .scenes: SceneIndex(words: words)
                    case .colors:
                        PalettePicker(chosen: Binding(get: { lastColors.split(separator: ",").map(String.init) }, set: { lastColors = $0.joined(separator: ",") }))
                        ColorWall(names: lastColors)
                    }
                }
            }
        }
        .modifier(SearchedScenes(on: way == .scenes, words: $words))
        .navigationTitle(way == .scenes ? "By scene" : "By colour").navigationBarTitleDisplayMode(.inline)
        .toolbar { ScopeButton() }
    }
}

private struct SearchedScenes: ViewModifier {
    let on: Bool
    @Binding var words: String
    func body(content: Content) -> some View {
        if on { content.searchable(text: $words, placement: .navigationBarDrawer(displayMode: .always), prompt: "Beach, night, sleeping…") } else { content }
    }
}

/// Every scene as a picture that shows it, in groups.
struct SceneIndex: View {
    let words: String
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    static let groups = [("place", "Places"), ("sky", "Sky and weather"), ("life", "What's going on"), ("look", "How it's made")]

    var body: some View {
        let all = model.catalog?.artScenes(model.scope) ?? []
        let q = words.trimmingCharacters(in: .whitespaces)
        let found = q.isEmpty ? all : all.filter { $0.label.localizedCaseInsensitiveContains(q) || SceneWords.of($0.id).contains { $0.hasPrefix(q.lowercased()) } }
        ForEach(Self.groups, id: \.0) { id, title in
            let scenes = found.filter { $0.group == id }
            if !scenes.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: title)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 1 : typeSize >= .xxLarge ? 2 : 3), spacing: 8) {
                        ForEach(scenes) { s in
                            NavigationLink(value: Route.gallery(ArtQuery(scenes: [s.id]))) {
                                PictureTile(title: s.label, detail: s.count.formatted(), card: s.cover.flatMap { model.catalog?.card($0) }, height: 88)
                            }
                            .buttonStyle(.pressable).accessibilityLabel("\(s.label), \(plural(s.count, "artwork"))").accessibilityIdentifier("tag-\(s.id)")
                        }
                    }
                }
            }
        }
        if found.isEmpty { EmptyStateView(symbol: "photo.artframe", title: "No scene like that", message: "Try a simpler word, such as sea, forest or night.") }
        else if q.isEmpty { Note("An image model sorted the illustrations. Every scene was then checked by eye on a sample, and its page says how often it was right.") }
    }
}

/// Other words people look for a scene with.
enum SceneWords {
    static func of(_ id: String) -> [String] {
        switch id {
        case "sea": ["ocean", "water", "waves"]; case "beach": ["shore", "sand", "coast", "summer"]; case "underwater": ["ocean", "sea", "reef", "diving"]
        case "river": ["lake", "waterfall", "stream", "pond"]; case "forest": ["woods", "trees", "jungle"]; case "meadow": ["grass", "field", "hill"]
        case "flowers": ["blossom", "garden", "plants"]; case "mountains": ["peak", "rocks", "cliff", "hill"]; case "cave": ["crystal", "rocks", "mine"]
        case "desert": ["sand", "dunes", "dry"]; case "volcano": ["lava", "fire", "magma"]; case "snow": ["ice", "winter", "cold"]
        case "city": ["town", "street", "buildings", "urban"]; case "village": ["town", "houses", "street"]; case "indoors": ["room", "house", "home", "inside"]
        case "kitchen", "food": ["eating", "cooking", "cake", "fruit"]; case "ruins": ["temple", "ancient", "stone"]; case "castle": ["tower", "palace"]
        case "space": ["stars", "galaxy", "planet", "cosmic"]; case "sky": ["clouds", "flying", "air"]; case "sunset": ["dusk", "sunrise", "evening", "dawn"]
        case "night": ["dark", "stars", "evening"]; case "moon": ["night", "moonlight"]; case "rain": ["weather", "wet"]; case "storm": ["lightning", "thunder", "weather"]
        case "rainbow": ["colours", "colorful"]; case "autumn": ["fall", "leaves"]; case "cherry": ["sakura", "blossom", "spring", "pink"]
        case "sleeping": ["nap", "asleep", "tired"]; case "cozy": ["cosy", "warm", "home"]; case "friends": ["group", "together", "many"]
        case "person", "people": ["trainer", "human", "child"]; case "spooky": ["ghost", "scary", "creepy", "halloween"]; case "action": ["battle", "fight", "attack"]
        case "festival": ["fireworks", "party", "celebration"]; case "machines": ["robot", "lab", "factory", "science"]
        case "cg": ["3d", "computer", "render"]; case "clay": ["figure", "sculpture", "plasticine"]; case "watercolor": ["watercolour", "paint", "soft"]
        case "painting": ["oil", "brush", "painterly"]; case "flat": ["graphic", "simple", "minimal"]; case "crayon": ["pencil", "drawing", "sketch"]; case "ink": ["line", "sumi", "brush"]
        default: []
        }
    }
}

// MARK: Colours

/// The sixteen colours as a paintbox. One alone, or up to three that have to appear together.
struct PalettePicker: View {
    @Binding var chosen: [String]
    /// None chosen is an answer too.
    var optional = false
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    static let most = 3
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: typeSize.isAccessibilitySize ? 4 : 8), spacing: 6) {
                ForEach(NamedColor.allCases) { c in
                    let on = chosen.contains(c.rawValue)
                    Button { withAnimation(.snappy(duration: 0.2)) { toggle(c) } } label: {
                        Circle().fill(c.color).frame(width: 34, height: 34)
                            .overlay(Circle().strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5))
                            .overlay { if on { Image(systemName: "checkmark").font(.footnote.weight(.heavy)).foregroundStyle(c.ink) } }
                            .padding(3).overlay(Circle().strokeBorder(on ? theme.ink : .clear, lineWidth: 2))
                            .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(c.title).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("color-\(c.rawValue)")
                }
            }
            .padding(.vertical, 6).padding(.horizontal, 6)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
            .sensoryFeedback(.selection, trigger: chosen)
        }
    }
    private func toggle(_ c: NamedColor) {
        if let i = chosen.firstIndex(of: c.rawValue) { if optional || chosen.count > 1 { chosen.remove(at: i) } }
        else { chosen = Array((chosen + [c.rawValue]).suffix(Self.most)) }
    }
}

/// The wall under the paintbox. It keeps its filters while the colours change.
private struct ColorWall: View {
    let names: String
    @State private var query = ArtQuery()
    var body: some View {
        let colors = names.split(separator: ",").map(String.init)
        GalleryWall(query: Binding(get: { var q = query; q.colors = colors; return q }, set: { query = $0 }), fixedColors: true)
    }
}

// MARK: A gallery

/// Everything that shows a scene, or has some colours, or both.
struct GalleryView: View {
    @State var query: ArtQuery
    @Environment(AppModel.self) private var model
    var body: some View {
        let title = query.title { id in model.catalog?.artScenes(.both).first { $0.id == id }?.label }
        PageColumn(spacing: 14) {
            Lettering(title, .title).lineLimit(2).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader).pageHeading()
            GalleryWall(query: $query)
        }
        .pageTitle(title)
    }
}

/// The artworks that have what `query` asks for, and the one row of controls that narrows or reorders them.
struct GalleryWall: View {
    @Binding var query: ArtQuery
    /// The colours are chosen elsewhere on the page.
    var fixedColors = false
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @AppStorage("galleryOrder") private var orderRaw = ArtOrder.varied.rawValue
    @AppStorage("galleryShows") private var showsRaw = Shows.artwork.rawValue
    @Query private var holdings: [Holding]
    @Query(filter: #Predicate<ArtPick> { $0.stateRaw == "saved" }) private var picks: [ArtPick]
    @State private var owned = OwnershipFilter.all
    @State private var found: [Art]?
    @State private var foundFor: ArtQuery?
    @State private var wider = false
    @State private var listing: Card?
    @State private var pocketing: Card?
    @State private var composing: BinderSeed?
    @State private var saved: String?

    enum Shows: String, CaseIterable, Identifiable {
        case artwork, cards, printings
        var id: String { rawValue }
        var title: String { switch self { case .artwork: "Artwork only"; case .cards: "Whole cards"; case .printings: "Every printing" } }
    }
    private struct Ask: Hashable { let query: ArtQuery, scope: LanguageScope, order: String, wider: Bool }

    var body: some View {
        let copies = holdings.countByCard
        let saved = Set(picks.lazy.filter { !$0.isSecret }.map(\.artKey))
        let shows = Shows(rawValue: showsRaw) ?? .artwork
        let all = found ?? []
        let arts = owned == .all ? all : all.filter { owned.matches(copies[$0.card.id] ?? 0) }
        VStack(alignment: .leading, spacing: 14) {
            controls(count: found == nil ? nil : arts.count)
            if found == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 220)
            } else if arts.isEmpty {
                EmptyStateView(symbol: "photo.artframe", title: "Nothing with all of that", message: "Take something out of the filter, or choose another language.", action: canReset ? "Clear filters" : nil) { reset() }
            } else if shows == .printings {
                CardGrid(cards: model.catalog?.printings(of: arts, scope: model.scope) ?? [])
            } else {
                ArtWall(arts: arts, wholeCards: shows == .cards) { a in
                    NavigationLink(value: Route.card(a.card.id)) {
                        ArtTile(art: a, owned: copies[a.card.id] ?? 0, picked: saved.contains(a.key), wholeCards: shows == .cards, named: theme.density != .compact)
                    }
                    .buttonStyle(.pressable)
                    .contextMenu { ArtMenu(card: a.card, picked: saved.contains(a.key), listing: $listing, pocketing: $pocketing) }
                }
            }
            if found != nil { ending(all) }
        }
        .task(id: Ask(query: query, scope: model.scope, order: orderRaw, wider: wider)) { await look() }
        .artSheets(listing: $listing, pocketing: $pocketing)
        .spreadComposer($composing)
        .toolbar {
            Menu {
                Section { Picker("Show", selection: $showsRaw) { ForEach(Shows.allCases) { Text($0.title).tag($0.rawValue) } } }
                if let found, !found.isEmpty {
                    Section {
                        Button("Design a spread with these", systemImage: "book.pages") { composing = BinderSeed(title: title, cards: found.prefix(400).map(\.card)) }
                        Button("Choose blind from these", systemImage: "eye.slash") { model.open(.blind(query)) }
                        Button("Keep as a list", systemImage: "list.bullet.rectangle") { keep(found) }
                    }
                }
            } label: { Image(systemName: "ellipsis.circle") }
            .accessibilityLabel("More").accessibilityIdentifier("gallery-menu")
            GridMenu()
        }
        .overlay(alignment: .top) { if let saved = self.saved { MadeNote(text: "Saved the list “\(saved)”").transition(.opacity) } }
    }

    private var title: String { query.title { id in model.catalog?.artScenes(.both).first { $0.id == id }?.label } }

    // MARK: Controls

    private func controls(count: Int?) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Menu {
                        Picker("Order", selection: $orderRaw) { ForEach(ArtOrder.allCases) { Text($0.title).tag($0.rawValue) } }
                    } label: { MenuPill(title: (ArtOrder(rawValue: orderRaw) ?? .varied).short) }
                    .accessibilityLabel("Order: \((ArtOrder(rawValue: orderRaw) ?? .varied).title)")
                    filterMenu
                    ForEach(parts, id: \.name) { p in
                        Button { withAnimation(.snappy) { p.remove() } } label: {
                            HStack(spacing: 6) { Text(p.name).lineLimit(1); Image(systemName: "xmark").imageScale(.small) }
                                .font(.subheadline.weight(.semibold)).foregroundStyle(theme.onInk).padding(.horizontal, 14).frame(minHeight: 44).background(theme.ink, in: Capsule())
                        }
                        .buttonStyle(.pressable).accessibilityLabel("Remove \(p.name)")
                    }
                }
            }
            .contentMargins(.horizontal, Metrics.margin, for: .scrollContent).padding(.horizontal, -Metrics.margin)
            Text(count.map { plural($0, "artwork") } ?? " ").font(.footnote.weight(.medium)).foregroundStyle(.secondary).contentTransition(.numericText()).accessibilityIdentifier("gallery-count")
        }
    }

    private struct Part { let name: String; let remove: () -> Void }
    /// What can be taken out again without leaving nothing to look at.
    private var parts: [Part] {
        var out: [Part] = []
        let scenes = model.catalog?.artScenes(.both) ?? []
        let base = query.scenes.count + (fixedColors ? 0 : query.colors.count)
        if base > 1 || fixedColors { for s in query.scenes { out.append(Part(name: scenes.first { $0.id == s }?.label ?? s.capitalized) { query.scenes.removeAll { $0 == s } }) } }
        if base > 1 && !fixedColors { for c in query.colors { out.append(Part(name: NamedColor(rawValue: c)?.title ?? c) { query.colors.removeAll { $0 == c } }) } }
        if let t = query.tone { out.append(Part(name: t.title) { query.tone = nil }) }
        if query.kind != .all { out.append(Part(name: query.kind.title) { query.kind = .all }) }
        if owned != .all { out.append(Part(name: owned == .have ? "Cards I have" : "Cards I need") { owned = .all }) }
        return out
    }
    private var canReset: Bool { !parts.isEmpty }
    private func reset() { for p in parts { p.remove() } }

    private var filterMenu: some View {
        Menu {
            Menu("Scene", systemImage: "photo") {
                ForEach(SceneIndex.groups, id: \.0) { id, name in
                    let scenes = (model.catalog?.artScenes(model.scope) ?? []).filter { $0.group == id && !query.scenes.contains($0.id) }
                    if !scenes.isEmpty { Menu(name) { ForEach(scenes) { s in Button(s.label) { query.scenes.append(s.id) } } } }
                }
            }
            if !fixedColors {
                Menu("Colour", systemImage: "paintpalette") {
                    ForEach(NamedColor.allCases.filter { !query.colors.contains($0.rawValue) }) { c in Button(c.title) { query.colors = Array((query.colors + [c.rawValue]).suffix(PalettePicker.most)) } }
                }
            }
            Picker("Mood of the colours", selection: $query.tone) {
                Text("Any mood").tag(ArtQuery.Tone?.none)
                ForEach(ArtQuery.Tone.allCases) { Text($0.title).tag(ArtQuery.Tone?.some($0)) }
            }
            .pickerStyle(.menu)
            Picker("Kind of card", selection: $query.kind) { ForEach(ArtQuery.Kind.allCases) { Text($0.title).tag($0) } }.pickerStyle(.menu)
            Picker("In my collection", selection: $owned) { Text("All cards").tag(OwnershipFilter.all); Text("Cards I have").tag(OwnershipFilter.have); Text("Cards I need").tag(OwnershipFilter.need) }.pickerStyle(.menu)
        } label: {
            HStack(spacing: 6) { Image(systemName: "line.3.horizontal.decrease").imageScale(.small); Text("Filter") }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.primary).padding(.horizontal, 14).frame(minHeight: 44).background(theme.well, in: Capsule()).contentShape(Capsule())
        }
        .accessibilityIdentifier("gallery-filter")
    }

    // MARK: After the last picture

    @ViewBuilder private func ending(_ all: [Art]) -> some View {
        if let catalog = model.catalog {
            let info = catalog.artScenes(.both).filter { query.scenes.contains($0.id) }
            VStack(alignment: .leading, spacing: 12) {
                if !query.scenes.isEmpty && !wider {
                    let more = catalog.arts(query, scope: model.scope, wider: true).count - all.count
                    if more > 0 {
                        Button { withAnimation { wider = true } } label: {
                            RowLabel(title: "\(more.formatted()) more that may fit", detail: info.count == 1 ? info[0].wider.map { "The image model was less sure. About \(Int(($0 * 100).rounded()))% were right in a check by eye." } ?? "The image model was less sure about these." : "The image model was less sure about these.",
                                     symbol: "questionmark", energy: .normal).surface(padding: 0)
                        }
                        .buttonStyle(.pressable).accessibilityIdentifier("gallery-wider")
                    }
                }
                if query.kind != .energy {
                    var energy = query; let _ = energy.kind = .energy
                    let n = catalog.arts(energy, scope: model.scope).count
                    if n > 0 {
                        NavigationLink(value: Route.gallery(energy)) { RowLabel(title: "Energy cards", detail: "\(plural(n, "artwork")), kept apart so they don't crowd out the rest", symbol: "bolt.fill", energy: .electric).surface(padding: 0) }
                            .buttonStyle(.pressable).accessibilityIdentifier("gallery-energy")
                    }
                }
                if info.count == 1, let p = info[0].precision { Note("Sorted by an image model, not by the publisher. \(Int((p * 100).rounded()))% of a checked sample really showed this.") }
                if !query.colors.isEmpty { Note("Colours are measured on the illustration alone. The card's frame and the Pokémon's type don't count.") }
            }
            .padding(.top, 10)
        }
    }

    // MARK: Looking

    private func look() async {
        guard let catalog = model.catalog else { found = []; return }
        let q = query, scope = model.scope, order = ArtOrder(rawValue: orderRaw) ?? .varied, wide = wider && foundFor?.scenes == query.scenes
        if foundFor?.scenes != nil && !wide { wider = false }
        let arts = await Task.detached(priority: .userInitiated) { catalog.gallery(q, scope: scope, order: order, wider: wide) }.value
        guard !Task.isCancelled else { return }
        found = arts; foundFor = q
    }

    private func keep(_ arts: [Art]) {
        let l = UserList(name: title, kind: .manual)
        l.cardIDs = arts.map(\.card.id)
        context.insert(l)
        withAnimation { saved = title }
        Task { try? await Task.sleep(for: .seconds(2.4)); withAnimation { saved = nil } }
    }
}

extension ArtOrder { var short: String { switch self { case .varied: "Varied"; case .best: "Strongest"; case .newest: "Newest"; case .oldest: "Oldest" } } }

extension CatalogStore {
    /// The artworks of a gallery in the order they are shown.
    func gallery(_ q: ArtQuery, scope: LanguageScope, order: ArtOrder, wider: Bool = false) -> [Art] {
        once("gallery \(q) \(scope.rawValue) \(order.rawValue) \(wider)") {
            Variety.sorted(arts(q, scope: scope, wider: wider), by: order) { [dates = once("released") { self.setDates() }] in dates[$0.setID] ?? "" }
        }
    }
    private func setDates() -> [String: String] {
        Dictionary((try? db.query("SELECT id, released FROM sets") { ($0.text(0), $0.text(1)) }) ?? [], uniquingKeysWith: { a, _ in a })
    }
}
