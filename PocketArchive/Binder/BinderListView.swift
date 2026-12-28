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
    @Environment(\.pocketStatus) private var status
    @State private var creating = false
    @State private var deleting: Binder?
    @State private var renaming: Binder?
    @State private var newName = ""
    @State private var drafts: [SpreadDraft] = []
    @State private var covering: Binder?

    var body: some View {
        PageColumn {
            if !drafts.isEmpty { UnfinishedSpreads(drafts: $drafts) }
            if binders.isEmpty {
                EmptyStateView(symbol: "book.closed.fill", title: "Start a binder",
                               message: "Pick a set, a favorite Pokémon or an artist, and fill it pocket by pocket. Moving cards around here never changes your collection.",
                               action: "New binder") { creating = true }
            } else {
                LongGrid(items: binders, columns: 2, spacing: 18, between: 28, about: 230) { b in shelfItem(b) }.padding(.top, 6)
            }
        }
        .navigationTitle("Binders").navigationBarTitleDisplayMode(.large)
        .toolbar {
            Button { creating = true } label: { Label("New binder", systemImage: "plus") }.accessibilityIdentifier("new-binder")
        }
        .sheet(isPresented: $creating) { NewBinderSheet { model.open($0) } }
        .sheet(item: $covering) { b in CoverSheet(binder: b, first: b.layout.placedRefs.first.flatMap { model.catalog?.card($0.cardID) }) }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { b in
            Button("Delete binder", role: .destructive) { let id = b.id; SpreadDrafts.standard.drop(binder: id); model.remove(b); withAnimation { drafts.removeAll { $0.binder == id } } }
        } message: { _ in Text("Only the arrangement goes. Your collection stays as it is.") }
        .alert("Rename binder", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } }), presenting: renaming) { b in
            TextField("Name", text: $newName)
            Button("Save") { b.name = newName.typed(or: b.name) }
            Button("Cancel", role: .cancel) {}
        }
        .onAppear { drafts = UnfinishedSpreads.load(binders) }
        .onChange(of: model.selectedTab) { if $1 == .binders { drafts = UnfinishedSpreads.load(binders) } }   // begun on another tab
        .accessibilityIdentifier("binder-list")
    }

    private func shelfItem(_ b: Binder) -> some View {
        let layout = b.layout
        let refs = layout.placedRefs
        let have = refs.filter(status.isOwned).count
        return VStack(alignment: .leading, spacing: 10) {
            NavigationLink(value: Screen.binder(b)) {
                BinderCover(name: b.name, first: refs.first.flatMap { model.catalog?.card($0.cardID) }, seed: b.name.count + layout.pages.count, look: b.look)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("\(b.name), \(have) of \(cardCount(refs.count)) collected").accessibilityIdentifier("open-binder")
            HStack(alignment: .top, spacing: 4) {
                VStack(alignment: .leading, spacing: 7) {
                    Text(refs.isEmpty ? "Empty" : have == refs.count ? "Complete, \(cardCount(refs.count))" : "\(have) of \(refs.count)").font(.subheadline.weight(.semibold).monospacedDigit())
                    if !refs.isEmpty { ProgressTrack(value: Double(have) / Double(refs.count), height: 6) }
                    Text("\(plural(layout.pages.count, "page"))\(layout.tray.isEmpty ? "" : ", \(layout.tray.count) unplaced")").font(.caption).foregroundStyle(.quiet)
                }
                Menu {
                    Button("Rename…", systemImage: "pencil") { newName = b.name; renaming = b }
                    Button("Cover and sticker…", systemImage: "paintpalette") { covering = b }
                    Button("Delete…", systemImage: "trash", role: .destructive) { deleting = b }
                } label: { Image(systemName: "ellipsis").foregroundStyle(.quiet).hitTarget() }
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
    var look = CoverLook()
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let energy = look.color ?? first.flatMap { model.catalog?.energy(of: $0) } ?? Energy.types[abs(seed) % Energy.types.count]
        VStack(spacing: 12) {
            Group {
                if let first { CardPicture(card: first, maxPixel: 360) }
                else { CardShape().strokeBorder(.white.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])).aspectRatio(63.0 / 88.0, contentMode: .fit) }
            }
            .shadow(color: .black.opacity(0.3), radius: 8, y: 5)
            .padding(.horizontal, 22)
            Lettering(name, .row).reserving(typeSize.isAccessibilitySize ? 3 : 2, downTo: 0.7).foregroundStyle(.white).multilineTextAlignment(.center)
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
        .overlay { WornCorners(wear: look.wear) }
        .overlay(alignment: .topTrailing) { if let s = look.sticker { StickerView(sticker: s).rotationEffect(.degrees(11)).padding(9) } }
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
    @Environment(\.owned) private var owned
    @Query(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }) private var wishes: [WishlistEntry]
    @State private var name = "My binder"
    @State private var template = BinderTemplate.blank
    @State private var mode = BinderMode.custom
    @State private var columns = 3
    @State private var rows = 3
    @State private var dex = ""
    @State private var param = ""
    @State private var portfolio: UUID?
    @Environment(\.portfolios) private var portfolios
    @Query private var holdings: [Holding]

    var body: some View {
        PaperNavigationStack {
            PageColumn(spacing: 26) {
                VStack(alignment: .leading, spacing: 14) {
                    NameField(prompt: "Name", text: $name, onPanel: true)
                    PocketLayoutPicker(columns: $columns, rows: $rows)
                }
                .frame(maxWidth: .infinity, alignment: .leading).surface()
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Fill it with", subtitle: template.detail)
                    TilePairs(items: BinderTemplate.visible(model.gates)) { t in
                        Button { withAnimation(.snappy(duration: 0.22)) { template = t } } label: { SymbolTile(title: t.title, symbol: t.symbol, chosen: template == t) }
                            .buttonStyle(.pressable).accessibilityHint(t.detail).accessibilityAddTraits(template == t ? .isSelected : []).accessibilityIdentifier("template-\(t.rawValue)")
                    }
                    if template != .blank && template != .wishlist {
                        RowPanel { subject }
                        if template == .masterSet { Note("Want all of them? Pokédex → Master sets counts every Pokémon for you.") }
                        Note(template == .portfolio && mine.isEmpty ? "There are no cards in it yet. The binder starts empty." : needsSubject ? "Choose one to fill the binder. Without it, the binder starts empty." : "\(plural(previewCount, "pocket")) will be filled.")
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "One pocket for each", subtitle: mode == .artwork ? "Any printing of an artwork you own fills its pocket." : mode == .printing ? "Only that exact version fills its pocket." : "You choose every card yourself.")
                    SegmentBar(selection: $mode, segments: [Segment(value: .artwork, title: "Artwork"), Segment(value: .printing, title: "Printing"), Segment(value: .custom, title: "Card I pick")])
                }
            }
            .navigationTitle("New binder").navigationBarTitleDisplayMode(.inline)
            .onChange(of: template) {
                param = ""
                if template == .portfolio { mode = .custom }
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
        case .blank, .portfolio, .wishlist, .connecting: false
        }
    }

    /// The copies of the chosen portfolio, or all of them.
    private var mine: [Holding] { portfolio == nil ? holdings : holdings.filter { $0.portfolioID == portfolio } }

    @ViewBuilder private var subject: some View {
        switch template {
        case .portfolio:
            MenuRow("From", $portfolio, [("All my cards", nil)] + portfolios.map { ($0.name, Optional($0.id)) })
                .font(.body).padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 50).accessibilityIdentifier("binder-portfolio")
        case .pokemonArtwork, .masterSet, .cameo:
            NavigationLink { SpeciesChooser(dex: $dex) } label: { RowLabel(title: "Pokémon", value: Int(dex).flatMap { model.catalog?.species($0)?.nameEN } ?? "Choose") }.buttonStyle(.plain)
        case .artist:
            NavigationLink { ArtistChooser(artistID: $param) } label: { RowLabel(title: "Illustrator", value: param.isEmpty ? "Choose" : model.catalog?.artist(param)?.name ?? param) }.buttonStyle(.plain)
        case .connecting:
            let groups = model.catalog?.pieceGroups(scope: model.scope) ?? []
            NavigationLink { PieceChooser(groups: groups, key: $param) } label: { RowLabel(title: "Picture", value: param.isEmpty ? "All \(groups.count)" : groups.first { $0.id == param }.flatMap { model.catalog?.card($0.cardIDs.first ?? "")?.title } ?? param) }.buttonStyle(.plain)
        case .blank, .wishlist: EmptyView()
        }
    }

    var cards: [Card] {
        guard let c = model.catalog else { return [] }
        switch template {
        case .pokemonArtwork, .masterSet: return Int(dex).map { c.cards(species: $0, scope: model.scope) } ?? []
        case .wishlist: return c.cards(ids: wishes.compactMap(\.cardID))
        case .portfolio: return c.cards(ids: mine.map(\.cardID))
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
        if template == .portfolio && mode == .custom { return model.pockets(mine).count }
        let b = Binder(name: name.typed(or: "My binder"), mode: mode)
        return BinderTargets.refs(cards: cards, mode: mode, binder: b, catalog: c, owned: owned).count
    }

    func create() {
        let b = Binder(name: name.typed(or: "My binder"), mode: mode)
        if template == .portfolio && mode == .custom && !mine.isEmpty {   // the versions you own
            b.layout = BinderEngine.build(refs: model.pockets(mine), columns: columns, rows: rows)
        } else if let c = model.catalog, !cards.isEmpty {
            b.layout = BinderEngine.build(refs: BinderTargets.refs(cards: cards, mode: mode, binder: b, catalog: c, owned: owned), columns: columns, rows: rows)
            let langs = model.scope.languages.map(\.rawValue)
            switch template {
            case .pokemonArtwork, .masterSet: if let d = Int(dex) { b.source = BinderSource(kind: .species, parameter: String(d), languages: langs) }
            case .artist: b.source = BinderSource(kind: .artist, parameter: param, languages: langs)
            case .cameo: b.source = BinderSource(kind: .cards, parameter: "cameo:\(dex)", languages: langs)
            case .connecting: b.source = BinderSource(kind: .cards, parameter: "pieces:\(param)", languages: langs)
            case .wishlist: b.source = BinderSource(kind: .wishlist, parameter: "", languages: langs)
            case .blank, .portfolio: break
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
        case .blank: "Empty pockets to fill yourself"; case .portfolio: "All your cards, or one portfolio"; case .pokemonArtwork: "Every different picture of one Pokémon"
        case .masterSet: "Every printing of one Pokémon"; case .artist: "Everything by one illustrator"
        case .cameo: "Where one Pokémon hides in the background"; case .connecting: "Cards that form one picture"; case .wishlist: "The cards you want"
        }
    }
    var symbol: String {
        switch self {
        case .blank: "square.dashed"; case .portfolio: "folder.fill"; case .pokemonArtwork: "photo.stack"; case .masterSet: "square.grid.3x3.fill"; case .artist: "paintbrush.pointed.fill"
        case .cameo: "eye.fill"; case .connecting: "puzzlepiece.fill"; case .wishlist: "star.fill"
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
                Text("\(columns * rows) to a page").font(.subheadline).foregroundStyle(.quiet)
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
        let typed = Typed(query)
        let shown = (model.catalog?.allSpecies() ?? []).filter { typed.fits($0.nameEN, $0.nameJA) || String($0.dex) == typed.text }
        ScrollViewReader { proxy in
            List(shown) { s in
                Button { dex = String(s.dex); dismiss() } label: {
                    HStack(spacing: 13) {
                        SpeciesThumb(species: s, size: 40)
                        Text(s.nameEN).foregroundStyle(.primary)
                        Spacer()
                        if String(s.dex) == dex { Image(systemName: "checkmark").fontWeight(.semibold) }
                        Text("#\(s.dex)").font(.footnote).foregroundStyle(.quiet)
                    }
                }
                .listRowBackground(theme.surface)
            }
            .startsOver(query, proxy, first: shown.first?.id)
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
        let typed = Typed(query)
        let shown = (model.catalog?.artistDirectory(scope: model.scope) ?? []).filter { typed.fits($0.name) }
        ScrollViewReader { proxy in
            List(shown) { a in
                Button { artistID = a.id; dismiss() } label: {
                    HStack {
                        Text(a.name).foregroundStyle(.primary)
                        Spacer()
                        if a.id == artistID { Image(systemName: "checkmark").fontWeight(.semibold) }
                        Text(cardCount(a.cardCount)).font(.footnote).foregroundStyle(.quiet)
                    }
                }
                .listRowBackground(theme.surface)
            }
            .startsOver(query, proxy, first: shown.first?.id)
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Illustrator name")
        .navigationTitle("Choose an illustrator").navigationBarTitleDisplayMode(.inline)
        .screenBackground()
    }
}

/// One of the pictures that are printed in pieces, or all of them.
struct PieceChooser: View {
    let groups: [PieceGroup]
    @Binding var key: String
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        List {
            row("All connecting cards", plural(groups.count, "picture"), "")
            ForEach(groups) { g in row(model.catalog?.card(g.cardIDs.first ?? "")?.title ?? g.id, "\(g.label), \(plural(g.cardIDs.count, "piece"))", g.id) }
        }
        .navigationTitle("Choose a picture").navigationBarTitleDisplayMode(.inline)
        .screenBackground()
    }
    private func row(_ title: String, _ detail: String, _ id: String) -> some View {
        Button { key = id; dismiss() } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                if key == id { Image(systemName: "checkmark").fontWeight(.semibold) }
                Text(detail).font(.footnote).foregroundStyle(.quiet)
            }
        }
        .listRowBackground(theme.surface)
    }
}

/// One card into one of your binders, and then where it is now.
struct AddToBinderSheet: View {
    let ref: PocketRef
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(sort: \Binder.updatedAt, order: .reverse) private var binders: [Binder]
    @State private var naming = false
    @State private var name = ""
    @State private var done: Done?

    /// The binder with the card in it. A binder made for the card has no layout from before.
    private struct Done { let binder: Binder, before: BinderLayout?, after: BinderLayout, at: SlotAddress }

    var body: some View {
        PaperNavigationStack {
            PageColumn(spacing: 18) { if let done { placed(done) } else { choice } }
                .navigationTitle(done == nil ? "Add to binder" : "").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if done == nil { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
                    else { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("binder-added") } }
                }
                .alert("New binder", isPresented: $naming) {
                    TextField("Name", text: $name)
                    Button("Create") { let b = Binder(name: name.typed(or: "My binder"), mode: .custom); context.insert(b); put(in: b, new: true) }
                    Button("Cancel", role: .cancel) {}
                }
        }
        .presentationDetents([.medium, .large])
        .sensoryFeedback(.success, trigger: done?.after)
    }

    @ViewBuilder private var choice: some View {
        if binders.isEmpty { Note("You have no binders yet. Start one with this card.") }
        else {
            RowPanel {
                ForEach(binders) { b in
                    let l = b.layout
                    Button { put(in: b) } label: {
                        RowLabel(title: b.name, detail: place(in: l) ?? "\(plural(l.pages.count, "page")), \(cardCount(l.placedRefs.count))", symbol: "book.closed.fill", chevron: false)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("add-to-binder")
                    if b != binders.last { RowDivider() }
                }
            }
        }
        Button { name = ""; naming = true } label: { Label("New binder with this card", systemImage: "plus") }.buttonStyle(.softPill)
    }
    /// Where a binder has this card already.
    private func place(in l: BinderLayout) -> String? {
        if let a = BinderEngine.addresses(l).first(where: { BinderEngine.slot(l, $0)?.ref?.cardID == ref.cardID }) { return "Has it already: \(l.title(a.page)), pocket \(a.slot + 1)" }
        return l.tray.contains { $0.cardID == ref.cardID } ? "Has it already, in its tray" : nil
    }

    private func put(in b: Binder, new: Bool = false) {
        let before = b.layout
        var l = before; let at = BinderEngine.add(ref, to: &l)
        b.layout = l
        withAnimation(.snappy) { done = Done(binder: b, before: new ? nil : before, after: l, at: at) }
    }

    @ViewBuilder private func placed(_ d: Done) -> some View {
        let left = BinderEngine.spread(of: d.at.page, count: d.after.pages.count, firstLeft: d.binder.firstPageLeft).left == d.at.page
        let beside = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 18))
        beside {
            OpenBinder(pages: [d.after.pages[d.at.page]], spread: Spread(left: left ? 0 : nil, right: left ? nil : 0), only: 0, small: true) { a, slot in
                SpreadPocket(slot: slot, card: slot.ref.flatMap { model.catalog?.card($0.cardID) }, selected: a.slot == d.at.slot, plain: true, maxPixel: 160).opacity(slot.ref == nil || a.slot == d.at.slot ? 1 : 0.45)
            }
            .frame(height: 176).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Lettering("It's in", .title)
                Text("\(d.after.title(d.at.page)), pocket \(d.at.slot + 1) of “\(d.binder.name)”").font(.body.weight(.medium))
                Note("Your collection hasn't changed.")
            }
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
        }
        .padding(.top, 4)
        SideBySide(spacing: 10) {
            Button { dismiss(); model.open(d.binder, page: d.at.page) } label: { Label("Open binder", systemImage: "book.closed") }.buttonStyle(.softPill).accessibilityIdentifier("binder-added-open")
            Button { takeBack(d) } label: { Label("Undo", systemImage: "arrow.uturn.backward") }.buttonStyle(.softPill).accessibilityIdentifier("binder-added-undo")
        }
    }
    private func takeBack(_ d: Done) {
        if let before = d.before { d.binder.layout = before } else { model.remove(d.binder) }
        withAnimation(.snappy) { done = nil }
    }
}
