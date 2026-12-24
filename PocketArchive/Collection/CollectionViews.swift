import SwiftUI
import SwiftData
import Charts

/// Collector level from unique owned card+variant targets (re-adding a removed card can't farm it).
enum CollectorLevel {
    static func uniqueTargets(_ holdings: [Holding]) -> Int { Set(holdings.filter { $0.variantID != nil }.map(\.targetKey)).count }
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
    @Query(sort: \Holding.updatedAt, order: .reverse) private var holdings: [Holding]
    @AppStorage("collectionSort") private var sortRaw = Sorting.recent.rawValue
    @AppStorage("collectionAsList") private var asList = false
    @State private var tab = Part.cards
    @State private var query = ""
    @State private var value: CollectionValue?
    @State private var shelf = LastAnswer<Shelf, [OwnedCard]>()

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
        let owned = shelf.to(Shelf(records: holdings.map(ObjectIdentifier.init), changed: holdings.first?.updatedAt, order: sortRaw, catalog: model.catalog.map(ObjectIdentifier.init))) { ownedCards() }
        let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        Group {
            if holdings.isEmpty {
                PageColumn { empty }
            } else {
                TabbedPage(light: model.catalog.flatMap { c in owned.first.map { PageLight.card($0.card, c, height: 380) } }, tab: $tab,
                           segments: Part.allCases.map { Segment(value: $0, title: $0.rawValue.capitalized) }, showsTabs: !searching) {
                    if !searching {
                        figures(owned)
                        attention
                    }
                } content: { tab in
                    if searching { cards(matches(owned)) }
                    else {
                        switch tab {
                        case .cards: cards(owned); strangers(owned)
                        case .sets: sets
                        case .insights: insights
                        }
                    }
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find in your collection")   // a page opened from Profile would hide the field until pulled
        .navigationTitle("Collection").navigationBarTitleDisplayMode(.inline)
        .task(id: "\(holdings.count) \(holdings.first?.updatedAt.timeIntervalSince1970 ?? 0) \(model.pricesRenewed)") {
            guard model.gates.isOpen(.prices) else { return }
            value = await CollectionValue.compute(holdings.map { ($0.cardID, $0.variantID, $0.quantity) })
        }
        .toolbar {
            if model.gates.isOpen(.scanner) {
                Button { model.scanForCollection() } label: { Image(systemName: "camera.viewfinder") }.accessibilityLabel("Scan cards").accessibilityIdentifier("collection-scan")
            }
            GridMenu()
        }
        .accessibilityIdentifier("collection-list")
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
        }
    }

    /// How many, how many different, and what they are worth: one line.
    private func figures(_ owned: [OwnedCard]) -> some View {
        let copies = holdings.reduce(0) { $0 + $1.quantity }
        return HStack(alignment: .top, spacing: 12) {
            figure(copies.formatted(), copies == 1 ? "card" : "cards").accessibilityLabel("\(cardCount(copies)) in your collection")
            figure(owned.count.formatted(), "different")
            if let value, let total = value.text {
                Button { withAnimation(.snappy) { tab = .insights } } label: { figure(total, "market value") }.buttonStyle(.pressable).accessibilityIdentifier("collection-worth")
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
            Text(n).font(.number).lineLimit(1).minimumScaleFactor(0.5)
            Text(label).font(.caption.weight(.medium)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }

    /// Only when something is waiting for you.
    @ViewBuilder private var attention: some View {
        let waiting = holdings.filter { $0.variantID == nil }.count
        if model.gates.isOpen(.scanner) && model.basket.count(for: nil) > 0 {
            Button { model.scanForCollection() } label: {
                RowLabel(title: "\(cardCount(model.basket.count(for: nil))) scanned", detail: "Check them and add them to your collection", symbol: "camera.viewfinder", energy: .water).surface(padding: 0)
            }
            .buttonStyle(.pressable)
        }
        if waiting > 0 {
            NavigationLink(value: Screen.quality) {
                RowLabel(title: "\(plural(waiting, "copy", "copies")) without a version", detail: "Choose which version you own so it counts.", symbol: "questionmark", energy: .electric).surface(padding: 0)
            }
            .buttonStyle(.pressable)
        }
    }

    private func cards(_ owned: [OwnedCard]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if !query.isEmpty { Text("Matches: \(plural(owned.count, "different card"))").font(.subheadline.weight(.semibold)) }
                else {
                    Menu {
                        Picker("Order", selection: $sortRaw) { ForEach(Sorting.allCases) { Text($0.title).tag($0.rawValue) } }
                    } label: { MenuPill(title: (Sorting(rawValue: sortRaw) ?? .recent).short) }
                    .accessibilityLabel("Order: \((Sorting(rawValue: sortRaw) ?? .recent).title)")
                }
                Spacer(minLength: 0)
                Button { withAnimation(.snappy) { asList.toggle() } } label: { Image(systemName: asList ? "square.grid.2x2" : "list.bullet").font(.body.weight(.semibold)).hitTarget() }
                    .accessibilityLabel(asList ? "Show as pictures" : "Show as a list")
            }
            if owned.isEmpty && !query.isEmpty {
                EmptyStateView(symbol: "magnifyingglass", title: "Not in your collection", message: "No card you own matches “\(query)”.")
            } else if asList {
                RowPanel(long: true) {
                    ForEach(owned) { o in
                        ForEach(o.holdings) { h in
                            NavigationLink(value: Screen.holding(h)) { HoldingRow(holding: h) }.buttonStyle(.plain)
                            if h.id != owned.last?.holdings.last?.id { RowDivider(inset: 74) }
                        }
                    }
                }
                .holdsPage(when: owned.count)
            } else {
                CardGrid(cards: owned.map(\.card))
            }
        }
    }

    /// Copies the installed catalog can't name.
    @ViewBuilder private func strangers(_ owned: [OwnedCard]) -> some View {
        let known = Set(owned.map(\.id))
        let unknown = holdings.filter { !known.contains($0.cardID) }
        if !unknown.isEmpty {
            Note(model.catalog == nil ? "Install the catalog pack to see your cards' names and pictures. Your records are safe."
                                      : "\(plural(unknown.count, "copy is", "copies are")) of cards the installed catalog doesn't have. Quality Center lists them.")
        }
    }

    @ViewBuilder private var sets: some View {
        let started = model.catalog?.progress(owned: Set(holdings.map(\.cardID))) ?? []
        if started.isEmpty { EmptyStateView(symbol: "books.vertical.fill", title: "No sets started", message: "The sets of the cards you own show up here.") }
        else { StartedSets(sets: started) }
    }

    @ViewBuilder private var insights: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.gates.isOpen(.prices) { ValuePanel(value: value, short: true) }
            LevelBar(targets: CollectorLevel.uniqueTargets(holdings)).surface()
        }
        RowPanel {
            if model.gates.isOpen(.catalog) {
                NavigationLink(value: Route.page(.stats)) { RowLabel(title: "Statistics", detail: "Rarities, artists, conditions and more", symbol: "chart.bar.fill", energy: .water) }
                    .buttonStyle(.plain).accessibilityIdentifier("open-stats")
                RowDivider()
            }
            NavigationLink(value: Screen.recordedValue) { RowLabel(title: "What you paid", detail: "From the prices you recorded", symbol: "chart.line.uptrend.xyaxis", energy: .grass) }.buttonStyle(.plain)
            RowDivider()
            if model.gates.isOpen(.catalog) {
                NavigationLink(value: Screen.planner) { RowLabel(title: "Missing-card planner", detail: "Copies to upgrade, sets to finish", symbol: "list.bullet.clipboard.fill", energy: .fighting) }.buttonStyle(.plain)
                RowDivider()
            }
            NavigationLink(value: Screen.quality) { RowLabel(title: "Quality Center", detail: "Records that need a decision", symbol: "checkmark.seal.fill", energy: .psychic) }.buttonStyle(.plain)
            RowDivider()
            NavigationLink(value: Screen.activity) { RowLabel(title: "Activity", detail: "What you added and removed", symbol: "clock.fill", energy: .normal) }.buttonStyle(.plain)
        }
    }

    private func matches(_ owned: [OwnedCard]) -> [OwnedCard] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return owned.filter { $0.card.title.localizedCaseInsensitiveContains(q) || $0.card.name.contains(q) || ($0.card.number ?? "").hasPrefix(q) }
    }

    private func ownedCards() -> [OwnedCard] {
        guard let catalog = model.catalog, !holdings.isEmpty else { return [] }
        let pairs = holdings.map { ($0.cardID, $0) }                      // last changed first, as they come
        let byCard = Dictionary(grouping: pairs) { $0.0 }.mapValues { $0.map(\.1) }
        let list = catalog.cards(ids: pairs.map(\.0)).map { c in OwnedCard(card: c, holdings: byCard[c.id] ?? [], copies: (byCard[c.id] ?? []).reduce(0) { $0 + $1.quantity }) }
        switch Sorting(rawValue: sortRaw) ?? .recent {
        case .recent: return list
        case .name: return list.sorted { $0.card.title.localizedStandardCompare($1.card.title) == .orderedAscending }
        case .copies: return list.sorted { ($0.copies, $1.card.title) > ($1.copies, $0.card.title) }
        case .set:
            return list.sorted { a, b in
                a.card.setID == b.card.setID ? (a.card.number ?? "").localizedStandardCompare(b.card.number ?? "") == .orderedAscending : a.card.setID < b.card.setID
            }
        }
    }
}

/// Every set you have a card of, closest to complete first.
struct StartedSets: View {
    let sets: [SetProgress]
    @Environment(AppModel.self) private var model
    var body: some View {
        RowPanel(long: true) {
            ForEach(sets) { p in
                NavigationLink(value: Route.set(p.id)) {
                    HStack(spacing: 14) {
                        ProgressRing(value: p.fraction, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Lettering(p.set.englishName, .row).lineLimit(2).multilineTextAlignment(.leading)
                            Text(p.have == p.total ? "Complete" : "\(p.total - p.have) to go, \(p.have) of \(p.total)").font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 6)
                        if model.hasLogo(p.set) { SetLogo(set: p.set, height: 34, maxPixel: 240).frame(width: 64) }
                        ChevronMark()
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if p != sets.last { RowDivider(inset: 70) }
            }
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
                let next = Text("\(plural(left, "printing")) to \(level + 1)").font(.footnote).foregroundStyle(.secondary)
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
    @Environment(AppModel.self) private var model
    var body: some View {
        let card = model.catalog?.card(holding.cardID)
        let variant = holding.variantID.map { id in model.catalog?.variants(card: holding.cardID).first { $0.variantID == id }?.name ?? id }
        HStack(spacing: 13) {
            if let card { CardPicture(card: card, maxPixel: 160).frame(width: 45) }
            VStack(alignment: .leading, spacing: 2) {
                Lettering(card?.title ?? holding.cardID, .row).lineLimit(2).multilineTextAlignment(.leading)
                if let ja = card?.subtitle { Text(ja).font(.caption).foregroundStyle(.secondary) }
                Text([variant ?? "Version not chosen", holding.gradingCompany.isEmpty ? holding.condition.rawValue : "\(holding.gradingCompany) \(holding.grade)"].joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.leading)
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
    @State private var variant: CardVariant
    @State private var condition = CardCondition.nm
    @State private var quantity = 1
    @State private var price = ""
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
                            Lettering(card.title, .title).lineLimit(2).minimumScaleFactor(0.7)
                            Text([card.subtitle, card.number].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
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
                        HStack { Text("Condition").font(.headline); Spacer(); Text(condition.title).font(.subheadline).foregroundStyle(.secondary) }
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
                                Text(currency).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                                TextField("Optional", text: $price).keyboardType(.decimalPad).focused($pricing)
                            }
                            .padding(.horizontal, 16).frame(height: 50).background(theme.surface, in: Capsule())
                        }
                    }
                }
                .padding(Metrics.margin)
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
        h.purchasePrice = Double(price.replacingOccurrences(of: ",", with: "."))
        h.currency = currency
        if h.purchasePrice != nil { h.purchaseDate = Date() }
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
                Lettering(card?.title ?? fallback, .title).lineLimit(3).minimumScaleFactor(0.7)
                Text([card?.subtitle, card?.number].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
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
    @State private var confirmDelete = false

    var body: some View {
        let variants = model.catalog?.variants(card: holding.cardID) ?? []
        Form {
            Section { FormCardHeader(card: model.catalog?.card(holding.cardID), fallback: holding.cardID) }
            Section {
                Picker("Version", selection: $holding.variantID) {
                    Text("Not chosen").tag(String?.none)
                    ForEach(variants) { Text($0.name).tag(Optional($0.variantID)) }
                }
                Picker("Condition", selection: $holding.conditionRaw) { ForEach(CardCondition.allCases) { Text($0.title).tag($0.rawValue) } }
                Stepper("Copies: \(holding.quantity)", value: $holding.quantity, in: 1...999)
            }
            .listRowBackground(theme.surface)
            Section("Grading") {
                LabeledContent("Company") { TextField("PSA, BGS, CGC", text: $holding.gradingCompany).multilineTextAlignment(.trailing) }
                LabeledContent("Grade") { TextField("None", text: $holding.grade).multilineTextAlignment(.trailing) }
                LabeledContent("Certificate") { TextField("Number", text: $holding.certNumber).multilineTextAlignment(.trailing) }
            }
            .listRowBackground(theme.surface)
            Section("Purchase") {
                LabeledContent("Price each") { TextField("Not recorded", value: $holding.purchasePrice, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing) }
                LabeledContent("Currency") { TextField("USD", text: $holding.currency).multilineTextAlignment(.trailing).textInputAutocapitalization(.characters) }
                if holding.purchaseDate == nil {
                    Button("Add purchase date") { holding.purchaseDate = Date() }
                } else {
                    DatePicker("Date", selection: Binding(get: { holding.purchaseDate ?? Date() }, set: { holding.purchaseDate = $0 }), displayedComponents: .date)
                }
                LabeledContent("Seller") { TextField("Not recorded", text: $holding.seller).multilineTextAlignment(.trailing) }
            }
            .listRowBackground(theme.surface)
            Section("Storage and notes (private)") {
                LabeledContent("Kept in") { TextField("Box, shelf, binder", text: $holding.storageLocation).multilineTextAlignment(.trailing) }
                TextField("Notes", text: $holding.notes, axis: .vertical)
            }
            .listRowBackground(theme.surface)
            Section { Button("Remove from collection", role: .destructive) { confirmDelete = true } }.listRowBackground(theme.surface)
        }
        .tint(theme.accent)
        .navigationTitle("Copy").navigationBarTitleDisplayMode(.inline)
        .toolbar { NavigationLink("Open card", value: Route.card(holding.cardID)) }
        .onChange(of: holding.quantity) { holding.updatedAt = Date() }
        .onChange(of: holding.variantID) { holding.updatedAt = Date() }      // another version has another price
        .confirmationDialog("Remove this copy from your collection?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                context.insert(ActivityEvent(kind: "remove", summary: "Removed \(model.catalog?.card(holding.cardID)?.title ?? holding.cardID)", cardID: holding.cardID))
                context.delete(holding); dismiss()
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
        let unknown = holdings.filter { model.catalog != nil && model.catalog?.card($0.cardID) == nil }
        PageColumn {
            if needs.isEmpty && unknown.isEmpty {
                EmptyStateView(symbol: "checkmark.seal.fill", title: "All in order", message: "Every copy has a version, and every card is in the installed catalog.")
            }
            if !needs.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Choose a version", subtitle: "\(plural(needs.count, "copy", "copies")) where the exact printing isn't recorded yet")
                    RowPanel(long: true) {
                        ForEach(needs) { h in
                            NavigationLink(value: Screen.holding(h)) { HoldingRow(holding: h) }.buttonStyle(.plain)
                            if h != needs.last { RowDivider(inset: 74) }
                        }
                    }
                }
            }
            if !unknown.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Not in the installed catalog", subtitle: "Kept in your collection. A newer catalog pack may have them.")
                    RowPanel(long: true) {
                        ForEach(unknown) { h in
                            NavigationLink(value: Screen.holding(h)) { RowLabel(title: h.cardID, value: h.quantity > 1 ? "×\(h.quantity)" : nil) }.buttonStyle(.plain)
                            if h != unknown.last { RowDivider(inset: 16) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Quality Center").navigationBarTitleDisplayMode(.inline)
    }
}

/// What you recorded paying, added up over time. One chart per currency: amounts in different currencies are never summed.
struct ValueChartView: View {
    @Query(sort: \Holding.purchaseDate) private var holdings: [Holding]
    var body: some View {
        let priced = holdings.filter { $0.purchasePrice != nil && $0.purchaseDate != nil }
        let byCurrency = Dictionary(grouping: priced, by: \.currency)
        PageColumn {
            if priced.isEmpty {
                EmptyStateView(symbol: "chart.line.uptrend.xyaxis", title: "No prices recorded", message: "Fill in what you paid for a copy to see your spending build up here.")
            } else {
                ForEach(byCurrency.keys.sorted(), id: \.self) { cur in SpendingPanel(currency: cur, points: cumulative(byCurrency[cur] ?? [])) }
                Note("Built only from purchase prices you recorded. Today's market value is under Statistics.")
            }
        }
        .navigationTitle("What you paid").navigationBarTitleDisplayMode(.inline)
    }
    struct Point: Identifiable { let id: Int; let date: Date; let total: Double }
    func cumulative(_ hs: [Holding]) -> [Point] {
        var total = 0.0
        return hs.sorted { ($0.purchaseDate ?? .distantPast) < ($1.purchaseDate ?? .distantPast) }.enumerated().map { i, h in
            total += (h.purchasePrice ?? 0) * Double(h.quantity); return Point(id: i, date: h.purchaseDate ?? Date(), total: total)
        }
    }
}

private struct SpendingPanel: View {
    let currency: String
    let points: [ValueChartView.Point]
    @Environment(\.theme) private var theme
    @State private var picked: Date?
    var body: some View {
        let shown = picked.flatMap { p in points.last { $0.date <= p } } ?? points.last
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 1) {
                Text((shown?.total ?? 0).formatted(.currency(code: currency))).font(.bigNumber)
                Text(picked == nil ? "paid in total" : "paid by \((shown?.date ?? .now).formatted(date: .abbreviated, time: .omitted))").font(.subheadline).foregroundStyle(.secondary)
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
    var body: some View {
        let days = Dictionary(grouping: events) { Calendar.current.startOfDay(for: $0.date) }
        PageColumn {
            if events.isEmpty { EmptyStateView(symbol: "clock.fill", title: "No activity yet", message: "Cards you add to or remove from your collection are noted here.") }
            ForEach(days.keys.sorted(by: >), id: \.self) { day in
                let list = days[day] ?? []
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: day.formatted(date: .long, time: .omitted))
                    RowPanel(long: true) {
                        ForEach(list) { e in
                            row(e)
                            if e != list.last { RowDivider(inset: 74) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Activity").navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private func row(_ e: ActivityEvent) -> some View {
        let card = e.cardID.flatMap { model.catalog?.card($0) }
        let label = HStack(spacing: 13) {
            Group {
                if let card { CardPicture(card: card, maxPixel: 160) }
                else { Image(systemName: e.kind == "remove" ? "minus" : "plus").font(.body.weight(.semibold)).foregroundStyle(.secondary) }
            }
            .frame(width: 45)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.summary).font(.body).multilineTextAlignment(.leading)
                Text(e.date.formatted(date: .omitted, time: .shortened)).font(.footnote).foregroundStyle(.secondary)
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
                    RowPanel(long: true) {
                        ForEach(upgrades) { h in
                            NavigationLink(value: Route.card(h.cardID)) { HoldingRow(holding: h) }.buttonStyle(.plain)
                            if h != upgrades.last { RowDivider(inset: 74) }
                        }
                    }
                }
            }
        }
        .navigationTitle("Missing-card planner").navigationBarTitleDisplayMode(.inline)
    }
}
