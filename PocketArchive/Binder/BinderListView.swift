import SwiftUI
import SwiftData

struct BindersTab: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.bindersPath) {
            BinderListView().routeDestinations()
        }
    }
}

struct BinderListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \Binder.updatedAt, order: .reverse) private var binders: [Binder]
    @State private var creating = false

    var body: some View {
        List {
            if binders.isEmpty {
                EmptyStateView(symbol: "book.closed", title: "No binders yet",
                               message: "A binder is an arrangement only: pockets point at cards and never add or remove anything from your collection.")
                    .listRowBackground(Color.clear)
            }
            ForEach(binders) { b in
                NavigationLink { BinderEditorView(binder: b).screenBackground() } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.name).font(.cardTitle)
                        let l = b.layout
                        Text("\(b.mode.title) · \(plural(l.pages.count, "page")) · \(cardCount(l.placedRefs.count))\(l.tray.isEmpty ? "" : " · \(l.tray.count) unplaced")")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(minHeight: 44)
                }
            }
            .onDelete { idx in idx.map { binders[$0] }.forEach { context.delete($0) } }
        }
        .navigationTitle("Binders")
        .toolbar {
            Button { creating = true } label: { Label("New binder", systemImage: "plus") }.accessibilityIdentifier("new-binder")
        }
        .sheet(isPresented: $creating) { NewBinderSheet() }
        .accessibilityIdentifier("binder-list")
    }
}

struct NewBinderSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var holdings: [Holding]
    @Query(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }) private var wishes: [WishlistEntry]
    @State private var name = "My binder"
    @State private var template = BinderTemplate.blank
    @State private var mode = BinderMode.custom
    @State private var columns = 3
    @State private var rows = 3
    @State private var dex = ""
    @State private var param = ""

    var body: some View {
        PaperNavigationStack {
            Form {
                TextField("Name", text: $name)
                Picker("Start from", selection: $template) { ForEach(BinderTemplate.visible(model.gates)) { Text($0.title).tag($0) } }
                if template == .pokemonArtwork || template == .masterSet || template == .cameo {
                    TextField(template == .cameo ? "Dex number of the cameo Pokémon" : "National Dex number", text: $dex).keyboardType(.numberPad)
                }
                if template == .artist {
                    Picker("Artist", selection: $param) {
                        Text("Choose").tag("")
                        ForEach(model.catalog?.artistDirectory(scope: model.scope) ?? []) { Text($0.name).tag($0.id) }
                    }
                }
                if template == .connecting {
                    Picker("Connecting group", selection: $param) {
                        Text("All connecting cards").tag("")
                        ForEach(model.catalog?.pieceGroups(scope: model.scope) ?? []) { g in
                            Text(model.catalog?.card(g.cardIDs.first ?? "")?.title ?? g.id).tag(g.id)
                        }
                    }
                }
                Picker("Mode", selection: $mode) { ForEach(BinderMode.allCases) { Text($0.title).tag($0) } }
                Stepper("Columns: \(columns)", value: $columns, in: 1...4)
                Stepper("Rows: \(rows)", value: $rows, in: 1...4)
                Section { Text("Preview: \(previewCount) pockets will be filled.").font(.caption) }
            }
            .navigationTitle("New binder")
            .onChange(of: template) {
                param = ""
                if template == .pokemonArtwork { mode = .artwork } else if template == .masterSet || template == .artist || template == .cameo || template == .connecting { mode = .printing }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Create") { create(); dismiss() }.accessibilityIdentifier("create-binder") }
            }
        }
    }

    var cards: [Card] {
        guard let c = model.catalog else { return [] }
        switch template {
        case .pokemonArtwork, .masterSet: return Int(dex).map { c.cards(species: $0, scope: model.scope) } ?? []
        case .wishlist: return c.cards(ids: wishes.compactMap(\.cardID))
        case .artist: return param.isEmpty ? [] : c.cards(artist: param, scope: model.scope)
        case .cameo: return Int(dex).map { c.cameoCards(dex: $0, scope: model.scope) } ?? []
        case .connecting:
            let groups = c.pieceGroups(scope: model.scope).filter { param.isEmpty || $0.id == param }
            return c.cards(ids: groups.flatMap(\.cardIDs))
        case .blank: return []
        }
    }
    var previewCount: Int {
        guard let c = model.catalog else { return 0 }
        let b = Binder(name: name, mode: mode)
        return BinderTargets.refs(cards: cards, mode: mode, binder: b, catalog: c, ownedKeys: Set(holdings.map(\.targetKey))).count
    }

    func create() {
        let b = Binder(name: name, mode: mode)
        if let c = model.catalog, !cards.isEmpty {
            b.layout = BinderEngine.build(refs: BinderTargets.refs(cards: cards, mode: mode, binder: b, catalog: c, ownedKeys: Set(holdings.map(\.targetKey))),
                                          columns: columns, rows: rows)
            let langs = model.scope.languages.map(\.rawValue)
            switch template {
            case .pokemonArtwork, .masterSet: if let d = Int(dex) { b.source = BinderSource(kind: .species, parameter: String(d), languages: langs) }
            case .artist: b.source = BinderSource(kind: .artist, parameter: param, languages: langs)
            case .cameo: b.source = BinderSource(kind: .cards, parameter: "cameo:\(dex)", languages: langs)
            case .connecting: b.source = BinderSource(kind: .cards, parameter: "pieces:\(param)", languages: langs)
            case .wishlist: b.source = BinderSource(kind: .wishlist, parameter: "", languages: langs)
            case .blank: break
            }
        } else {
            var l = BinderLayout(); BinderEngine.addPage(&l, columns: columns, rows: rows); b.layout = l
        }
        context.insert(b)
    }
}

struct AddToBinderSheet: View {
    let ref: PocketRef
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Binder.updatedAt, order: .reverse) private var binders: [Binder]
    var body: some View {
        PaperNavigationStack {
            List {
                if binders.isEmpty { Text("Create a binder first in the Binders tab.").foregroundStyle(.secondary) }
                ForEach(binders) { b in
                    Button(b.name) {
                        var l = b.layout
                        if l.pages.isEmpty { BinderEngine.addPage(&l) }
                        BinderEngine.fill(&l, refs: [ref])
                        b.layout = l
                        dismiss()
                    }
                    .frame(minHeight: 44)
                }
            }
            .navigationTitle("Add to binder")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
