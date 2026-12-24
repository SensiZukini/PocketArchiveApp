import SwiftUI
import SwiftData

/// Everything you keep apart from the collection, side by side as equals: the wishlist, your art picks, your own lists.
struct ListsHome: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \UserList.createdAt, order: .reverse) private var lists: [UserList]
    @Query(sort: \WishlistEntry.priority) private var wishes: [WishlistEntry]
    @Query(filter: #Predicate<ArtPick> { $0.stateRaw == "saved" }, sort: \ArtPick.decidedAt, order: .reverse) private var picks: [ArtPick]
    @Query private var holdings: [Holding]
    @State private var creating = false
    @State private var deleting: UserList?

    var body: some View {
        let owned = holdings.countByCard
        PageColumn(spacing: 12) {
            let wanted = wishes.filter { $0.state == .wanted }
            NavigationLink(value: Route.wishlist) {
                ListRow(name: "Wishlist", detail: wishes.isEmpty ? "Cards you're looking for" : "\(wanted.count) wanted, \(wishes.count - wanted.count) found",
                        cards: first(wanted.compactMap(\.cardID)), empty: "star.fill", progress: wishes.isEmpty ? nil : Double(wishes.count - wanted.count) / Double(wishes.count))
            }
            .buttonStyle(.pressable).accessibilityIdentifier("open-wishlist")
            if model.catalog?.knowsArtwork == true || !picks.isEmpty {
                NavigationLink(value: Route.picks) {
                    ListRow(name: "Art picks", detail: picks.isEmpty ? "Artwork you save, or choose blind" : "\(plural(picks.count, "artwork"))", cards: first(picks.filter { !$0.isSecret }.map(\.cardID)), empty: "heart.fill", progress: nil)
                }
                .buttonStyle(.pressable).accessibilityIdentifier("open-picks")
            }
            ForEach(lists) { l in
                let cards = l.cards(in: model.catalog, scope: model.scope, holdings: holdings)
                let have = cards.filter { owned[$0.id] != nil }.count
                NavigationLink(value: Screen.list(l)) {
                    ListRow(name: l.name, detail: cards.isEmpty ? l.kind.title : "\(have) of \(cardCount(cards.count)) collected", cards: Array(cards.prefix(3)), empty: "list.bullet",
                            progress: cards.isEmpty ? nil : Double(have) / Double(cards.count), menu: true)
                }
                .buttonStyle(.pressable)
                .overlay(alignment: .trailing) {
                    Menu { Button("Delete…", systemImage: "trash", role: .destructive) { deleting = l } } label: { Image(systemName: "ellipsis").foregroundStyle(Color.secondary).hitTarget() }
                        .padding(.trailing, 6).accessibilityLabel("Options for \(l.name)")
                }
            }
            Button { creating = true } label: { Label("New list", systemImage: "plus") }.buttonStyle(.softPill).padding(.top, 4)
            if lists.isEmpty { Note("Keep cards together your way: trades, favorites, or everything by one artist.") }
        }
        .navigationTitle("Lists").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button { creating = true } label: { Label("Create List", systemImage: "plus") }.accessibilityIdentifier("create-list") }
        .sheet(isPresented: $creating) { NewListSheet() }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { l in
            Button("Delete list", role: .destructive) { withAnimation { context.delete(l) } }
        } message: { _ in Text("The cards stay in your collection and binders.") }
    }

    private func first(_ ids: [String]) -> [Card] { model.catalog?.cards(ids: Array(ids.prefix(3))) ?? [] }
}

/// One list, whatever kind it is: a few of its cards, its name, and how far along it is.
struct ListRow: View {
    let name: String
    let detail: String
    let cards: [Card]
    let empty: String
    let progress: Double?
    /// Leaves room for the menu that lies over the end of the row.
    var menu = false
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        HStack(spacing: 14) {
            if !typeSize.isAccessibilitySize {
                Group { if cards.isEmpty { PocketFan(symbol: empty, width: 34) } else { CardFan(cards: cards, width: 40) } }.frame(width: 84, height: 62)
            }
            VStack(alignment: .leading, spacing: 4) {
                Lettering(name, .row).lineLimit(2).multilineTextAlignment(.leading)
                Text(detail).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                if let progress { ProgressTrack(value: progress, height: 5).padding(.top, 2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if menu { Color.clear.frame(width: 26, height: 1) } else { ChevronMark() }
        }
        .surface(padding: 12).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

extension ListKind {
    var title: String {
        switch self { case .manual: "Picked by you"; case .species: "One Pokémon"; case .illustrator: "One illustrator"; case .language: "Your cards in one language"; case .masterSet: "Master set" }
    }
}

extension UserList {
    /// The cards a list holds now. Rule lists follow the catalog and your collection.
    @MainActor func cards(in catalog: CatalogStore?, scope: LanguageScope, holdings: [Holding]) -> [Card] {
        guard let c = catalog else { return [] }
        switch kind {
        case .manual, .masterSet: return c.cards(ids: cardIDs)
        case .species: return Int(parameter).map { c.cards(species: $0, scope: scope) } ?? []
        case .illustrator: return c.cards(artist: parameter, scope: scope)
        case .language: return c.cards(ids: holdings.map(\.cardID)).filter { $0.language.rawValue == parameter }   // your cards in that language
        }
    }
}

struct NewListSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @State private var name = ""
    @State private var kind = ListKind.manual
    @State private var parameter = ""

    private struct Choice: Identifiable { let kind: ListKind, title: String, detail: String, symbol: String, energy: Energy; var id: String { kind.rawValue } }
    private var choices: [Choice] {
        var out = [Choice(kind: .manual, title: "Cards I pick", detail: "You add each card from its page.", symbol: "hand.tap.fill", energy: .fire)]
        if app.gates.isOpen(.pokedex) { out.append(Choice(kind: .species, title: "One Pokémon", detail: "Every card of it, new ones included.", symbol: "pawprint.fill", energy: .grass)) }
        if app.gates.isOpen(.catalog) {
            out.append(Choice(kind: .illustrator, title: "One illustrator", detail: "Everything by them, new cards included.", symbol: "paintbrush.pointed.fill", energy: .psychic))
            out.append(Choice(kind: .language, title: "One language", detail: "The cards of your collection in that language.", symbol: "character.book.closed.fill", energy: .water))
        }
        return out
    }
    var body: some View {
        PaperNavigationStack {
            PageColumn(spacing: 26) {
                NameField(prompt: "Trades, favorites, …", text: $name)
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "What it holds", subtitle: choices.first { $0.kind == kind }?.detail)
                    TilePairs(items: choices) { c in
                        Button { withAnimation(.snappy(duration: 0.22)) { kind = c.kind } } label: { SymbolTile(title: c.title, symbol: c.symbol, energy: c.energy, chosen: kind == c.kind) }
                            .buttonStyle(.pressable).accessibilityHint(c.detail).accessibilityAddTraits(kind == c.kind ? .isSelected : []).accessibilityIdentifier("list-\(c.kind.rawValue)")
                    }
                    switch kind {
                    case .species:
                        RowPanel { NavigationLink { SpeciesChooser(dex: $parameter) } label: { RowLabel(title: "Pokémon", value: Int(parameter).flatMap { app.catalog?.species($0)?.nameEN } ?? "Choose") }.buttonStyle(.plain) }
                    case .illustrator:
                        RowPanel { NavigationLink { ArtistChooser(artistID: $parameter) } label: { RowLabel(title: "Illustrator", value: parameter.isEmpty ? "Choose" : app.catalog?.artist(parameter)?.name ?? parameter) }.buttonStyle(.plain) }
                    case .language: SegmentBar(selection: $parameter, segments: [Segment(value: "en", title: "English"), Segment(value: "ja", title: "Japanese")])
                    default: EmptyView()
                    }
                }
            }
            .onChange(of: kind) { parameter = kind == .language ? "en" : "" }
            .navigationTitle("New list").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { context.insert(UserList(name: name.isEmpty ? "Untitled list" : name, kind: kind, parameter: parameter)); dismiss() }
                        .disabled(kind != .manual && parameter.isEmpty)
                }
            }
        }
    }
}

struct ListDetailView: View {
    let list: UserList
    @Query private var holdings: [Holding]
    @Environment(AppModel.self) private var app
    @State private var renaming = false
    @State private var newName = ""
    var body: some View {
        let cards = list.cards(in: app.catalog, scope: app.scope, holdings: holdings)
        let owned = holdings.countByCard
        PageColumn(light: app.catalog.flatMap { c in cards.first.map { PageLight.card($0, c, height: 380) } }) {
            if cards.isEmpty {
                EmptyStateView(symbol: "list.bullet", title: "Nothing here yet", message: list.kind == .manual ? "Open a card and choose List to put it here." : "No cards match this list in the chosen language.",
                               action: list.kind == .manual ? "Find a card" : nil) { app.open(.search) }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Lettering(list.name, .title).lineLimit(3).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader).pageHeading()
                    ProgressRow(title: list.kind.title, have: cards.filter { owned[$0.id] != nil }.count, total: cards.count)
                }
                FilteredCards(cards: cards, scoped: list.kind == .species || list.kind == .illustrator)
            }
        }
        .pageTitle(list.name)
        .toolbar {
            Button { newName = list.name; renaming = true } label: { Image(systemName: "pencil") }.accessibilityLabel("Rename list")
            GridMenu(album: true)
        }
        .alert("Rename list", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Save") { if !newName.isEmpty { list.name = newName } }
            Button("Cancel", role: .cancel) {}
        }
    }
}

struct AddToListSheet: View {
    let cardID: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.theme) private var theme
    @Query(filter: #Predicate<UserList> { $0.kindRaw == "manual" }, sort: \UserList.createdAt, order: .reverse) private var lists: [UserList]
    @State private var naming = false
    @State private var name = ""
    @State private var changes = 0
    var body: some View {
        PaperNavigationStack {
            PageColumn(spacing: 18) {
                if lists.isEmpty { Note("You have no lists yet. Start one with this card.") }
                else {
                    RowPanel {
                        ForEach(lists) { l in
                            let on = l.cardIDs.contains(cardID)
                            Button {
                                if on { l.cardIDs.removeAll { $0 == cardID } } else { l.cardIDs.append(cardID) }
                                changes += 1
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(l.name).font(.body.weight(.medium)).foregroundStyle(.primary)
                                        Text(cardCount(l.cardIDs.count)).font(.footnote).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(on ? theme.accent : Color.primary.opacity(0.22))
                                }
                                .padding(.horizontal, 16).padding(.vertical, 9).frame(minHeight: 54).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
                            if l != lists.last { RowDivider(inset: 16) }
                        }
                    }
                }
                Button { name = ""; naming = true } label: { Label("New list with this card", systemImage: "plus") }.buttonStyle(.softPill)
            }
            .navigationTitle("Lists").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .alert("New list", isPresented: $naming) {
                TextField("Name", text: $name)
                Button("Create") { let l = UserList(name: name.isEmpty ? "Untitled list" : name, kind: .manual); l.cardIDs = [cardID]; context.insert(l); changes += 1 }
                Button("Cancel", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
        .sensoryFeedback(.selection, trigger: changes)
    }
}

// MARK: Wishlist

struct WishlistView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Query(sort: \WishlistEntry.priority) private var entries: [WishlistEntry]
    @State private var stateFilter = "wanted"
    @State private var language = "all"
    @State private var kind = "all"
    @State private var binderMade: Binder?

    var body: some View {
        let shown = entries.filter {
            (stateFilter == "all" || $0.stateRaw == stateFilter) && (kind == "all" || $0.kindRaw == kind)
                && (language == "all" || $0.languageLimit == language || (app.catalog?.card($0.cardID ?? "")?.language.rawValue == language))
        }
        PageColumn(spacing: 20) {
            if entries.isEmpty {
                EmptyStateView(symbol: "star.fill", title: "Nothing on your wishlist", message: "Open a card and tap Wishlist. Ask for that exact printing, or any printing of its artwork.", action: "Find a card") {
                    app.open(.search)
                }
            } else {
                SegmentBar(selection: $stateFilter, segments: [Segment(value: "wanted", title: "Wanted"), Segment(value: "fulfilled", title: "Found"), Segment(value: "all", title: "All")])
                if shown.isEmpty {
                    EmptyStateView(symbol: "star.fill", title: stateFilter == "fulfilled" ? "None found yet" : "Nothing here", message: "No entry matches these filters.",
                                   action: "Show everything") { stateFilter = "all"; language = "all"; kind = "all" }
                } else {
                    RowPanel(long: true) {
                        ForEach(shown) { w in
                            NavigationLink(value: Screen.wish(w)) { WishRow(entry: w) }.buttonStyle(.plain)
                                .contextMenu { Button("Remove from wishlist", systemImage: "trash", role: .destructive) { context.delete(w) } }
                            if w != shown.last { RowDivider(inset: 74) }
                        }
                    }
                }
                if entries.contains(where: { $0.state == .wanted }) {
                    VStack(spacing: 10) {
                        Button { makeBinder() } label: { Label("Create wishlist binder", systemImage: "book.closed.fill") }.buttonStyle(.softPill)
                        if let binderMade { MadeNote(text: "Created “Wishlist”", binder: binderMade) }
                    }
                    .animation(.snappy, value: binderMade)
                }
            }
            Note("Pocket Archive does not watch listings or send price alerts. Marketplace buttons on card pages open searches.")
        }
        .navigationTitle("Wishlist").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Picker("Language", selection: $language) { Text("Any language").tag("all"); Text("English").tag("en"); Text("Japanese").tag("ja") }
                Picker("Target", selection: $kind) { Text("Any target").tag("all"); Text("Exact printing").tag("printing"); Text("Any printing of an artwork").tag("artwork") }
            } label: { Image(systemName: language == "all" && kind == "all" ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") }
            .accessibilityLabel("Filter")
        }
        .accessibilityIdentifier("wishlist")
    }

    private func makeBinder() {
        let b = Binder(name: "Wishlist", mode: .custom)
        let refs = entries.filter { $0.state == .wanted }.compactMap { w in w.cardID.map { PocketRef(kind: w.kind == .artwork ? .artwork : .printing, cardID: $0, variantID: w.variantID, paintingID: w.paintingID) } }
        b.layout = BinderEngine.build(refs: refs)
        b.source = BinderSource(kind: .wishlist, parameter: "", languages: [])
        context.insert(b); binderMade = b
    }
}

struct WishRow: View {
    let entry: WishlistEntry
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    var body: some View {
        let card = entry.cardID.flatMap { app.catalog?.card($0) }
        HStack(spacing: 13) {
            Group {
                if let card { CardPicture(card: card, maxPixel: 160) } else { CardShape().fill(theme.well).aspectRatio(63.0 / 88.0, contentMode: .fit) }
            }
            .frame(width: 45)
            VStack(alignment: .leading, spacing: 3) {
                Lettering(card?.title ?? entry.displayName, .row).lineLimit(2).multilineTextAlignment(.leading)
                Text(target(card))
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading).lineLimit(2)
                if entry.state == .fulfilled { Label("Found", systemImage: "checkmark.circle.fill").font(.footnote.weight(.semibold)).foregroundStyle(theme.goldText) }
                else { PriorityStars(priority: entry.priority) }
            }
            Spacer(minLength: 6)
            if let p = entry.targetPrice { Text(p.formatted(.currency(code: entry.currency).precision(.fractionLength(0...2)))).font(.subheadline.weight(.semibold).monospacedDigit()).fixedSize() }
            ChevronMark()
        }
        .padding(.horizontal, 16).padding(.vertical, 10).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func target(_ card: Card?) -> String {
        if entry.kind == .artwork {
            let language = entry.languageLimit.flatMap { CatalogLanguage(rawValue: $0) }
            return language.map { "Any \($0.label) printing of this artwork" } ?? "Any printing of this artwork"
        }
        guard let card, let set = app.catalog?.set(card.setID) else { return "This printing" }
        return set.englishName
    }
}

struct WishEditor: View {
    @Bindable var entry: WishlistEntry
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Form {
            Section { FormCardHeader(card: entry.cardID.flatMap { app.catalog?.card($0) }, fallback: entry.displayName) }
            Section {
                if entry.kind == .printing, let id = entry.cardID {
                    Picker("Version", selection: $entry.variantID) {
                        Text("Any version").tag(String?.none)
                        ForEach(app.catalog?.variants(card: id) ?? []) { Text($0.name).tag(Optional($0.variantID)) }
                    }
                } else {
                    Picker("Language", selection: $entry.languageLimit) { Text("Any").tag(String?.none); Text("English").tag(Optional("en")); Text("Japanese").tag(Optional("ja")) }
                }
            } header: { Text("Looking for") } footer: { Text(entry.kind == .artwork ? "Any printing of this artwork counts." : "Only this exact printing counts.") }
            .listRowBackground(theme.surface)
            Section("Details") {
                Picker("Condition at least", selection: $entry.minConditionRaw) { ForEach(CardCondition.allCases) { Text($0.title).tag($0.rawValue) } }
                Stepper("Copies: \(entry.quantity)", value: $entry.quantity, in: 1...99)
                Picker("Priority", selection: $entry.priority) { Text("High").tag(1); Text("Medium").tag(2); Text("Low").tag(3) }
                LabeledContent("Top price") { TextField("No limit", value: $entry.targetPrice, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                LabeledContent("Currency") { TextField("USD", text: $entry.currency).multilineTextAlignment(.trailing).textInputAutocapitalization(.characters) }
                TextField("Notes", text: $entry.notes, axis: .vertical)
            }
            .listRowBackground(theme.surface)
            Section {
                Button(entry.state == .wanted ? "Mark as found" : "Mark as wanted again") {
                    entry.setState(entry.state == .wanted ? .fulfilled : .wanted, note: "Changed manually")
                }
                ForEach(entry.history, id: \.self) { h in
                    LabeledContent(h.state == WishState.fulfilled.rawValue ? "Found" : "Wanted") {
                        VStack(alignment: .trailing) { Text(h.date.formatted(date: .abbreviated, time: .shortened)); Text(h.note).font(.footnote) }
                    }
                }
                Button("Remove from wishlist", role: .destructive) { dismiss(); context.delete(entry) }
            }
            .listRowBackground(theme.surface)
        }
        .tint(theme.accent)
        .navigationTitle("Wishlist target").navigationBarTitleDisplayMode(.inline)
        .toolbar { if let id = entry.cardID { NavigationLink("Open card", value: Route.card(id)) } }
    }
}
