import SwiftUI
import SwiftData

/// Editor state: every edit snapshots for undo, then autosaves to the binder.
@Observable @MainActor
final class BinderEditorModel {
    let binder: Binder
    var layout: BinderLayout
    var history = UndoHistory()
    var pageIndex = 0
    var selected: SlotAddress?
    var selectedTray: Int?
    var placeMode: PlaceMode = .swap

    init(binder: Binder) { self.binder = binder; layout = binder.layout; if layout.pages.isEmpty { BinderEngine.addPage(&layout) } }

    func edit(_ f: (inout BinderLayout) -> Void) {
        history.record(layout)
        f(&layout)
        binder.layout = layout     // autosave
        pageIndex = min(pageIndex, max(layout.pages.count - 1, 0))
    }
    func undo() { if let l = history.undo(layout) { layout = l; binder.layout = l } }
    func redo() { if let l = history.redo(layout) { layout = l; binder.layout = l } }

    /// Tap-to-select then place: the drag-free alternative for every move.
    func tap(_ a: SlotAddress) {
        if let t = selectedTray {
            edit { BinderEngine.placeFromTray(&$0, trayIndex: t, at: a, mode: placeMode) }
            selectedTray = nil; return
        }
        if let s = selected {
            if s != a, let ref = BinderEngine.slot(layout, s)?.ref {
                edit { BinderEngine.place(&$0, ref: ref, at: a, mode: placeMode, from: s) }
            }
            selected = nil
        } else if BinderEngine.slot(layout, a)?.ref != nil {
            selected = a
        }
    }
}

struct BinderEditorView: View {
    let binder: Binder
    @State private var m: BinderEditorModel?

    var body: some View {
        Group {
            if let m { BinderEditorContent(m: m) } else { ProgressView() }
        }
        .onAppear { if m == nil { m = BinderEditorModel(binder: binder) } }
    }
}

struct BinderEditorContent: View {
    @Bindable var m: BinderEditorModel
    @Environment(AppModel.self) private var app
    @Query private var holdings: [Holding]
    @Query(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }) private var wishes: [WishlistEntry]
    @State private var renaming = false
    @State private var newName = ""
    @State private var modeSheet = false
    @State private var printSheet = false
    @State private var picker = false

    var body: some View {
        let status = PocketStatusResolver(holdings: holdings, wishes: wishes, catalog: app.catalog)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageStrip(m: m)
                if m.layout.pages.indices.contains(m.pageIndex) {
                    PocketGrid(m: m, page: m.layout.pages[m.pageIndex], pageIndex: m.pageIndex, status: status)
                }
                PlaceModeBar(m: m)
                TrayView(m: m)
                LegendView()
            }
            .padding(16)
        }
        .navigationTitle(m.binder.name).navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .alert("Rename page", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Save") { m.edit { BinderEngine.renamePage(&$0, m.pageIndex, newName) } }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $modeSheet) { ModeChangeSheet(m: m) }
        .sheet(isPresented: $printSheet) { PrintSetupView(binder: m.binder, layout: m.layout) }
        .sheet(isPresented: $picker) { CardPickerSheet { ref in m.edit { BinderEngine.fill(&$0, refs: [ref]) } } }
        .accessibilityIdentifier("binder-editor")
    }

    @ToolbarContentBuilder var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { m.undo() } label: { Image(systemName: "arrow.uturn.backward") }.disabled(!m.history.canUndo).accessibilityLabel("Undo")
            Button { m.redo() } label: { Image(systemName: "arrow.uturn.forward") }.disabled(!m.history.canRedo).accessibilityLabel("Redo")
            Menu {
                Button("Add card…", systemImage: "plus.rectangle.on.rectangle") { picker = true }
                Button("Change mode…", systemImage: "square.grid.3x3") { modeSheet = true }
                Menu("Page") {
                    Button("Add page") { m.edit { BinderEngine.addPage(&$0) } }
                    Button("Insert page here") { m.edit { BinderEngine.addPage(&$0, at: m.pageIndex) } }
                    Button("Duplicate page") { m.edit { BinderEngine.duplicatePage(&$0, m.pageIndex) } }
                    Button("Rename page") { newName = m.layout.pages[safe: m.pageIndex]?.name ?? ""; renaming = true }
                    Button("Move page left") { m.edit { BinderEngine.movePage(&$0, from: m.pageIndex, to: m.pageIndex - 1) }; m.pageIndex = max(0, m.pageIndex - 1) }
                    Button("Move page right") { m.edit { BinderEngine.movePage(&$0, from: m.pageIndex, to: m.pageIndex + 1) }; m.pageIndex = min(m.layout.pages.count - 1, m.pageIndex + 1) }
                    Button("Delete page (cards go to tray)", role: .destructive) { m.edit { BinderEngine.deletePage(&$0, m.pageIndex) } }
                }
                Menu("Layout") {
                    ForEach(1...4, id: \.self) { c in
                        Menu("\(c) columns") {
                            ForEach(1...4, id: \.self) { r in
                                Button("\(c) × \(r)") { m.edit { BinderEngine.setLayout(&$0, page: m.pageIndex, columns: c, rows: r) } }
                            }
                        }
                    }
                }
                Button("Sort by number", systemImage: "arrow.up.arrow.down") { m.edit { BinderEngine.sort(&$0) { $0.cardID } } }
                Button("Print / PDF…", systemImage: "printer") { printSheet = true }
            } label: { Image(systemName: "ellipsis.circle") }
            .accessibilityLabel("Binder actions").accessibilityIdentifier("binder-menu")
        }
    }
}

extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }

struct PageStrip: View {
    @Bindable var m: BinderEditorModel
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(m.layout.pages.enumerated()), id: \.element.id) { i, p in
                    Button { m.pageIndex = i } label: {
                        Text("\(p.name) · \(p.columns)×\(p.rows)").font(.caption)
                            .padding(.horizontal, 10).frame(minHeight: 36)
                            .background(i == m.pageIndex ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.05), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(i == m.pageIndex ? .isSelected : [])
                    .dropDestination(for: String.self) { items, _ in
                        guard let a = DragPayload.address(items.first) else { return false }
                        m.edit { BinderEngine.move(&$0, from: a, toPage: i) }; return true
                    }
                }
            }
        }
    }
}

enum DragPayload {
    static func encode(_ a: SlotAddress) -> String { "slot:\(a.page):\(a.slot)" }
    static func address(_ s: String?) -> SlotAddress? {
        guard let p = s?.split(separator: ":"), p.count == 3, p[0] == "slot", let pg = Int(p[1]), let sl = Int(p[2]) else { return nil }
        return SlotAddress(page: pg, slot: sl)
    }
    static func tray(_ s: String?) -> Int? {
        guard let p = s?.split(separator: ":"), p.count == 2, p[0] == "tray" else { return nil }
        return Int(p[1])
    }
}

struct PocketStatusResolver {
    let ownedTargets: Set<String>
    let ownedCards: Set<String>
    let ownedPaintings: Set<String>
    let wanted: Set<String>
    init(holdings: [Holding], wishes: [WishlistEntry], catalog: CatalogStore?) {
        ownedTargets = Set(holdings.map(\.targetKey)); ownedCards = Set(holdings.map(\.cardID))
        ownedPaintings = catalog?.paintingIDs(cardIDs: ownedCards) ?? []
        wanted = Set(wishes.compactMap(\.cardID))
    }
    /// Printing pockets need that exact variant; artwork pockets are owned by any printing of the painting.
    func isOwned(_ r: PocketRef) -> Bool {
        switch r.kind {
        case .printing: ownedTargets.contains(r.cardID + "#" + (r.variantID ?? "?"))
        case .artwork: ownedCards.contains(r.cardID) || r.paintingID.map(ownedPaintings.contains) == true
        }
    }
    func status(_ slot: PocketSlot) -> PocketStatus {
        guard let r = slot.ref else { return slot.locked ? .locked : .empty }
        if isOwned(r) { return .owned }
        return wanted.contains(r.cardID) ? .wanted : .need
    }
}

struct PocketGrid: View {
    @Bindable var m: BinderEditorModel
    let page: BinderPage
    let pageIndex: Int
    let status: PocketStatusResolver
    @Environment(AppModel.self) private var app

    var body: some View {
        let cols = Array(repeating: GridItem(.flexible(), spacing: 8), count: page.columns)
        LazyVGrid(columns: cols, spacing: 8) {
            ForEach(Array(page.slots.enumerated()), id: \.element.id) { i, slot in
                PocketCell(slot: slot, status: status.status(slot), selected: m.selected == SlotAddress(page: pageIndex, slot: i))
                    .onTapGesture { m.tap(SlotAddress(page: pageIndex, slot: i)) }
                    .draggable(DragPayload.encode(SlotAddress(page: pageIndex, slot: i)))
                    .dropDestination(for: String.self) { items, _ in drop(items.first, at: SlotAddress(page: pageIndex, slot: i)) }
                    .contextMenu { menu(SlotAddress(page: pageIndex, slot: i), slot) }
                    .accessibilityAction(named: "Select or place") { m.tap(SlotAddress(page: pageIndex, slot: i)) }
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }

    func drop(_ s: String?, at a: SlotAddress) -> Bool {
        if let from = DragPayload.address(s), let ref = BinderEngine.slot(m.layout, from)?.ref {
            m.edit { BinderEngine.place(&$0, ref: ref, at: a, mode: m.placeMode, from: from) }; return true
        }
        if let t = DragPayload.tray(s) { m.edit { BinderEngine.placeFromTray(&$0, trayIndex: t, at: a, mode: m.placeMode) }; return true }
        return false
    }

    @ViewBuilder func menu(_ a: SlotAddress, _ slot: PocketSlot) -> some View {
        Button(slot.locked ? "Unlock pocket" : "Lock pocket", systemImage: slot.locked ? "lock.open" : "lock") { m.edit { BinderEngine.toggleLock(&$0, a) } }
        if slot.ref != nil && !slot.locked {
            Menu("Move to…") {
                ForEach(Array(m.layout.pages.enumerated()), id: \.element.id) { i, p in
                    Button(p.name) { m.edit { BinderEngine.move(&$0, from: a, toPage: i) } }
                }
            }
            Button("Remove from binder (collection unchanged)", systemImage: "minus.circle", role: .destructive) { m.edit { BinderEngine.remove(&$0, a) } }
        }
        if let r = slot.ref { Button("Open card", systemImage: "rectangle.portrait") { app.bindersPath.append(Route.card(r.cardID)) } }
    }
}

struct PocketCell: View {
    let slot: PocketSlot
    let status: PocketStatus
    let selected: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        let card = slot.ref.flatMap { app.catalog?.card($0.cardID) }
        VStack(spacing: 3) {
            ZStack(alignment: .topTrailing) {
                if let card, let c = app.catalog {
                    CatalogImage(url: card.imageExact ? c.imageURL(card.imageID) : nil, absence: c.isFixture ? .fixture : .notPublished, maxPixel: 240)
                        .opacity(status == .owned ? 1 : 0.55)
                } else {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4])).foregroundStyle(.secondary)
                        .aspectRatio(63.0 / 88.0, contentMode: .fit)
                }
                Image(systemName: status.symbol).font(.caption2).padding(3).background(.thinMaterial, in: Circle())
                if slot.locked { Image(systemName: "lock.fill").font(.caption2).padding(3).offset(y: 22) }
            }
            Text(card?.title ?? status.rawValue).font(.system(size: 10)).lineLimit(1)
        }
        .padding(3)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected ? Color.accentColor : .clear, lineWidth: 2))
        .frame(minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(card?.title ?? "Empty pocket"), \(status.rawValue)\(slot.locked ? ", locked" : "")\(selected ? ", selected" : "")")
    }
}

struct PlaceModeBar: View {
    @Bindable var m: BinderEditorModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Picker("When placing", selection: $m.placeMode) { ForEach(PlaceMode.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
            Text(m.selected != nil || m.selectedTray != nil ? "Tap a pocket to place the selected card." : "Tap a card to select it, then tap where it goes. Drag also works. Long-press for lock, move and remove.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct TrayView: View {
    @Bindable var m: BinderEditorModel
    @Environment(AppModel.self) private var app
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionHeader(title: "Unplaced tray (\(m.layout.tray.count))", subtitle: "Cards that no longer fit. Nothing is deleted.")
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Array(m.layout.tray.enumerated()), id: \.offset) { i, r in
                        let card = app.catalog?.card(r.cardID)
                        Button { m.selectedTray = (m.selectedTray == i ? nil : i); m.selected = nil } label: {
                            Text(card?.title ?? r.cardID).font(.caption).lineLimit(2).frame(width: 90, height: 56)
                                .background(Color.primary.opacity(m.selectedTray == i ? 0.18 : 0.06), in: RoundedRectangle(cornerRadius: 6))
                        }
                        .buttonStyle(.plain)
                        .draggable("tray:\(i)")
                        .accessibilityLabel("Unplaced: \(card?.title ?? r.cardID)\(m.selectedTray == i ? ", selected" : "")")
                    }
                }
            }
            .dropDestination(for: String.self) { items, _ in
                guard let a = DragPayload.address(items.first), let ref = BinderEngine.slot(m.layout, a)?.ref else { return false }
                m.edit { l in BinderEngine.remove(&l, a); l.tray.append(ref) }; return true
            }
        }
    }
}

struct LegendView: View {
    var body: some View {
        HStack(spacing: 10) { ForEach(PocketStatus.allCases, id: \.self) { StatusLabel(status: $0, compact: true) } }
            .foregroundStyle(.secondary).accessibilityElement(children: .contain).accessibilityLabel("Legend")
    }
}

struct ModeChangeSheet: View {
    @Bindable var m: BinderEditorModel
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Query private var holdings: [Holding]
    @State private var mode: BinderMode = .artwork
    @State private var rep: RepresentativePreference = .ownedFirst
    @State private var wcd = false
    @State private var jumbo = false
    @State private var errors = false

    var body: some View {
        let preview = computed()
        PaperNavigationStack {
            Form {
                Picker("Mode", selection: $mode) { ForEach(BinderMode.allCases) { Text($0.title).tag($0) } }
                if mode == .artwork { Picker("Representative", selection: $rep) { ForEach(RepresentativePreference.allCases) { Text($0.title).tag($0) } } }
                if mode == .printing {
                    Toggle("Include World Championship decks", isOn: $wcd)
                    Toggle("Include jumbo cards", isOn: $jumbo)
                    Toggle("Include error cards", isOn: $errors)
                }
                Section("Preview") {
                    if let p = preview?.1 {
                        LabeledContent("Cards now", value: "\(p.beforePockets)")
                        LabeledContent("Cards after", value: "\(p.afterPockets)")
                        LabeledContent("Added", value: "\(p.added)")
                        LabeledContent("Moved to tray", value: "\(p.toTray)")
                        LabeledContent("Locked, kept in place", value: "\(p.lockedKept)")
                    } else {
                        Text("This binder has no saved source, so only the mode label changes; pockets stay as they are.").font(.caption)
                    }
                }
            }
            .navigationTitle("Change mode")
            .onAppear { mode = m.binder.mode; rep = m.binder.representative; wcd = m.binder.includeWorldChampionship; jumbo = m.binder.includeJumbo; errors = m.binder.includeErrors }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") {
                        apply()
                        if let p = preview { m.edit { $0 = p.0 } }
                        dismiss()
                    }
                }
            }
        }
    }

    func apply() {
        m.binder.mode = mode; m.binder.representative = rep
        m.binder.includeWorldChampionship = wcd; m.binder.includeJumbo = jumbo; m.binder.includeErrors = errors
    }

    func computed() -> (BinderLayout, ModeChangePreview)? {
        guard let catalog = app.catalog, let src = m.binder.source, src.kind == .species, let dex = Int(src.parameter) else { return nil }
        let scope: LanguageScope = src.languages.count == 2 ? .both : (src.languages.first == "ja" ? .ja : .en)
        let probe = Binder(name: "", mode: mode)
        probe.representative = rep; probe.includeWorldChampionship = wcd; probe.includeJumbo = jumbo; probe.includeErrors = errors
        let refs = BinderTargets.refs(cards: catalog.cards(species: dex, scope: scope), mode: mode, binder: probe, catalog: catalog,
                                      ownedKeys: Set(holdings.map(\.targetKey)))
        let first = m.layout.pages.first
        return BinderEngine.retarget(m.layout, to: refs, columns: first?.columns ?? 3, rows: first?.rows ?? 3)
    }
}

struct CardPickerSheet: View {
    let onPick: (PocketRef) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Query private var holdings: [Holding]
    @Query private var wishes: [WishlistEntry]
    @State private var source = PickSource.catalog
    @State private var query = ""
    @State private var notOwned = false
    @State private var chosen: Card?

    enum PickSource: String, CaseIterable, Identifiable { case catalog = "Catalog", owned = "Owned", wishlist = "Wishlist"; var id: String { rawValue } }

    var body: some View {
        PaperNavigationStack {
            List {
                Picker("Source", selection: $source) { ForEach(PickSource.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented)
                ScopePicker()
                Toggle("Not owned only", isOn: $notOwned)
                ForEach(results) { c in
                    Button { chosen = c } label: { HStack { CardTitle(card: c); Spacer(); LanguageBadge(language: c.language) } }
                }
            }
            .searchable(text: $query)
            .navigationTitle("Add card")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .confirmationDialog("Which variant?", isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } })) {
                if let c = chosen {
                    ForEach(app.catalog?.variants(card: c.id) ?? []) { v in
                        Button(v.name) { onPick(PocketRef(kind: .printing, cardID: c.id, variantID: v.variantID)); dismiss() }
                    }
                }
            }
        }
    }

    var results: [Card] {
        guard let cat = app.catalog else { return [] }
        let owned = Set(holdings.map(\.cardID))
        var list: [Card]
        switch source {
        case .catalog: list = cat.search(query, scope: app.scope, limit: 100)
        case .owned: list = cat.cards(ids: Array(owned))
        case .wishlist: list = cat.cards(ids: wishes.compactMap(\.cardID))
        }
        list = list.filter { app.scope.includes($0.language) }
        if source != .catalog && !query.isEmpty { list = list.filter { $0.title.localizedCaseInsensitiveContains(query) || $0.name.contains(query) } }
        return notOwned ? list.filter { !owned.contains($0.id) } : list
    }
}
