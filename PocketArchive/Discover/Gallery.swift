import SwiftUI
import SwiftData

// Finding artwork by what it shows and by its colors. Every illustration appears once, however often it was printed; its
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
                TabbedPage(tab: $way, segments: ways.map { Segment(value: $0, title: $0 == .scenes ? "Scenes" : "Colors") }, showsTabs: ways.count > 1) {
                } content: { way in
                    switch way {
                    case .scenes:
                        SearchField(text: $words, prompt: "Beach, night, sleeping…")
                        SceneIndex(words: words)
                    case .colors:
                        PalettePicker(chosen: Binding(get: { lastColors.split(separator: ",").map(String.init) }, set: { lastColors = $0.joined(separator: ",") }))
                        ColorWall(names: lastColors)
                    }
                }
            }
        }
        .navigationTitle(way == .scenes ? "By scene" : "By color").navigationBarTitleDisplayMode(.inline)
        .toolbar { ScopeButton() }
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
        VStack(alignment: .leading, spacing: 28) { groups(found); ending(found, searching: !q.isEmpty) }.holdsPage(when: found.count)
    }

    private func groups(_ found: [ArtScene]) -> some View {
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
    }

    @ViewBuilder private func ending(_ found: [ArtScene], searching: Bool) -> some View {
        if found.isEmpty {
            EmptyStateView(symbol: "photo.artframe", title: searching ? "No scene like that" : "Nothing to browse yet",
                           message: searching ? "Try a simpler word, such as sea, forest or night." : "The installed catalog has no pictures to look through.")
        }
        else if !searching { Note("An image model found these scenes. Each was checked on samples, and its page says how many clearly fit.") }
    }
}

/// Other words people look for a scene with. The names are the ones in pipeline/scenes.py.
enum SceneWords {
    static func of(_ id: String) -> [String] {
        switch id {
        case "forest": ["woods", "trees", "jungle"]; case "meadow": ["grass", "field", "hill", "plain"]; case "flowers": ["plants", "bloom", "garden"]
        case "garden": ["farm", "fruit", "berries", "field", "orchard"]; case "river": ["lake", "waterfall", "stream", "pond", "water"]
        case "sea": ["ocean", "water", "waves", "surf"]; case "beach": ["shore", "sand", "coast", "summer", "palm"]; case "underwater": ["ocean", "sea", "reef", "diving", "coral"]
        case "mountains": ["peak", "rocks", "cliff", "hill"]; case "cave": ["crystal", "rocks", "mine", "gems"]; case "volcano": ["lava", "fire", "magma"]
        case "desert": ["sand", "dunes", "dry", "canyon"]; case "snow": ["ice", "winter", "cold", "frozen"]; case "highsky": ["sky", "clouds", "flying", "air"]
        case "space": ["stars", "galaxy", "planet", "cosmic", "universe"]; case "town": ["city", "street", "buildings", "urban", "village", "houses"]
        case "stone": ["temple", "ancient", "castle", "tower", "palace", "ruins"]; case "indoors": ["room", "house", "home", "inside", "kitchen"]
        case "machines": ["robot", "lab", "factory", "science", "computer"]; case "arena": ["stadium", "stage", "sport", "show"]
        case "bluesky": ["sunny", "clouds", "day", "clear"]; case "sunset": ["dusk", "sunrise", "evening", "dawn"]; case "night": ["dark", "stars", "evening"]
        case "moon": ["night", "moonlight"]; case "rain": ["weather", "wet", "umbrella"]; case "storm": ["lightning", "thunder", "weather"]
        case "rainbow": ["colors", "colorful"]; case "blossom": ["sakura", "cherry", "spring", "pink"]; case "autumn": ["fall", "leaves"]
        case "festival": ["fireworks", "party", "celebration", "christmas", "halloween", "holiday"]
        case "sleeping": ["nap", "asleep", "tired", "cozy", "dream"]; case "food": ["eating", "cooking", "cake", "fruit", "sweets"]
        case "friends": ["group", "together", "pair"]; case "crowd": ["many", "group", "swarm"]; case "person": ["trainer", "human", "child", "people"]
        case "flying": ["wings", "air", "sky"]; case "swimming": ["water", "diving"]; case "battle": ["action", "fight", "attack"]; case "spooky": ["ghost", "scary", "creepy", "halloween"]
        case "closeup": ["face", "portrait", "head"]; case "wide": ["scenery", "panorama", "landscape", "view"]; case "watercolor": ["watercolour", "paint", "soft"]
        case "crayon": ["pencil", "drawing", "sketch"]; case "flat": ["graphic", "simple", "minimal", "pop"]; case "clay": ["figure", "sculpture", "plush", "knitted", "photo"]
        case "3d": ["computer", "render", "cgi"]; case "prism": ["rainbow", "foil", "secret"]; case "gold": ["golden", "secret", "foil"]
        default: []
        }
    }
}

// MARK: Colors

/// The sixteen colors as a paintbox. A tap takes one color; "Combine" keeps it and adds up to two that have to appear with it.
struct PalettePicker: View {
    @Binding var chosen: [String]
    /// None chosen is an answer too.
    var optional = false
    @State private var combining = false
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    static let most = 3
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: typeSize.isAccessibilitySize ? 4 : 8), spacing: 2) {
                ForEach(NamedColor.allCases) { c in
                    let on = chosen.contains(c.rawValue)
                    Button { withAnimation(.snappy(duration: 0.2)) { take(c) } } label: {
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
            .padding(.horizontal, 6)
            HStack(spacing: 8) {
                Text(name).font(.subheadline.weight(.semibold)).foregroundStyle(chosen.isEmpty ? AnyShapeStyle(.quiet) : AnyShapeStyle(.primary)).lineLimit(2).minimumScaleFactor(0.85)
                Spacer(minLength: 8)
                Button { withAnimation(.snappy(duration: 0.2)) { combine() } } label: {
                    HStack(spacing: 5) { Image(systemName: combining ? "checkmark" : "plus").imageScale(.small); Text("Combine") }
                        .font(.footnote.weight(.semibold)).foregroundStyle(combining ? theme.onInk : Color.primary).lineLimit(1).fixedSize()
                        .padding(.horizontal, 12).frame(minHeight: 32).background(combining ? theme.ink : theme.well, in: Capsule()).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.pressable).disabled(chosen.isEmpty).opacity(chosen.isEmpty ? 0.4 : 1)
                .accessibilityLabel("Combine colors").accessibilityHint("Adds a second and a third color that have to appear together").accessibilityAddTraits(combining ? .isSelected : []).accessibilityIdentifier("color-combine")
            }
            .padding(.leading, 14).padding(.trailing, 10)
        }
        .padding(.top, 6).padding(.bottom, 2)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
        .sensoryFeedback(.selection, trigger: chosen)
        .onAppear { if chosen.count > 1 { combining = true } }
    }
    /// "Pink", "Pink with sky blue and white".
    private var name: String {
        let all = chosen.compactMap { NamedColor(rawValue: $0)?.title }
        guard let first = all.first else { return "Any color" }
        if all.count == 1 { return combining ? "\(first) with …" : first }
        return "\(first) with \(all.dropFirst().map { $0.lowercased() }.formatted(.list(type: .and)))"
    }
    private func take(_ c: NamedColor) {
        if let i = chosen.firstIndex(of: c.rawValue) { if optional || chosen.count > 1 { chosen.remove(at: i) } }
        else if combining { chosen = Array((chosen + [c.rawValue]).suffix(Self.most)) }
        else { chosen = [c.rawValue] }
    }
    private func combine() {
        combining.toggle()
        if !combining { chosen = Array(chosen.prefix(1)) }
    }
}

/// The wall under the paintbox. It keeps its filters while the colors change.
private struct ColorWall: View {
    let names: String
    @State private var query = ArtQuery()
    var body: some View {
        let colors = names.split(separator: ",").map(String.init)
        GalleryWall(query: Binding(get: { var q = query; q.colors = colors; return q }, set: { query = $0 }), fixedColors: true)
    }
}

// MARK: A gallery

/// Everything that shows a scene, or has some colors, or both.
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
    /// The colors are chosen elsewhere on the page.
    var fixedColors = false
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @AppStorage("galleryOrder") private var orderRaw = ArtOrder.varied.rawValue
    @AppStorage("galleryShows") private var showsRaw = Shows.artwork.rawValue
    @Environment(\.ownedCopies) private var copies
    @Query(filter: #Predicate<ArtPick> { $0.stateRaw == "saved" }) private var picks: [ArtPick]
    @State private var owned = OwnershipFilter.all
    @State private var found: [Art]?
    @State private var foundFor: ArtQuery?
    /// Counted along with what was found: weaker matches, and Energy cards with the same colors or scenes.
    @State private var beyond = (maybe: 0, energy: 0)
    /// Every printing of what was found, by artwork, once it is asked for.
    @State private var printings: [String: [Card]]?
    @State private var looked = 0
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
    private struct Each: Hashable { let asked: Bool, looked: Int }

    var body: some View {
        let saved = Set(picks.lazy.filter { !$0.isSecret }.map(\.artKey))
        let shows = Shows(rawValue: showsRaw) ?? .artwork
        let there = found ?? atOnce, all = there ?? []
        let arts = owned == .all ? all : all.filter { owned.matches(copies[$0.card.id] ?? 0) }
        VStack(alignment: .leading, spacing: 14) {
            controls(count: there == nil ? nil : arts.count)
            if there == nil {
                ProgressView().frame(maxWidth: .infinity, minHeight: 220)
            } else if arts.isEmpty {
                EmptyStateView(symbol: "photo.artframe", title: "Nothing with all of that", message: "Take something out of the filter, or choose another language.", action: canReset ? "Clear filters" : nil) { reset() }
            } else if shows == .printings, let printings {
                CardGrid(cards: arts.flatMap { printings[$0.key] ?? [$0.card] })
            } else {
                ArtWall(arts: arts, wholeCards: shows != .artwork) { a in
                    NavigationLink(value: Route.card(a.card.id)) {
                        ArtTile(art: a, owned: copies[a.card.id] ?? 0, picked: saved.contains(a.key), wholeCards: shows != .artwork, named: theme.density != .compact)
                    }
                    .buttonStyle(.pressable)
                    .contextMenu { ArtMenu(card: a.card, picked: saved.contains(a.key), listing: $listing, pocketing: $pocketing) }
                }
            }
            if found != nil { ending }
        }
        .task(id: Ask(query: query, scope: model.scope, order: orderRaw, wider: wider)) { await look() }
        .task(id: Each(asked: shows == .printings, looked: looked)) { await lookAtEach(shows == .printings) }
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
            .tint(theme.ink).accessibilityLabel("More").accessibilityIdentifier("gallery-menu")
            GridMenu().tint(theme.ink)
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
            Text(count.map { plural($0, "artwork") } ?? " ").font(.footnote.weight(.medium)).foregroundStyle(.quiet).contentTransition(.numericText()).accessibilityIdentifier("gallery-count")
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
                Menu("Color", systemImage: "paintpalette") {
                    ForEach(NamedColor.allCases.filter { !query.colors.contains($0.rawValue) }) { c in Button(c.title) { query.colors = Array((query.colors + [c.rawValue]).suffix(PalettePicker.most)) } }
                }
            }
            Picker("Mood of the colors", selection: $query.tone) {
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

    @ViewBuilder private var ending: some View {
        if let catalog = model.catalog {
            let info = catalog.artScenes(.both).filter { query.scenes.contains($0.id) }
            VStack(alignment: .leading, spacing: 12) {
                if beyond.maybe > 0 {
                    Button { withAnimation { wider = true } } label: {
                        RowLabel(title: "\(beyond.maybe.formatted()) more that may fit", detail: "Arguable, or the image model was less sure",
                                 symbol: "questionmark", energy: .normal).surface(padding: 0)
                    }
                    .buttonStyle(.pressable).accessibilityIdentifier("gallery-wider")
                }
                if beyond.energy > 0 {
                    NavigationLink(value: Route.gallery(energy(query))) { RowLabel(title: "Energy cards", detail: "\(plural(beyond.energy, "artwork")), kept apart so they don't crowd out the rest", symbol: "bolt.fill", energy: .electric).surface(padding: 0) }
                        .buttonStyle(.pressable).accessibilityIdentifier("gallery-energy")
                }
                if info.count == 1, let p = info[0].precision {
                    Note("Found by an image model, not named by the publisher. " + (p > 0.995 ? "Each one was checked." : "Going by checked samples, about \(Int((p * 100).rounded()))% clearly show it."))
                }
                if !query.colors.isEmpty { Note("Colors are measured on the illustration alone. The card's frame and the Pokémon's type don't count.") }
            }
            .padding(.top, 10)
        }
    }

    // MARK: Looking

    private func energy(_ q: ArtQuery) -> ArtQuery { var e = q; e.kind = .energy; return e }

    /// What a scene or a color finds is there from the first frame on.
    private var atOnce: [Art]? {
        query.scenes.isEmpty && query.colors.isEmpty ? nil : model.catalog?.gallery(query, scope: model.scope, order: ArtOrder(rawValue: orderRaw) ?? .varied)
    }

    /// Everything after that is looked up and counted off the main thread: a broad question takes a tenth of a second.
    private func look() async {
        guard let catalog = model.catalog else { found = []; return }
        let q = query, scope = model.scope, order = ArtOrder(rawValue: orderRaw) ?? .varied, wide = wider && foundFor?.scenes == query.scenes
        if foundFor?.scenes != nil && !wide { wider = false }
        let e = q.kind == .energy ? nil : energy(q)
        let (arts, maybe, others) = await Task.detached(priority: .userInitiated) {
            let arts = catalog.gallery(q, scope: scope, order: order, wider: wide)
            return (arts, q.scenes.isEmpty || wide ? 0 : catalog.count(q, scope: scope, wider: true) - arts.count, e.map { catalog.count($0, scope: scope) } ?? 0)
        }.value
        guard !Task.isCancelled else { return }
        found = arts; foundFor = q; beyond = (maybe, others); looked += 1
    }
    private func lookAtEach(_ asked: Bool) async {
        guard asked, let catalog = model.catalog, let found else { printings = nil; return }
        let scope = model.scope
        let all = await Task.detached(priority: .userInitiated) { Dictionary(grouping: catalog.printings(of: found, scope: scope), by: CatalogStore.artKey) }.value
        if !Task.isCancelled { printings = all }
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
