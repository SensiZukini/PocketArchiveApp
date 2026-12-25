import SwiftUI
import SwiftData

/// Everything you keep apart from the collection, side by side as equals: the wishlist, your art picks, your own lists.
struct ListsHome: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \UserList.createdAt, order: .reverse) private var lists: [UserList]
    @Query(sort: WishlistEntry.order) private var wishes: [WishlistEntry]
    @Query(filter: #Predicate<ArtPick> { $0.stateRaw == "saved" }, sort: \ArtPick.decidedAt, order: .reverse) private var picks: [ArtPick]
    @Query private var holdings: [Holding]
    @State private var creating = false
    @State private var editing: UserList?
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
                    Menu {
                        Button(l.holdsCards ? "Edit list" : "Rename", systemImage: "pencil") { editing = l }
                        Button("Delete…", systemImage: "trash", role: .destructive) { deleting = l }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(.quiet).hitTarget() }
                    .padding(.trailing, 6).accessibilityLabel("Options for \(l.name)")
                }
            }
            Button { creating = true } label: { Label("New list", systemImage: "plus") }.buttonStyle(.softPill).padding(.top, 4)
            if lists.isEmpty { Note("Keep cards together your way: trades, favorites, or everything by one artist.") }
        }
        .navigationTitle("Lists").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button { creating = true } label: { Label("Create List", systemImage: "plus") }.accessibilityIdentifier("create-list") }
        .sheet(isPresented: $creating) { NewListSheet { model.open($0) } }
        .sheet(item: $editing) { EditListSheet(list: $0) }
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
                Text(detail).font(.footnote).foregroundStyle(.quiet).multilineTextAlignment(.leading)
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
    /// Hears of the list once it is there.
    var created: (UserList) -> Void = { _ in }
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @State private var name = ""
    @State private var kind = ListKind.manual
    @State private var parameter = ""

    private struct Choice: Identifiable { let kind: ListKind, title: String, detail: String, symbol: String, energy: Energy; var id: String { kind.rawValue } }
    private var choices: [Choice] {
        var out = [Choice(kind: .manual, title: "Cards I pick", detail: "Search for them, or add each from its page.", symbol: "hand.tap.fill", energy: .fire)]
        if app.gates.isOpen(.pokedex) { out.append(Choice(kind: .species, title: "One Pokémon", detail: "Every card of it, new ones included.", symbol: "pawprint.fill", energy: .grass)) }
        if app.gates.isOpen(.catalog) {
            out.append(Choice(kind: .illustrator, title: "One illustrator", detail: "Everything by them, new cards included.", symbol: "paintbrush.pointed.fill", energy: .psychic))
            out.append(Choice(kind: .language, title: "One language", detail: "The cards of your collection in that language.", symbol: "character.book.closed.fill", energy: .water))
        }
        return out
    }
    /// What a list that follows a rule is called if you don't name it.
    private var usual: String? {
        switch kind {
        case .species: Int(parameter).flatMap { app.catalog?.species($0)?.nameEN }
        case .illustrator: app.catalog?.artist(parameter)?.name
        case .language: parameter == "ja" ? "Japanese cards" : "English cards"
        case .manual, .masterSet: nil
        }
    }
    var body: some View {
        PaperNavigationStack {
            PageColumn(spacing: 26) {
                NameField(prompt: usual ?? "Trades, favorites, …", text: $name)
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
                    Button("Create") {
                        let l = UserList(name: name.isEmpty ? usual ?? "Untitled list" : name, kind: kind, parameter: parameter)
                        context.insert(l); dismiss(); created(l)
                    }
                    .disabled(kind != .manual && parameter.isEmpty)
                }
            }
        }
    }
}

/// One list: how far along it is, its cards, and what you can make of them.
struct ListDetailView: View {
    let list: UserList
    @Query private var holdings: [Holding]
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    @State private var editing = false
    @State private var deleting = false
    @State private var composing: BinderSeed?

    var body: some View {
        let cards = list.cards(in: app.catalog, scope: app.scope, holdings: holdings)
        let owned = holdings.countByCard, canAdd = list.holdsCards && app.gates.isOpen(.catalog)
        let unknown = list.holdsCards && app.catalog != nil ? Set(list.cardIDs).count - cards.count : 0
        PageColumn(light: app.catalog.flatMap { c in cards.first.map { PageLight.card($0, c, height: 380) } }) {
            VStack(alignment: .leading, spacing: 12) {
                Lettering(list.name, .title).lineLimit(3).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader).pageHeading()
                if !cards.isEmpty { ProgressRow(title: list.kind.title, have: cards.filter { owned[$0.id] != nil }.count, total: cards.count) }
            }
            if cards.isEmpty {
                EmptyStateView(symbol: "list.bullet", title: "Nothing here yet", message: list.holdsCards ? "Search for the cards you want here, or open any card and choose List." : "No cards match this list in the chosen language.",
                               action: canAdd ? "Add cards" : nil) { adding = true }
            } else {
                FilteredCards(cards: cards, scoped: list.kind == .species || list.kind == .illustrator)
            }
            if unknown > 0 { Note("\(plural(unknown, "card")) of this list \(unknown == 1 ? "isn't" : "aren't") in the installed catalog. \(unknown == 1 ? "It stays" : "They stay") on the list.") }
        }
        .pageTitle(list.name)
        .toolbar {
            if canAdd { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add cards").accessibilityIdentifier("list-add") }
            Menu {
                Button(list.holdsCards ? "Edit list" : "Rename", systemImage: "pencil") { editing = true }
                if !cards.isEmpty {
                    Section {
                        Button("Design a spread", systemImage: "book.pages") { composing = BinderSeed(title: list.name, cards: Array(cards.prefix(400))) }
                        Button("Make a binder", systemImage: "book.closed") { makeBinder(cards) }
                    }
                }
                Section { Button("Delete list…", systemImage: "trash", role: .destructive) { deleting = true } }
            } label: { Image(systemName: "ellipsis.circle") }
            .accessibilityLabel("More").accessibilityIdentifier("list-menu")
            GridMenu(album: true)
        }
        .sheet(isPresented: $adding) { CardPickerSheet(.list(list)) }
        .sheet(isPresented: $editing) { EditListSheet(list: list) }
        .spreadComposer($composing)
        .confirmationDialog("Delete “\(list.name)”?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete list", role: .destructive) { context.delete(list, leaving: dismiss) }
        } message: { Text("The cards stay in your collection and binders.") }
    }

    /// A pocket for each card, in the order of the list. Any version of a card fills its pocket.
    private func makeBinder(_ cards: [Card]) {
        let b = Binder(name: list.name.free(among: (try? context.fetch(FetchDescriptor<Binder>()))?.map(\.name) ?? []), mode: .custom)
        b.layout = BinderEngine.build(refs: cards.map { PocketRef(kind: .printing, cardID: $0.id) })
        let languages = app.scope.languages.map(\.rawValue)
        if list.kind == .species { b.source = BinderSource(kind: .species, parameter: list.parameter, languages: languages) }
        if list.kind == .illustrator { b.source = BinderSource(kind: .artist, parameter: list.parameter, languages: languages) }
        context.insert(b)
        app.made = Made(text: "Created the binder “\(b.name)”", binder: b)
    }
}

/// A list's name, and for one that holds cards of its own their order: drag a card to its place, or take it off the list.
/// Nothing is changed before “Save”.
struct EditListSheet: View {
    let list: UserList
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var ids: [String]
    @State private var mode = EditMode.active

    init(list: UserList) {
        self.list = list
        var seen = Set<String>()
        _name = State(initialValue: list.name); _ids = State(initialValue: list.holdsCards ? list.cardIDs.filter { seen.insert($0).inserted } : [])
    }

    var body: some View {
        let before = list.holdsCards ? list.cardIDs : []
        PaperNavigationStack {
            List {
                Section("Name") { TextField("Name", text: $name).submitLabel(.done).accessibilityIdentifier("list-name") }.listRowBackground(theme.surface)
                if !ids.isEmpty {
                    Section {
                        ForEach(ids, id: \.self) { id in row(id) }
                            .onMove { ids.move(fromOffsets: $0, toOffset: $1) }
                            .onDelete { ids.remove(atOffsets: $0) }
                    } header: {
                        HStack {
                            Text(cardCount(ids.count))
                            Spacer()
                            Menu {
                                Button("By set and number") { sort(app.catalog?.shelfPlaces(ids) ?? [:]) }
                                Button("By name") { sort(Dictionary((app.catalog?.cards(ids: ids) ?? []).map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })) }
                                Button("The other way round") { withAnimation { ids.reverse() } }
                            } label: { MenuPill(title: "Sort") }
                            .textCase(nil).accessibilityIdentifier("list-sort")
                        }
                    }
                    .listRowBackground(theme.surface)
                }
            }
            .environment(\.editMode, $mode)
            .tint(theme.accent)
            .navigationTitle(list.holdsCards ? "Edit list" : "Rename list").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save(); dismiss() }.accessibilityIdentifier("list-save") }
            }
        }
        .interactiveDismissDisabled(ids != before || name != list.name)
        .presentationDetents(list.holdsCards ? [.large] : [.medium])
    }

    private func row(_ id: String) -> some View {
        let card = app.catalog?.card(id)
        return HStack(spacing: 12) {
            Group { if let card { CardPicture(card: card, maxPixel: 120) } else { CardShape().fill(theme.well).aspectRatio(63.0 / 88.0, contentMode: .fit) } }.frame(width: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(card?.title ?? id).font(.body.weight(.medium)).lineLimit(2)
                Text(card.map { c in [app.catalog?.set(c.setID)?.englishName, c.number].compactMap { $0 }.joined(separator: " · ") } ?? "Not in the installed catalog").font(.footnote).foregroundStyle(.quiet).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine).accessibilityIdentifier("list-row-\(id)")
    }

    private func sort(_ keys: [String: String]) { withAnimation { ids = UserList.sorted(ids, by: keys) } }
    private func save() {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !n.isEmpty && n != list.name { list.name = n }
        if list.holdsCards && ids != list.cardIDs { list.cardIDs = ids }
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
                                        Text(cardCount(l.cardIDs.count)).font(.footnote).foregroundStyle(.quiet)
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
