import SwiftData
import SwiftUI

// Scanning into a binder: which binder, which pocket each card gets, and a last look before anything changes. Placing a
// card and owning a copy are two things here: the collection is only touched when the user switches that on.

/// The scanned cards, their binder, and where each would go.
@MainActor
struct ScanPlacing {
    let binder: Binder
    let target: ScanTarget
    let before: BinderLayout
    let plan: ScanPlan

    /// `owned`: the cards in the collection. A pocket that shows one of them goes on showing it.
    init?(_ basket: ScanBasket, _ binders: [Binder], catalog: CatalogStore?, owned: Set<String> = []) {
        guard let target = basket.target, let catalog, let binder = binders.first(where: { $0.id == target.binder }) else { return nil }
        self.binder = binder; self.target = target; before = binder.layout
        plan = ScanPlan(before, basket.current.reversed().flatMap { Self.copies(of: $0, mode: binder.mode, painting: catalog.card($0.cardID)?.paintingID, owned: owned) }, target)
    }

    /// One entry for every copy. A binder with one pocket for each artwork takes any printing of it; others want the very version.
    nonisolated static func copies(of item: ScanItem, mode: BinderMode, painting: String?, owned: Set<String>) -> [ScanPlan.Card] {
        let id = item.cardID, version = item.askVersion == true ? nil : item.variantID
        let ref = mode == .artwork ? PocketRef(kind: .artwork, cardID: id, paintingID: painting) : PocketRef(kind: .printing, cardID: id, variantID: item.variantID)
        return (0..<max(item.quantity, 1)).map { n in
            ScanPlan.Card(copy: .init(item: item.id, number: n), ref: ref, another: item.another?.contains(n) == true, chosen: item.pockets?[n], spot: item.spots?[n],
                          suits: { r in
                              if r.kind == .artwork { return r.cardID == id || (r.paintingID != nil && r.paintingID == painting) }
                              return r.cardID == id && (r.variantID == nil || version == nil || r.variantID == version)
                          },
                          shows: { r in r.kind == .artwork && r.cardID != id && !owned.contains(r.cardID) })
        }
    }

    /// Copies the collection doesn't have yet.
    nonisolated static func missing(_ items: [ScanItem], have: [String: Int]) -> [(item: ScanItem, count: Int)] {
        var left = have
        return items.compactMap { i in
            let key = i.cardID + "#" + (i.variantID ?? "?"), had = min(left[key] ?? 0, i.quantity)
            left[key, default: 0] -= had
            return i.quantity > had ? (i, i.quantity - had) : nil
        }
    }

    /// Where a copy goes, in words.
    func words(_ s: ScanPlan.Step, _ catalog: CatalogStore?) -> String {
        switch s.place {
        case .waiting(let a): "Already on \(plan.name(a))"
        case .pocket(let a, let old?): "\(plan.name(a)), instead of \(catalog?.card(old.cardID)?.title ?? "its card")"
        case .pocket(let a, nil): plan.name(a)
        case .tray: "The tray, no pocket is free"
        }
    }
    var nextWords: String { plan.next.map { "Next: \(plan.name($0))" } ?? (target.overflow == .pages ? "Next: a new page" : "Full. Next: the tray") }

    static func freePockets(_ l: BinderLayout) -> Int { l.pages.reduce(0) { $0 + $1.slots.filter { $0.ref == nil && !$0.locked }.count } }
}

// MARK: While scanning

/// Where scans go, over the camera picture. Tap to change it.
struct ScanDestinationPill: View {
    let placing: ScanPlacing?
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: placing == nil ? "square.stack.fill" : "book.closed.fill").font(.footnote.weight(.semibold))
                VStack(alignment: .leading, spacing: 0) {
                    Text(placing.map { "Into \($0.binder.name)" } ?? "Into my collection").font(.subheadline.weight(.semibold)).lineLimit(1).truncationMode(.middle)
                    if let placing { Text(placing.nextWords).font(.caption).opacity(0.8).lineLimit(1).contentTransition(.numericText()) }
                }
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.bold)).opacity(0.7)
            }
            .foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 6).frame(minHeight: 44)
            .background(.black.opacity(0.55), in: Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine).accessibilityHint("Choose where scanned cards go").accessibilityIdentifier("scan-destination")
    }
}

/// My collection, one of the binders or a new one, and how a binder is filled.
struct ScanDestinationSheet: View {
    let session: ScanSession
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \Binder.updatedAt, order: .reverse) private var binders: [Binder]
    @State private var creating = false
    @State private var moving: Move?

    private struct Move { let target: ScanTarget?; let name: String }

    var body: some View {
        let basket = session.basket, now = basket.target, binder = binders.first { $0.id == now?.binder }
        PaperNavigationStack {
            PageColumn(spacing: 24) {
                if let binder { settings(binder) } else {
                    HStack(spacing: 14) {
                        EnergyOrb(energy: .grass, symbol: "square.stack.fill", size: 40)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("My collection").font(.headline)
                            Text("After a look at them, scanned cards count as copies you own.").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(theme.accent)
                    }
                    .surface().accessibilityElement(children: .combine).accessibilityAddTraits(.isSelected)
                }
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: binder == nil ? "Or put them in a binder" : "Somewhere else",
                                  subtitle: binder == nil ? "Each card gets a pocket. Your collection stays as it is unless you say so." : nil)
                    RowPanel {
                        if binder != nil {
                            row("My collection", "Scanned cards count as copies you own", "square.stack.fill", .grass, basket.count(for: nil)) { go(nil, "my collection") }
                            RowDivider()
                        }
                        ForEach(binders.filter { $0.id != binder?.id }) { b in
                            row(b.name, detail(b), "book.closed.fill", Energy.types[abs(b.name.count + b.layout.pages.count) % Energy.types.count], basket.count(for: b.id)) { go(ScanTarget(binder: b.id), b.name) }
                            RowDivider()
                        }
                        row("New binder", "Name it, choose its pockets, start scanning", "plus", .normal, 0) { creating = true }.accessibilityIdentifier("scan-new-binder")
                    }
                }
            }
            .navigationTitle("Where scans go").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("scan-destination-done") } }
        }
        .presentationDetents([.large])
        .sensoryFeedback(.selection, trigger: now)
        .sheet(isPresented: $creating) { NewBinderSheet { b in go(ScanTarget(binder: b.id), b.name) } }
        .confirmationDialog(one ? "Take the card you've scanned along?" : "Take the \(cardCount(session.basket.currentCount)) you've scanned along?", isPresented: Binding(get: { moving != nil }, set: { if !$0 { moving = nil } }), titleVisibility: .visible, presenting: moving) { m in
            Button("Yes, put \(one ? "it" : "them") into \(m.name)") { aim(m, taking: true) }
            Button(one ? "No, it waits where it is" : "No, they wait where they are") { aim(m, taking: false) }
        }
    }

    private var one: Bool { session.basket.currentCount == 1 }

    private func row(_ title: String, _ detail: String, _ symbol: String, _ energy: Energy, _ waiting: Int, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { RowLabel(title: title, detail: waiting > 0 ? "\(detail) · \(waiting) waiting" : detail, symbol: symbol, energy: energy, chevron: false) }.buttonStyle(.plain).accessibilityIdentifier("scan-into")
    }
    private func detail(_ b: Binder) -> String {
        let l = b.layout, free = ScanPlacing.freePockets(l)
        return "\(plural(l.pages.count, "page")), \(free == 0 ? "no free pocket" : plural(free, "free pocket"))"
    }

    private func go(_ t: ScanTarget?, _ name: String) {
        let m = Move(target: t, name: name)
        if session.basket.current.isEmpty { aim(m, taking: false) } else { moving = m }
    }
    private func aim(_ m: Move, taking: Bool) { session.basket.aim(at: m.target, taking: taking); if m.target == nil { dismiss() } }

    /// How the chosen binder is filled.
    private func settings(_ b: Binder) -> some View {
        let l = b.layout, first = l.pages.first { $0.id == session.basket.target?.page } ?? l.pages.first
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                EnergyOrb(energy: Energy.types[abs(b.name.count + l.pages.count) % Energy.types.count], symbol: "book.closed.fill", size: 40)
                VStack(alignment: .leading, spacing: 1) { Text(b.name).font(.headline).lineLimit(2); Text(detail(b)).font(.footnote).foregroundStyle(.secondary) }
                Spacer(minLength: 0)
                Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(theme.accent)
            }
            .padding(16).accessibilityElement(children: .combine).accessibilityAddTraits(.isSelected)
            RowDivider(inset: 16)
            line("Begin on") {
                Menu {
                    Picker("Begin on", selection: bind(\.page)) {
                        ForEach(l.pages) { p in
                            let free = p.slots.filter { $0.ref == nil && !$0.locked }.count
                            Text(free == 0 ? "\(p.name), full" : "\(p.name), \(free) free").tag(p.id == l.pages.first?.id ? nil : Optional(p.id))
                        }
                    }
                } label: { MenuPill(title: first?.name ?? "Page 1") }
                .accessibilityIdentifier("scan-first-page")
            }
            RowDivider(inset: 16)
            line("When it's full") {
                Menu {
                    Picker("When it's full", selection: bind(\.overflow)) { Text("Add a page").tag(ScanTarget.Overflow.pages); Text("Use the binder's tray").tag(ScanTarget.Overflow.tray) }
                } label: { MenuPill(title: session.basket.target?.overflow == .tray ? "Use the tray" : "Add a page") }
            }
            RowDivider(inset: 16)
            Toggle(isOn: bind(\.asTheyLie)) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Copy whole pages")
                    Text("Cards scanned with Page keep the pockets they were in.").font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
        }
        .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
    }
    private func line(_ title: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack { Text(title); Spacer(minLength: 8); control() }.padding(.leading, 16).padding(.trailing, 10).padding(.vertical, 6)
    }
    private func bind<T>(_ key: WritableKeyPath<ScanTarget, T>) -> Binding<T> {
        Binding(get: { (session.basket.target ?? ScanTarget(binder: UUID()))[keyPath: key] }, set: { session.basket.target?[keyPath: key] = $0 })
    }
}

// MARK: Which pocket

/// The binder's pages with everything scanned so far in them: tap a pocket and the card goes there.
struct PocketSheet: View {
    let session: ScanSession
    let copy: ScanPlan.Copy
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Query private var binders: [Binder]
    @State private var page: UUID?
    @State private var replacing: SlotAddress?

    var body: some View {
        PaperNavigationStack {
            if let placing = ScanPlacing(session.basket, binders, catalog: model.catalog), let step = placing.plan.step(copy) { content(placing, step) }
            else { EmptyStateView(symbol: "square.grid.3x3", title: "This scan is gone", message: "") }
        }
        .presentationDetents([.large])
    }

    private func content(_ placing: ScanPlacing, _ step: ScanPlan.Step) -> some View {
        let pages = pages(placing), shown = pages.first { $0.id == page } ?? pages.first
        let title = model.catalog?.card(step.ref.cardID)?.title ?? "this card"
        return VStack(spacing: 14) {
            VStack(spacing: 2) {
                Lettering("Which pocket for \(title)?", .section).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                Text(now(placing, step)).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(.horizontal, Metrics.margin)
            GeometryReader { g in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 0) {
                        ForEach(Array(pages.enumerated()), id: \.element.id) { i, p in
                            sheet(placing, step, p, i).padding(.horizontal, Metrics.margin).frame(width: g.size.width, height: g.size.height)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging).scrollPosition(id: $page)
            }
            HStack(spacing: 10) {
                arrow("chevron.left", "Previous page", pages, -1)
                Menu {
                    Picker("Page", selection: Binding(get: { shown?.id }, set: { p in withAnimation(.snappy) { page = p } })) {
                        ForEach(pages) { p in
                            let free = p.slots.filter { $0.ref == nil && !$0.locked }.count
                            Text(free == 0 ? "\(p.name), full" : "\(p.name), \(free) free").tag(Optional(p.id))
                        }
                    }
                } label: { MenuPill(title: shown?.name ?? "") }
                arrow("chevron.right", "Next page", pages, 1)
            }
            if case .waiting = step.place {
                Button("Give it the next free pocket too") { session.basket.setAnother(true, for: copy); dismiss() }.buttonStyle(.softPill).padding(.horizontal, Metrics.margin).accessibilityIdentifier("pocket-another")
            } else if item?.pockets?[copy.number] != nil || item?.another?.contains(copy.number) == true {
                Button("Choose for me") { session.basket.setAnother(false, for: copy); session.basket.choose(nil, for: copy); dismiss() }.buttonStyle(.softPill).padding(.horizontal, Metrics.margin)
            }
        }
        .padding(.vertical, 12)
        .navigationTitle(placing.binder.name).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        .onAppear { if page == nil { page = step.place.address.map { pages[$0.page].id } ?? placing.target.page ?? pages.first?.id } }
        .confirmationDialog("Put \(title) here instead?", isPresented: Binding(get: { replacing != nil }, set: { if !$0 { replacing = nil } }), titleVisibility: .visible, presenting: replacing) { a in
            Button("Replace \(name(placing.plan.layout, a))") { choose(pages, a) }
        } message: { a in Text("\(name(placing.plan.layout, a)) moves to this binder's tray. Nothing is lost.") }
    }

    private var item: ScanItem? { session.basket.items.first { $0.id == copy.item } }
    private func name(_ l: BinderLayout, _ a: SlotAddress) -> String { BinderEngine.slot(l, a)?.ref.flatMap { model.catalog?.card($0.cardID)?.title } ?? "the card there" }
    private func now(_ p: ScanPlacing, _ s: ScanPlan.Step) -> String {
        switch s.place {
        case .waiting(let a): "It has one already: \(p.plan.name(a))"
        case .pocket(let a, _): "Now: \(p.plan.name(a))"
        case .tray: "No pocket is free, so it goes to the binder's tray"
        }
    }
    /// The binder as it would be, and an empty page after that.
    private func pages(_ p: ScanPlacing) -> [BinderPage] {
        guard p.target.overflow == .pages else { return p.plan.layout.pages }
        let like = p.plan.layout.pages.last
        var extra = BinderPage(name: "Page \(p.plan.layout.pages.count + 1), new", columns: like?.columns ?? 3, rows: like?.rows ?? 3)
        extra.id = ScanPlan.newPage(p.plan.newPages, of: p.binder.id, p.before)
        return p.plan.layout.pages + [extra]
    }
    private func arrow(_ symbol: String, _ label: String, _ pages: [BinderPage], _ by: Int) -> some View {
        let i = pages.firstIndex { $0.id == page } ?? 0, to = pages[safe: i + by]
        return Button { withAnimation(.snappy) { page = to?.id } } label: { Image(systemName: symbol).font(.subheadline.weight(.bold)).frame(width: 44, height: 44).background(theme.well, in: Circle()) }
            .buttonStyle(.pressable).disabled(to == nil).opacity(to == nil ? 0.35 : 1).accessibilityLabel(label)
    }

    private func sheet(_ placing: ScanPlacing, _ step: ScanPlan.Step, _ p: BinderPage, _ i: Int) -> some View {
        let left = BinderEngine.spread(of: i, count: placing.plan.layout.pages.count + 1, firstLeft: placing.binder.firstPageLeft).left == i
        return OpenBinder(pages: [p], spread: Spread(left: left ? 0 : nil, right: left ? nil : 0), only: 0) { a, slot in
            pocket(placing, step, SlotAddress(page: i, slot: a.slot), slot)
        }
    }
    private func pocket(_ placing: ScanPlacing, _ step: ScanPlan.Step, _ a: SlotAddress, _ slot: PocketSlot) -> some View {
        let here = step.place.address == a, card = slot.ref.flatMap { model.catalog?.card($0.cardID) }
        // A card scanned along with this one: it finds another pocket by itself.
        let fresh = placing.plan.steps.contains { if case .pocket(a, _) = $0.place { true } else { false } }
        return Button {
            if here { dismiss() } else if slot.ref == nil || fresh { choose(pages(placing), a) } else { replacing = a }
        } label: {
            SpreadPocket(slot: slot, card: card, plain: true, maxPixel: 320)
                .overlay { if slot.ref == nil && !slot.locked { Image(systemName: "plus").font(.title3.weight(.semibold)).foregroundStyle(theme.accent) } }
                .opacity(slot.ref == nil || here ? 1 : fresh ? 0.6 : 0.45)
                .overlay { if here { CardShape(inset: -4).strokeBorder(theme.accent, lineWidth: 3) } }
                .overlay(alignment: .topTrailing) { if fresh && !here { Image(systemName: "viewfinder").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.onInk).frame(width: 20, height: 20).background(theme.ink, in: Circle()).padding(3) } }
        }
        .buttonStyle(.plain).disabled(slot.locked)
        .accessibilityLabel("Pocket \(a.slot + 1), \(slot.locked ? "locked" : card?.title ?? "free")").accessibilityAddTraits(here ? .isSelected : []).accessibilityIdentifier("pick-pocket-\(a.page)-\(a.slot)")
    }
    private func choose(_ pages: [BinderPage], _ a: SlotAddress) {
        guard let p = pages[safe: a.page] else { return }
        session.basket.choose(ScanPocket(page: p.id, slot: a.slot), for: copy); dismiss()
    }
}

extension ScanPlan.Copy: Identifiable { var id: Self { self } }

// MARK: The last look

/// Everything scanned for a binder with its pocket, before the binder changes.
struct ScanBinderReview: View {
    let session: ScanSession
    /// Closes the scanner.
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Query private var binders: [Binder]
    @Query private var holdings: [Holding]
    @State private var editing: ScanItem?
    @State private var pocketing: ScanPlan.Copy?
    @State private var recording = false
    @State private var asking = false
    @State private var clearing = false
    @State private var done: Done?

    private struct Done {
        let binder: Binder, before: BinderLayout, plan: ScanPlan, taken: ScanBasket.Taking
        let missing: [(item: ScanItem, count: Int)]
        var recorded: [Holding] = []
        var noted: [ActivityEvent] = []
    }

    var body: some View {
        let basket = session.basket
        let placing = done == nil ? ScanPlacing(basket, binders, catalog: model.catalog, owned: Set(holdings.map(\.cardID))) : nil
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if let done { finished(done) }
                else if let placing, !placing.plan.steps.isEmpty { review(placing) }
                else { EmptyStateView(symbol: "viewfinder", title: "Nothing scanned", message: "Go back and hold a card in front of the camera.", action: "Scan cards") { dismiss() } }
            }
            .padding(.horizontal, Metrics.margin).padding(.top, 8).padding(.bottom, 28)
        }
        .tint(theme.accent)
        .background(theme.paper.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            if let placing, !placing.plan.steps.isEmpty {
                ActionBar {
                    Button { if basket.unchecked.isEmpty { place() } else { asking = true } } label: { Text(action(placing)) }
                        .buttonStyle(.pill).accessibilityIdentifier("scan-place")
                }
            }
        }
        .navigationTitle(done == nil ? "Review" : "").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if done == nil && !basket.current.isEmpty {
                Menu {
                    Button("Let the app choose every pocket", systemImage: "arrow.counterclockwise") { for i in basket.current { var i = i; i.pockets = nil; i.another = nil; basket.update(i) } }
                    Button("Remove all scans", systemImage: "trash", role: .destructive) { clearing = true }
                } label: { Image(systemName: "ellipsis.circle").hitTarget() }
                .accessibilityLabel("More")
            }
        }
        .confirmationDialog(basket.stillToCheck, isPresented: $asking, titleVisibility: .visible) {
            Button(basket.unchecked.count == 1 ? "Look at it first" : "Look at them first") { editing = basket.unchecked.first }
            Button("Place all anyway") { place() }
        }
        .confirmationDialog("Remove all scans?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Remove \(cardCount(basket.currentCount))", role: .destructive) { basket.takeCurrent() }
        }
        .sheet(item: $editing) { ScanItemSheet(session: session, id: $0.id) }
        .sheet(item: $pocketing) { PocketSheet(session: session, copy: $0) }
        .sensoryFeedback(.success, trigger: done != nil)
    }

    private func action(_ p: ScanPlacing) -> String {
        let n = p.plan.placed + p.plan.toTray, add = recording ? missing.reduce(0) { $0 + $1.count } : 0
        if n == 0 { return add > 0 ? "Add \(cardCount(add)) to my collection" : "Done" }
        return add > 0 ? "Place \(cardCount(n)), add \(add)" : "Place \(cardCount(n))"
    }
    private var missing: [(item: ScanItem, count: Int)] {
        ScanPlacing.missing(session.basket.current.reversed(), have: Dictionary(holdings.map { ($0.targetKey, $0.quantity) }, uniquingKeysWith: +))
    }

    // MARK: Before

    @ViewBuilder private func review(_ p: ScanPlacing) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Lettering("Into \(p.binder.name)", .title).lineLimit(2).minimumScaleFactor(0.7)
            Text(summary(p)).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine).accessibilityIdentifier("scan-placing-summary")
        ScanPages(plan: p.plan, firstLeft: p.binder.firstPageLeft)
        let doubtful = session.basket.unchecked, ids = Set(doubtful.map(\.id))
        if !doubtful.isEmpty { list("Have a look", "The scanner wasn't certain about \(doubtful.count == 1 ? "this one" : "these").", p.plan.steps.filter { ids.contains($0.copy.item) }, p) }
        let sure = p.plan.steps.filter { !ids.contains($0.copy.item) }
        if !sure.isEmpty { list(doubtful.isEmpty ? "Your scans" : "The rest", "Tap a pocket to choose another one.", sure, p) }
        let new = missing.reduce(0) { $0 + $1.count }
        if new > 0 {
            Toggle(isOn: $recording) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Also add \(cardCount(new)) to my collection")
                    Text(recording ? "\(new == 1 ? "It counts" : "They count") as \(new == 1 ? "a copy" : "copies") you own." : "Off: only the binder changes. The collection doesn't have \(new == 1 ? "this one" : "these") yet, so \(new == 1 ? "its pocket reads" : "their pockets read") as needed.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .surface().accessibilityIdentifier("scan-record")
        } else { Note("Your collection has all of these already. It stays as it is.") }
    }

    private func summary(_ p: ScanPlacing) -> String {
        var out: [String] = []
        if p.plan.placed > 0 { out.append("\(cardCount(p.plan.placed)) \(p.plan.placed == 1 ? "gets" : "get") a pocket") }
        if p.plan.waiting > 0 { out.append("\(out.isEmpty ? cardCount(p.plan.waiting) : "\(p.plan.waiting)") \(p.plan.waiting == 1 ? "has" : "have") one already") }
        if p.plan.newPages > 0 { out.append("\(plural(p.plan.newPages, "new page"))") }
        if !p.plan.replaced.isEmpty { out.append("\(cardCount(p.plan.replaced.count)) \(p.plan.replaced.count == 1 ? "moves" : "move") to the tray") }
        if p.plan.toTray > 0 { out.append("\(cardCount(p.plan.toTray)) \(p.plan.toTray == 1 ? "waits" : "wait") in the tray, because no pocket is free") }
        return out.joined(separator: ", ") + "."
    }

    private func list(_ title: String, _ note: String, _ steps: [ScanPlan.Step], _ p: ScanPlacing) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: title, subtitle: note)
            RowPanel(long: true) {
                ForEach(steps, id: \.copy) { s in
                    if let item = session.basket.items.first(where: { $0.id == s.copy.item }), let card = model.catalog?.card(item.cardID) {
                        ScanCopyRow(item: item, step: s, card: card, words: p.words(s, model.catalog), basket: session.basket, onOpen: { editing = item }, onPocket: { pocketing = s.copy })
                        if s.copy != steps.last?.copy { RowDivider(inset: 16) }
                    }
                }
            }
        }
    }

    // MARK: Placing

    private func place() {
        guard let p = ScanPlacing(session.basket, binders, catalog: model.catalog, owned: Set(holdings.map(\.cardID))) else { return }
        withAnimation(.snappy) {   // all of it in one step, or the page shows what is true in between
            var d = Done(binder: p.binder, before: p.before, plan: p.plan, taken: ScanBasket.Taking(items: [], photos: [:]), missing: missing)
            if p.plan.layout != p.before { p.binder.layout = p.plan.layout }
            if recording { record(&d) }
            do { try context.save() } catch { p.binder.layout = p.before; d.recorded.forEach(context.delete); d.noted.forEach(context.delete); return }   // the scans stay where they are
            let taken = session.basket.takeCurrent()
            done = Done(binder: d.binder, before: d.before, plan: d.plan, taken: taken, missing: d.missing, recorded: d.recorded, noted: d.noted)
        }
    }
    /// The copies the collection doesn't have, kept in this binder.
    private func record(_ d: inout Done) {
        let currency = UserDefaults.standard.string(forKey: "currency") ?? "USD"
        for (item, n) in d.missing {
            guard let card = model.catalog?.card(item.cardID) else { continue }
            let h = Holding(cardID: item.cardID, variantID: item.variantID, condition: item.condition, quantity: n)
            h.currency = currency; h.storageLocation = d.binder.name
            if let l = item.otherLanguage, let name = CardLanguage.names[l] { h.notes = "Printed in \(name)" }
            context.insert(h)
            let version = model.catalog?.variants(card: item.cardID).first { $0.variantID == item.variantID }?.name
            let note = ActivityEvent(kind: "add", summary: "Added \(n)× \(card.title)\(version.map { " (\($0))" } ?? "")", cardID: card.id)
            context.insert(note)
            d.recorded.append(h); d.noted.append(note)
        }
    }
    private func undo(_ d: Done) {
        if d.binder.layout == d.plan.layout { d.binder.layout = d.before }
        d.recorded.forEach(context.delete); d.noted.forEach(context.delete)
        try? context.save()
        withAnimation(.snappy) { session.basket.putBack(d.taken); done = nil; recording = false }
    }

    // MARK: After

    @ViewBuilder private func finished(_ d: Done) -> some View {
        let n = d.plan.placed + d.plan.toTray, added = d.recorded.reduce(0) { $0 + $1.quantity }, left = d.missing.reduce(0) { $0 + $1.count }
        VStack(alignment: .leading, spacing: 3) {
            Lettering(n == 0 ? "All in place" : "\(cardCount(n)) placed", .hero)
            Text("In \(d.binder.name). " + (added > 0 ? "\(cardCount(added)) joined your collection." : "Your collection hasn't changed.")).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine).accessibilityIdentifier("scan-placed")
        ScanPages(plan: d.plan, firstLeft: d.binder.firstPageLeft)
        VStack(spacing: 10) {
            Button("Open the binder") {
                onClose()
                model.open(d.binder, page: d.plan.steps.compactMap { if case .pocket(let a, _) = $0.place { a.page } else { nil } }.min() ?? d.plan.steps.compactMap(\.place.address?.page).min() ?? 0)
            }
            .buttonStyle(.pill).accessibilityIdentifier("scan-open-binder")
            Button("Scan more") { dismiss() }.buttonStyle(.softPill).accessibilityIdentifier("scan-more")
            HStack(spacing: 4) {
                Button("Undo") { undo(d) }.frame(maxWidth: .infinity, minHeight: 44).accessibilityIdentifier("scan-undo")
                if added == 0 && left > 0 {
                    Button("Add \(left) to my collection") {
                        var d = d
                        record(&d)
                        guard (try? context.save()) != nil else { d.recorded.forEach(context.delete); d.noted.forEach(context.delete); return }
                        withAnimation(.snappy) { done = d }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44).accessibilityIdentifier("scan-record-after")
                }
            }
            .font(.subheadline.weight(.semibold))
        }
    }
}

/// The pages that change, with the new cards in full color.
private struct ScanPages: View {
    let plan: ScanPlan
    let firstLeft: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        let here = Dictionary(grouping: plan.steps.compactMap { s in s.place.address }) { $0.page }
        Carousel(spacing: 14) {
            ForEach(plan.pages, id: \.self) { i in
                let page = plan.layout.pages[i], new = Set((here[i] ?? []).map(\.slot)), left = BinderEngine.spread(of: i, count: plan.layout.pages.count, firstLeft: firstLeft).left == i
                VStack(alignment: .leading, spacing: 7) {
                    OpenBinder(pages: [page], spread: Spread(left: left ? 0 : nil, right: left ? nil : 0), only: 0, small: true) { a, slot in
                        SpreadPocket(slot: slot, card: slot.ref.flatMap { model.catalog?.card($0.cardID) }, selected: new.contains(a.slot), plain: true, maxPixel: 160)
                            .opacity(slot.ref == nil || new.contains(a.slot) ? 1 : 0.4)
                    }
                    .frame(height: 196)
                    Text(page.name).font(.footnote.weight(.semibold)).lineLimit(1)
                }
                .accessibilityElement(children: .ignore).accessibilityLabel("\(page.name): \(cardCount(new.count)) from this scan")
            }
        }
    }
}

/// One copy of a scanned card: your photo, the match, its version and its pocket.
private struct ScanCopyRow: View {
    let item: ScanItem
    let step: ScanPlan.Step
    let card: Card
    let words: String
    let basket: ScanBasket
    let onOpen: () -> Void
    let onPocket: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let variants = model.catalog?.variants(card: card.id) ?? []
        HStack(alignment: .top, spacing: 14) {
            Button(action: onOpen) {
                ZStack(alignment: .topLeading) {
                    ScanPhoto(image: basket.photo(item.id)).frame(width: 46).rotationEffect(.degrees(-5)).opacity(0.9)
                    CardPicture(card: card, maxPixel: 200).frame(width: 52).shadow(color: theme.shadow, radius: 5, y: 3).padding(.leading, 18).padding(.top, 7)
                }
            }
            .buttonStyle(.pressable).accessibilityLabel("Compare your photo with \(card.title)")
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 0) {
                    Button(action: onOpen) {
                        VStack(alignment: .leading, spacing: 2) {
                            Lettering(card.title, .row).lineLimit(1)
                            Text([model.catalog?.set(card.setID)?.englishName, card.number].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                            if item.check || item.askVersion == true {
                                Label(item.check ? "Is this the one?" : "Which version is it?", systemImage: "questionmark.circle.fill").font(.footnote.weight(.semibold)).foregroundStyle(theme.goldText)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    Menu {
                        Button("One more copy", systemImage: "plus") { var i = item; i.quantity += 1; basket.update(i) }
                        Button("Remove", systemImage: "trash", role: .destructive) { withAnimation(.snappy) { basket.remove(step.copy) } }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(Color.secondary).hitTarget() }
                    .padding(.top, -12).padding(.trailing, -10).accessibilityLabel("Options for \(card.title)")
                }
                if variants.count > 1 {
                    Menu {
                        Picker("Version", selection: Binding(get: { item.variantID }, set: { basket.chooseVersion($0, for: item.id) })) { ForEach(variants) { Text($0.name).tag(Optional($0.variantID)) } }
                    } label: {
                        HStack(spacing: 4) { Text(variants.first { $0.variantID == item.variantID }?.name ?? "Choose version").lineLimit(1); Image(systemName: "chevron.up.chevron.down").imageScale(.small) }
                            .font(.footnote.weight(.semibold)).foregroundStyle(theme.accent).frame(minHeight: 30).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("scan-version")
                }
                Button(action: onPocket) { PocketTag(words: words, step: step) }.buttonStyle(.pressable).accessibilityHint("Choose another pocket").accessibilityIdentifier("scan-pocket")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .accessibilityElement(children: .contain)
    }
}

/// Where a scanned card goes, as a small button.
struct PocketTag: View {
    let words: String
    let step: ScanPlan.Step
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).font(.caption.weight(.bold))
            Text(words).font(.footnote.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .heavy)).opacity(0.5)
        }
        .foregroundStyle(attention ? theme.goldText : Color.primary)
        .padding(.horizontal, 12).padding(.vertical, 6).frame(minHeight: 36).background(theme.well, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
    }
    private var symbol: String { switch step.place { case .waiting: "checkmark"; case .pocket: "square.grid.3x3.fill"; case .tray: "tray.fill" } }
    private var attention: Bool { switch step.place { case .waiting, .tray: true; case .pocket(_, let old): old != nil } }
}
