import SwiftUI
import SwiftData

// Designing two facing pages as one picture. You can do all of it by hand; suggestions are an offer beside it. The binder
// stays as it is until you have seen what changes and saved.

@Observable @MainActor
final class SpreadComposerModel {
    private(set) var draft: SpreadDraft
    /// Empty pages this spread needs so that two really face each other.
    let added: Int
    let resumed: Bool
    private(set) var history = History<SpreadState>()
    var selected: SlotAddress?
    /// One page large, or nil for both.
    var showing: Int?
    private(set) var known: [String: SpreadCard] = [:]   // every card met so far, by its pocket key
    private(set) var pool: [SpreadCard]?                 // the chosen source; nil while it is being looked up
    private(set) var drawer: [SpreadCard] = []           // the same cards, best match for the selected pocket first
    private(set) var working = false
    private(set) var onlyWay = false                     // another try was asked for, and there is none
    private let drafts: SpreadDrafts

    init(_ draft: SpreadDraft, added: Int = 0, resumed: Bool = false, drafts: SpreadDrafts = .standard) {
        self.draft = draft; self.added = added; self.resumed = resumed; self.drafts = drafts
    }

    var state: SpreadState { draft.state }
    var layout: BinderLayout { draft.state.layout }
    var refs: [PocketRef] { layout.placedRefs }
    var isRearranging: Bool { draft.source == .pages }
    func slot(_ a: SlotAddress) -> PocketSlot? { BinderEngine.slot(layout, a) }
    func card(_ slot: PocketSlot) -> Card? { slot.ref.flatMap { known[$0.key]?.card } }

    // MARK: Changes

    private func change(_ f: (inout SpreadState) -> Void) {
        var s = draft.state; f(&s)
        onlyWay = false
        guard s != draft.state else { return }
        history.record(draft.state); draft.state = s; keep()
    }
    private func keep() { draft.changed = Date(); if draft.isChanged { drafts.keep(draft) } else { drafts.drop(draft) } }
    func undo() { if let s = history.undo(draft.state) { draft.state = s; selected = nil; keep() } }
    func redo() { if let s = history.redo(draft.state) { draft.state = s; selected = nil; keep() } }
    func forget() { drafts.drop(draft) }
    func startOver() { change { $0 = SpreadState(layout: BinderLayout(pages: self.draft.before)) }; selected = nil }

    /// Tap a card, then the pocket it goes to. Tapping an empty pocket chooses it for the next card from below.
    func tap(_ a: SlotAddress) {
        guard let s = selected, s != a else { selected = selected == a ? nil : a; return }
        guard let from = slot(s), let to = slot(a), from.ref != nil, !from.locked, !to.locked else { selected = a; return }
        change { $0.move(s, to: a) }
        selected = nil
    }
    func move(_ from: SlotAddress, to: SlotAddress) { change { $0.move(from, to: to) }; selected = nil }

    /// Puts a card from the drawer into the chosen pocket, or into the next free one. Returns false when all are taken.
    @discardableResult
    func place(_ ref: PocketRef, at a: SlotAddress? = nil) -> Bool {
        let free = state.nextFree()
        guard let target = a ?? selected.flatMap({ slot($0)?.locked == false ? $0 : nil }) ?? free else { return false }
        let wasEmpty = slot(target)?.ref == nil
        change { $0.put(ref, at: target) }
        // On to the next free pocket; a pocket whose card was exchanged stays chosen, to try another one in it.
        if wasEmpty { selected = selected == nil && a == nil ? nil : state.nextFree(after: target) } else { selected = target }
        if showing != nil, let s = selected { showing = s.page }
        return true
    }
    func takeOut(_ a: SlotAddress) { change { $0.takeOut(a) } }
    func togglePin(_ a: SlotAddress) { change { $0.togglePin(a) } }
    func pinSuggested() { change { s in s.pinned.formUnion(s.suggested.filter { i in s.layout.pages.contains { $0.slots.contains { $0.id == i && $0.ref != nil } } }) } }
    func clearSuggested() { change { $0.clearSuggested() }; selected = nil }
    func setPockets(columns: Int, rows: Int) {
        change { s in for p in s.layout.pages.indices { BinderEngine.setLayout(&s.layout, page: p, columns: columns, rows: rows) }; s.said = nil }
        selected = nil
    }
    func whereIs(_ c: SpreadCard) -> SlotAddress? { BinderEngine.addresses(layout).first { a in slot(a)?.ref.flatMap { known[$0.key]?.art } == c.art } }

    // MARK: Cards

    func use(_ source: SpreadSource) { guard source != draft.source else { return }; draft.source = source; pool = nil; drawer = []; if draft.isChanged { drafts.keep(draft) } }
    func learn(_ cards: [SpreadCard]) { for c in cards { known[c.ref.key] = c } }
    func fill(_ cards: [SpreadCard]) { learn(cards); pool = cards; drawer = cards }

    /// Best match for the chosen pocket first: by color, next to what lies around it and across from it.
    func sortDrawer() async {
        guard let pool else { return }
        guard let a = selected, slot(a)?.locked == false else { drawer = pool; return }
        let pages = layout.pages, known = self.known
        let sorted = await Task.detached(priority: .userInitiated) { SpreadPlanner.fits(a, pages: pages, known: known, pool: pool) }.value
        if !Task.isCancelled { drawer = sorted }
    }

    // MARK: Suggestions

    var open: [SlotAddress] { state.open(rearranging: isRearranging) }
    private var material: [SpreadCard] { isRearranging ? open.compactMap { slot($0)?.ref.flatMap { known[$0.key] } } : pool ?? [] }
    var ideas: [SpreadIdea] { SpreadPlanner.ideas(pool: material, open: open.count) }

    /// Fills what may change. The same idea again gives another try.
    func suggest(_ idea: SpreadIdea) async {
        let start = state, open = self.open, rearranging = isRearranging, cards = material, known = self.known
        let last = start.said?.idea == idea ? start.said?.variation : nil
        let pages = start.planning(open)
        working = true; defer { working = false }
        let found = await Task.detached(priority: .userInitiated) { SpreadPlanner.next(idea, pages: pages, known: known, pool: cards, after: last) }.value
        guard state == start else { return }
        guard let found else { onlyWay = last != nil; return }
        selected = nil
        change { $0.apply(found.plan, open: open, rearranging: rearranging, variation: found.variation) }
    }
}

// MARK: The screen

struct SpreadComposer: View {
    @State private var m: SpreadComposerModel
    /// Puts the finished pages into the binder.
    let save: (SpreadDraft) -> Void
    let close: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @Query(sort: \Holding.createdAt, order: .reverse) private var holdings: [Holding]
    @Query(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }) private var wishes: [WishlistEntry]
    @Query(filter: #Predicate<ArtPick> { $0.stateRaw == "saved" }, sort: \ArtPick.decidedAt, order: .reverse) private var picks: [ArtPick]
    @Query(sort: \UserList.createdAt) private var lists: [UserList]
    @AppStorage("spreadOnlyMine") private var onlyMine = false
    @State private var status = PocketStatusResolver(holdings: [], wishes: [], catalog: nil)
    @State private var panel = Panel.cards
    @State private var choosingSource = false
    @State private var finding = false
    @State private var reviewing = false
    @State private var inspecting = false
    @State private var leaving = false
    @State private var peek: Card?
    @State private var full = false

    enum Panel: Hashable { case cards, ideas }

    init(_ m: SpreadComposerModel, save: @escaping (SpreadDraft) -> Void, close: @escaping () -> Void) { _m = State(initialValue: m); self.save = save; self.close = close }

    var body: some View {
        GeometryReader { g in
            VStack(spacing: 0) {
                header
                pages.frame(maxHeight: g.size.height * (m.showing == nil ? 0.43 : 0.6)).padding(.horizontal, 10).padding(.top, 6)
                    .frame(maxWidth: .infinity)
                strip.padding(.horizontal, 14).frame(height: 56)
                SpreadPanel(m: m, panel: $panel, onlyMine: $onlyMine, status: status, sourceName: sourceName(m.draft.source), full: $full,
                            choose: { choosingSource = true }, find: { finding = true }, peek: { peek = $0 })
                    .frame(maxHeight: .infinity)
            }
        }
        .background(theme.paper.ignoresSafeArea())
        .environment(\.barInset, 0)
        .animation(.snappy(duration: 0.28), value: m.layout)
        .animation(.snappy(duration: 0.28), value: m.showing)
        .animation(.snappy(duration: 0.2), value: m.selected)
        .sensoryFeedback(.selection, trigger: m.selected)
        .sensoryFeedback(.impact(weight: .light), trigger: m.layout.placedRefs)
        .task(id: holdings.count) { status = PocketStatusResolver(holdings: holdings, wishes: wishes, catalog: app.catalog) }
        .task(id: Ask(source: m.draft.source, scope: app.scope, onlyMine: onlyMine, owned: holdings.count, pages: m.isRearranging ? m.refs.count : 0)) { await gather() }
        .task(id: Fit(at: m.selected, layout: m.layout, count: m.pool?.count ?? -1)) { await m.sortDrawer() }
        .sheet(isPresented: $choosingSource) { SpreadSourceSheet(current: m.draft.source, seed: m.draft.seed.isEmpty ? nil : (m.draft.seedTitle, m.draft.seed.count), filled: !m.refs.isEmpty) { m.use($0) } }
        .sheet(isPresented: $finding) { CardPickerSheet { ref in Task { await meet([ref]); if !m.place(ref) { full = true } } } }
        .sheet(isPresented: $reviewing) { SpreadReview(m: m, status: status) { save(m.draft); m.forget() } }
        .sheet(item: $peek) { SpreadPeek(card: $0) }
        .fullScreenCover(isPresented: $inspecting) { SpreadInspect(m: m, status: status) }
        .confirmationDialog("This spread isn't saved", isPresented: $leaving, titleVisibility: .visible) {
            Button("See the changes and save") { reviewing = true }
            Button("Keep it for later") { close() }
            Button("Discard it", role: .destructive) { m.forget(); close() }
        } message: { Text("Your binder is unchanged so far.") }
        .alert("Every pocket is taken", isPresented: $full) { Button("OK", role: .cancel) {} } message: { Text("Tap the card you want to replace first, then choose the new one.") }
    }

    // MARK: Top

    private var header: some View {
        HStack(spacing: 8) {
            Button { if m.draft.isChanged { leaving = true } else { m.forget(); close() } } label: { Image(systemName: "xmark").font(.subheadline.weight(.bold)).frame(width: 34, height: 34).background(theme.well, in: Circle()).hitTarget() }
                .buttonStyle(.pressable).accessibilityLabel("Close").accessibilityIdentifier("spread-close")
            VStack(spacing: 0) {
                Text(m.draft.spread.title).font(.headline)
                Text(m.draft.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
            Button { reviewing = true } label: { Text("Review").font(.subheadline.weight(.semibold)).foregroundStyle(theme.onInk).padding(.horizontal, 15).frame(height: 34).background(theme.ink, in: Capsule()).hitTarget() }
                .buttonStyle(.pressable).disabled(!m.draft.isChanged).opacity(m.draft.isChanged ? 1 : 0.35).accessibilityLabel("Review the changes").accessibilityIdentifier("spread-review")
        }
        .foregroundStyle(.primary).padding(.horizontal, 12).frame(height: 48)
    }

    private var pages: some View {
        OpenBinder(pages: m.layout.pages, spread: m.draft.spread, only: m.showing) { a, slot in
            let carrying = m.selected.flatMap(m.slot)?.ref != nil && m.selected != a && !slot.locked
            SpreadPocket(slot: slot, card: m.card(slot), owned: slot.ref.map(status.isOwned) == true, suggested: m.state.isSuggested(a), pinned: m.state.isPinned(a),
                         selected: m.selected == a, targeted: carrying, maxPixel: m.showing == nil ? 260 : 480)
                .onTapGesture { m.tap(a) }
                .draggable(DragPayload.encode(a))
                .dropDestination(for: String.self) { items, _ in drop(items.first, at: a) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spoken(a, slot)).accessibilityAddTraits(m.selected == a ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { m.tap(a) }
                .accessibilityIdentifier("pocket-\(a.page)-\(a.slot)")
        }
    }

    private func spoken(_ a: SlotAddress, _ slot: PocketSlot) -> String {
        let page = m.layout.pages[a.page], side = m.layout.pages.count == 2 ? (a.page == 0 ? "Left page, " : "Right page, ") : ""
        let place = "\(side)row \(a.slot / page.columns + 1), pocket \(a.slot % page.columns + 1)"
        guard let ref = slot.ref else { return "\(place), empty\(slot.locked ? ", locked" : "")" }
        return [place, m.card(slot)?.title ?? "card", status.isOwned(ref) ? "yours" : "still needed", m.state.isPinned(a) ? "pinned" : nil, m.state.isSuggested(a) ? "suggested" : nil, slot.locked ? "locked" : nil].compactMap { $0 }.joined(separator: ", ")
    }

    private func drop(_ s: String?, at a: SlotAddress) -> Bool {
        if let from = DragPayload.address(s) { m.move(from, to: a); return true }
        if let key = DragPayload.ref(s), let c = m.known[key] { m.place(c.ref, at: a); return true }
        return false
    }

    // MARK: Between the pages and the cards: what is chosen, or how to look at it

    @ViewBuilder private var strip: some View {
        if let a = m.selected, let slot = m.slot(a) {
            HStack(spacing: 6) {
                if let card = m.card(slot) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(card.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(slot.locked ? "Locked in your binder" : "Tap a pocket to move it").font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 2)
                    tool("eye", "Look at \(card.title)") { peek = card }
                    tool(m.state.isPinned(a) ? "pin.slash" : "pin", m.state.isPinned(a) ? "Unpin" : "Pin in place", on: m.state.isPinned(a)) { m.togglePin(a) }.disabled(slot.locked)
                    tool("tray.and.arrow.down", "Take out") { m.takeOut(a) }.disabled(slot.locked)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Free pocket").font(.subheadline.weight(.semibold))
                        Text(m.pool?.isEmpty == false ? "Best matches for it come first below" : "Choose a card for it below").font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 2)
                }
                tool("xmark", "Done with this pocket") { m.selected = nil }
            }
        } else {
            let refs = m.refs, have = refs.filter(status.isOwned).count
            HStack(spacing: 2) {
                tool("arrow.uturn.backward", "Undo") { m.undo() }.disabled(!m.history.canUndo).accessibilityIdentifier("spread-undo")
                tool("arrow.uturn.forward", "Redo") { m.redo() }.disabled(!m.history.canRedo)
                Text(refs.isEmpty ? "\(BinderEngine.addresses(m.layout).count) free pockets" : have == refs.count ? "All \(refs.count) are yours" : "\(have) of \(refs.count) yours").font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(.secondary)
                    .lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity).accessibilityIdentifier("spread-owned")
                if m.layout.pages.count == 2 {
                    HStack(spacing: 0) {
                        look("rectangle.lefthalf.inset.filled", 0, "Left page large"); look("rectangle.split.2x1", nil, "Both pages"); look("rectangle.righthalf.inset.filled", 1, "Right page large")
                    }
                    .background(theme.well, in: Capsule())
                }
                tool("arrow.up.left.and.arrow.down.right", "Fill the screen") { inspecting = true }.accessibilityIdentifier("spread-inspect")
            }
        }
    }
    private func tool(_ symbol: String, _ label: String, on: Bool = false, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) { Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(on ? theme.accent : Color.primary).frame(width: 42, height: 44).contentShape(Rectangle()) }.buttonStyle(.pressable).accessibilityLabel(label)
    }
    private func look(_ symbol: String, _ page: Int?, _ label: String) -> some View {
        Button { m.showing = page } label: {
            Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(m.showing == page ? theme.onInk : Color.primary).frame(width: 38, height: 30).background(m.showing == page ? theme.ink : .clear, in: Capsule()).frame(height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(label).accessibilityAddTraits(m.showing == page ? .isSelected : [])
    }

    // MARK: Where the cards come from

    private struct Ask: Hashable { let source: SpreadSource, scope: LanguageScope, onlyMine: Bool, owned: Int, pages: Int }
    private struct Fit: Hashable { let at: SlotAddress?, layout: BinderLayout, count: Int }

    func sourceName(_ s: SpreadSource) -> String {
        switch s {
        case .pages: "These pages"; case .seed: m.draft.seedTitle; case .collection: "My collection"; case .wishlist: "Wishlist"; case .picks: "Art picks"
        case .list(let id): lists.first { $0.id == id }?.name ?? "List"
        case .art(let q): q.isEmpty ? "Whole catalog" : q.title { id in app.catalog?.artScenes(.both).first { $0.id == id }?.label }
        case .species(let d): app.catalog?.species(d)?.nameEN ?? "Pokémon"; case .artist(let a): app.catalog?.artist(a)?.name ?? "Artist"
        }
    }

    /// A pocket for a card: the exact version where the source is about versions, otherwise any printing of the artwork.
    private func pocket(_ c: Card, exact: Bool) -> PocketRef {
        exact && m.draft.mode != .artwork ? PocketRef(kind: .printing, cardID: c.id, variantID: holdings.first { $0.cardID == c.id }?.variantID ?? c.defaultVariant) : Picks.refs([c])[0]
    }

    private func meet(_ refs: [PocketRef]) async {
        guard let catalog = app.catalog else { return }
        let status = PocketStatusResolver(holdings: holdings, wishes: wishes, catalog: catalog)
        m.learn(await Task.detached(priority: .userInitiated) { catalog.spreadCards(refs, owned: status.isOwned) }.value)
    }

    private func gather() async {
        guard let catalog = app.catalog else { m.fill([]); return }
        let known = m.refs + m.layout.tray + m.draft.whole.tray
        if known.contains(where: { m.known[$0.key] == nil }) { await meet(known) }
        var refs: [PocketRef]?, query: (@Sendable () -> [Card])?
        let scope = app.scope
        switch m.draft.source {
        case .pages: refs = m.refs
        case .seed: refs = catalog.cards(ids: m.draft.seed).map { pocket($0, exact: false) }
        case .collection:
            refs = m.draft.mode == .artwork ? catalog.cards(ids: holdings.map(\.cardID)).map { pocket($0, exact: false) }
                : holdings.map { PocketRef(kind: .printing, cardID: $0.cardID, variantID: $0.variantID ?? catalog.card($0.cardID)?.defaultVariant) }
        case .wishlist:
            refs = wishes.compactMap { w in
                guard let id = w.cardID else { return nil }
                return w.kind == .artwork ? PocketRef(kind: .artwork, cardID: id, paintingID: w.paintingID) : PocketRef(kind: .printing, cardID: id, variantID: w.variantID ?? catalog.card(id)?.defaultVariant)
            }
        case .picks: refs = Picks.refs(Picks.arts(picks.filter { !$0.isSecret }, catalog).map(\.card))
        case .list(let id): refs = lists.first { $0.id == id }.map { $0.cards(in: catalog, scope: scope, holdings: holdings).map { pocket($0, exact: true) } } ?? []
        case .art(let q): query = { catalog.gallery(q, scope: scope, order: .varied).map(\.card) }
        case .species(let d): query = { catalog.cards(species: d, scope: scope) }
        case .artist(let a): query = { catalog.cards(artist: a, scope: scope) }
        }
        let status = PocketStatusResolver(holdings: holdings, wishes: wishes, catalog: catalog), only = onlyMine && m.draft.source != .pages
        let found = await Task.detached(priority: .userInitiated) { [refs, query] () -> [SpreadCard] in
            var seen = Set<String>()
            let list = (refs ?? Picks.refs(query?() ?? [])).filter { seen.insert($0.key).inserted && (!only || status.isOwned($0)) }
            return catalog.spreadCards(list, owned: status.isOwned)
        }.value
        guard !Task.isCancelled else { return }
        m.fill(found)
        await m.sortDrawer()
    }
}

// MARK: Below the pages

private struct SpreadPanel: View {
    @Bindable var m: SpreadComposerModel
    @Binding var panel: SpreadComposer.Panel
    @Binding var onlyMine: Bool
    let status: PocketStatusResolver
    let sourceName: String
    @Binding var full: Bool
    let choose: () -> Void, find: () -> Void, peek: (Card) -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            SegmentBar(selection: $panel, segments: [Segment(value: .cards, title: "Cards"), Segment(value: .ideas, title: "Suggestions")]).padding(.horizontal, 14).padding(.top, 12)
            HStack(spacing: 8) {
                Button(action: choose) {
                    HStack(spacing: 5) {
                        Text("From").foregroundStyle(.secondary)
                        Text(sourceName).fontWeight(.semibold).lineLimit(1)
                        Image(systemName: "chevron.down").font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                    }
                    .font(.subheadline).padding(.horizontal, 13).frame(minHeight: 38).background(theme.well, in: Capsule()).hitTarget()
                }
                .buttonStyle(.pressable).accessibilityLabel("Cards from: \(sourceName)").accessibilityIdentifier("spread-source")
                Spacer(minLength: 0)
                if m.draft.source != .collection && !m.isRearranging {
                    Button { onlyMine.toggle() } label: {
                        Label("Only mine", systemImage: onlyMine ? "checkmark" : "circle.dashed").font(.subheadline.weight(.medium)).lineLimit(1)
                            .foregroundStyle(onlyMine ? theme.onInk : Color.primary).padding(.horizontal, 12).frame(minHeight: 38).background(onlyMine ? theme.ink : theme.well, in: Capsule()).hitTarget()
                    }
                    .buttonStyle(.pressable).fixedSize().accessibilityLabel("Only cards I have").accessibilityAddTraits(onlyMine ? .isSelected : []).accessibilityIdentifier("spread-only-mine")
                }
                if panel == .cards {
                    Button(action: find) { Image(systemName: "magnifyingglass").font(.subheadline.weight(.semibold)).frame(width: 38, height: 38).background(theme.well, in: Circle()).hitTarget() }.buttonStyle(.pressable).accessibilityLabel("Find a card by name")
                }
            }
            .foregroundStyle(.primary).padding(.horizontal, 14).frame(height: 52)
            if panel == .cards { cards } else { SpreadIdeas(m: m, status: status, sourceName: sourceName) }
        }
        .background { theme.surface.clipShape(UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous)).shadow(color: theme.shadow, radius: 14, y: -2).ignoresSafeArea(edges: .bottom) }
    }

    @ViewBuilder private var cards: some View {
        let aside = (m.layout.tray + m.draft.whole.tray).filter { r in !m.refs.contains { $0.key == r.key } }
        if m.pool == nil { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        else if m.showing != nil {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) { ForEach(m.drawer) { tile($0).frame(width: 62) } }.padding(.horizontal, 14).padding(.vertical, 4)
            }
            .id(m.selected)   // the best match is at the start
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if !aside.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Set aside").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            ScrollView(.horizontal, showsIndicators: false) { HStack(spacing: 8) { ForEach(Array(aside.enumerated()), id: \.offset) { _, r in if let c = m.known[r.key] { tile(c).frame(width: 54) } } } }
                        }
                    }
                    if m.drawer.isEmpty { empty } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 62), spacing: 8)], spacing: 8) { ForEach(m.drawer) { tile($0) } }
                    }
                }
                .padding(.horizontal, 14).padding(.top, 2).padding(.bottom, 16)
            }
            .id(m.selected.map { "\($0.page) \($0.slot)" } ?? "")
        }
    }

    private func tile(_ c: SpreadCard) -> some View {
        let there = m.whereIs(c)
        return Button {
            if let there, m.selected == nil { m.selected = there; if m.showing != nil { m.showing = there.page } }          // shows where it is
            else if let there, let to = m.selected, to != there, m.slot(there)?.locked == false { m.move(there, to: to) }   // it can only be in one place
            else if there == nil, !m.place(c.ref) { full = true }
        } label: {
            CardPicture(card: c.card, maxPixel: 200).opacity(there == nil ? 1 : 0.35)
                .overlay(alignment: .bottomTrailing) { if status.isOwned(c.ref) { OwnedSeal(count: 1, size: 15).padding(2) } }
                .overlay { if there != nil { Image(systemName: "checkmark").font(.footnote.weight(.heavy)).foregroundStyle(theme.onInk).frame(width: 24, height: 24).background(theme.ink, in: Circle()) } }
        }
        .buttonStyle(.pressable)
        .draggable(DragPayload.encode(c.ref))
        .contextMenu {
            Button("Look at it", systemImage: "eye") { peek(c.card) }
            if there != nil { Button("Put in another copy", systemImage: "plus.square.on.square") { if !m.place(c.ref) { full = true } } }
        }
        .accessibilityLabel("\(c.card.title)\(status.isOwned(c.ref) ? ", yours" : "")\(there == nil ? "" : ", already on these pages")").accessibilityIdentifier("spread-card-\(c.card.id)")
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Text(onlyMine && m.draft.source != .collection ? "None of these cards are in your collection yet." : m.draft.source == .collection ? "Your collection is empty so far." : m.draft.source == .pages ? "There are no cards on these pages yet." : "No cards here.").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button(action: choose) { Text("Choose where cards come from") }.buttonStyle(PillStyle(kind: .soft, fills: false))
        }
        .frame(maxWidth: .infinity).padding(.vertical, 26)
    }
}

/// Ways to arrange the cards, each with the reason for what it did.
private struct SpreadIdeas: View {
    @Bindable var m: SpreadComposerModel
    let status: PocketStatusResolver
    let sourceName: String
    @Environment(\.theme) private var theme

    var body: some View {
        let open = m.open, ideas = m.ideas, said = m.state.said
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(intro(open.count)).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if open.isEmpty {
                    if !m.refs.isEmpty && !m.isRearranging { Button { m.use(.pages) } label: { Label("Rearrange the cards here", systemImage: "rectangle.2.swap") }.buttonStyle(.softPill) }
                } else if m.pool == nil { ProgressView().frame(maxWidth: .infinity, minHeight: 80) }
                else if ideas.isEmpty { Text("These cards are too few to suggest anything with. Choose another source above, or go on by hand.").font(.subheadline) }
                else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(alignment: .top, spacing: 10) { ForEach(ideas) { tile($0, said?.idea == $0) } }
                    }
                    .contentMargins(.horizontal, 14, for: .scrollContent).padding(.horizontal, -14)
                    .disabled(m.working).overlay { if m.working { ProgressView() } }
                }
                if let said { result(said) }
            }
            .padding(.horizontal, 14).padding(.top, 2).padding(.bottom, 16)
        }
        .id(sourceName)   // other cards: from the top again
    }

    private func intro(_ open: Int) -> String {
        if m.isRearranging { return open == 0 ? "Every card here is pinned or locked." : "Moves the \(cardCount(open)) on these pages. Pinned cards stay where they are." }
        if open == 0 { return "Every pocket holds a card you chose. Take some out to try others, or rearrange the ones that are here." }
        return m.refs.count - m.state.layout.pages.flatMap(\.slots).filter { m.state.suggested.contains($0.id) && $0.ref != nil && !m.state.pinned.contains($0.id) }.count > 0
            ? "Fills \(plural(open, "pocket")). Cards you put there yourself, or pinned, stay." : "Fills \(plural(open, "pocket")) with cards from \(sourceName)."
    }

    private func tile(_ i: SpreadIdea, _ on: Bool) -> some View {
        Button { Task { await m.suggest(i) } } label: {
            VStack(alignment: .leading, spacing: 6) {
                IdeaDiagram(idea: i).frame(height: 46)
                    .overlay(alignment: .topTrailing) { if on { Image(systemName: "arrow.clockwise").font(.caption2.weight(.bold)).foregroundStyle(theme.onInk).padding(5).background(theme.ink, in: Circle()).padding(-5) } }
                Text(i.title).font(.footnote.weight(.semibold)).lineLimit(1)
                Text(on ? "Tap for another try" : i.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(3, reservesSpace: true).multilineTextAlignment(.leading)
            }
            .foregroundStyle(.primary).padding(10).frame(width: 138, alignment: .leading)
            .background(theme.well, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.ink, lineWidth: on ? 2 : 0))
        }
        .buttonStyle(.pressable).accessibilityLabel("\(i.title). \(i.detail)").accessibilityHint(on ? "Tries another arrangement" : "Arranges the cards this way").accessibilityIdentifier("idea-\(i.rawValue)")
    }

    private func result(_ said: SpreadState.Said) -> some View {
        let refs = m.refs, need = refs.filter { !status.isOwned($0) }.count, free = m.state.nextFree() != nil
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(said.reasons, id: \.self) { Label($0, systemImage: said.idea == .connected ? "puzzlepiece.fill" : "sparkle").labelStyle(ReasonLabel()) }
                Label(need == 0 ? "All \(cardCount(refs.count)) are yours." : "\(refs.count - need) of \(cardCount(refs.count)) are yours, \(need) you still need.", systemImage: "checkmark.seal.fill").labelStyle(ReasonLabel())
                if free { Label("There weren't enough cards that fit to fill every pocket.", systemImage: "square.dashed").labelStyle(ReasonLabel()) }
                if m.onlyWay { Label("These cards allow no other way for this idea. Try another idea or more cards.", systemImage: "arrow.clockwise").labelStyle(ReasonLabel()) }
            }
            .font(.subheadline).accessibilityElement(children: .combine).accessibilityIdentifier("spread-reasons")
            SideBySide(spacing: 8) {
                Button { Task { await m.suggest(said.idea) } } label: { Text("Another try") }.buttonStyle(.softPill).accessibilityIdentifier("idea-again")
                if !m.isRearranging {
                    Button { m.pinSuggested() } label: { Text("Keep all") }.buttonStyle(.softPill).accessibilityHint("Pins every suggested card")
                    Button { m.clearSuggested() } label: { Text("Clear") }.buttonStyle(.softPill).accessibilityHint("Takes out suggested cards that aren't pinned")
                } else { Button { m.undo() } label: { Text("Put back") }.buttonStyle(.softPill) }
            }
            Note(said.idea == .connected ? "Which cards were printed as one picture is documented in the catalog." : said.idea == .families ? "Evolution lines are the Pokédex's. Placing them this way is a suggestion." : "Goes by colors measured on the artwork. It isn't an official connection between the cards.")
        }
        .disabled(m.working)
    }
}

private struct ReasonLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) { configuration.icon.font(.caption2).foregroundStyle(.secondary).frame(width: 14); configuration.title.fixedSize(horizontal: false, vertical: true) }
    }
}

/// What an idea does, drawn as two tiny pages.
struct IdeaDiagram: View {
    let idea: SpreadIdea
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<2, id: \.self) { p in
                Grid(horizontalSpacing: 2, verticalSpacing: 2) {
                    ForEach(0..<3, id: \.self) { r in
                        GridRow { ForEach(0..<3, id: \.self) { c in RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(color(p * 3 + c, r)) } }
                    }
                }
                .padding(3).background(theme.surface, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        }
        .accessibilityHidden(true)
    }
    private func color(_ x: Int, _ y: Int) -> Color {
        let pale = Color.primary.opacity(0.13)
        switch idea {
        case .flow: return [NamedColor.sky, .blue, .purple, .lilac, .pink, .red][x].color
        case .mirror: return [NamedColor.teal, .yellow, .orange, .orange, .yellow, .teal][x].color.opacity(y == 1 ? 1 : 0.6)
        case .focus: return x % 3 == 1 && y == 1 ? NamedColor.red.color : NamedColor.red.color.opacity(x % 3 == 1 || y == 1 ? 0.45 : 0.2)
        case .families: return ([NamedColor.lime, .orange, .sky][y].color).opacity([0.35, 0.65, 1][x % 3])
        case .dusk: return Color(white: 0.95 - Double(x) * 0.16)
        case .connected: return x < 2 && y < 2 ? NamedColor.blue.color : (x == 3 || x == 4) && y == 1 ? NamedColor.orange.color : pale
        }
    }
}
