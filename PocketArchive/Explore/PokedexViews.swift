import SwiftUI
import SwiftData

// MARK: Pokédex

struct PokedexTab: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.pokedexPath) { PokedexView().routeDestinations() }
    }
}

struct PokedexView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.ownedCopies) private var copies
    @State private var query = ""
    @State private var region = 0            // 0 = every region, else the generation
    @State private var type: Energy?
    @State private var collectedOnly = false
    @AppStorage("ghostMissing") private var ghosts = true

    static let regions = [(1, "Kanto"), (2, "Johto"), (3, "Hoenn"), (4, "Sinnoh"), (5, "Unova"), (6, "Kalos"), (7, "Alola"), (8, "Galar"), (9, "Paldea")]

    var body: some View {
        let all = model.catalog?.allSpecies() ?? []
        let have = model.catalog?.species(ownedCards: Set(copies.keys)) ?? []
        let typed = Typed(query)
        let shown = all.filter { s in
            (typed.fits(s.nameEN, s.nameJA) || String(s.dex) == typed.text)
                && (region == 0 || s.generation == region) && (type == nil || s.energies.contains(type!)) && (!collectedOnly || have.contains(s.dex))
        }
        let inRegion = region == 0 ? all : all.filter { $0.generation == region }
        PageColumn(spacing: 20, about: query) {
            VStack(alignment: .leading, spacing: 18) {
                if typed.isEmpty {   // while searching, the matches come first
                    ProgressRow(title: region == 0 ? "Collected" : "Collected in \(Self.regions.first { $0.0 == region }?.1 ?? "")",
                                have: inRegion.filter { have.contains($0.dex) }.count, total: inRegion.count).surface()
                    RowPanel { NavigationLink(value: Route.page(.masterSets)) { RowLabel(title: "Master sets", detail: "Every version of every card, counted for you") }.buttonStyle(.plain).accessibilityIdentifier("open-master-sets") }
                }
                Carousel(spacing: 8) {
                    Button { region = 0 } label: { Chip(title: "All regions", selected: region == 0) }.buttonStyle(.pressable)
                    ForEach(Self.regions, id: \.0) { r in
                        Button { region = r.0 } label: { Chip(title: r.1, selected: region == r.0) }.buttonStyle(.pressable)
                    }
                }
            }
            LongGrid(items: shown, columns: typeSize.isAccessibilitySize ? 2 : 3, spacing: 10, about: 120) { s in
                NavigationLink(value: Route.species(s.dex)) { SpeciesTile(species: s, collected: have.contains(s.dex), faded: ghosts && !have.isEmpty && !have.contains(s.dex)) }
                    .buttonStyle(.pressable).accessibilityIdentifier("species-\(s.dex)")
            }
            if shown.isEmpty {
                EmptyStateView(symbol: "magnifyingglass", title: "No Pokémon match", message: "Clear a filter to see more of them.", action: "Clear filters") {
                    query = ""; region = 0; type = nil; collectedOnly = false
                }
            }
            FanNotice()
        }
        .searchable(text: $query, prompt: "Name, 名前 or number")
        .navigationTitle("Pokédex").navigationBarTitleDisplayMode(.large)
        .toolbar {
            Menu {
                Toggle("Only collected", systemImage: "checkmark.seal", isOn: $collectedOnly)
                Picker("Type", selection: $type) {
                    Text("Every type").tag(Energy?.none)
                    ForEach(Energy.types) { t in Label(t.title, systemImage: t.symbol).tag(Optional(t)) }
                }
            } label: { Image(systemName: type == nil && !collectedOnly ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") }
            .accessibilityLabel("Filter")
        }
        .sensoryFeedback(.selection, trigger: region)
    }
}

/// A Pokémon as in a field guide: its number, its picture and its name on plain paper. One you haven't met yet is only a sketch.
struct SpeciesTile: View {
    let species: Species
    var collected = false
    var faded = false
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        let url = model.catalog?.speciesArtURL(species)
        VStack(spacing: 4) {
            HStack {
                Text(String(format: "%04d", species.dex)).font(.caption2.monospacedDigit()).foregroundStyle(.quiet)
                Spacer(minLength: 0)
                if collected { OwnedMark() }
            }
            .frame(height: 18)
            ZStack {
                if url != nil { FreeImage(url: url, maxPixel: 260) }
                else { Image(systemName: species.energy.symbol).font(.system(size: 34, weight: .bold)).foregroundStyle(species.energy.field) }
            }
            .saturation(faded ? 0 : 1).opacity(faded ? 0.45 : 1).frame(height: 66)
            Lettering(species.nameEN, .card).fits(downTo: 0.7)
        }
        .padding(10).frame(maxWidth: .infinity)
        .background(theme.surface).overlay { Rectangle().strokeBorder(theme.hairline, lineWidth: 0.5) }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(species.nameEN), number \(species.dex)\(collected ? ", collected" : "")")
    }
}

private struct OwnedMark: View {
    @Environment(\.theme) private var theme
    var body: some View {
        Image(systemName: "checkmark").font(.system(size: 9, weight: .black)).foregroundStyle(Color(hex: "2A1C00"))
            .frame(width: 18, height: 18).background(theme.gold, in: Circle())
    }
}

/// Round portrait of a Pokémon: its art on its type's color, or the type's orb when the pack has no art.
struct SpeciesThumb: View {
    let species: Species
    var size: CGFloat = 44
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        Group {
            if let url = model.catalog?.speciesArtURL(species) {
                Circle().fill(species.energy.field).overlay { FreeImage(url: url, maxPixel: 180).padding(size * 0.08) }
            } else {
                EnergyOrb(energy: species.energy, size: size)
            }
        }
        .frame(width: size, height: size)
        .overlay(Circle().strokeBorder(theme.surface, lineWidth: 2).padding(-1))
        .accessibilityHidden(true)
    }
}

// MARK: One Pokémon

struct SpeciesView: View {
    let dex: Int
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Other cards it can be spotted on.
    @State private var hidden = 0

    var body: some View {
        if let catalog = model.catalog, let s = catalog.species(dex) {
            let cards = catalog.cards(species: dex, scope: model.scope)
            PageColumn(light: PageLight(colors: s.energy.glow, height: 420)) {
                VStack(alignment: .leading, spacing: 16) {
                    portrait(s, catalog)
                    if let h = s.heightDM, let w = s.weightHG {
                        StatRow([(String(format: "%.1f m", Double(h) / 10), "height"), (String(format: "%.1f kg", Double(w) / 10), "weight"),
                                 ("\(Set(cards.compactMap(\.paintingID)).count)", "artworks")])
                    }
                }
                let family = catalog.evolutions(of: s)
                if family.count > 1 { EvolutionLine(family: family, current: dex) }
                VStack(alignment: .leading, spacing: 14) {
                    CollectedPanel(name: s.nameEN, cards: cards, source: BinderSource(kind: .species, parameter: String(dex), languages: model.scope.languages.map(\.rawValue)), species: dex)
                    if hidden > 0 {
                        NavigationLink(value: Route.cameos(dex)) {
                            HStack(spacing: 8) {
                                Image(systemName: "eye").foregroundStyle(.quiet)
                                Text("Hidden on \(hidden == 1 ? "another Pokémon's card" : "\(hidden) other cards")")
                                ChevronMark()
                            }
                            .font(.subheadline.weight(.medium)).padding(.horizontal, 2).frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.pressable).accessibilityIdentifier("open-cameos")
                    }
                }
                FilteredCards(cards: cards)
            }
            .pageTitle(s.nameEN)
            .toolbar { GridMenu() }
            .task(id: model.scope) { hidden = model.gates.isOpen(.cameos) ? catalog.cameoCards(dex: dex, scope: model.scope).count : 0 }
        } else {
            EmptyStateView(symbol: "questionmark", title: "Species not found", message: "#\(dex)")
        }
    }

    /// The Pokémon beside its name, so its cards begin on the first screen.
    private func portrait(_ s: Species, _ catalog: CatalogStore) -> some View {
        let url = catalog.speciesArtURL(s)
        let beside = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
        return beside {
            ZStack {
                if url != nil { FreeImage(url: url, maxPixel: 900).shadow(color: .black.opacity(0.22), radius: 14, y: 10) }
                else { EnergyOrb(energy: s.energy, size: 112).shadow(color: .black.opacity(0.18), radius: 14, y: 8) }
            }
            .frame(width: 148, height: 148)
            VStack(alignment: .leading, spacing: 3) {
                Text(String(format: "#%04d", s.dex)).font(.system(.subheadline, design: .rounded).weight(.bold)).foregroundStyle(.quiet)
                Lettering(s.nameEN, .hero).fits(downTo: 0.5).accessibilityAddTraits(.isHeader).pageHeading()
                Text(s.nameJA).font(.title3.weight(.medium)).foregroundStyle(.quiet).fits(downTo: 0.7)
                if let c = s.category { Text(c).font(.subheadline).foregroundStyle(.quiet).fits(downTo: 0.7) }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 14) { ForEach(s.energies) { EnergyLabel(energy: $0) } }
                    VStack(alignment: .leading, spacing: 6) { ForEach(s.energies) { EnergyLabel(energy: $0) } }
                }
                .padding(.top, 5)
            }
        }
    }
}

private struct EvolutionLine: View {
    let family: [Species]
    let current: Int
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Evolution family").font(.eyebrow).foregroundStyle(.quiet).accessibilityAddTraits(.isHeader)
            Carousel(spacing: 18) {
                ForEach(family) { f in
                    let here = f.dex == current
                    NavigationLink(value: Route.species(f.dex)) {
                        VStack(spacing: 7) {
                            SpeciesThumb(species: f, size: 56)
                                .overlay(Circle().strokeBorder(theme.ink, lineWidth: here ? 2.5 : 0).padding(-5))
                            Text(f.nameEN).font(.footnote.weight(here ? .bold : .medium)).foregroundStyle(.primary)
                        }
                        .padding(.top, 5)
                    }
                    .buttonStyle(.pressable).disabled(here)
                    .accessibilityAddTraits(here ? .isSelected : [])
                }
            }
        }
    }
}

// MARK: Printings of one artwork

struct PrintingExplorerView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    /// What fits the text, until the next answer is there. None before the first.
    @State private var results: [Card]?
    var body: some View {
        let often = query.isEmpty ? model.catalog?.mostPrinted(model.scope) ?? [] : []
        PageColumn(spacing: 18, about: query) {
            if !often.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "One artwork, many cards", subtitle: "These Pokémon artworks came back most often. Search for any other card to see its printings.")
                    ArtWall(arts: often) { a in NavigationLink(value: Screen.printings(a.card)) { ArtTile(art: a) }.buttonStyle(.pressable).accessibilityIdentifier("printings-\(a.card.id)") }
                }
            } else if query.isEmpty {
                EmptyStateView(symbol: "square.on.square.fill", title: "One artwork, many cards", message: "Find a card and see every time its art was printed, in English and Japanese.")
            } else if let results, results.isEmpty {
                EmptyStateView(symbol: "magnifyingglass", title: "No matches", message: "Try the English or Japanese name, the set, or the number printed on the card.")
            } else if let results {
                LongPanel(items: results) { c in NavigationLink(value: Screen.printings(c)) { CardRow(card: c) }.buttonStyle(.plain) }
                if results.count >= CatalogStore.mostFound { Note("These are the first \(results.count.formatted()). Add the set or the number to find the others.") }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, set or number")
        .task(id: query + model.scope.rawValue) {
            guard !query.isEmpty else { results = nil; return }
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled, let catalog = model.catalog else { return }
            let q = query, scope = model.scope, found = await Task.detached(priority: .userInitiated) { catalog.search(q, scope: scope) }.value
            if !Task.isCancelled { results = found }
        }
        .navigationTitle("Printings").navigationBarTitleDisplayMode(.inline)
        .toolbar { ScopeButton() }
    }
}

/// A card as a row: picture, names, where it is from.
struct CardRow<Trailing: View>: View {
    let card: Card
    var detail: String?
    let trailing: Trailing
    @Environment(AppModel.self) private var model
    init(card: Card, detail: String? = nil, @ViewBuilder trailing: () -> Trailing) { self.card = card; self.detail = detail; self.trailing = trailing() }
    var body: some View {
        HStack(spacing: 13) {
            CardPicture(card: card, maxPixel: 160).frame(width: 45)
            VStack(alignment: .leading, spacing: 2) {
                Lettering(card.title, .row).lineLimit(2).multilineTextAlignment(.leading)
                if let ja = card.subtitle { Text(ja).font(.caption).foregroundStyle(.quiet) }
                HStack(spacing: 5) {
                    if detail == nil, let r = card.rarity { RarityMark(rarity: r) }
                    Text(detail ?? [model.catalog?.set(card.setID)?.englishName, card.number].compactMap { $0 }.joined(separator: " · "))
                        .font(.footnote).foregroundStyle(.quiet).multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 6)
            trailing
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}
extension CardRow where Trailing == ChevronMark {
    init(card: Card, detail: String? = nil) { self.init(card: card, detail: detail) { ChevronMark() } }
}
struct ChevronMark: View {
    var body: some View { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).accessibilityHidden(true) }
}

struct PrintingFamilyView: View {
    let card: Card
    @Environment(AppModel.self) private var model
    var body: some View {
        let family = card.paintingID.flatMap { model.catalog?.cards(painting: $0) } ?? [card]
        PageColumn(light: model.catalog.map { PageLight.card(card, $0, height: 380) }, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Lettering(card.title, .hero).fits(2, downTo: 0.7)
                Text("\(plural(family.count, "card")) with this artwork").font(.subheadline).foregroundStyle(.quiet)
            }
            .pageHeading()
            LongGrid(items: family, spacing: 16, about: 160) { c in
                RowPanel {
                    NavigationLink(value: Route.card(c.id)) { CardRow(card: c) }.buttonStyle(.plain)
                    ForEach(model.catalog?.variants(card: c.id) ?? []) { v in
                        RowDivider(inset: 74)
                        HStack(spacing: 13) {
                            FoilSwatch(foil: Foil(finish: v.finish), width: 22).frame(width: 45)
                            Text(v.name).font(.subheadline)
                            Spacer()
                            Text(v.finishLabel).font(.footnote).foregroundStyle(.quiet)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 9)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .pageTitle(card.title)
    }
}

// MARK: Finishes

struct FinishGuideView: View {
    struct Item: Identifiable { let title: String; let finish: String?; let symbol: String; let text: String; var id: String { title } }
    let items: [Item] = [
        Item(title: "Non-holo", finish: "non_holo", symbol: "square", text: "No foil. The standard finish for commons and uncommons."),
        Item(title: "Holo", finish: "holo", symbol: "sparkles", text: "The picture shines, the rest doesn't."),
        Item(title: "Reverse holo", finish: "reverse_holo", symbol: "sparkles.rectangle.stack", text: "Everything shines except the picture."),
        Item(title: "Cosmos, cracked ice and other patterns", finish: "cosmos_holo", symbol: "circle.hexagongrid", text: "Foil patterns with a name, like Poké Ball or Cosmos."),
        Item(title: "1st Edition", finish: nil, symbol: "1.circle.fill", text: "Early print run marked with the 1st Edition stamp (English vintage)."),
        Item(title: "Shadowless", finish: nil, symbol: "square.dashed", text: "Early Base Set print without the drop shadow on the art box."),
        Item(title: "Stamps", finish: nil, symbol: "seal.fill", text: "Promo, prerelease, event and staff stamps. Each one counts as its own version."),
        Item(title: "Jumbo", finish: nil, symbol: "rectangle.expand.vertical", text: "The big ones that don't fit a sleeve."),
        Item(title: "Errors", finish: nil, symbol: "exclamationmark.triangle.fill", text: "Documented misprints and corrected versions; never inferred."),
    ]
    @Environment(AppModel.self) private var model
    @State private var a: String?
    @State private var b: String?

    var body: some View {
        let finishes = model.catalog?.vocabulary("finish") ?? []
        PageColumn {
            if finishes.isEmpty {
                RowPanel {
                    ForEach(items) { i in
                        row(i.title, i.text) {
                            if let f = i.finish { FoilSwatch(foil: Foil(finish: f), width: 34) } else { Image(systemName: i.symbol).font(.title3.weight(.semibold)).frame(width: 34) }
                        }
                        if i.id != items.last?.id { RowDivider(inset: 66) }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Side by side", subtitle: "The colored part is where the card shines.")
                    HStack(alignment: .top, spacing: 12) { FinishColumn(finishes: finishes, selection: $a); FinishColumn(finishes: finishes, selection: $b) }
                }
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Every finish", subtitle: "Every foil our catalog knows. Holo and reverse holo always count apart.")
                    RowPanel {
                        ForEach(finishes) { f in
                            NavigationLink(value: Screen.finish(f)) {
                                row(f.entry.label, f.entry.tell) { FoilSwatch(foil: Foil(finish: f.id), width: 34) }
                            }
                            .buttonStyle(.plain).accessibilityIdentifier("finish-\(f.id)")
                            if f != finishes.last { RowDivider(inset: 66) }
                        }
                    }
                }
            }
        }
        .navigationTitle(finishes.isEmpty ? "Finish guide" : "Finishes").navigationBarTitleDisplayMode(.inline)
        .task { a = a ?? finishes.first { $0.id == "holo" }?.id; b = b ?? finishes.first { $0.id == "reverse_holo" }?.id }
    }

    func row<S: View>(_ title: String, _ text: String?, @ViewBuilder swatch: () -> S) -> some View {
        HStack(spacing: 14) {
            swatch()
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(.primary)
                if let text { Text(text).font(.footnote).foregroundStyle(.quiet).multilineTextAlignment(.leading) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 11).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct FinishColumn: View {
    let finishes: [VocabItem]
    @Binding var selection: String?
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let f = finishes.first { $0.id == selection }
        let examples = selection.map { model.catalog?.examples(finish: $0, scope: model.scope) ?? [] } ?? []
        VStack(alignment: .leading, spacing: 12) {
            TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion)) { t in
                FoilSwatch(foil: Foil(finish: selection), width: 104, phase: reduceMotion ? 0.35 : 0.5 + 0.5 * sin(t.date.timeIntervalSinceReferenceDate * 0.9))
            }
            .frame(maxWidth: .infinity)
            Menu {
                Picker("Finish", selection: $selection) { ForEach(finishes) { x in Text(x.entry.label).tag(Optional(x.id)) } }
            } label: {
                HStack { Text(f?.entry.label ?? "Choose").fits(downTo: 0.8); Spacer(minLength: 2); Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(.quiet) }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    .padding(.horizontal, 14).frame(minHeight: 44).background(Color.primary.opacity(0.07), in: Capsule())
            }
            if let t = f?.entry.tell { Text(t).font(.footnote).foregroundStyle(.quiet) }
            ForEach(examples) { c in CardButton(entry: CardEntry(card: c)) }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .surface(padding: 14)
    }
}

/// Every card that has a version with this finish. There can be more than thirty thousand, so they are looked up beside the page.
struct FinishCardsView: View {
    let id: String
    let label: String
    let tell: String?
    @Environment(AppModel.self) private var model
    @State private var found: Found?
    private struct Found { let scope: LanguageScope, cards: [Card] }
    var body: some View {
        PageColumn {
            HStack(alignment: .center, spacing: 16) {
                FoilSwatch(foil: Foil(finish: id), width: 74)
                VStack(alignment: .leading, spacing: 5) {
                    Lettering(label, .title).accessibilityAddTraits(.isHeader).pageHeading()
                    if let tell { Text(tell).font(.callout).foregroundStyle(.quiet) }
                    if let found { Text("\(cardCount(found.cards.count)), newest first").font(.footnote.weight(.semibold)).contentTransition(.numericText()) }
                }
            }
            if let found { FilteredCards(cards: found.cards) } else { ProgressView().frame(maxWidth: .infinity, minHeight: 220) }
        }
        .pageTitle(label)
        .toolbar { GridMenu() }
        .task(id: model.scope) {
            guard found?.scope != model.scope, let catalog = model.catalog else { return }
            let scope = model.scope, id = id
            let cards = await Task.detached(priority: .userInitiated) {
                let all = catalog.cards(finish: id, scope: scope)
                catalog.learnVersions(of: all.map(\.id))
                return all
            }.value
            if !Task.isCancelled { found = Found(scope: scope, cards: cards) }
        }
    }
}

// MARK: Card-show mode

/// The wishlist, sized to be read at arm's length across a dealer's table.
struct CardShowView: View {
    @Kept(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }, sort: WishlistEntry.order) private var wants: [WishlistEntry]
    @Environment(AppModel.self) private var model

    /// "Shadowless · EN · LP or better": the version by its name, not its catalog code.
    private func terms(_ w: WishlistEntry) -> String {
        var parts: [String] = []
        if let id = w.variantID {
            let known = w.cardID.flatMap { model.catalog?.variants(card: $0).first { $0.variantID == id } }
            parts.append(known?.name ?? id.asLabel)
        }
        if let l = w.languageLimit { parts.append(l.uppercased()) }
        parts.append("\(w.minCondition.rawValue) or better")
        return parts.joined(separator: " · ")
    }

    var body: some View {
        PageColumn(spacing: 14) {
            if wants.isEmpty {
                EmptyStateView(symbol: "star.fill", title: "No wants yet", message: "Cards on your wishlist appear here in large type, with your minimum condition and top price.")
            }
            LongGrid(items: wants, spacing: 14, about: 160) { w in
                HStack(alignment: .top, spacing: 16) {
                    if let id = w.cardID, let c = model.catalog?.card(id) { CardPicture(card: c, maxPixel: 320).frame(width: 92) }
                    VStack(alignment: .leading, spacing: 6) {
                        PriorityStars(priority: w.priority)
                        Lettering(w.displayName, .section)
                        Text(terms(w)).font(.body)
                        if let p = w.targetPrice { Text("Up to \(p.formatted(.currency(code: w.currency)))").font(.number) }
                    }
                    Spacer(minLength: 0)
                }
                .surface(padding: 14)
                .accessibilityElement(children: .combine)
            }
        }
        .navigationTitle("Card-show mode").navigationBarTitleDisplayMode(.inline)
    }
}

/// Three stars for high, one for low.
struct PriorityStars: View {
    let priority: Int
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...3, id: \.self) { i in Image(systemName: i <= 4 - priority ? "star.fill" : "star").foregroundStyle(i <= 4 - priority ? theme.gold : Color.primary.opacity(0.25)) }
        }
        .font(.footnote.weight(.semibold))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Priority \(priority == 1 ? "high" : priority == 2 ? "medium" : "low")")
    }
}

// MARK: About

struct AboutView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        PageColumn(spacing: 26) {
            block("What this is", ["Pocket Archive is an unofficial fan project for collectors of physical Pokémon cards in English and Japanese. It is free and has no ads.", FanNotice.text, "Neither Wizards of the Coast nor CardCorpus nor any marketplace makes or supports this app. Names of cards and Pokémon are used here only to say which card is meant."])
            block("Sources and credits", sources)
            block("Why Pokémon TCG Pocket is excluded", ["Pocket is a digital game. This archive covers physical cards only, and digital sets are excluded by their series and set metadata, never by the word “Pocket”. The Japanese physical game is ポケモンカードゲーム."])
            block("Scope", ["The catalog reflects a pinned CardCorpus snapshot. That is a verified inventory of that snapshot, not proof that every card ever printed is included. Sections whose complete scope could not be verified are left out of this build entirely."])
        }
        .navigationTitle("About").navigationBarTitleDisplayMode(.inline)
        .accessibilityIdentifier("about")
    }
    private var sources: [String] {
        [
            "Card data: CardCorpus (cardcorpus.com), CC BY 4.0. Version \(model.catalog?.meta["source_version"] ?? "–").",
            "Card pictures and set logos: CardCorpus image mirror (img.cardcorpus.com) and its Hugging Face picture dataset. Logos, and pictures your pack doesn't have, are loaded one by one while you browse, if you allowed that; the mirror then sees which picture is asked for and your internet address. No license to the pictures is granted; they are © The Pokémon Company, Nintendo, Creatures, GAME FREAK, Wizards of the Coast and the artists. Used on your device only for identifying cards.",
            "Species height, weight and evolution: PokéAPI (BSD 3-Clause).",
            "Official Japanese card database (pokemon-card.com): reference search links only.",
            "Cameos: TCGdex cards-database (MIT), community-documented.",
            "Card scanner: based on the CardCorpus Scanner (Apache 2.0). Its models come with the catalog pack. Built with DINOv3.",
            "Scenes and similar artwork: worked out from the card pictures with the SigLIP 2 So400m image model (Apache 2.0), then checked on samples. They are not official connections. Colors are measured on the illustration alone, never on the frame, and two printings of one artwork are not matched to each other.",
            "Same artwork: CardCorpus records which cards share a painting. English names of Japanese cards come from its reviewed mapping.",
        ] + (OnlineSource.prices.isBuiltIn() ? ["Market prices: prices.cardcorpus.com (TCGplayer USD, Cardmarket EUR), renewed once a day if you allowed that. The app then names the sets of the cards you own or want, so CardCorpus could tell which sets those are. Prices are estimates: they come from sales and listings of ungraded copies."] : [])
    }

    func block(_ title: String, _ paragraphs: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title)
            ForEach(paragraphs, id: \.self) { Text($0).font(.callout).foregroundStyle(.primary.opacity(0.82)).fixedSize(horizontal: false, vertical: true) }
        }
    }
}
