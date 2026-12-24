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

/// The shelf: every binder as its cover, with how much of it you have.
struct BinderListView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Query(sort: \Binder.updatedAt, order: .reverse) private var binders: [Binder]
    @Query private var holdings: [Holding]
    @State private var creating = false
    @State private var deleting: Binder?
    @State private var renaming: Binder?
    @State private var newName = ""
    @State private var drafts: [SpreadDraft] = []

    var body: some View {
        let status = PocketStatusResolver(holdings: holdings, wishes: [], catalog: model.catalog)
        PageColumn {
            if !drafts.isEmpty { UnfinishedSpreads(drafts: $drafts) }
            if binders.isEmpty {
                EmptyStateView(symbol: "book.closed.fill", title: "Start a binder",
                               message: "Lay out a set, an artist or a favorite Pokémon in pockets, then fill it. Binders only arrange cards. They never change your collection.",
                               action: "New binder") { creating = true }
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 18, alignment: .top), GridItem(.flexible(), alignment: .top)], spacing: 28) {
                    ForEach(binders) { b in shelfItem(b, status) }
                }
                .padding(.top, 6)
            }
        }
        .navigationTitle("Binders").navigationBarTitleDisplayMode(.large)
        .toolbar {
            Button { creating = true } label: { Label("New binder", systemImage: "plus") }.accessibilityIdentifier("new-binder")
        }
        .sheet(isPresented: $creating) { NewBinderSheet() }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { b in
            Button("Delete binder", role: .destructive) { SpreadDrafts.standard.drop(binder: b.id); withAnimation { context.delete(b); drafts.removeAll { $0.id == b.id } } }
        } message: { _ in Text("Only the arrangement goes. Your collection stays as it is.") }
        .alert("Rename binder", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { b in
            TextField("Name", text: $newName)
            Button("Save") { if !newName.isEmpty { b.name = newName } }
            Button("Cancel", role: .cancel) {}
        }
        .onAppear { drafts = UnfinishedSpreads.load(binders) }
        .accessibilityIdentifier("binder-list")
    }

    private func shelfItem(_ b: Binder, _ status: PocketStatusResolver) -> some View {
        let layout = b.layout
        let refs = layout.placedRefs
        let have = refs.filter(status.isOwned).count
        return VStack(alignment: .leading, spacing: 10) {
            NavigationLink(value: Screen.binder(b)) {
                BinderCover(name: b.name, first: refs.first.flatMap { model.catalog?.card($0.cardID) }, seed: b.name.count + layout.pages.count)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("\(b.name), \(have) of \(cardCount(refs.count)) collected").accessibilityIdentifier("open-binder")
            HStack(alignment: .top, spacing: 4) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(refs.isEmpty ? "Empty" : have == refs.count ? "Complete, \(cardCount(refs.count))" : "\(have) of \(refs.count)").font(.subheadline.weight(.semibold).monospacedDigit())
                    if !refs.isEmpty { ProgressTrack(value: Double(have) / Double(refs.count), height: 6) }
                    Text("\(plural(layout.pages.count, "page"))\(layout.tray.isEmpty ? "" : ", \(layout.tray.count) unplaced")").font(.caption).foregroundStyle(.secondary)
                }
                Menu {
                    Button("Rename…", systemImage: "pencil") { newName = b.name; renaming = b }
                    Button("Delete…", systemImage: "trash", role: .destructive) { deleting = b }
                } label: { Image(systemName: "ellipsis").foregroundStyle(Color.secondary).hitTarget() }
                .padding(.top, -12).padding(.trailing, -10)
                .accessibilityLabel("Options for \(b.name)")
            }
            .padding(.horizontal, 2)
        }
    }
}

/// A binder's front: its first card in the cover window, its name printed below, the spine on the left.
struct BinderCover: View {
    let name: String
    let first: Card?
    var seed = 0
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let energy = first.flatMap { model.catalog?.energy(of: $0) } ?? Energy.types[abs(seed) % Energy.types.count]
        VStack(spacing: 12) {
            Group {
                if let first { CardPicture(card: first, maxPixel: 360) }
                else { CardShape().strokeBorder(.white.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])).aspectRatio(63.0 / 88.0, contentMode: .fit) }
            }
            .shadow(color: .black.opacity(0.3), radius: 8, y: 5)
            .padding(.horizontal, 22)
            Lettering(name, .row).foregroundStyle(.white).lineLimit(typeSize.isAccessibilitySize ? 3 : 2, reservesSpace: true).multilineTextAlignment(.center).minimumScaleFactor(0.7)
        }
        .padding(.top, 20).padding(.bottom, 12).padding(.leading, 26).padding(.trailing, 10)
        .frame(maxWidth: .infinity)
        .background {
            energy.field.overlay(alignment: .leading) {
                HStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(0.32), .black.opacity(0.16)], startPoint: .leading, endPoint: .trailing).frame(width: 15)
                    Rectangle().fill(.white.opacity(0.28)).frame(width: 1)
                    LinearGradient(colors: [.black.opacity(0.14), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 8)
                }
            }
        }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 7, bottomLeadingRadius: 7, bottomTrailingRadius: 16, topTrailingRadius: 16, style: .continuous))
        .shadow(color: theme.shadow, radius: 9, x: 2, y: 6)
    }
}

// MARK: New binder

struct NewBinderSheet: View {
    /// Hears of the binder once it is there.
    var created: (Binder) -> Void = { _ in }
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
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
                Section("Name") { TextField("Name", text: $name) }.listRowBackground(theme.surface)
                Section("Fill it with") {
                    ForEach(BinderTemplate.visible(model.gates)) { t in
                        Button { template = t } label: {
                            HStack(spacing: 13) {
                                EnergyOrb(energy: t.energy, symbol: t.symbol, size: 34)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(t.title).font(.body.weight(.medium)).foregroundStyle(.primary)
                                    Text(t.detail).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: template == t ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(template == t ? theme.accent : Color.primary.opacity(0.22))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityAddTraits(template == t ? .isSelected : [])
                    }
                }
                .listRowBackground(theme.surface)
                if template != .blank && template != .wishlist {
                    Section { subject } footer: {
                        if needsSubject { Text("Choose one to fill the binder. Without it, the binder starts empty.") }
                        else { Text("\(plural(previewCount, "pocket")) will be filled.") }
                    }
                    .listRowBackground(theme.surface)
                }
                Section("One pocket for each") {
                    Picker("One pocket for each", selection: $mode) {
                        Text("Artwork").tag(BinderMode.artwork); Text("Printing").tag(BinderMode.printing); Text("Card I pick").tag(BinderMode.custom)
                    }
                    .pickerStyle(.segmented).labelsHidden()
                }
                .listRowBackground(theme.surface)
                Section("Pockets on a page") { PocketLayoutPicker(columns: $columns, rows: $rows) }.listRowBackground(theme.surface)
            }
            .tint(theme.accent)
            .navigationTitle("New binder").navigationBarTitleDisplayMode(.inline)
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

    private var needsSubject: Bool {
        switch template {
        case .pokemonArtwork, .masterSet, .cameo: Int(dex) == nil
        case .artist: param.isEmpty
        case .blank, .wishlist, .connecting: false
        }
    }

    @ViewBuilder private var subject: some View {
        switch template {
        case .pokemonArtwork, .masterSet, .cameo:
            NavigationLink { SpeciesChooser(dex: $dex) } label: {
                LabeledContent("Pokémon", value: Int(dex).flatMap { model.catalog?.species($0)?.nameEN } ?? "Choose")
            }
        case .artist:
            NavigationLink { ArtistChooser(artistID: $param) } label: {
                LabeledContent("Artist", value: param.isEmpty ? "Choose" : model.catalog?.artist(param)?.name ?? param)
            }
        case .connecting:
            Picker("Picture", selection: $param) {
                Text("All connecting cards").tag("")
                ForEach(model.catalog?.pieceGroups(scope: model.scope) ?? []) { g in Text(model.catalog?.card(g.cardIDs.first ?? "")?.title ?? g.id).tag(g.id) }
            }
        case .blank, .wishlist: EmptyView()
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
        created(b)
    }
}

extension BinderTemplate {
    var detail: String {
        switch self {
        case .blank: "Empty pockets to fill yourself"; case .pokemonArtwork: "Every different picture of one Pokémon"
        case .masterSet: "Every printing of one Pokémon"; case .artist: "Everything by one illustrator"
        case .cameo: "Where one Pokémon hides in the background"; case .connecting: "Cards that form one picture"; case .wishlist: "The cards you want"
        }
    }
    var symbol: String {
        switch self {
        case .blank: "square.dashed"; case .pokemonArtwork: "photo.stack"; case .masterSet: "square.grid.3x3.fill"; case .artist: "paintbrush.pointed.fill"
        case .cameo: "eye.fill"; case .connecting: "puzzlepiece.fill"; case .wishlist: "star.fill"
        }
    }
    var energy: Energy {
        switch self {
        case .blank: .normal; case .pokemonArtwork: .grass; case .masterSet: .fire; case .artist: .psychic; case .cameo: .fighting; case .connecting: .ice; case .wishlist: .electric
        }
    }
}

/// Tap the last pocket you want: columns across, rows down, up to 4 × 4.
struct PocketLayoutPicker: View {
    @Binding var columns: Int
    @Binding var rows: Int
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 22) {
            Grid(horizontalSpacing: 5, verticalSpacing: 5) {
                ForEach(1...4, id: \.self) { r in
                    GridRow {
                        ForEach(1...4, id: \.self) { c in
                            let on = c <= columns && r <= rows
                            Button { withAnimation(.snappy(duration: 0.2)) { columns = c; rows = r } } label: {
                                CardShape().fill(on ? theme.accent : theme.well).frame(width: 27, height: 27 * 88 / 63)
                            }
                            .buttonStyle(.plain).accessibilityLabel("\(c) across, \(r) down")
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(columns) × \(rows)").font(.bigNumber)
                Text("\(columns * rows) to a page").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
        .sensoryFeedback(.selection, trigger: columns * 10 + rows)
    }
}

/// Pick a Pokémon by name instead of by number.
struct SpeciesChooser: View {
    @Binding var dex: String
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        let shown = (model.catalog?.allSpecies() ?? []).filter { q.isEmpty || $0.nameEN.localizedCaseInsensitiveContains(q) || $0.nameJA.contains(q) || String($0.dex) == q }
        List(shown) { s in
            Button { dex = String(s.dex); dismiss() } label: {
                HStack(spacing: 13) {
                    SpeciesThumb(species: s, size: 40)
                    Text(s.nameEN).foregroundStyle(.primary)
                    Spacer()
                    if String(s.dex) == dex { Image(systemName: "checkmark").fontWeight(.semibold) }
                    Text("#\(s.dex)").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .listRowBackground(theme.surface)
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, 名前 or number")
        .navigationTitle("Choose a Pokémon").navigationBarTitleDisplayMode(.inline)
        .screenBackground()
    }
}

struct ArtistChooser: View {
    @Binding var artistID: String
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    var body: some View {
        List((model.catalog?.artistDirectory(scope: model.scope) ?? []).filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) }) { a in
            Button { artistID = a.id; dismiss() } label: {
                HStack {
                    Text(a.name).foregroundStyle(.primary)
                    Spacer()
                    if a.id == artistID { Image(systemName: "checkmark").fontWeight(.semibold) }
                    Text(cardCount(a.cardCount)).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .listRowBackground(theme.surface)
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Illustrator name")
        .navigationTitle("Choose an artist").navigationBarTitleDisplayMode(.inline)
        .screenBackground()
    }
}

struct AddToBinderSheet: View {
    let ref: PocketRef
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var model
    @Query(sort: \Binder.updatedAt, order: .reverse) private var binders: [Binder]
    @State private var naming = false
    @State private var name = ""
    @State private var placed = 0
    var body: some View {
        PaperNavigationStack {
            PageColumn(spacing: 18) {
                if binders.isEmpty { Note("You have no binders yet. Start one with this card.") }
                else {
                    RowPanel {
                        ForEach(binders) { b in
                            Button { put(in: b) } label: {
                                RowLabel(title: b.name, detail: "\(plural(b.layout.pages.count, "page")) · \(cardCount(b.layout.placedRefs.count))", symbol: "book.closed.fill",
                                         energy: b.layout.placedRefs.first.flatMap { model.catalog?.card($0.cardID) }.flatMap { model.catalog?.energy(of: $0) } ?? .normal, chevron: false)
                            }
                            .buttonStyle(.plain)
                            if b != binders.last { RowDivider() }
                        }
                    }
                }
                Button { name = ""; naming = true } label: { Label("New binder with this card", systemImage: "plus") }.buttonStyle(.softPill)
            }
            .navigationTitle("Add to binder").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .alert("New binder", isPresented: $naming) {
                TextField("Name", text: $name)
                Button("Create") { let b = Binder(name: name.isEmpty ? "My binder" : name, mode: .custom); context.insert(b); put(in: b) }
                Button("Cancel", role: .cancel) {}
            }
        }
        .presentationDetents([.medium, .large])
        .sensoryFeedback(.success, trigger: placed)
    }
    private func put(in b: Binder) {
        var l = b.layout
        if l.pages.isEmpty { BinderEngine.addPage(&l) }
        BinderEngine.fill(&l, refs: [ref])
        b.layout = l
        placed += 1
        dismiss()
    }
}
