import SwiftUI
import SwiftData

/// Editor state: every edit snapshots for undo, then autosaves to the binder. A step is the pages and the rule they follow.
@Observable @MainActor
final class BinderEditorModel {
    let binder: Binder
    var layout: BinderLayout
    struct Step: Equatable { let layout: BinderLayout, rule: BinderRule }
    var history = History<Step>()
    var pageIndex = 0
    var selected: SlotAddress?
    var selectedTray: Int?
    var placeMode: PlaceMode = .swap

    init(binder: Binder) { self.binder = binder; layout = binder.layout; if layout.pages.isEmpty { BinderEngine.addPage(&layout) } }

    func edit(rule: BinderRule? = nil, _ f: (inout BinderLayout) -> Void) {
        var l = layout; f(&l)
        let before = now, next = Step(layout: l, rule: rule ?? before.rule)
        guard next != before else { return }
        history.record(before); take(next)
        pageIndex = min(pageIndex, max(layout.pages.count - 1, 0))
    }
    func undo() { if let s = history.undo(now) { take(s); settle() } }
    func redo() { if let s = history.redo(now) { take(s); settle() } }
    private var now: Step { Step(layout: layout, rule: binder.rule) }
    private func take(_ s: Step) {     // autosave
        if layout != s.layout { layout = s.layout; binder.layout = s.layout }
        if binder.rule != s.rule { binder.rule = s.rule }
    }

    /// The binder was changed elsewhere, by the scanner or from a card's page. Taken over as a step that can be undone.
    func adopt() {
        let l = binder.layout
        guard l != layout, !l.pages.isEmpty else { return }
        history.record(now); layout = l; settle()
    }
    private func settle() { selected = nil; selectedTray = nil; turn(to: pageIndex) }
    func turn(to page: Int) { pageIndex = min(max(page, 0), max(layout.pages.count - 1, 0)) }

    var spread: Spread { BinderEngine.spread(of: pageIndex, count: layout.pages.count, firstLeft: binder.firstPageLeft) }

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
    @Environment(AppModel.self) private var app
    @State private var m: BinderEditorModel?

    var body: some View {
        Group {
            if let m { BinderEditorContent(m: m) } else { ProgressView() }
        }
        .onAppear { let now = m ?? BinderEditorModel(binder: binder); turn(now); m = now }
        .onChange(of: app.pageTurn) { if let m { turn(m) } }
    }

    /// Whoever opened the binder may want a certain page of it.
    private func turn(_ m: BinderEditorModel) {
        guard let t = app.pageTurn, t.binder == binder.id else { return }
        app.pageTurn = nil
        m.adopt(); m.turn(to: t.page)
    }
}

struct BinderEditorContent: View {
    @Bindable var m: BinderEditorModel
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.pocketStatus) private var status
    @Environment(\.portfolios) private var portfolios
    @State private var renaming = false
    @State private var newName = ""
    @State private var modeSheet = false
    @State private var printSheet = false
    @State private var composing: Composing?
    /// Where a card chosen in the picker goes: one pocket, or the first free one.
    @State private var picking: PickTarget?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct Composing: Identifiable { let id = UUID(); let model: SpreadComposerModel }
    struct PickTarget: Identifiable { let slot: SlotAddress?; var id: String { slot.map { "\($0.page):\($0.slot)" } ?? "any" } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {   // close together, so that a whole page and what can be done with it stand above the tab bar
                HStack(spacing: 2) { PageStrip(m: m); steps }
                if let page = m.layout.pages[safe: m.pageIndex] {
                    VStack(spacing: 6) {
                        BinderSheetView(m: m, page: page, pageIndex: m.pageIndex, isLeft: m.spread.left == m.pageIndex, status: status) { picking = PickTarget(slot: $0) }
                            .modifier(PageCelebration(page: page.id, finished: page.isFinished(status)))
                            .id(page.id).transition(PageTurn.transition(left: m.spread.left == m.pageIndex, still: reduceMotion))
                        pager(page)
                    }
                    SideBySide(spacing: 10) {
                        Button { compose() } label: { Label(design("–"), systemImage: "book.pages") }
                            .buttonStyle(PillStyle(kind: .soft, inset: 10)).accessibilityLabel(design(" and ")).accessibilityIdentifier("compose-spread")
                        if app.gates.isOpen(.scanner) {
                            Button { app.scan(into: m.binder, page: m.pageIndex) } label: { Label("Scan cards in", systemImage: "viewfinder") }.buttonStyle(PillStyle(kind: .soft, inset: 10)).accessibilityIdentifier("binder-scan")
                        }
                    }
                }
                TrayView(m: m).padding(.top, 10)
                whole.padding(.top, 10)
            }
            .padding(.horizontal, Metrics.margin).padding(.top, 8).padding(.bottom, 28)
            .tint(theme.accent).pageWide()
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if m.selected != nil || m.selectedTray != nil { PocketActionBar(m: m).transition(.move(edge: .bottom).combined(with: .opacity)) }
        }
        .animation(.snappy(duration: 0.25), value: m.selected)
        .animation(.snappy(duration: 0.25), value: m.selectedTray)
        .animation(.snappy(duration: 0.38), value: m.pageIndex)
        .sensoryFeedback(.selection, trigger: m.selected)
        .sensoryFeedback(.impact(weight: .light), trigger: m.layout.placedRefs)
        .navigationTitle(m.binder.name).navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .alert("Rename page", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Save") { m.edit { BinderEngine.renamePage(&$0, m.pageIndex, newName) } }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $modeSheet) { ModeChangeSheet(m: m) }
        .sheet(isPresented: $printSheet) { PrintSetupView(binder: m.binder, layout: m.layout) }
        .fullScreenCover(item: $composing) { c in
            SpreadComposer(c.model, save: { d in m.edit { $0 = d.saved(into: $0) }; composing = nil }, close: { composing = nil })
        }
        .onChange(of: m.binder.layoutData) { m.adopt() }
        .sheet(item: $picking) { target in
            CardPickerSheet { ref in
                m.edit { l in
                    if let a = target.slot { BinderEngine.place(&l, ref: ref, at: a, mode: .swap) } else { BinderEngine.fill(&l, refs: [ref]) }
                }
            }
        }
        .accessibilityIdentifier("binder-editor")
    }

    /// The pages lying open now, as one picture. An unsaved design of the same two pages is taken up again.
    private func compose() {
        let (whole, spread, added) = SpreadDraft.of(m.layout, page: m.pageIndex, firstLeft: m.binder.firstPageLeft)
        let pages = spread.pages.map { whole.pages[$0] }
        if var d = SpreadDrafts.standard.resume(m.binder.id, pages: Array(pages.prefix(spread.pages.count - added))) {
            d.name = m.binder.name; d.firstLeft = m.binder.firstPageLeft
            let (now, added) = d.onto(m.layout)
            composing = Composing(model: SpreadComposerModel(now, added: added))
        } else {
            composing = Composing(model: SpreadComposerModel(SpreadDraft(binder: m.binder.id, name: m.binder.name, isNew: false, mode: m.binder.mode, firstLeft: m.binder.firstPageLeft, whole: whole, left: spread.left, right: spread.right,
                                                                         state: SpreadState(layout: BinderLayout(pages: pages)), source: .collection), added: added))
        }
    }

    private var steps: some View {
        HStack(spacing: 0) {
            Button { m.undo() } label: { Image(systemName: "arrow.uturn.backward").hitTarget() }.disabled(!m.history.canUndo).accessibilityLabel("Undo")
            Button { m.redo() } label: { Image(systemName: "arrow.uturn.forward").hitTarget() }.disabled(!m.history.canRedo).accessibilityLabel("Redo")
        }
        .font(.body.weight(.semibold)).padding(.trailing, -8)
    }

    /// The binder as a whole, and what the marks on its cards mean.
    private var whole: some View {
        let refs = m.layout.placedRefs
        let have = refs.filter(status.isOwned).count
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 13) {
                ProgressRing(value: refs.isEmpty ? 0 : Double(have) / Double(refs.count), size: 38, line: 5)
                VStack(alignment: .leading, spacing: 1) {
                    Text(refs.isEmpty ? "No cards yet" : "\(have) of \(refs.count) collected").font(.headline)
                    Text(m.binder.mode == .custom ? "Arranged by you" : m.binder.mode == .artwork ? "One pocket per artwork" : "One pocket per printing").font(.footnote).foregroundStyle(.quiet)
                }
            }
            .accessibilityElement(children: .combine)
            LegendView()
        }
        .frame(maxWidth: .infinity, alignment: .leading).surface()
    }

    private func pager(_ page: BinderPage) -> some View {
        let refs = page.slots.compactMap(\.ref), all = m.layout.placedRefs
        let here = refs.filter(status.isOwned).count
        return HStack {
            Button { m.pageIndex -= 1 } label: { Image(systemName: "chevron.left").hitTarget() }.disabled(m.pageIndex == 0).accessibilityLabel("Previous page")
            Spacer()
            VStack(spacing: 1) {
                Text("Page \(m.pageIndex + 1) of \(m.layout.pages.count), \(m.spread.left == m.pageIndex ? "left" : "right")").font(.subheadline.weight(.semibold).monospacedDigit())
                Text(refs.isEmpty ? "Tap a pocket to fill it" : "\(here) of \(refs.count) collected" + (all.count == refs.count ? "" : " here, \(all.filter(status.isOwned).count) of \(all.count) in all"))
                    .font(.caption).foregroundStyle(.quiet).fits(downTo: 0.8)
            }
            Spacer()
            Button { m.pageIndex += 1 } label: { Image(systemName: "chevron.right").hitTarget() }.disabled(m.pageIndex >= m.layout.pages.count - 1).accessibilityLabel("Next page")
        }
        .font(.body.weight(.semibold))
    }

    /// Puts the cards of a portfolio, or all you have, into the free pockets and onto new pages. It is one step to undo.
    private func take(_ p: PortfolioName?) {
        let copies = ((try? m.binder.modelContext?.fetch(FetchDescriptor<Holding>())) ?? []).filter { p == nil || $0.portfolioID == p?.id }
        let new = app.missing(copies, in: m.layout), from = p.map { "“\($0.name)”" } ?? "your collection"
        guard !new.isEmpty else { app.made = Made(text: copies.isEmpty ? "There are no cards in \(from) yet" : "All cards of \(from) are in this binder already"); return }
        m.edit { BinderEngine.fill(&$0, refs: new) }
        app.made = Made(text: "Added \(cardCount(new.count)) from \(from)")
    }

    /// Two pages that lie side by side are designed together.
    private func design(_ and: String) -> String {
        let open = m.spread.pages.map { $0 + 1 }
        return open.count == 2 ? "Design pages \(open[0])\(and)\(open[1])" : "Design this page"
    }

    @ToolbarContentBuilder var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button("Add card…", systemImage: "plus.rectangle.on.rectangle") { picking = PickTarget(slot: nil) }
                if status.owned.count > 0 {
                    Menu("Add cards I own", systemImage: "folder") {
                        Button("All my cards") { take(nil) }
                        if !portfolios.isEmpty { Section("Portfolios") { ForEach(portfolios) { p in Button(p.name) { take(p) } } } }
                    }
                }
                Button(design("–") + "…", systemImage: "book.pages") { compose() }
                if app.gates.isOpen(.scanner) { Button("Scan cards into it…", systemImage: "viewfinder") { app.scan(into: m.binder, page: m.pageIndex) } }
                Button("Print / PDF…", systemImage: "printer") { printSheet = true }
                Menu("Page", systemImage: "doc") {
                    Button("Add page") { m.edit { BinderEngine.addPage(&$0) }; m.pageIndex = m.layout.pages.count - 1 }
                    Button("Insert page here") { m.edit { BinderEngine.addPage(&$0, at: m.pageIndex) } }
                    Button("Duplicate page") { m.edit { BinderEngine.duplicatePage(&$0, m.pageIndex) } }
                    Button("Rename page") { newName = m.layout.title(m.pageIndex); renaming = true }
                    Button("Move page left") { m.edit { BinderEngine.movePage(&$0, from: m.pageIndex, to: m.pageIndex - 1) }; m.pageIndex = max(0, m.pageIndex - 1) }.disabled(m.pageIndex == 0)
                    Button("Move page right") { m.edit { BinderEngine.movePage(&$0, from: m.pageIndex, to: m.pageIndex + 1) }; m.pageIndex = min(m.layout.pages.count - 1, m.pageIndex + 1) }.disabled(m.pageIndex >= m.layout.pages.count - 1)
                    Button("Delete page (cards go to tray)", role: .destructive) { m.edit { BinderEngine.deletePage(&$0, m.pageIndex) } }
                }
                Menu("Pockets on this page", systemImage: "square.grid.3x3") {
                    ForEach(1...4, id: \.self) { c in
                        Menu("\(c) across") {
                            ForEach(1...4, id: \.self) { r in
                                Button("\(c) × \(r)") { m.edit { BinderEngine.setLayout(&$0, page: m.pageIndex, columns: c, rows: r) } }
                            }
                        }
                    }
                }
                Button("Change mode…", systemImage: "rectangle.2.swap") { modeSheet = true }
                Button("Sort by set and number", systemImage: "arrow.up.arrow.down") {
                    let places = app.catalog?.shelfPlaces(m.layout.placedRefs.map(\.cardID)) ?? [:]
                    m.edit { BinderEngine.sort(&$0) { places[$0.cardID] ?? "9999 " + $0.cardID } }
                }
                Picker("First page", selection: Binding(get: { m.binder.firstPageLeft }, set: { m.binder.firstPageLeft = $0 })) { Text("On the right, facing the cover").tag(false); Text("On the left, beside page 2").tag(true) }.pickerStyle(.menu)
                Picker("When a pocket is taken", selection: $m.placeMode) { ForEach(PlaceMode.allCases) { Text($0.title).tag($0) } }.pickerStyle(.menu)
            } label: { Image(systemName: "ellipsis.circle") }
            .accessibilityLabel("Binder actions").accessibilityIdentifier("binder-menu")
        }
    }
}

/// Page tabs. Drop a card on one to move it to that page.
struct PageStrip: View {
    @Bindable var m: BinderEditorModel
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(Array(m.layout.pages.enumerated()), id: \.element.id) { i, p in
                        Button { m.pageIndex = i } label: { Chip(title: m.layout.title(i), selected: i == m.pageIndex) }
                            .buttonStyle(.pressable).id(p.id)
                            .accessibilityLabel("\(m.layout.title(i)), \(p.columns) by \(p.rows)")
                            .dropDestination(for: String.self) { items, _ in
                                guard let a = DragPayload.address(items.first) else { return false }
                                m.edit { BinderEngine.move(&$0, from: a, toPage: i) }; return true
                            }
                    }
                    Button { m.edit { BinderEngine.addPage(&$0) }; m.pageIndex = m.layout.pages.count - 1 } label: { Chip(title: "Add", symbol: "plus") }
                        .buttonStyle(.pressable).accessibilityLabel("Add page")
                }
                .padding(.leading, Metrics.margin).padding(.trailing, 16)
            }
            .mask { HStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 16) } }
            .padding(.leading, -Metrics.margin)
            .onChange(of: m.pageIndex) { if let p = m.layout.pages[safe: m.pageIndex] { withAnimation(.snappy) { proxy.scrollTo(p.id, anchor: .center) } } }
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
    /// A card that isn't in a pocket yet, by its pocket key.
    static func encode(_ r: PocketRef) -> String { "ref:" + r.key }
    static func ref(_ s: String?) -> String? { s.flatMap { $0.hasPrefix("ref:") ? String($0.dropFirst(4)) : nil } }
}

/// One page of the binder: a sheet with punched holes and a pocket for every card.
struct BinderSheetView: View {
    @Bindable var m: BinderEditorModel
    let page: BinderPage
    let pageIndex: Int
    /// The rings are on the inner side: on the right of a left-hand page.
    var isLeft = false
    let status: PocketStatusResolver
    let onFill: (SlotAddress) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme

    var body: some View {
        let gap: CGFloat = page.columns > 3 ? 7 : 9
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: page.columns), spacing: gap) {
            ForEach(Array(page.slots.enumerated()), id: \.element.id) { i, slot in
                let a = SlotAddress(page: pageIndex, slot: i)
                PocketCell(slot: slot, status: status.status(slot), selected: m.selected == a, targeted: (m.selected != nil && m.selected != a || m.selectedTray != nil) && !slot.locked)
                    .onTapGesture { tap(a, slot) }
                    .draggable(DragPayload.encode(a))
                    .dropDestination(for: String.self) { items, _ in drop(items.first, at: a) }
                    .contextMenu { menu(a, slot) }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { tap(a, slot) }
            }
        }
        .padding(.vertical, 11).padding(isLeft ? .leading : .trailing, 11).padding(isLeft ? .trailing : .leading, 27).frame(maxWidth: .infinity)
        .overlay(alignment: isLeft ? .trailing : .leading) {
            VStack { ForEach(0..<3, id: \.self) { i in if i > 0 { Spacer() }; Circle().fill(theme.paper).overlay(Circle().strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)).frame(width: 13, height: 13) } }
                .padding(.vertical, 34).frame(width: 27).accessibilityHidden(true)
        }
        .background(theme.surface, in: UnevenRoundedRectangle(topLeadingRadius: isLeft ? 18 : 6, bottomLeadingRadius: isLeft ? 18 : 6, bottomTrailingRadius: isLeft ? 6 : 18, topTrailingRadius: isLeft ? 6 : 18, style: .continuous))
        .shadow(color: theme.shadow, radius: 10, y: 5)
    }

    /// With nothing picked up, an empty pocket asks for a card; otherwise the picked-up card goes there.
    private func tap(_ a: SlotAddress, _ slot: PocketSlot) {
        if m.selected == nil && m.selectedTray == nil && slot.ref == nil && !slot.locked { onFill(a) } else { m.tap(a) }
    }

    func drop(_ s: String?, at a: SlotAddress) -> Bool {
        if let from = DragPayload.address(s), let ref = BinderEngine.slot(m.layout, from)?.ref {
            m.edit { BinderEngine.place(&$0, ref: ref, at: a, mode: m.placeMode, from: from) }; return true
        }
        if let t = DragPayload.tray(s) { m.edit { BinderEngine.placeFromTray(&$0, trayIndex: t, at: a, mode: m.placeMode) }; return true }
        return false
    }

    @ViewBuilder func menu(_ a: SlotAddress, _ slot: PocketSlot) -> some View {
        if let r = slot.ref { Button("Open card", systemImage: "rectangle.portrait") { app.open(.card(r.cardID)) } }
        Button(slot.locked ? "Unlock pocket" : "Lock pocket", systemImage: slot.locked ? "lock.open" : "lock") { m.edit { BinderEngine.toggleLock(&$0, a) } }
        if slot.ref != nil && !slot.locked {
            Menu("Move to…") {
                ForEach(Array(m.layout.pages.enumerated()), id: \.element.id) { i, _ in
                    Button(m.layout.title(i)) { m.edit { BinderEngine.move(&$0, from: a, toPage: i) } }
                }
            }
            Button("Remove from binder (collection unchanged)", systemImage: "minus.circle", role: .destructive) { m.edit { BinderEngine.remove(&$0, a) } }
        }
    }
}

/// A pocket. Cards you have sit in it in full color; the ones you still need are ghosts.
struct PocketCell: View {
    let slot: PocketSlot
    let status: PocketStatus
    let selected: Bool
    var targeted = false
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme

    var body: some View {
        let card = slot.ref.flatMap { app.catalog?.card($0.cardID) }
        ZStack {
            if let card {
                CardPicture(card: card, maxPixel: 300)
                    .saturation(status == .owned ? 1 : 0).opacity(status == .owned ? 1 : 0.34)
            } else {
                CardShape().fill(theme.well).aspectRatio(63.0 / 88.0, contentMode: .fit)
                    .overlay { Image(systemName: slot.locked ? "lock.fill" : slot.ref != nil ? "questionmark" : "plus").font(.body.weight(.semibold)).foregroundStyle(.tertiary) }
            }
        }
        .overlay { PocketShine() }
        .overlay(alignment: .bottomTrailing) {
            Group {
                switch status {
                case .owned: OwnedSeal(count: 1, size: 17)
                case .wanted: Image(systemName: "star.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(theme.onInk).frame(width: 17, height: 17).background(theme.ink, in: Circle())
                case .need, .empty, .locked: EmptyView()
                }
            }
            .padding(3)
        }
        .overlay(alignment: .topTrailing) {
            if slot.locked && slot.ref != nil { Image(systemName: "lock.fill").font(.system(size: 9, weight: .bold)).frame(width: 17, height: 17).background(theme.surface, in: Circle()).padding(3) }
        }
        .overlay {
            if selected { CardShape(inset: -2.5).strokeBorder(theme.accent, lineWidth: 3) }
            else if targeted { CardShape().strokeBorder(theme.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])) }
        }
        .scaleEffect(selected ? 1.05 : 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(card?.title ?? "Empty pocket"), \(status.rawValue)\(slot.locked ? ", locked" : "")\(selected ? ", selected" : "")")
    }
}

/// Shown while a card is picked up: what it is, what to do with it, and what happens if the pocket is taken.
struct PocketActionBar: View {
    @Bindable var m: BinderEditorModel
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    var body: some View {
        let slot = m.selected.flatMap { BinderEngine.slot(m.layout, $0) }
        let ref = slot?.ref ?? m.selectedTray.flatMap { m.layout.tray[safe: $0] }
        let card = ref.flatMap { app.catalog?.card($0.cardID) }
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                if let card { CardPicture(card: card, maxPixel: 140).frame(width: 34) }
                VStack(alignment: .leading, spacing: 1) {
                    Lettering(card?.title ?? "Card", .row).lineLimit(2)
                    Text(slot?.locked == true ? "Unlock it to move it" : "Tap a pocket to put it there").font(.footnote).foregroundStyle(.quiet)
                }
                Spacer(minLength: 0)
                Button { m.selected = nil; m.selectedTray = nil } label: { Image(systemName: "xmark").font(.subheadline.weight(.bold)).frame(width: 34, height: 34).background(theme.well, in: Circle()).hitTarget() }
                    .accessibilityLabel("Put it back")
            }
            SegmentBar(selection: $m.placeMode, segments: PlaceMode.allCases.map { Segment(value: $0, title: $0.title) })
            HStack(spacing: 8) {
                if let ref { action("Open", "rectangle.portrait") { app.open(.card(ref.cardID)) } }
                if let a = m.selected, let slot {
                    action(slot.locked ? "Unlock" : "Lock", slot.locked ? "lock.open" : "lock") { m.edit { BinderEngine.toggleLock(&$0, a) } }
                    if !slot.locked { action("Remove", "minus.circle") { m.edit { BinderEngine.remove(&$0, a) }; m.selected = nil } }
                }
                if let t = m.selectedTray, m.layout.tray.indices.contains(t) { action("Remove", "minus.circle") { m.edit { $0.tray.remove(at: t) }; m.selectedTray = nil } }
            }
        }
        .foregroundStyle(.primary)
        .padding(14)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
        .shadow(color: theme.shadow, radius: 16, y: 4)
        .padding(.horizontal, 14).padding(.vertical, 8)
    }
    private func action(_ title: String, _ symbol: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) { Label(title, systemImage: symbol) }.buttonStyle(PillStyle(kind: .soft, inset: 8))
    }
}

struct TrayView: View {
    @Bindable var m: BinderEditorModel
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: m.layout.tray.isEmpty ? "Tray" : "Tray (\(m.layout.tray.count))",
                          subtitle: m.layout.tray.isEmpty ? "Drop a card here to take it off its page. Cards that no longer fit land here too." : "Off the page, still in this binder. Tap one, then a pocket.") {
                if !m.layout.tray.isEmpty {
                    Menu {
                        Button("Put them into free pockets", systemImage: "square.grid.3x3") { m.selectedTray = nil; m.edit { let cards = $0.tray; $0.tray = []; BinderEngine.fill(&$0, refs: cards) } }
                        Button("Take them out of the binder", systemImage: "minus.circle", role: .destructive) { m.selectedTray = nil; m.edit { $0.tray = [] } }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(.quiet).hitTarget() }
                    .padding(.trailing, -10).accessibilityLabel("Options for the tray").accessibilityIdentifier("tray-menu")
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    if m.layout.tray.isEmpty {
                        CardShape().strokeBorder(Color.primary.opacity(0.2), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])).frame(width: 58, height: 58 * 88 / 63).accessibilityHidden(true)
                    }
                    ForEach(Array(m.layout.tray.enumerated()), id: \.offset) { i, r in
                        let card = app.catalog?.card(r.cardID)
                        Button { m.selectedTray = (m.selectedTray == i ? nil : i); m.selected = nil } label: {
                            Group {
                                if let card { CardPicture(card: card, maxPixel: 200) }
                                else { CardShape().fill(theme.well).aspectRatio(63.0 / 88.0, contentMode: .fit).overlay { Text(r.cardID).font(.system(size: 8)).padding(3) } }
                            }
                            .frame(width: 58)
                            .overlay { if m.selectedTray == i { CardShape(inset: -2.5).strokeBorder(theme.accent, lineWidth: 3) } }
                        }
                        .buttonStyle(.pressable)
                        .draggable("tray:\(i)")
                        .accessibilityLabel("Unplaced: \(card?.title ?? r.cardID)\(m.selectedTray == i ? ", selected" : "")")
                    }
                }
                .padding(4)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .dropDestination(for: String.self) { items, _ in
                guard let a = DragPayload.address(items.first), let ref = BinderEngine.slot(m.layout, a)?.ref else { return false }
                m.edit { l in BinderEngine.remove(&l, a); l.tray.append(ref) }; return true
            }
        }
    }
}

struct LegendView: View {
    var body: some View {
        FlowLayout(spacing: 12) { ForEach(PocketStatus.allCases, id: \.self) { StatusLabel(status: $0) } }
            .foregroundStyle(.quiet).accessibilityElement(children: .contain).accessibilityLabel("Legend")
    }
}

struct ModeChangeSheet: View {
    @Bindable var m: BinderEditorModel
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.owned) private var owned
    @State private var mode: BinderMode = .artwork
    @State private var rep: RepresentativePreference = .ownedFirst
    @State private var wcd = false
    @State private var jumbo = false
    @State private var errors = false

    var body: some View {
        let preview = computed()
        PaperNavigationStack {
            Form {
                Section("One pocket for each") {
                    Picker("Mode", selection: $mode) { Text("Artwork").tag(BinderMode.artwork); Text("Printing").tag(BinderMode.printing); Text("Card I pick").tag(BinderMode.custom) }
                        .pickerStyle(.segmented).labelsHidden()
                    if mode == .artwork { MenuRow("Show the", $rep, RepresentativePreference.allCases.map { ($0.title, $0) }) }
                    if mode == .printing {
                        Toggle("World Championship decks", isOn: $wcd)
                        Toggle("Jumbo cards", isOn: $jumbo)
                        Toggle("Error cards", isOn: $errors)
                    }
                }
                .listRowBackground(theme.surface)
                Section("What changes") {
                    if let p = preview?.1 {
                        LabeledContent("Cards now", value: "\(p.beforePockets)")
                        LabeledContent("Cards after", value: "\(p.afterPockets)")
                        LabeledContent("Added", value: "\(p.added)")
                        LabeledContent("Moved to the tray", value: "\(p.toTray)")
                        LabeledContent("Locked, kept in place", value: "\(p.lockedKept)")
                    } else {
                        Text("Only the mode changes. The pockets stay as they are.").font(.callout).foregroundStyle(.quiet)
                    }
                }
                .listRowBackground(theme.surface)
            }
            .tint(theme.accent)
            .navigationTitle("Change mode").navigationBarTitleDisplayMode(.inline)
            .onAppear { mode = m.binder.mode; rep = m.binder.representative; wcd = m.binder.includeWorldChampionship; jumbo = m.binder.includeJumbo; errors = m.binder.includeErrors }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Apply") { m.edit(rule: rule) { if let p = preview { $0 = p.0 } }; dismiss() }
                }
            }
        }
    }

    private var rule: BinderRule { BinderRule(mode: mode, shows: rep, championships: wcd, jumbo: jumbo, errors: errors) }

    func computed() -> (BinderLayout, ModeChangePreview)? {
        guard let catalog = app.catalog, let src = m.binder.source, src.kind == .species, let dex = Int(src.parameter) else { return nil }
        let scope: LanguageScope = src.languages.count == 2 ? .both : (src.languages.first == "ja" ? .ja : .en)
        let probe = Binder(name: "", mode: mode)
        probe.rule = rule
        let refs = BinderTargets.refs(cards: catalog.cards(species: dex, scope: scope), mode: mode, binder: probe, catalog: catalog, owned: owned, counting: app.counting)
        let first = m.layout.pages.first
        return BinderEngine.retarget(m.layout, to: refs, columns: first?.columns ?? 3, rows: first?.rows ?? 3)
    }
}

/// Finds cards and says where they go: one into a pocket, or as many as you like onto a list or the wishlist.
struct CardPickerSheet: View {
    enum Target { case pocket((PocketRef) -> Void), list(UserList), wishlist }
    private let target: Target
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Kept(sort: \Holding.createdAt, order: .reverse) private var holdings: [Holding]
    @Kept(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }, sort: WishlistEntry.order) private var wishes: [WishlistEntry]
    @State private var source = PickSource.catalog
    @State private var query = ""
    @State private var notOwned = false
    @State private var chosen: Card?
    /// Wishes made here: a second tap takes them back. Older ones are changed on the wishlist, where all there is to them shows.
    @State private var wished: [String: WishlistEntry] = [:]
    @State private var taps = 0
    @FocusState private var typing: Bool
    /// The last answer, until the next one is there. None before the first.
    @State private var found: Found?

    private struct Search: Equatable { let source: PickSource, query: String, scope: LanguageScope, notOwned: Bool, copies: Int, wishes: Int }
    /// `asked` is false for the catalog before a word is typed. What the page says goes by the question that was answered, not by
    /// the one just typed: that one has no answer yet.
    private struct Found { let cards: [Card], isAll: Bool, source: PickSource, asked: Bool }

    init(onPick: @escaping (PocketRef) -> Void) { target = .pocket(onPick) }
    init(_ target: Target) { self.target = target }

    enum PickSource: String, CaseIterable, Identifiable { case catalog = "Catalog", owned = "Owned", wishlist = "Wishlist"; var id: String { rawValue } }
    private var many: Bool { if case .pocket = target { false } else { true } }
    private var sources: [PickSource] { if case .wishlist = target { [.catalog, .owned] } else { PickSource.allCases } }

    var body: some View {
        let list = found?.cards ?? [], there = present
        PaperNavigationStack {
            // The search stays in reach over the results, and “Done” beside it: a search in the bar would hide it while one types.
            VStack(spacing: 0) {
                VStack(spacing: 12) {
                    SearchField(text: $query, prompt: "Name, set or number", focus: $typing)
                    SegmentBar(selection: $source, segments: sources.map { Segment(value: $0, title: $0.rawValue) })
                }
                .padding(.horizontal, Metrics.margin).padding(.top, 6).padding(.bottom, 10)
                ScrollViewReader { proxy in ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            ScopePicker()
                            Spacer()
                            Button { notOwned.toggle() } label: { Chip(title: "Only ones I need", selected: notOwned) }.buttonStyle(.pressable)
                        }
                        if list.isEmpty {
                            if let found {
                                EmptyStateView(symbol: "magnifyingglass", title: found.asked ? "Nothing here" : "Find a card",
                                               message: found.source == .catalog ? "Type a name, a set or the number printed on the card, or some of each: “pikachu 151”." : "No card matches. Try another source or language.")
                            }
                        } else {
                            LongPanel(items: list) { c in row(c, on: there.contains(c.id)) }
                            if found?.isAll == false { Note("Not all that fit are here. Add the set or the number to find the others.") }
                        }
                    }
                    .padding(.horizontal, Metrics.margin).padding(.vertical, 6).id(pageStart).pageWide()
                }
                .scrollDismissesKeyboard(.immediately)
                .startsOver(query, proxy)
                .onChange(of: source) { proxy.scrollTo(pageStart, anchor: .top) } }
            }
            .tint(theme.accent)
            .task { typing = source == .catalog }
            .task(id: Search(source: source, query: query, scope: app.scope, notOwned: notOwned, copies: holdings.count, wishes: source == .wishlist ? wishes.count : 0)) {
                if !query.isEmpty { try? await Task.sleep(for: .milliseconds(120)) }   // while one types
                guard !Task.isCancelled else { return }
                let answer = await results()
                if !Task.isCancelled { found = answer }
            }
            .onChange(of: source) { if source != .catalog { typing = false } }
            .navigationTitle(many ? "Add cards" : "Add card").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if many { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("pick-done") } }
                else { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            }
            .confirmationDialog("Which version?", isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } }), titleVisibility: .visible) {
                if let c = chosen {
                    ForEach(app.catalog?.variants(card: c.id) ?? []) { v in
                        Button(v.name) { place(c, v.variantID) }
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: taps)
        }
    }

    @ViewBuilder private func row(_ c: Card, on: Bool) -> some View {
        let old = on && wished[c.id] == nil && { if case .wishlist = target { true } else { false } }()
        Button { choose(c, on: on) } label: {
            CardRow(card: c, detail: old ? "Already on your wishlist" : nil) {
                Image(systemName: on ? "checkmark.circle.fill" : many ? "circle" : "plus.circle.fill").font(.title3).foregroundStyle(many && !on ? Color.primary.opacity(0.22) : theme.accent)
            }
        }
        .buttonStyle(.plain).disabled(old).opacity(old ? 0.6 : 1)
        .accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("pick-\(c.id)")
    }

    /// Where the cards go: which of them are there already.
    private var present: Set<String> {
        switch target {
        case .pocket: []
        case .list(let l): Set(l.cardIDs)
        case .wishlist: Set(wishes.filter { $0.kind == .printing }.compactMap(\.cardID))
        }
    }

    private func choose(_ c: Card, on: Bool) {
        taps += 1
        switch target {
        case .pocket:       // asks which version only when there is more than one
            let variants = app.catalog?.variants(card: c.id) ?? []
            if variants.count > 1 { chosen = c } else { place(c, variants.first?.variantID ?? c.defaultVariant) }
        case .list(let l):
            if on { l.cardIDs.removeAll { $0 == c.id } } else { l.cardIDs.append(c.id) }
        case .wishlist:
            if let w = wished.removeValue(forKey: c.id) { app.remove(w) }
            else if !on { let w = WishlistEntry(printing: c.id, variantID: nil, name: c.title); context.insert(w); wished[c.id] = w }
        }
    }
    private func place(_ c: Card, _ variant: String?) {
        if case .pocket(let onPick) = target { onPick(PocketRef(kind: .printing, cardID: c.id, variantID: variant)) }
        dismiss()
    }

    private func results() async -> Found {
        let source = source, query = query, asked = source != .catalog || !query.isEmpty
        guard let cat = app.catalog else { return Found(cards: [], isAll: true, source: source, asked: asked) }
        let scope = app.scope, own = holdings.map(\.cardID), owned = notOwned ? Set(own) : []   // the latest first
        let wanted = source == .wishlist ? wishes.compactMap(\.cardID) : []
        return await Task.detached(priority: .userInitiated) {
            var list = source == .catalog ? cat.search(query, scope: scope) : cat.cards(ids: source == .owned ? own : wanted).filter { scope.includes($0.language) }
            let isAll = source != .catalog || list.count < CatalogStore.mostFound
            if source != .catalog && !Typed(query).isEmpty { let fits = cat.matching(query, scope: scope); list = list.filter { fits.contains($0.id) } }
            return Found(cards: owned.isEmpty ? list : list.filter { !owned.contains($0.id) }, isAll: isAll, source: source, asked: asked)
        }.value
    }
}
