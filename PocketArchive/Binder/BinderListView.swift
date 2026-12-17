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
                NavigationLink { BinderEditorView(binder: b) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.name).font(.cardTitle)
                        let l = b.layout
                        Text("\(b.mode.title) · \(l.pages.count) pages · \(l.placedRefs.count) cards\(l.tray.isEmpty ? "" : " · \(l.tray.count) unplaced")")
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

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                Picker("Start from", selection: $template) { ForEach(BinderTemplate.visible(model.gates)) { Text($0.title).tag($0) } }
                if template == .pokemonArtwork || template == .masterSet {
                    TextField("National Dex number", text: $dex).keyboardType(.numberPad)
                }
                Picker("Mode", selection: $mode) { ForEach(BinderMode.allCases) { Text($0.title).tag($0) } }
                Stepper("Columns: \(columns)", value: $columns, in: 1...4)
                Stepper("Rows: \(rows)", value: $rows, in: 1...4)
                Section { Text("Preview: \(previewCount) pockets will be filled.").font(.caption) }
            }
            .navigationTitle("New binder")
            .onChange(of: template) { if template == .pokemonArtwork { mode = .artwork } else if template == .masterSet { mode = .printing } }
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
        default: return []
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
            if let d = Int(dex) { b.source = BinderSource(kind: .species, parameter: String(d), languages: model.scope.languages.map(\.rawValue)) }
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
        NavigationStack {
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
