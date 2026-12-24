import SwiftUI
import SwiftData

// Around the composer: where a spread begins, where its cards come from, looking at it large, and seeing what changes
// before it is saved.

/// Cards to start a spread from, and what they are called.
struct BinderSeed: Identifiable, Hashable {
    let id = UUID()
    let title: String
    let cards: [Card]
}

extension View {
    /// Opens the composer with some cards, once a binder for them has been chosen.
    func spreadComposer(_ seed: Binding<BinderSeed?>) -> some View { fullScreenCover(item: seed) { SpreadStart(seed: $0) } }
}

// MARK: Which binder

struct SpreadStart: View {
    let seed: BinderSeed?
    /// A spread that was begun earlier.
    var draft: SpreadDraft? = nil
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(sort: \Binder.updatedAt, order: .reverse) private var binders: [Binder]
    @State private var name = ""
    @State private var columns = 3
    @State private var rows = 3
    @State private var firstLeft = false
    @State private var composing: SpreadComposerModel?
    @State private var saved: Saved?

    struct Saved { let binder: Binder; let before: BinderLayout?; let draft: SpreadDraft }

    var body: some View {
        Group {
            if let saved { SpreadSaved(binder: saved.binder, before: saved.before, draft: saved.draft, close: { dismiss() }) }
            else if let m = composing { SpreadComposer(m, save: finish, close: { dismiss() }).id(ObjectIdentifier(m)) }
            else if let seed { choosing(seed) }
            else { theme.paper.ignoresSafeArea() }
        }
        .environment(\.barInset, 0)
        .onAppear { if let draft, composing == nil, saved == nil { resume(draft) } }
    }

    /// Goes on with it on the binder as it is by now.
    private func resume(_ d: SpreadDraft) {
        guard let b = binders.first(where: { $0.id == d.id }) else { composing = SpreadComposerModel(d, resumed: true); return }
        var (now, added) = d.onto(b.layout)
        now.name = b.name
        composing = SpreadComposerModel(now, added: added, resumed: true)
    }

    private func choosing(_ seed: BinderSeed) -> some View {
        PaperNavigationStack {
            PageColumn(spacing: 24) {
                HStack(spacing: 16) {
                    CardFan(cards: Array(seed.cards.prefix(3)), width: 54)
                    VStack(alignment: .leading, spacing: 2) {
                        Lettering("Where should it go?", .section)
                        Text("\(cardCount(seed.cards.count)) from \(seed.title) to choose from").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "A new binder")
                    VStack(alignment: .leading, spacing: 16) {
                        TextField("Name", text: $name).font(.body.weight(.medium)).padding(.horizontal, 14).frame(minHeight: 46).background(theme.well, in: RoundedRectangle(cornerRadius: 13, style: .continuous)).accessibilityIdentifier("spread-name")
                        PocketLayoutPicker(columns: $columns, rows: $rows)
                        Toggle(isOn: $firstLeft) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Opens with two pages")
                                Text(firstLeft ? "Pages 1 and 2 lie side by side." : "Page 1 faces the cover by itself, so it stays free. Pages 2 and 3 lie side by side.").font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        Button { startNew() } label: { Label("Start designing", systemImage: "book.pages") }.buttonStyle(.pill).accessibilityIdentifier("spread-start")
                    }
                    .surface()
                }
                if !binders.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "One of your binders", subtitle: "Two facing pages of it, or two new ones")
                        RowPanel {
                            ForEach(binders) { b in
                                NavigationLink { SpreadChooser(binder: b) { open(b, $0) } } label: {
                                    RowLabel(title: b.name, detail: "\(plural(b.layout.pages.count, "page")), \(cardCount(b.layout.placedRefs.count))", symbol: "book.closed.fill", energy: Energy.types[abs(b.name.count + b.layout.pages.count) % Energy.types.count])
                                }
                                .buttonStyle(.plain)
                                if b != binders.last { RowDivider() }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Design a spread").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        .onAppear { if name.isEmpty { name = seed.title } }
    }

    private func startNew() {
        var l = BinderLayout()
        let (s, _) = BinderEngine.addSpread(&l, columns: columns, rows: rows, firstLeft: firstLeft)
        compose(SpreadDraft(id: UUID(), name: name.trimmingCharacters(in: .whitespaces).isEmpty ? "My binder" : name, isNew: true, mode: .custom, firstLeft: firstLeft, whole: l, left: s.left, right: s.right,
                            state: SpreadState(layout: BinderLayout(pages: s.pages.map { l.pages[$0] })), source: .seed))
    }
    private func open(_ b: Binder, _ page: Int?) {
        var l = b.layout, spread: Spread
        if let page { (l, spread, _) = SpreadDraft.of(l, page: page, firstLeft: b.firstPageLeft) }
        else { spread = BinderEngine.addSpread(&l, columns: l.pages.last?.columns ?? 3, rows: l.pages.last?.rows ?? 3, firstLeft: b.firstPageLeft).spread }
        compose(SpreadDraft(id: b.id, name: b.name, isNew: false, mode: b.mode, firstLeft: b.firstPageLeft, whole: l, left: spread.left, right: spread.right,
                            state: SpreadState(layout: BinderLayout(pages: spread.pages.map { l.pages[$0] })), source: .seed))
    }
    private func compose(_ d: SpreadDraft) {
        var d = d
        d.seed = seed?.cards.map(\.id) ?? []; d.seedTitle = seed?.title ?? ""
        withAnimation(.snappy) { composing = SpreadComposerModel(d) }
    }

    private func finish(_ d: SpreadDraft) {
        if let b = binders.first(where: { $0.id == d.id }) {
            let before = b.layout
            b.layout = d.saved(into: before)
            withAnimation(.snappy) { saved = Saved(binder: b, before: before, draft: d) }
        } else {
            let b = Binder(name: d.name, mode: d.mode)
            b.id = d.id; b.firstPageLeft = d.firstLeft; b.layout = d.saved(into: BinderLayout())
            context.insert(b)
            withAnimation(.snappy) { saved = Saved(binder: b, before: nil, draft: d) }
        }
    }
}

/// Spreads you began and haven't saved. Nothing of them is in a binder yet.
struct UnfinishedSpreads: View {
    @Binding var drafts: [SpreadDraft]
    @Environment(AppModel.self) private var app
    @Query private var binders: [Binder]
    @State private var opened: SpreadDraft?
    @State private var dropping: SpreadDraft?

    static func load(_ binders: [Binder]) -> [SpreadDraft] { SpreadDrafts.standard.all().filter { d in d.isNew || binders.contains { $0.id == d.id } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Unfinished", subtitle: "Pages you're designing. They join a binder when you save.")
            RowPanel {
                ForEach(drafts, id: \.key) { d in
                    HStack(spacing: 0) {
                        Button { opened = d } label: {
                            HStack(spacing: 14) {
                                OpenBinder(pages: d.state.layout.pages, spread: d.spread, small: true) { _, slot in SpreadPocket(slot: slot, card: slot.ref.flatMap { app.catalog?.card($0.cardID) }, plain: true, maxPixel: 60) }
                                    .frame(width: 104, height: 74)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(binders.first { $0.id == d.id }?.name ?? d.name).font(.body.weight(.medium)).lineLimit(1)
                                    Text("\(d.isNew ? "New binder" : d.spread.title), \(cardCount(d.state.layout.placedRefs.count))").font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                                    Text(d.changed, format: .relative(presentation: .named)).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.leading, 14).padding(.vertical, 12).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityHint("Go on designing").accessibilityIdentifier("resume-spread")
                        Menu { Button("Discard…", systemImage: "trash", role: .destructive) { dropping = d } } label: { Image(systemName: "ellipsis").foregroundStyle(Color.secondary).hitTarget() }
                            .padding(.trailing, 6).accessibilityLabel("Options for this spread")
                    }
                    if d.key != drafts.last?.key { RowDivider(inset: 132) }
                }
            }
        }
        .fullScreenCover(item: $opened, onDismiss: { drafts = Self.load(binders) }) { SpreadStart(seed: nil, draft: $0) }
        .confirmationDialog("Discard these pages?", isPresented: Binding(get: { dropping != nil }, set: { if !$0 { dropping = nil } }), titleVisibility: .visible, presenting: dropping) { d in
            Button("Discard", role: .destructive) { SpreadDrafts.standard.drop(d); withAnimation(.snappy) { drafts = Self.load(binders) } }
        } message: { _ in Text("What you've arranged is lost. Your binders stay as they are.") }
    }
}

/// The pairs of facing pages in a binder.
struct SpreadChooser: View {
    let binder: Binder
    /// The number of a page on the spread, or nil for two new pages.
    let pick: (Int?) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    var body: some View {
        let l = binder.layout
        PageColumn(spacing: 18) {
            Button { pick(nil) } label: { Label("Two new pages at the end", systemImage: "plus") }.buttonStyle(.softPill).accessibilityIdentifier("spread-new-pages")
            LazyVStack(spacing: 14) {
                ForEach(BinderEngine.spreads(l.pages.count, firstLeft: binder.firstPageLeft)) { s in
                    Button { pick(s.pages.first) } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            OpenBinder(pages: s.pages.map { l.pages[$0] }, spread: s, small: true) { _, slot in
                                SpreadPocket(slot: slot, card: slot.ref.flatMap { app.catalog?.card($0.cardID) }, plain: true, maxPixel: 120)
                            }
                            .frame(maxHeight: 170)
                            HStack {
                                Text(s.title).font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(cardCount(s.pages.reduce(0) { $0 + l.pages[$1].slots.filter { $0.ref != nil }.count })).font(.footnote).foregroundStyle(.secondary)
                                ChevronMark()
                            }
                        }
                        .foregroundStyle(.primary).surface(padding: 14)
                    }
                    .buttonStyle(.pressable).accessibilityElement(children: .ignore).accessibilityLabel(s.title).accessibilityAddTraits(.isButton)
                }
            }
        }
        .navigationTitle(binder.name).navigationBarTitleDisplayMode(.inline)
    }
}

/// After saving: look at it, print it, open the binder, or take it back.
private struct SpreadSaved: View {
    let binder: Binder
    let before: BinderLayout?
    let draft: SpreadDraft
    let close: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @State private var printing = false
    @State private var undone = false
    var body: some View {
        PaperNavigationStack {
            PageColumn(spacing: 20) {
                VStack(alignment: .leading, spacing: 3) {
                    Lettering(undone ? "Taken back" : "Saved", .hero)
                    Text(undone ? (before == nil ? "The new binder is gone again." : "“\(binder.name)” is as it was before.") : "\(draft.spread.title) of “\(binder.name)”").font(.subheadline).foregroundStyle(.secondary)
                }
                OpenBinder(pages: undone ? draft.before : draft.state.layout.pages, spread: draft.spread) { _, slot in
                    SpreadPocket(slot: slot, card: slot.ref.flatMap { app.catalog?.card($0.cardID) }, plain: true)
                }
                .frame(maxHeight: 380)
                if !undone {
                    SideBySide(spacing: 10) {
                        Button { close(); app.selectedTab = .binders; app.bindersPath = NavigationPath([Screen.binder(binder)]) } label: { Label("Open binder", systemImage: "book.closed") }.buttonStyle(.softPill).accessibilityIdentifier("spread-open-binder")
                        Button { printing = true } label: { Label("Print inserts", systemImage: "printer") }.buttonStyle(.softPill)
                    }
                    Button { if let before { binder.layout = before } else { context.delete(binder) }; withAnimation { undone = true } } label: { Text("Undo").font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).hitTarget() }.accessibilityIdentifier("spread-take-back")
                }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: close).accessibilityIdentifier("spread-done") } }
        }
        .sheet(isPresented: $printing) { PrintSetupView(binder: binder, layout: binder.layout, preselected: draft.spread.pages) }
        .sensoryFeedback(.success, trigger: undone)
    }
}

// MARK: What changes

struct SpreadReview: View {
    let m: SpreadComposerModel
    let status: PocketStatusResolver
    let save: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }) private var wishes: [WishlistEntry]
    @State private var after = true
    @State private var wishing = false

    var body: some View {
        let d = m.draft, diff = SpreadDiff(from: d.before, to: m.layout.pages)
        let need = needed
        PaperNavigationStack {
            PageColumn(spacing: 18) {
                VStack(spacing: 12) {
                    if d.before.contains(where: { $0.slots.contains { $0.ref != nil } }) { SegmentBar(selection: $after, segments: [Segment(value: false, title: "Before"), Segment(value: true, title: "After")]) }
                    OpenBinder(pages: after ? m.layout.pages : d.before, spread: d.spread) { _, slot in SpreadPocket(slot: slot, card: m.card(slot), owned: slot.ref.map(status.isOwned) == true, maxPixel: 240) }
                        .frame(maxHeight: 330).frame(maxWidth: .infinity).animation(.snappy, value: after)
                }
                RowPanel {
                    let parts = lines(diff)
                    ForEach(Array(parts.enumerated()), id: \.offset) { i, p in
                        HStack(alignment: .top, spacing: 13) {
                            Image(systemName: p.symbol).font(.subheadline.weight(.bold)).foregroundStyle(p.color).frame(width: 26).padding(.top, 2)
                            VStack(alignment: .leading, spacing: 1) { Text(p.title).font(.body.weight(.medium)); if let t = p.detail { Text(t).font(.footnote).foregroundStyle(.secondary) } }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 12).accessibilityElement(children: .combine)
                        if i < parts.count - 1 { RowDivider(inset: 55) }
                    }
                }
                if !need.isEmpty {
                    Toggle(isOn: $wishing) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Add \(cardCount(need.count)) to my wishlist")
                            Text("The ones on these pages that you neither have nor want yet.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .surface().accessibilityIdentifier("spread-wish")
                }
                Note("Saving changes only this binder. Your collection stays as it is, and you can take it back afterwards.")
            }
            .navigationTitle(d.isNew ? "New binder" : "What changes").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Go on designing") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                Button { if wishing { wish(need) }; dismiss(); save() } label: { Text(d.isNew ? "Create “\(d.name)”" : "Save to “\(d.name)”").lineLimit(1) }
                    .buttonStyle(.pill).accessibilityIdentifier("spread-save").padding(.horizontal, Metrics.margin).padding(.vertical, 10).background(theme.paper.opacity(0.96).ignoresSafeArea())
            }
        }
    }

    private struct Line { let symbol: String; let color: Color; let title: String; var detail: String? = nil }
    private func lines(_ diff: SpreadDiff) -> [Line] {
        var out: [Line] = []
        func names(_ r: [PocketRef]) -> String { r.prefix(4).compactMap { m.known[$0.key]?.card.title }.joined(separator: ", ") + (r.count > 4 ? " and \(r.count - 4) more" : "") }
        if !diff.added.isEmpty { out.append(Line(symbol: "plus.circle.fill", color: theme.accent, title: "\(cardCount(diff.added.count)) put in", detail: names(diff.added))) }
        if diff.moved > 0 { out.append(Line(symbol: "arrow.left.arrow.right.circle.fill", color: theme.accent, title: "\(cardCount(diff.moved)) moved")) }
        if !diff.removed.isEmpty { out.append(Line(symbol: "tray.circle.fill", color: theme.accent, title: "\(cardCount(diff.removed.count)) taken off the page", detail: "\(names(diff.removed)). \(diff.removed.count == 1 ? "It stays" : "They stay") in the binder's tray.")) }
        let grid = m.draft.before.map { "\($0.columns) × \($0.rows)" }, now = m.layout.pages.map { "\($0.columns) × \($0.rows)" }
        if grid != now { out.append(Line(symbol: "square.grid.3x3.fill", color: theme.accent, title: "Pockets: \(now.first ?? "")", detail: "Before: \(grid.first ?? "")")) }
        if m.added > 0 && !m.draft.isNew { out.append(Line(symbol: "doc.badge.plus", color: theme.accent, title: "\(plural(m.added, "page")) added", detail: "So that two pages face each other.")) }
        let refs = m.refs, have = refs.filter(status.isOwned).count
        out.append(Line(symbol: "checkmark.seal.fill", color: theme.gold, title: refs.isEmpty ? "Both pages are empty" : have == refs.count ? "All \(refs.count) cards are yours" : "\(have) of \(refs.count) cards are yours", detail: have < refs.count ? "\(refs.count - have) still to find" : nil))
        return out
    }

    private var needed: [PocketRef] {
        var seen = Set<String>()
        let cards = Set(wishes.compactMap(\.cardID)), paintings = Set(wishes.compactMap(\.paintingID))
        return m.refs.filter { !status.isOwned($0) && !cards.contains($0.cardID) && $0.paintingID.map(paintings.contains) != true && seen.insert($0.key).inserted }
    }
    private func wish(_ refs: [PocketRef]) {
        for r in refs {
            let name = m.known[r.key]?.card.title ?? r.cardID
            if r.kind == .artwork, let p = r.paintingID { context.insert(WishlistEntry(artwork: p, language: nil, name: name, sampleCardID: r.cardID)) }
            else { context.insert(WishlistEntry(printing: r.cardID, variantID: r.variantID, name: name)) }
        }
    }
}

// MARK: Looking at it

/// Both pages as large as the phone allows, turned on their side.
struct SpreadInspect: View {
    let m: SpreadComposerModel
    let status: PocketStatusResolver
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var shown = Shown.finished
    enum Shown: String, CaseIterable { case finished = "Finished", today = "Today", before = "Before" }

    var body: some View {
        GeometryReader { g in
            HStack(spacing: 12) {
                VStack(spacing: 10) {
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.body.weight(.bold)).frame(width: 44, height: 44).background(theme.well, in: Circle()) }.accessibilityLabel("Back to the composer").accessibilityIdentifier("inspect-close")
                    Spacer(minLength: 0)
                    ForEach(Shown.allCases, id: \.self) { s in
                        Button { shown = s } label: { Text(s.rawValue).font(.footnote.weight(.semibold)).foregroundStyle(shown == s ? theme.onInk : Color.primary).frame(width: 82, height: 44).background(shown == s ? theme.ink : theme.well, in: Capsule()) }
                            .accessibilityAddTraits(shown == s ? .isSelected : [])
                    }
                    Text(shown == .finished ? "With every card in place" : shown == .today ? "What you have now" : "As it is in the binder").font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(width: 90, height: 34, alignment: .top)
                }
                .buttonStyle(.plain).padding(.vertical, 12)
                OpenBinder(pages: shown == .before ? m.draft.before : m.layout.pages, spread: m.draft.spread) { _, slot in
                    SpreadPocket(slot: slot, card: m.card(slot), owned: slot.ref.map(status.isOwned) == true, ghosts: shown == .today, plain: true, maxPixel: 420)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(width: g.size.height, height: g.size.width)
            .rotationEffect(.degrees(90))
            .position(x: g.size.width / 2, y: g.size.height / 2)
            .animation(.snappy, value: shown)
        }
        .background(theme.paper.ignoresSafeArea())
        .accessibilityIdentifier("spread-large")
    }
}

/// One card, large, without leaving the composer.
struct SpreadPeek: View {
    let card: Card
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        PaperNavigationStack {
            PageColumn(light: app.catalog.map { .card(card, $0, height: 420) }, spacing: 14) {
                CardPicture(card: card, maxPixel: 1100, explains: true).frame(maxWidth: 290).shadow(color: .black.opacity(0.28), radius: 18, y: 10).frame(maxWidth: .infinity)
                VStack(spacing: 2) {
                    Lettering(card.title, .title).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center)
                    Text([app.catalog?.set(card.setID)?.englishName, card.number, card.rarity].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if let c = card.credit { Text("Art by \(c)").font(.footnote).foregroundStyle(.secondary) }
                }
                .frame(maxWidth: .infinity)
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.large])
    }
}

// MARK: Where the cards come from

struct SpreadSourceSheet: View {
    let current: SpreadSource
    let seed: (title: String, count: Int)?
    let filled: Bool
    let pick: (SpreadSource) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Query private var holdings: [Holding]
    @Query(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }) private var wishes: [WishlistEntry]
    @Query(filter: #Predicate<ArtPick> { $0.stateRaw == "saved" }) private var picks: [ArtPick]
    @Query(sort: \UserList.createdAt) private var lists: [UserList]
    @State private var query = ArtQuery()
    @State private var dex = ""
    @State private var artist = ""

    var body: some View {
        PaperNavigationStack {
            PageColumn(spacing: 24) {
                RowPanel {
                    let rows = own
                    ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                        Button { pick(r.source); dismiss() } label: { RowLabel(title: r.title, detail: r.detail, symbol: r.symbol, energy: r.energy, value: r.source == current ? "✓" : nil, chevron: false) }.buttonStyle(.plain)
                        if i < rows.count - 1 { RowDivider() }
                    }
                }
                if app.catalog?.knowsArtwork == true {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeader(title: "The whole catalog", subtitle: "By colour, by what the artwork shows, or both")
                        PalettePicker(chosen: $query.colors, optional: true)
                        ForEach(SceneIndex.groups, id: \.0) { id, name in
                            let scenes = (app.catalog?.artScenes(app.scope) ?? []).filter { $0.group == id }
                            if !scenes.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(name).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                                    Carousel(spacing: 8) {
                                        ForEach(scenes) { s in
                                            Button { withAnimation(.snappy) { if let i = query.scenes.firstIndex(of: s.id) { query.scenes.remove(at: i) } else { query.scenes.append(s.id) } } } label: { Chip(title: s.label, selected: query.scenes.contains(s.id)) }.buttonStyle(.pressable)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                RowPanel {
                    NavigationLink { SpeciesChooser(dex: $dex) } label: { RowLabel(title: "One Pokémon", detail: "All of its artwork", symbol: "pawprint.fill", energy: .grass) }.buttonStyle(.plain)
                    RowDivider()
                    NavigationLink { ArtistChooser(artistID: $artist) } label: { RowLabel(title: "One artist", detail: "Everything they drew", symbol: "paintbrush.pointed.fill", energy: .psychic) }.buttonStyle(.plain)
                }
            }
            .navigationTitle("Cards from").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                if !query.isEmpty {
                    let n = app.catalog?.arts(query, scope: app.scope).count ?? 0
                    Button { pick(.art(query)); dismiss() } label: { Text(n == 0 ? "No artwork has all of that" : "Use \(plural(n, "artwork"))") }.buttonStyle(.pill).disabled(n == 0).opacity(n == 0 ? 0.5 : 1)
                        .padding(.horizontal, Metrics.margin).padding(.vertical, 10).background(theme.paper.opacity(0.96).ignoresSafeArea()).accessibilityIdentifier("source-use")
                }
            }
            .onChange(of: dex) { if let d = Int(dex) { pick(.species(d)); dismiss() } }
            .onChange(of: artist) { if !artist.isEmpty { pick(.artist(artist)); dismiss() } }
            .onAppear { if case .art(let q) = current { query = q } }
        }
    }

    private struct Own { let source: SpreadSource; let title: String; let detail: String; let symbol: String; let energy: Energy }
    private var own: [Own] {
        var out: [Own] = []
        if let seed { out.append(Own(source: .seed, title: seed.title, detail: "What you started from, \(cardCount(seed.count))", symbol: "sparkles", energy: .fire)) }
        out.append(Own(source: .collection, title: "My collection", detail: holdings.isEmpty ? "Nothing in it yet" : cardCount(Set(holdings.map(\.cardID)).count), symbol: "square.stack.3d.up.fill", energy: .electric))
        out.append(Own(source: .wishlist, title: "Wishlist", detail: wishes.isEmpty ? "Nothing on it yet" : cardCount(wishes.count), symbol: "star.fill", energy: .water))
        let open = picks.filter { !$0.isSecret }.count
        out.append(Own(source: .picks, title: "Art picks", detail: open == 0 ? "Nothing saved yet" : plural(open, "artwork"), symbol: "heart.fill", energy: .fairy))
        for l in lists { out.append(Own(source: .list(l.id), title: l.name, detail: l.kind.title, symbol: "list.bullet.rectangle.fill", energy: .normal)) }
        if filled { out.append(Own(source: .pages, title: "These pages", detail: "Rearrange the cards already on them", symbol: "rectangle.2.swap", energy: .steel)) }
        return out
    }
}
