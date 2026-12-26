import SwiftUI
import SwiftData
import Charts

/// Collector level from the different printings you own (`Owned.printings`; adding a removed card again can't farm it).
enum CollectorLevel {
    static func level(for targets: Int) -> Int { Int((Double(targets) / 10).squareRoot()) + 1 }
    static func nextThreshold(level: Int) -> Int { level * level * 10 }
    /// How far from this level's start to the next one, 0...1.
    static func progress(for targets: Int) -> Double {
        let l = level(for: targets), start = nextThreshold(level: l - 1), end = nextThreshold(level: l)
        return Double(targets - start) / Double(max(end - start, 1))
    }
}

extension CardCondition {
    var title: String {
        switch self { case .nm: "Near mint"; case .lp: "Lightly played"; case .mp: "Moderately played"; case .hp: "Heavily played"; case .damaged: "Damaged" }
    }
}

/// One card you own, with every copy of it.
struct OwnedCard: Identifiable {
    let card: Card
    let holdings: [Holding]
    let copies: Int
    var id: String { card.id }
}

/// Your cards, straight away. The sets they belong to and what they add up to are each a tab beside them.
struct CollectionHome: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.owned) private var mine
    @Environment(\.portfolios) private var portfolios
    @Environment(\.modelContext) private var context
    @Query(sort: \Holding.updatedAt, order: .reverse) private var all: [Holding]
    @Query(sort: \Binder.updatedAt, order: .reverse) private var binders: [Binder]
    @AppStorage(PortfolioChoice.key) private var addTo = ""
    @AppStorage("collectionSort") private var sortRaw = Sorting.recent.rawValue
    @AppStorage("collectionAsList") private var asList = false
    @State private var tab = Part.cards
    @State private var query = ""
    @State private var worth: Worth?
    @State private var shelf = LastAnswer<Shelf, [OwnedCard]>()
    @State private var tally = LastAnswer<Shelf, Owned>()
    @State private var picking: Picking?
    @State private var naming: PortfolioNaming?
    @State private var asking: Question?

    private struct Worth { let portfolio: UUID?, value: CollectionValue }
    /// Copies being chosen, to do something with all of them at once.
    private struct Picking {
        /// What the page showed when it began.
        let portfolio: UUID?
        /// Where they go, if that is settled.
        var goal: PortfolioName? = nil
        var on = Set<UUID>()
    }
    private enum Question { case empty, delete, drop }

    /// What the list of owned cards depends on.
    private struct Shelf: Equatable { let records: [ObjectIdentifier], changed: Date?, order: String, catalog: ObjectIdentifier? }

    enum Part: String, CaseIterable { case cards, sets, insights }
    enum Sorting: String, CaseIterable, Identifiable {
        case recent, name, set, copies
        var id: String { rawValue }
        var title: String { switch self { case .recent: "Last added or changed"; case .name: "Name"; case .set: "Set and number"; case .copies: "Most copies" } }
        var short: String { switch self { case .recent: "Latest"; case .name: "Name"; case .set: "Set"; case .copies: "Copies" } }
    }

    var body: some View {
        let shown = portfolios[model.portfolio], left = model.gone, outside = picking?.goal?.id
        let holdings = all.filter { h in
            (shown == nil || h.portfolioID == shown?.id) && (left.isEmpty || !left.contains(h.persistentModelID)) && (outside == nil || h.portfolioID != outside)
        }
        let key = Shelf(records: holdings.map(ObjectIdentifier.init), changed: holdings.first?.updatedAt, order: sortRaw, catalog: model.catalog.map(ObjectIdentifier.init))
        let owned = shelf.to(key) { ownedCards(holdings) }
        let counts = shown == nil && outside == nil ? mine : tally.to(key) { Owned(holdings, catalog: model.catalog) }
        let value = worth.flatMap { $0.portfolio == shown?.id ? $0.value : nil }
        let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        Group {
            if holdings.isEmpty && portfolios.isEmpty {
                PageColumn { empty }
            } else {
                TabbedPage(light: model.catalog.flatMap { c in owned.first.map { PageLight.card($0.card, c, height: 380) } }, tab: $tab,
                           segments: Part.allCases.map { Segment(value: $0, title: $0.rawValue.capitalized) }, showsTabs: !searching && !holdings.isEmpty, about: query) {
                    if !searching {
                        PortfolioBar { naming = PortfolioNaming() }
                        if !holdings.isEmpty {
                            figures(owned, counts, value, shown)
                            if shown == nil { attention }
                        }
                    }
                } content: { tab in
                    if holdings.isEmpty { if let shown, mine.count > 0 { bare(shown) } else { empty } }
                    else if searching { cards(matches(owned), counts, shown) }
                    else {
                        switch tab {
                        case .cards: cards(owned, counts, shown); if picking == nil { strangers(owned, counts) }
                        case .sets: sets(counts)
                        case .insights: insights(holdings, counts, value, shown)
                        }
                    }
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, set or number")   // a page opened from Profile would hide the field until pulled
        .safeAreaInset(edge: .bottom) { if let picking { actions(picking, holdings.filter { picking.on.contains($0.id) }, shown) } }
        .navigationTitle(picking == nil ? "Collection" : picking?.goal.map { "Add to “\($0.name)”" } ?? "Select cards").navigationBarTitleDisplayMode(.inline)
        .task(id: "\(holdings.count) \(holdings.first?.updatedAt.timeIntervalSince1970 ?? 0) \(model.pricesRenewed) \(shown?.id.uuidString ?? "")") {
            guard model.gates.isOpen(.prices) else { return }
            let v = await CollectionValue.compute(holdings.map { ($0.cardID, $0.variantID, $0.quantity) })
            if !Task.isCancelled { worth = Worth(portfolio: shown?.id, value: v) }
        }
        .toolbar {
            if picking != nil {
                Button("Cancel") { withAnimation(.snappy) { picking = nil } }.accessibilityIdentifier("select-cancel")
            } else {
                if model.gates.isOpen(.scanner) {
                    Button { if let shown { addTo = shown.id.uuidString }; model.scanForCollection() } label: { Image(systemName: "camera.viewfinder") }.accessibilityLabel("Scan cards").accessibilityIdentifier("collection-scan")
                }
                Menu { menu(holdings, shown) } label: { Image(systemName: "ellipsis.circle").hitTarget() }.accessibilityLabel("More").accessibilityIdentifier("collection-menu")
            }
        }
        .modifier(AsksPortfolioName(asked: $naming) { picking = nil })
        .confirmationDialog(question(holdings, shown), isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { q in
            let picked = holdings.filter { picking?.on.contains($0.id) ?? false }
            switch q {
            case .empty: Button("Remove \(cardCount(sum(holdings)))", role: .destructive) { model.remove(holdings, in: context) }
            case .drop: Button("Remove \(cardCount(sum(picked)))", role: .destructive) { model.remove(picked, in: context); picking = nil }
            case .delete:
                if let shown {
                    Button(holdings.isEmpty ? "Delete portfolio" : "Delete it, keep the cards") { model.dissolve(shown, in: context); model.portfolio = nil }
                    if !holdings.isEmpty { Button("Delete it and its \(cardCount(sum(holdings)))", role: .destructive) { model.remove(holdings, and: shown, in: context); model.portfolio = nil } }
                }
            }
        } message: { q in
            Text(q == .delete ? "Cards you keep stay in your collection." : "They leave your collection. Your binders, lists and wishlist stay as they are. A backup is saved first.")
        }
        .onChange(of: tab) { picking = nil }
        .onChange(of: model.portfolio) { if picking?.portfolio != model.portfolio { picking = nil } }
        .accessibilityIdentifier("collection-list")
    }

    private func sum(_ copies: [Holding]) -> Int { copies.reduce(0) { $0 + $1.quantity } }
    private func question(_ holdings: [Holding], _ shown: PortfolioName?) -> String {
        switch asking {
        case .delete: "Delete “\(shown?.name ?? "")”?"
        case .drop: "Remove \(cardCount(sum(holdings.filter { picking?.on.contains($0.id) ?? false })))?"
        default: shown.map { "Remove all \(cardCount(sum(holdings))) in “\($0.name)”?" } ?? "Remove all \(cardCount(sum(holdings)))?"
        }
    }

    /// What can be done with everything the page shows.
    @ViewBuilder private func menu(_ holdings: [Holding], _ shown: PortfolioName?) -> some View {
        if !holdings.isEmpty {
            Button("Select cards", systemImage: "checkmark.circle") { choose() }
            Menu(shown == nil ? "Put all into a binder" : "Put into a binder", systemImage: "book.closed") { binderChoices(holdings, shown) }
        }
        Section {
            if let shown {
                if mine.count > sum(holdings) { Button("Add cards you have", systemImage: "square.stack") { choose(for: shown) } }
                Button("Rename portfolio", systemImage: "pencil") { naming = PortfolioNaming(renames: shown) }
            }
            Button("New portfolio", systemImage: "folder.badge.plus") { naming = PortfolioNaming() }
        }
        Section { CardSizeChoice().pickerStyle(.menu) }
        Section {
            if !holdings.isEmpty { Button(shown == nil ? "Remove all cards" : "Remove its cards", systemImage: "trash", role: .destructive) { asking = .empty } }
            if shown != nil { Button("Delete portfolio", systemImage: "folder.badge.minus", role: .destructive) { asking = .delete } }
        }
    }
    private func binderChoices(_ copies: [Holding], _ shown: PortfolioName?) -> some View {
        IntoBinderChoices(binders: binders.filter { !model.gone.contains($0.persistentModelID) },
                          new: { model.makeBinder(of: copies, named: shown?.name ?? "My cards", among: binders.map(\.name), in: context); picking = nil },
                          into: { model.put(copies, into: $0); picking = nil })
    }

    /// Begins to choose cards. For a portfolio, from all those that aren't in it.
    private func choose(for goal: PortfolioName? = nil) {
        withAnimation(.snappy) {
            if goal != nil { model.portfolio = nil }
            picking = Picking(portfolio: model.portfolio, goal: goal); tab = .cards
        }
    }

    /// What becomes of the chosen ones.
    private func actions(_ p: Picking, _ copies: [Holding], _ shown: PortfolioName?) -> some View {
        let n = sum(copies)
        return ActionBar {
            if let goal = p.goal {
                Button(n == 0 ? "Tap the cards to add" : "Add \(cardCount(n)) to “\(goal.name)”") { model.move(copies, to: goal); picking = nil; model.portfolio = goal.id }
                    .buttonStyle(.pill).disabled(n == 0).accessibilityIdentifier("select-add")
            } else {
                HStack(spacing: 10) {
                    Menu {
                        Button("New portfolio", systemImage: "folder.badge.plus") { naming = PortfolioNaming(takes: copies) }
                        Section { ForEach(portfolios.filter { $0 != shown }) { t in Button(t.name) { model.move(copies, to: t); picking = nil } } }
                        if copies.contains(where: { $0.portfolioID != nil }) { Button("No portfolio", systemImage: "folder.badge.minus") { model.move(copies, to: nil); picking = nil } }
                    } label: { PillLabel(title: "Move to") }
                    .accessibilityLabel("Move to a portfolio").accessibilityIdentifier("select-move")
                    Menu { binderChoices(copies, shown) } label: { PillLabel(title: "Binder", soft: true) }
                        .accessibilityLabel("Put into a binder").accessibilityIdentifier("select-binder")
                    Button("Remove") { asking = .drop }.buttonStyle(PillStyle(kind: .soft, inset: 10)).accessibilityIdentifier("select-remove")
                }
                .disabled(n == 0)
            }
        }
    }

    /// A portfolio with nothing in it yet.
    private func bare(_ p: PortfolioName) -> some View {
        VStack(spacing: 10) {
            EmptyStateView(symbol: "folder.fill", title: "Nothing in here yet", message: "Choose from the cards you have. When you add or scan new ones, you can pick “\(p.name)” as well.", action: "Choose from my cards") { choose(for: p) }
        }
    }

    private var empty: some View {
        let open = model.gates.isOpen(.catalog), scans = model.gates.isOpen(.scanner)
        return VStack(spacing: 10) {
            EmptyStateView(symbol: "square.stack.fill", title: "Your collection starts here",
                           message: scans ? "Hold your cards in front of the camera and they take their place here." : open ? "Find a card you own, pick its version, and it takes its place here." : "Install the catalog pack to add cards.",
                           action: scans ? "Scan cards" : open ? "Find a card" : "Install catalog pack") {
                if scans { model.scanForCollection() } else { model.open(open ? .search : .dataStatus) }
            }
            if scans { Button("Find a card by name") { model.open(.search) }.font(.subheadline.weight(.semibold)).frame(minHeight: 44) }
            if open { Button("Import from Collectr") { model.open(.collectr) }.font(.subheadline.weight(.semibold)).frame(minHeight: 44) }
        }
    }

    /// How many, how many different, and what they are worth: one line.
    private func figures(_ owned: [OwnedCard], _ mine: Owned, _ value: CollectionValue?, _ shown: PortfolioName?) -> some View {
        HStack(alignment: .top, spacing: 12) {
            figure(mine.count.formatted(), mine.count == 1 ? "card" : "cards").accessibilityLabel("\(cardCount(mine.count)) in \(shown.map { "“\($0.name)”" } ?? "your collection")")
            figure(owned.count.formatted(), "different")
            if let value, let total = value.text {
                // A sum that leaves some copies out says so; Insights has the whole count.
                Button { withAnimation(.snappy) { tab = .insights } } label: { figure(total, value.unpriced > 0 ? "value of \(cardCount(value.priced))" : "market value") }
                    .buttonStyle(.pressable).accessibilityIdentifier("collection-worth")
            } else if model.gates.isOpen(.prices) && value == nil { figure("…", "market value").accessibilityLabel("Market value, loading") }
            else if model.gates.isOpen(.catalog) {
                let sets = Set(owned.map(\.card.setID)).count
                Button { withAnimation(.snappy) { tab = .sets } } label: { figure(sets.formatted(), sets == 1 ? "set" : "sets") }.buttonStyle(.pressable).accessibilityIdentifier("collection-sets")
            }
        }
        .padding(.top, 2)
    }
    private func figure(_ n: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(n).font(.number).fits(downTo: 0.5)
            Text(label).font(.caption.weight(.medium)).foregroundStyle(.quiet).fits(2, downTo: 0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }

    /// Only when something is waiting for you.
    @ViewBuilder private var attention: some View {
        if model.gates.isOpen(.scanner) && model.basket.count(for: nil) > 0 {
            Button { model.scanForCollection() } label: {
                RowLabel(title: "\(cardCount(model.basket.count(for: nil))) scanned", detail: "Check them and add them to your collection", symbol: "camera.viewfinder", energy: .water).surface(padding: 0)
            }
            .buttonStyle(.pressable)
        }
        if mine.unsorted > 0 {
            NavigationLink(value: Screen.quality) {
                RowLabel(title: "\(plural(mine.unsorted, "copy", "copies")) without a version", detail: "Choose which one you own, for its price and your level.", symbol: "questionmark", energy: .electric).surface(padding: 0)
            }
            .buttonStyle(.pressable).accessibilityIdentifier("without-version")
        }
    }

    private func cards(_ owned: [OwnedCard], _ counts: Owned, _ shown: PortfolioName?) -> some View {
        let ids = picking == nil ? [:] : Dictionary(owned.map { ($0.id, Set($0.holdings.map(\.id))) }, uniquingKeysWith: { a, _ in a })
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if let picking {
                    let here = ids.values.reduce(into: Set<UUID>()) { $0.formUnion($1) }, every = !here.isEmpty && here.isSubset(of: picking.on)
                    Text(picking.on.isEmpty ? "Tap cards to select them" : "\(cardCount(sum(owned.flatMap(\.holdings).filter { picking.on.contains($0.id) }))) selected")
                        .font(.subheadline.weight(.semibold)).accessibilityIdentifier("select-count")
                    Spacer(minLength: 0)
                    Button(every ? "None" : "All") { if every { self.picking?.on.subtract(here) } else { self.picking?.on.formUnion(here) } }
                        .font(.subheadline.weight(.semibold)).padding(.horizontal, 6).frame(minHeight: 44).accessibilityLabel(every ? "Select none" : "Select all").accessibilityIdentifier("select-all")
                }
                else if !query.isEmpty { Text("Matches: \(plural(owned.count, "different card"))").font(.subheadline.weight(.semibold)) }
                else {
                    Menu {
                        Picker("Order", selection: $sortRaw) { ForEach(Sorting.allCases) { Text($0.title).tag($0.rawValue) } }
                    } label: { MenuPill(title: (Sorting(rawValue: sortRaw) ?? .recent).short) }
                    .accessibilityLabel("Order: \((Sorting(rawValue: sortRaw) ?? .recent).title)")
                }
                if picking == nil { Spacer(minLength: 0) }
                Button { withAnimation(.snappy) { asList.toggle() } } label: { Image(systemName: asList ? "square.grid.2x2" : "list.bullet").font(.body.weight(.semibold)).foregroundStyle(Color.primary).hitTarget() }
                    .accessibilityLabel(asList ? "Show as pictures" : "Show as a list")
            }
            if owned.isEmpty && !query.isEmpty {
                EmptyStateView(symbol: "magnifyingglass", title: shown == nil ? "Not in your collection" : "Not in “\(shown?.name ?? "")”", message: "No card \(shown == nil ? "you own" : "in it") matches “\(query)”.")
            } else if asList {
                LongPanel(items: owned.flatMap(\.holdings)) { h in
                    if let picking {
                        let on = picking.on.contains(h.id)
                        Button { toggle([h.id]) } label: { HoldingRow(holding: h, chevron: false, places: shown == nil).overlay(alignment: .trailing) { PickMark(on: on).padding(.trailing, 16) } }
                            .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("pick-copy")
                    } else {
                        NavigationLink(value: Screen.holding(h)) { HoldingRow(holding: h, places: shown == nil) }.buttonStyle(.plain).accessibilityIdentifier("open-copy")
                    }
                }
            } else {
                CardGrid(cards: owned.map(\.card), picks: picking.map { p in ({ c in ids[c.id]?.isSubset(of: p.on) ?? false }, { c in toggle(ids[c.id] ?? []) }) })
                    .environment(\.owned, counts)   // how many copies are in what the page shows
            }
        }
    }

    private func toggle(_ copies: Set<UUID>) {
        guard let on = picking?.on else { return }
        picking?.on = copies.isSubset(of: on) ? on.subtracting(copies) : on.union(copies)
    }

    /// Copies the installed catalog can't name.
    @ViewBuilder private func strangers(_ owned: [OwnedCard], _ mine: Owned) -> some View {
        let known = Set(owned.map(\.id))
        let unknown = mine.copies.reduce(0) { known.contains($1.key) ? $0 : $0 + $1.value }
        if unknown > 0 {
            Note(model.catalog == nil ? "Install the catalog pack to see your cards' names and pictures. Your records are safe."
                                      : "\(plural(unknown, "copy is", "copies are")) of cards the installed catalog doesn't have. Quality Center lists them.")
        }
    }

    @ViewBuilder private func sets(_ mine: Owned) -> some View {
        let started = model.catalog?.progress(owned: Set(mine.cards)) ?? []
        if started.isEmpty { EmptyStateView(symbol: "books.vertical.fill", title: "No sets started", message: "The sets of the cards you own show up here.") }
        else { StartedSets(sets: started) }
    }

    @ViewBuilder private func insights(_ holdings: [Holding], _ mine: Owned, _ value: CollectionValue?, _ shown: PortfolioName?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.gates.isOpen(.prices) { ValuePanel(value: value, short: true) }
            if shown == nil { LevelBar(targets: mine.printings).surface() }
        }
        if shown == nil && !portfolios.isEmpty { PortfolioList(holdings: holdings) }
        RowPanel {
            if model.gates.isOpen(.catalog) {
                NavigationLink(value: Route.page(.stats)) { RowLabel(title: "Statistics", detail: "Rarities, illustrators, conditions and more", symbol: "chart.bar.fill", energy: .water) }
                    .buttonStyle(.plain).accessibilityIdentifier("open-stats")
                RowDivider()
            }
            NavigationLink(value: Screen.recordedValue) { RowLabel(title: "What you paid", detail: "From the prices you recorded", symbol: "chart.line.uptrend.xyaxis", energy: .grass) }
                .buttonStyle(.plain).accessibilityIdentifier("open-paid")
            RowDivider()
            if model.gates.isOpen(.catalog) {
                NavigationLink(value: Screen.planner) { RowLabel(title: "Missing-card planner", detail: "Copies to upgrade, sets to finish", symbol: "list.bullet.clipboard.fill", energy: .fighting) }
                    .buttonStyle(.plain).accessibilityIdentifier("open-planner")
                RowDivider()
            }
            NavigationLink(value: Screen.quality) { RowLabel(title: "Quality Center", detail: "Records that need a decision", symbol: "checkmark.seal.fill", energy: .psychic) }
                .buttonStyle(.plain).accessibilityIdentifier("open-quality")
            RowDivider()
            NavigationLink(value: Screen.activity) { RowLabel(title: "Activity", detail: "What you added and removed", symbol: "clock.fill", energy: .normal) }
                .buttonStyle(.plain).accessibilityIdentifier("open-activity")
        }
    }

    private func matches(_ owned: [OwnedCard]) -> [OwnedCard] {
        let fits = model.catalog?.matching(query, scope: .both) ?? []
        return owned.filter { fits.contains($0.id) }
    }

    private func ownedCards(_ holdings: [Holding]) -> [OwnedCard] {
        guard let catalog = model.catalog, !holdings.isEmpty else { return [] }
        let pairs = holdings.map { ($0.cardID, $0) }                      // last changed first, as they come
        let byCard = Dictionary(grouping: pairs) { $0.0 }.mapValues { $0.map(\.1) }
        let list = catalog.cards(ids: pairs.map(\.0)).map { c in OwnedCard(card: c, holdings: byCard[c.id] ?? [], copies: (byCard[c.id] ?? []).reduce(0) { $0 + $1.quantity }) }
        switch Sorting(rawValue: sortRaw) ?? .recent {
        case .recent: return list
        case .name: return list.sorted { $0.card.title.localizedStandardCompare($1.card.title) == .orderedAscending }
        case .copies: return list.sorted { ($0.copies, $1.card.title) > ($1.copies, $0.card.title) }
        case .set:
            let places = catalog.shelfPlaces(list.map(\.card.id))
            return list.sorted { (places[$0.card.id] ?? "", $0.card.id) < (places[$1.card.id] ?? "", $1.card.id) }
        }
    }
}

/// Every set you have a card of, closest to complete first.
struct StartedSets: View {
    let sets: [SetProgress]
    @Environment(AppModel.self) private var model
    var body: some View {
        LongPanel(items: sets, inset: 70) { p in
            NavigationLink(value: Route.set(p.id)) {
                HStack(spacing: 14) {
                    ProgressRing(value: p.fraction, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Lettering(p.set.englishName, .row).lineLimit(2).multilineTextAlignment(.leading)
                        Text(p.have == p.total ? "Complete" : "\(p.total - p.have) to go, \(p.have) of \(p.total)").font(.footnote).foregroundStyle(.quiet)
                    }
                    Spacer(minLength: 6)
                    if model.hasLogo(p.set) { SetLogo(set: p.set, height: 34, maxPixel: 240).frame(width: 64) }
                    ChevronMark()
                }
                .padding(.horizontal, 16).padding(.vertical, 10).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }
}

/// Collector level and the road to the next one.
struct LevelBar: View {
    let targets: Int
    @Environment(\.theme) private var theme
    var body: some View {
        let level = CollectorLevel.level(for: targets)
        let left = CollectorLevel.nextThreshold(level: level) - targets
        HStack(spacing: 14) {
            Text("\(level)").font(.system(.title2, design: .rounded).weight(.heavy)).foregroundStyle(Color(hex: "2A1C00")).minimumScaleFactor(0.6).lineLimit(1)
                .frame(width: 46, height: 46).background(theme.gold, in: Circle())
            VStack(alignment: .leading, spacing: 7) {
                let title = Text("Collector level \(level)").font(.subheadline.weight(.semibold))
                let next = Text("\(plural(left, "printing")) to \(level + 1)").font(.footnote).foregroundStyle(.quiet)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline) { title.lineLimit(1); Spacer(); next.lineLimit(1) }
                    VStack(alignment: .leading, spacing: 1) { title; next }
                }
                ProgressTrack(value: CollectorLevel.progress(for: targets))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Collector level \(level), \(plural(targets, "unique printing")), \(left) more to level \(level + 1)")
    }
}

struct HoldingRow: View {
    let holding: Holding
    var chevron = true
    /// Whether it says which portfolio the copy is in.
    var places = true
    @Environment(AppModel.self) private var model
    @Environment(\.portfolios) private var portfolios
    var body: some View {
        let card = model.catalog?.card(holding.cardID)
        let variant = holding.variantID.map { id in model.catalog?.variants(card: holding.cardID).first { $0.variantID == id }?.name ?? id }
        HStack(spacing: 13) {
            if let card { CardPicture(card: card, maxPixel: 160).frame(width: 45) }
            VStack(alignment: .leading, spacing: 2) {
                Lettering(card?.title ?? holding.cardID, .row).lineLimit(2).multilineTextAlignment(.leading)
                if let ja = card?.subtitle { Text(ja).font(.caption).foregroundStyle(.quiet) }
                Text([variant ?? "Version not chosen", holding.gradingCompany.isEmpty ? holding.condition.rawValue : "\(holding.gradingCompany) \(holding.grade)", places ? portfolios[holding.portfolioID]?.name : nil].compactMap { $0 }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.quiet).multilineTextAlignment(.leading)
            }
            Spacer(minLength: 6)
            if holding.quantity > 1 { Text("×\(holding.quantity)").font(.system(.subheadline, design: .rounded).weight(.bold)) }
            if chevron { ChevronMark() }
        }
        .padding(.horizontal, 16).padding(.vertical, 10).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: Adding and editing copies

/// Which version, in what condition, how many. Everything else can be filled in later from the copy itself.
struct AddHoldingSheet: View {
    let card: Card
    let variants: [CardVariant]
    let onAdded: (Holding) -> Void
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @AppStorage("defaultCondition") private var defaultCondition = CardCondition.nm.rawValue
    @AppStorage("currency") private var currency = "USD"
    @AppStorage(PortfolioChoice.key) private var addTo = ""
    @Environment(\.portfolios) private var portfolios
    @State private var variant: CardVariant
    @State private var condition = CardCondition.nm
    @State private var quantity = 1
    @State private var price: Double?
    @FocusState private var pricing: Bool

    init(card: Card, variant: CardVariant, variants: [CardVariant], onAdded: @escaping (Holding) -> Void = { _ in }) {
        self.card = card; self.variants = variants.isEmpty ? [variant] : variants; self.onAdded = onAdded
        _variant = State(initialValue: variant)
    }

    var body: some View {
        PaperNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    HStack(spacing: 16) {
                        CardPicture(card: card, maxPixel: 320).frame(width: 84).shadow(color: theme.shadow, radius: 6, y: 4)
                        VStack(alignment: .leading, spacing: 3) {
                            Lettering(card.title, .title).fits(2, downTo: 0.7)
                            Text([card.subtitle, card.number].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.quiet)
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Version").font(.headline)
                        RowPanel {
                            ForEach(variants) { v in
                                Button { variant = v } label: {
                                    HStack(spacing: 13) {
                                        FoilSwatch(foil: Foil(finish: v.finish), width: 26)
                                        Text(v.name).font(.body.weight(v == variant ? .semibold : .regular)).multilineTextAlignment(.leading)
                                        Spacer(minLength: 6)
                                        Image(systemName: v == variant ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(v == variant ? theme.accent : Color.primary.opacity(0.22))
                                    }
                                    .padding(.horizontal, 14).padding(.vertical, 8).contentShape(Rectangle())
                                }
                                .buttonStyle(.plain).accessibilityAddTraits(v == variant ? .isSelected : [])
                                if v != variants.last { RowDivider(inset: 53) }
                            }
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        HStack { Text("Condition").font(.headline); Spacer(); Text(condition.title).font(.subheadline).foregroundStyle(.quiet) }
                        SegmentBar(selection: $condition, segments: CardCondition.allCases.map { Segment(value: $0, title: $0 == .damaged ? "DMG" : $0.rawValue) })
                    }
                    HStack(alignment: .top, spacing: 14) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Copies").font(.headline)
                            CountStepper(value: $quantity)
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Paid each").font(.headline)
                            HStack(spacing: 8) {
                                Text(currency).font(.subheadline.weight(.semibold)).foregroundStyle(.quiet)
                                PriceField(prompt: "Optional", price: $price, typing: pricing).focused($pricing)
                            }
                            .padding(.horizontal, 16).frame(height: 50).background(theme.surface, in: Capsule())
                        }
                    }
                    PortfolioChoice()
                }
                .padding(Metrics.margin).pageWide()
            }
            .tint(theme.accent)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                ActionBar {
                    Button(action: add) { Text(quantity > 1 ? "Add \(quantity) copies" : "Add to collection") }.buttonStyle(.pill).accessibilityIdentifier("confirm-add")
                }
            }
            .navigationTitle("Add to collection").navigationBarTitleDisplayMode(.inline)
            .onAppear { condition = CardCondition(rawValue: defaultCondition) ?? .nm }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { pricing = false } }
            }
        }
        .sensoryFeedback(.selection, trigger: variant)
    }

    private func add() {
        let h = Holding(cardID: card.id, variantID: variant.variantID, condition: condition, quantity: quantity)
        h.purchasePrice = price
        if h.purchasePrice != nil { h.purchaseDate = Date() }
        h.portfolioID = portfolios.chosen(addTo)?.id
        context.insert(h)
        context.insert(ActivityEvent(kind: "add", summary: "Added \(quantity)× \(card.title) (\(variant.name))", cardID: card.id))
        onAdded(h)
        dismiss()
    }
}

/// Minus, the number, plus.
struct CountStepper: View {
    @Binding var value: Int
    var range = 1...999
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 0) {
            Button { value = max(range.lowerBound, value - 1) } label: { Image(systemName: "minus").hitTarget() }.disabled(value <= range.lowerBound).accessibilityLabel("Fewer")
            Text("\(value)").font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit().frame(minWidth: 34).contentTransition(.numericText(value: Double(value)))
            Button { value = min(range.upperBound, value + 1) } label: { Image(systemName: "plus").hitTarget() }.disabled(value >= range.upperBound).accessibilityLabel("More")
        }
        .font(.body.weight(.bold)).foregroundStyle(.primary)
        .padding(.horizontal, 4).frame(height: 50).background(theme.surface, in: Capsule())
        .animation(.snappy(duration: 0.2), value: value)
        .sensoryFeedback(.selection, trigger: value)
        .accessibilityElement(children: .contain).accessibilityValue("\(value)")
    }
}

/// The top of an editing form: which card this is about.
struct FormCardHeader: View {
    let card: Card?
    let fallback: String
    var body: some View {
        HStack(spacing: 16) {
            if let card { CardPicture(card: card, maxPixel: 320).frame(width: 78) }
            VStack(alignment: .leading, spacing: 3) {
                Lettering(card?.title ?? fallback, .title).fits(3, downTo: 0.7)
                Text([card?.subtitle, card?.number].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.quiet)
            }
        }
        .listRowBackground(Color.clear).listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
    }
}

struct HoldingEditor: View {
    @Bindable var holding: Holding
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.portfolios) private var portfolios
    @State private var confirmDelete = false
    /// Typing a note is one change, not one for every letter.
    @State private var touched = false
    @FocusState private var field: Field?
    private enum Field { case company, grade, certificate, price, seller, place, notes }

    /// What else can be changed here, beside the number of copies and the version.
    private var details: [String] {
        let grading = [holding.conditionRaw, holding.gradingCompany, holding.grade, holding.certNumber]
        let bought = [Money.written(holding.purchasePrice), holding.currency, holding.purchaseDate?.description ?? "", holding.seller]
        return grading + bought + [holding.storageLocation, holding.notes]
    }

    var body: some View {
        let variants = model.catalog?.variants(card: holding.cardID) ?? []
        Form {
            Section { FormCardHeader(card: model.catalog?.card(holding.cardID), fallback: holding.cardID) }
            Section {
                MenuRow("Version", $holding.variantID, [("Not chosen", nil)] + variants.map { ($0.name, $0.variantID) }).accessibilityIdentifier("copy-version")
                MenuRow("Condition", $holding.conditionRaw, CardCondition.choices).accessibilityIdentifier("copy-condition")
                Stepper("Copies: \(holding.quantity)", value: $holding.quantity, in: 1...999)
                if !portfolios.isEmpty { MenuRow("Portfolio", $holding.portfolioID, portfolios.choices).accessibilityIdentifier("copy-portfolio") }
            }
            .listRowBackground(theme.surface)
            Section("Grading") {
                LabeledContent("Company") { TextField("PSA, BGS, CGC", text: $holding.gradingCompany).focused($field, equals: .company).multilineTextAlignment(.trailing) }
                LabeledContent("Grade") { TextField("None", text: $holding.grade).focused($field, equals: .grade).multilineTextAlignment(.trailing) }
                LabeledContent("Certificate") { TextField("Number", text: $holding.certNumber).focused($field, equals: .certificate).multilineTextAlignment(.trailing) }
            }
            .listRowBackground(theme.surface)
            Section("Purchase") {
                LabeledContent("Price each") { PriceField(prompt: "Not recorded", price: $holding.purchasePrice, typing: field == .price).focused($field, equals: .price).multilineTextAlignment(.trailing).accessibilityIdentifier("copy-price") }
                MenuRow("Currency", $holding.currency, Money.menu(with: holding.currency))
                if holding.purchaseDate == nil {
                    Button("Add purchase date") { holding.purchaseDate = Date() }
                } else {
                    DatePicker("Date", selection: Binding(get: { holding.purchaseDate ?? Date() }, set: { holding.purchaseDate = $0 }), displayedComponents: .date)
                }
                LabeledContent("Seller") { TextField("Not recorded", text: $holding.seller).focused($field, equals: .seller).multilineTextAlignment(.trailing) }
            }
            .listRowBackground(theme.surface)
            Section("Storage and notes (private)") {
                LabeledContent("Kept in") { TextField("Box, shelf, binder", text: $holding.storageLocation).focused($field, equals: .place).multilineTextAlignment(.trailing) }
                TextField("Notes", text: $holding.notes, axis: .vertical).focused($field, equals: .notes)
            }
            .listRowBackground(theme.surface)
            Section { Button("Remove from collection", role: .destructive) { confirmDelete = true } }.listRowBackground(theme.surface)
        }
        .tint(theme.accent)
        .navigationTitle("Copy").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { NavigationLink("Open card", value: Route.card(holding.cardID)) }
            ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { field = nil } }
        }
        .onChange(of: holding.quantity) { holding.updatedAt = Date() }
        .onChange(of: holding.variantID) { holding.updatedAt = Date() }      // another version has another price
        .onChange(of: details) { if !touched { touched = true; holding.updatedAt = Date() } }
        .confirmationDialog("Remove this copy from your collection?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                context.insert(ActivityEvent(kind: "remove", summary: "Removed \(model.catalog?.card(holding.cardID)?.title ?? holding.cardID)", cardID: holding.cardID))
                model.remove(holding, leaving: dismiss)
            }
        }
    }
}

// MARK: Tools

struct QualityCenterView: View {
    @Query private var holdings: [Holding]
    @Environment(AppModel.self) private var model
    var body: some View {
        let needs = holdings.filter { $0.variantID == nil }
        let known = model.catalog.map { c in Set(c.cards(ids: Array(Set(holdings.map(\.cardID)))).map(\.id)) }
        let unknown = known.map { k in holdings.filter { !k.contains($0.cardID) } } ?? []
        PageColumn {
            if needs.isEmpty && unknown.isEmpty {
                EmptyStateView(symbol: "checkmark.seal.fill", title: "All in order", message: "Every copy has a version, and every card is in the installed catalog.")
            }
            if !needs.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Choose a version", subtitle: "\(plural(needs.reduce(0) { $0 + $1.quantity }, "copy", "copies")) where the exact printing isn't recorded yet")
                    LongPanel(items: needs) { h in NavigationLink(value: Screen.holding(h)) { HoldingRow(holding: h) }.buttonStyle(.plain) }
                }
            }
            if !unknown.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Not in the installed catalog", subtitle: "Kept in your collection. A newer catalog pack may have them.")
                    LongPanel(items: unknown, inset: 16) { h in
                        NavigationLink(value: Screen.holding(h)) { RowLabel(title: h.cardID, value: h.quantity > 1 ? "×\(h.quantity)" : nil) }.buttonStyle(.plain)
                    }
                }
            }
        }
        .navigationTitle("Quality Center").navigationBarTitleDisplayMode(.inline)
    }
}

/// What you recorded paying, added up over time. One chart per currency: amounts in different currencies are never summed.
struct ValueChartView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.portfolios) private var portfolios
    @Query(sort: \Holding.purchaseDate) private var all: [Holding]
    var body: some View {
        let shown = portfolios[model.portfolio]
        let holdings = shown == nil ? all : all.filter { $0.portfolioID == shown?.id }
        let priced = holdings.filter { $0.purchasePrice != nil }
        let undated = priced.filter { $0.purchaseDate == nil }
        let byCurrency = Dictionary(grouping: priced, by: \.currency)
        PageColumn {
            PortfolioBar()
            if priced.isEmpty {
                EmptyStateView(symbol: "chart.line.uptrend.xyaxis", title: "No prices recorded", message: "Fill in what you paid for a copy to see your spending build up here.")
            } else {
                ForEach(byCurrency.keys.sorted(), id: \.self) { cur in SpendingPanel(currency: cur, spent: Spending(byCurrency[cur] ?? [])) }
                Note("Built only from purchase prices you recorded. Today's market value is under Statistics.")
                if !undated.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeader(title: "Without a purchase date", subtitle: "They count toward the total. Once you add the day they are on the chart too.")
                        LongPanel(items: undated) { h in NavigationLink(value: Screen.holding(h)) { HoldingRow(holding: h) }.buttonStyle(.plain) }
                    }
                }
            }
        }
        .navigationTitle("What you paid").navigationBarTitleDisplayMode(.inline)
    }
}

private struct SpendingPanel: View {
    let currency: String
    let spent: Spending
    @Environment(\.theme) private var theme
    @State private var picked: Date?
    var body: some View {
        let points = spent.points
        let at = picked.flatMap { p in points.last { $0.date <= p } ?? points.first }
        let shown = at ?? points.last
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text((at?.total ?? spent.total).formatted(.currency(code: currency))).font(.bigNumber)
                Text(at.map { "paid by \($0.date.formatted(date: .abbreviated, time: .omitted))" } ?? "paid in total").font(.subheadline).foregroundStyle(.quiet)
            }
            if points.count > 1 {
                Chart {
                    ForEach(points) { p in
                        LineMark(x: .value("Date", p.date), y: .value("Total", p.total)).interpolationMethod(.stepEnd)
                            .foregroundStyle(theme.chart).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    }
                    if let s = shown {
                        PointMark(x: .value("Date", s.date), y: .value("Total", s.total)).foregroundStyle(theme.surface).symbolSize(170)
                        PointMark(x: .value("Date", s.date), y: .value("Total", s.total)).foregroundStyle(theme.chart).symbolSize(72)
                    }
                }
                .chartXSelection(value: $picked)
                .chartXScale(range: .plotDimension(startPadding: 0, endPadding: 9))   // keeps the last dot off the axis labels
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(theme.hairline)
                        AxisValueLabel { if let d = v.as(Double.self) { Text(d.formatted(.currency(code: currency).precision(.fractionLength(0)))) } }
                    }
                }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisValueLabel(format: .dateTime.month(.abbreviated).year(.twoDigits)) } }
                .frame(height: 180)
                .accessibilityLabel("Cumulative recorded cost in \(currency)")
            }
        }
        .surface()
    }
}

struct ActivityLogView: View {
    @Query(sort: \ActivityEvent.date, order: .reverse) private var events: [ActivityEvent]
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    /// An entry, and whether it is the first or the last of its day. All days are one long list: with a panel for each, a year of
    /// them would all be drawn before the page came up.
    private struct Entry: Identifiable {
        let event: ActivityEvent, day: Date
        var first = false, last = false
        var id: ActivityEvent.ID { event.id }
    }
    private var entries: [Entry] {
        var all = events.map { Entry(event: $0, day: Calendar.current.startOfDay(for: $0.date)) }
        for i in all.indices {
            all[i].first = i == 0 || all[i - 1].day != all[i].day
            all[i].last = i == all.count - 1 || all[i + 1].day != all[i].day
        }
        return all
    }

    var body: some View {
        let entries = entries
        PageColumn {
            if entries.isEmpty { EmptyStateView(symbol: "clock.fill", title: "No activity yet", message: "Cards you add to or remove from your collection are noted here.") }
            LongGrid(items: entries, about: 90) { e in
                if e.first {
                    SectionHeader(title: e.day.formatted(date: .long, time: .omitted)).padding(.top, e.id == entries.first?.id ? 0 : 28).padding(.bottom, 14)
                }
                VStack(spacing: 0) {
                    row(e.event)
                    if !e.last { RowDivider(inset: 74) }
                }
                .background(theme.surface, in: UnevenRoundedRectangle(
                    topLeadingRadius: e.first ? theme.radius : 0, bottomLeadingRadius: e.last ? theme.radius : 0,
                    bottomTrailingRadius: e.last ? theme.radius : 0, topTrailingRadius: e.first ? theme.radius : 0, style: .continuous))
            }
        }
        .navigationTitle("Activity").navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func row(_ e: ActivityEvent) -> some View {
        let card = e.cardID.flatMap { model.catalog?.card($0) }
        let label = HStack(spacing: 13) {
            Group {
                if let card { CardPicture(card: card, maxPixel: 160) }
                else { Image(systemName: e.kind == "remove" ? "minus" : "plus").font(.body.weight(.semibold)).foregroundStyle(.quiet) }
            }
            .frame(width: 45)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.summary).font(.body).multilineTextAlignment(.leading)
                Text(e.date.formatted(date: .omitted, time: .shortened)).font(.footnote).foregroundStyle(.quiet)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 10).contentShape(Rectangle())
        if let card { NavigationLink(value: Route.card(card.id)) { label }.buttonStyle(.plain) } else { label }
    }
}

/// Copies worth replacing with a better one, and the sets you've started.
struct MissingPlannerView: View {
    @Environment(AppModel.self) private var model
    @Query private var holdings: [Holding]
    var body: some View {
        let started = model.catalog?.progress(owned: Set(holdings.map(\.cardID))) ?? []
        let upgrades = holdings.filter { $0.condition.rank >= CardCondition.mp.rank }
        PageColumn {
            if !started.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Sets you've started", subtitle: "Closest to complete first")
                    StartedSets(sets: started)
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "Worth upgrading", subtitle: "Copies in moderately played condition or worse")
                if upgrades.isEmpty { Note("None. Every copy is in better shape than that.") }
                else {
                    LongPanel(items: upgrades) { h in NavigationLink(value: Route.card(h.cardID)) { HoldingRow(holding: h) }.buttonStyle(.plain) }
                }
            }
        }
        .navigationTitle("Missing-card planner").navigationBarTitleDisplayMode(.inline)
    }
}
