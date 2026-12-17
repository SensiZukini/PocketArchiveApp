import SwiftUI
import SwiftData

struct ListsTab: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.listsPath) {
            ListsHome().routeDestinations()
        }
    }
}

struct ListsHome: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \UserList.createdAt, order: .reverse) private var lists: [UserList]
    @Query(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }) private var wanted: [WishlistEntry]
    @State private var creating = false

    var body: some View {
        List {
            Section {
                NavigationLink(value: Route.wishlist) {
                    Label("Wishlist (\(wanted.count) wanted)", systemImage: "star").frame(minHeight: 44)
                }
                .accessibilityIdentifier("open-wishlist")
            }
            Section("Your lists") {
                if lists.isEmpty { Text("No lists yet.").foregroundStyle(.secondary) }
                ForEach(lists) { l in
                    NavigationLink { ListDetailView(list: l) } label: {
                        VStack(alignment: .leading) {
                            Text(l.name).font(.cardTitle)
                            Text(l.kind.rawValue.capitalized).font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(minHeight: 44)
                    }
                }
                .onDelete { $0.map { lists[$0] }.forEach { context.delete($0) } }
            }
        }
        .navigationTitle("Lists")
        .toolbar { Button { creating = true } label: { Label("Create List", systemImage: "plus") }.accessibilityIdentifier("create-list") }
        .sheet(isPresented: $creating) { NewListSheet() }
    }
}

struct NewListSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @State private var name = ""
    @State private var kind = ListKind.manual
    @State private var parameter = ""
    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                Picker("Type", selection: $kind) {
                    Text("Manual").tag(ListKind.manual)
                    if app.gates.isOpen(.pokedex) { Text("By species").tag(ListKind.species) }
                    if app.gates.isOpen(.catalog) {
                        Text("By illustrator").tag(ListKind.illustrator)
                        Text("By language").tag(ListKind.language)
                    }
                }
                switch kind {
                case .species: TextField("National Dex number", text: $parameter).keyboardType(.numberPad)
                case .illustrator: TextField("Illustrator id (e.g. mitsuhiro-arita)", text: $parameter).textInputAutocapitalization(.never)
                case .language: Picker("Language", selection: $parameter) { Text("English").tag("en"); Text("Japanese").tag("ja") }
                default: EmptyView()
                }
            }
            .navigationTitle("Create List")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { context.insert(UserList(name: name.isEmpty ? "Untitled list" : name, kind: kind, parameter: parameter)); dismiss() }
                }
            }
        }
    }
}

struct ListDetailView: View {
    let list: UserList
    @Query private var holdings: [Holding]
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    var body: some View {
        let cards = resolve()
        ScrollView {
            if let catalog = app.catalog {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: theme.density.gridMin))], spacing: theme.density.spacing) {
                    ForEach(cards) { c in NavigationLink(value: Route.card(c.id)) { CardTile(card: c, catalog: catalog) }.buttonStyle(.plain) }
                }
                .padding(16)
            }
            if cards.isEmpty { EmptyStateView(symbol: "list.bullet", title: "Nothing here yet", message: list.kind == .manual ? "Add cards from any card page." : "No cards match this rule.") }
        }
        .navigationTitle(list.name)
    }
    func resolve() -> [Card] {
        guard let c = app.catalog else { return [] }
        switch list.kind {
        case .manual, .masterSet: return c.cards(ids: list.cardIDs)
        case .species: return Int(list.parameter).map { c.cards(species: $0, scope: app.scope) } ?? []
        case .illustrator: return c.cards(artist: list.parameter, scope: app.scope)
        case .language: return c.cards(ids: holdings.map(\.cardID)).filter { $0.language.rawValue == list.parameter }   // your cards in that language
        }
    }
}

struct AddToListSheet: View {
    let cardID: String
    @Environment(\.dismiss) private var dismiss
    @Query(filter: #Predicate<UserList> { $0.kindRaw == "manual" }) private var lists: [UserList]
    var body: some View {
        NavigationStack {
            List {
                if lists.isEmpty { Text("Create a manual list first in the Lists tab.").foregroundStyle(.secondary) }
                ForEach(lists) { l in
                    Button(l.name) { if !l.cardIDs.contains(cardID) { l.cardIDs.append(cardID) }; dismiss() }.frame(minHeight: 44)
                }
            }
            .navigationTitle("Add to list")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

struct WishlistView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Query(sort: \WishlistEntry.priority) private var entries: [WishlistEntry]
    @State private var stateFilter = "wanted"
    @State private var language = "all"
    @State private var kind = "all"
    @State private var binderMade = false

    var body: some View {
        let shown = entries.filter {
            (stateFilter == "all" || $0.stateRaw == stateFilter) && (kind == "all" || $0.kindRaw == kind)
                && (language == "all" || $0.languageLimit == language || (app.catalog?.card($0.cardID ?? "")?.language.rawValue == language))
        }
        List {
            Section {
                Picker("State", selection: $stateFilter) { Text("Wanted").tag("wanted"); Text("Fulfilled").tag("fulfilled"); Text("All").tag("all") }.pickerStyle(.segmented)
                Picker("Language", selection: $language) { Text("Any").tag("all"); Text("EN").tag("en"); Text("JP").tag("ja") }.pickerStyle(.segmented)
                Picker("Target", selection: $kind) { Text("All").tag("all"); Text("Exact printing").tag("printing"); Text("Any printing of artwork").tag("artwork") }
                Text("Pocket Archive does not watch listings or send price alerts. Marketplace buttons on card pages open searches.").font(.caption2).foregroundStyle(.secondary)
            }
            Section {
                if shown.isEmpty { Text("Nothing here.").foregroundStyle(.secondary) }
                ForEach(shown) { w in NavigationLink { WishEditor(entry: w) } label: { WishRow(entry: w) } }
                    .onDelete { $0.map { shown[$0] }.forEach { context.delete($0) } }
            }
            Section {
                Button("Create wishlist binder") {
                    let b = Binder(name: "Wishlist", mode: .custom)
                    let refs = entries.filter { $0.state == .wanted }.compactMap { w in w.cardID.map { PocketRef(kind: w.kind == .artwork ? .artwork : .printing, cardID: $0, variantID: w.variantID, paintingID: w.paintingID) } }
                    b.layout = BinderEngine.build(refs: refs)
                    b.source = BinderSource(kind: .wishlist, parameter: "", languages: [])
                    context.insert(b); binderMade = true
                }
                if binderMade { Label("Created in Binders", systemImage: "checkmark").font(.caption) }
            }
        }
        .navigationTitle("Wishlist")
        .accessibilityIdentifier("wishlist")
    }
}

struct WishRow: View {
    let entry: WishlistEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Image(systemName: entry.state == .fulfilled ? "checkmark.circle.fill" : "star").accessibilityHidden(true)
                Text(entry.displayName).font(.callout.weight(.medium))
            }
            Text([entry.kind == .artwork ? "Any printing of artwork" : "Exact printing", entry.variantID, entry.languageLimit?.uppercased(),
                  "P\(entry.priority)", entry.state.rawValue.capitalized].compactMap { $0 }.joined(separator: " · "))
                .font(.caption2).foregroundStyle(.secondary)
        }
        .frame(minHeight: 44)
    }
}

struct WishEditor: View {
    @Bindable var entry: WishlistEntry
    @Environment(AppModel.self) private var app
    var body: some View {
        Form {
            Section("Target") {
                Text(entry.displayName)
                if entry.kind == .printing, let id = entry.cardID {
                    Picker("Exact variant", selection: $entry.variantID) {
                        Text("Any variant of this printing").tag(String?.none)
                        ForEach(app.catalog?.variants(card: id) ?? []) { Text($0.name).tag(Optional($0.variantID)) }
                    }
                } else {
                    Picker("Language", selection: $entry.languageLimit) { Text("Any").tag(String?.none); Text("English").tag(Optional("en")); Text("Japanese").tag(Optional("ja")) }
                }
            }
            Section("Details") {
                Picker("Minimum condition", selection: $entry.minConditionRaw) { ForEach(CardCondition.allCases) { Text($0.rawValue).tag($0.rawValue) } }
                Stepper("Quantity: \(entry.quantity)", value: $entry.quantity, in: 1...99)
                Picker("Priority", selection: $entry.priority) { Text("High").tag(1); Text("Medium").tag(2); Text("Low").tag(3) }
                TextField("Target price", value: $entry.targetPrice, format: .number).keyboardType(.decimalPad)
                TextField("Currency", text: $entry.currency)
                TextField("Notes", text: $entry.notes, axis: .vertical)
            }
            Section("Fulfillment") {
                Button(entry.state == .wanted ? "Mark fulfilled" : "Mark wanted again") {
                    entry.setState(entry.state == .wanted ? .fulfilled : .wanted, note: "Changed manually")
                }
                ForEach(entry.history, id: \.self) { h in
                    Text("\(h.date.formatted(date: .abbreviated, time: .shortened)): \(h.state) – \(h.note)").font(.caption)
                }
            }
        }
        .navigationTitle("Wishlist target")
    }
}
