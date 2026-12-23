import SwiftUI
import SwiftData
import Charts

struct CollectionTab: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.collectionPath) {
            CollectionHome().routeDestinations()
        }
    }
}

/// Collector level from unique owned card+variant targets (re-adding a removed card can't farm it).
enum CollectorLevel {
    static func uniqueTargets(_ holdings: [Holding]) -> Int { Set(holdings.filter { $0.variantID != nil }.map(\.targetKey)).count }
    static func level(for targets: Int) -> Int { Int((Double(targets) / 10).squareRoot()) + 1 }
    static func nextThreshold(level: Int) -> Int { level * level * 10 }
}

struct CollectionHome: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Query(sort: \Holding.updatedAt, order: .reverse) private var holdings: [Holding]
    @Query(sort: \ActivityEvent.date, order: .reverse) private var activity: [ActivityEvent]

    var body: some View {
        let targets = CollectorLevel.uniqueTargets(holdings)
        let level = CollectorLevel.level(for: targets)
        let needsVariant = holdings.filter { $0.variantID == nil }
        List {
            Section {
                HStack(spacing: 16) {
                    stat("\(holdings.reduce(0) { $0 + $1.quantity })", "copies")
                    stat("\(targets)", "unique printings")
                    stat("Lv \(level)", "collector level")
                }
                .frame(maxWidth: .infinity)
                if model.gates.isOpen(.catalog) {
                    NavigationLink(value: Route.page(.stats)) { Label("Statistics & market value", systemImage: "chart.bar.xaxis") }
                        .accessibilityIdentifier("open-stats")
                }
            }
            if !needsVariant.isEmpty || !holdings.isEmpty {
                Section("Tools") {
                    NavigationLink { QualityCenterView().screenBackground() } label: {
                        Label("Quality Center (\(needsVariant.count) need a variant)", systemImage: "checkmark.seal")
                    }
                    NavigationLink { ValueChartView().screenBackground() } label: { Label("Recorded value over time", systemImage: "chart.xyaxis.line") }
                    if model.gates.isOpen(.catalog) {
                        NavigationLink { MissingPlannerView().screenBackground() } label: { Label("Missing-card planner", systemImage: "list.bullet.clipboard") }
                    }
                    NavigationLink { ActivityLogView().screenBackground() } label: { Label("Activity log", systemImage: "clock.arrow.circlepath") }
                    if !AppTab.visible(model.gates).contains(.binders) {
                        NavigationLink(value: Route.binders) { Label("Binders", systemImage: "book.closed") }
                    }
                }
            }
            Section("Holdings") {
                if holdings.isEmpty {
                    EmptyStateView(symbol: "square.stack.3d.up", title: "Your collection is empty",
                                   message: model.gates.isOpen(.catalog) ? "Open any card and tap Add on the exact variant you own." : "Install the catalog pack to add cards.")
                        .listRowBackground(Color.clear)
                }
                ForEach(holdings) { h in
                    NavigationLink { HoldingEditor(holding: h).screenBackground() } label: { HoldingRow(holding: h) }
                }
            }
        }
        .navigationTitle("Collection")
        .accessibilityIdentifier("collection-list")
    }

    func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

struct HoldingRow: View {
    let holding: Holding
    @Environment(AppModel.self) private var model
    var body: some View {
        let card = model.catalog?.card(holding.cardID)
        HStack(spacing: 12) {
            if let card, let c = model.catalog {
                CatalogImage(url: card.imageExact ? c.imageURL(card.imageID) : nil, absence: c.isFixture ? .fixture : .notPublished, maxPixel: 160).frame(width: 44)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(card?.title ?? holding.cardID).font(.callout.weight(.medium))
                if let ja = card?.subtitle { Text(ja).font(.caption2).foregroundStyle(.secondary) }
                Text([holding.variantID ?? "Variant not chosen", holding.condition.rawValue, holding.gradingCompany.isEmpty ? nil : "\(holding.gradingCompany) \(holding.grade)"]
                    .compactMap { $0 }.joined(separator: " · ")).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Text("×\(holding.quantity)").monospacedDigit()
        }
        .frame(minHeight: 44)
    }
}

struct AddHoldingSheet: View {
    let card: Card
    let variant: CardVariant
    var onAdded: (Holding) -> Void = { _ in }
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @AppStorage("defaultCondition") private var defaultCondition = CardCondition.nm.rawValue
    @AppStorage("currency") private var currency = "USD"
    @State private var condition = CardCondition.nm
    @State private var quantity = 1
    @State private var price = ""

    var body: some View {
        PaperNavigationStack {
            Form {
                Section { CardTitle(card: card); Text(variant.name).font(.callout) }
                Section("Copy") {
                    Picker("Condition", selection: $condition) { ForEach(CardCondition.allCases) { Text($0.rawValue).tag($0) } }
                    Stepper("Quantity: \(quantity)", value: $quantity, in: 1...999)
                    TextField("Purchase price (\(currency), optional)", text: $price).keyboardType(.decimalPad)
                }
            }
            .navigationTitle("Add to collection")
            .onAppear { condition = CardCondition(rawValue: defaultCondition) ?? .nm }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        let h = Holding(cardID: card.id, variantID: variant.variantID, condition: condition, quantity: quantity)
                        h.purchasePrice = Double(price.replacingOccurrences(of: ",", with: "."))
                        h.currency = currency
                        if h.purchasePrice != nil { h.purchaseDate = Date() }
                        context.insert(h)
                        context.insert(ActivityEvent(kind: "add", summary: "Added \(quantity)× \(card.title) (\(variant.name))", cardID: card.id))
                        onAdded(h)
                        dismiss()
                    }
                    .accessibilityIdentifier("confirm-add")
                }
            }
        }
    }
}

struct HoldingEditor: View {
    @Bindable var holding: Holding
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false

    var body: some View {
        let variants = model.catalog?.variants(card: holding.cardID) ?? []
        Form {
            Section("Printing") {
                Text(model.catalog?.card(holding.cardID)?.title ?? holding.cardID)
                Picker("Variant", selection: $holding.variantID) {
                    Text("Not chosen").tag(String?.none)
                    ForEach(variants) { Text($0.name).tag(Optional($0.variantID)) }
                }
            }
            Section("Copy") {
                Picker("Condition", selection: $holding.conditionRaw) { ForEach(CardCondition.allCases) { Text($0.rawValue).tag($0.rawValue) } }
                Stepper("Quantity: \(holding.quantity)", value: $holding.quantity, in: 1...999)
            }
            Section("Grading") {
                TextField("Company", text: $holding.gradingCompany)
                TextField("Grade", text: $holding.grade)
                TextField("Cert number", text: $holding.certNumber)
            }
            Section("Purchase") {
                TextField("Price", value: $holding.purchasePrice, format: .number).keyboardType(.decimalPad)
                TextField("Currency", text: $holding.currency)
                DatePicker("Date", selection: Binding(get: { holding.purchaseDate ?? Date() }, set: { holding.purchaseDate = $0 }), displayedComponents: .date)
                TextField("Seller", text: $holding.seller)
            }
            Section("Storage & notes (private)") {
                TextField("Storage location", text: $holding.storageLocation)
                TextField("Notes", text: $holding.notes, axis: .vertical)
            }
            Section {
                Button("Remove from collection", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle("Copy")
        .onChange(of: holding.quantity) { holding.updatedAt = Date() }
        .confirmationDialog("Remove this copy from your collection?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                context.insert(ActivityEvent(kind: "remove", summary: "Removed \(holding.cardID)", cardID: holding.cardID))
                context.delete(holding); dismiss()
            }
        }
    }
}

struct QualityCenterView: View {
    @Query private var holdings: [Holding]
    @Environment(AppModel.self) private var model
    var body: some View {
        let needs = holdings.filter { $0.variantID == nil }
        let unknown = holdings.filter { model.catalog != nil && model.catalog?.card($0.cardID) == nil }
        List {
            Section("Needs a variant chosen (\(needs.count))") {
                ForEach(needs) { h in NavigationLink { HoldingEditor(holding: h).screenBackground() } label: { HoldingRow(holding: h) } }
            }
            Section("Card not in installed catalog (\(unknown.count))") {
                ForEach(unknown) { h in Text(h.cardID).font(.caption.monospaced()) }
            }
        }
        .navigationTitle("Quality Center")
    }
}

struct ValueChartView: View {
    @Query(sort: \Holding.purchaseDate) private var holdings: [Holding]
    var body: some View {
        let priced = holdings.filter { $0.purchasePrice != nil && $0.purchaseDate != nil }
        let byCurrency = Dictionary(grouping: priced, by: \.currency)
        List {
            Section {
                Text("Built only from purchase prices you recorded. Today's market value is under Collection › Statistics.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if priced.isEmpty {
                EmptyStateView(symbol: "chart.xyaxis.line", title: "No recorded prices", message: "Add a purchase price to a copy to see it here.")
            }
            ForEach(byCurrency.keys.sorted(), id: \.self) { cur in
                let points = cumulative(byCurrency[cur] ?? [])
                Section("Cumulative recorded cost, \(cur)") {
                    Chart(points) { p in
                        LineMark(x: .value("Date", p.date), y: .value(cur, p.total))
                    }
                    .frame(height: 200)
                    .accessibilityLabel("Cumulative recorded cost in \(cur)")
                }
            }
        }
        .navigationTitle("Recorded value")
    }
    struct Point: Identifiable { let id: Int; let date: Date; let total: Double }
    func cumulative(_ hs: [Holding]) -> [Point] {
        var total = 0.0
        return hs.sorted { ($0.purchaseDate ?? .distantPast) < ($1.purchaseDate ?? .distantPast) }.enumerated().map { i, h in
            total += (h.purchasePrice ?? 0) * Double(h.quantity); return Point(id: i, date: h.purchaseDate ?? Date(), total: total)
        }
    }
}

struct ActivityLogView: View {
    @Query(sort: \ActivityEvent.date, order: .reverse) private var events: [ActivityEvent]
    var body: some View {
        List(events) { e in
            VStack(alignment: .leading) {
                Text(e.summary).font(.callout)
                Text(e.date.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .overlay { if events.isEmpty { EmptyStateView(symbol: "clock", title: "No activity yet", message: "") } }
        .navigationTitle("Activity")
    }
}

/// Upgrades + missing: for each species you own a card of, the printings you still lack.
struct MissingPlannerView: View {
    @Environment(AppModel.self) private var model
    @Query private var holdings: [Holding]
    var body: some View {
        let owned = Set(holdings.map(\.cardID))
        let ownedCards = model.catalog?.cards(ids: Array(owned)) ?? []
        let upgrades = holdings.filter { $0.condition.rank >= CardCondition.mp.rank }
        List {
            Section("Upgrade candidates (MP or worse)") {
                if upgrades.isEmpty { Text("None").foregroundStyle(.secondary) }
                ForEach(upgrades) { h in HoldingRow(holding: h) }
            }
            Section("Sets you've started") {
                let bySet = Dictionary(grouping: ownedCards, by: \.setID)
                ForEach(bySet.keys.sorted(), id: \.self) { sid in
                    if let s = model.catalog?.set(sid) {
                        NavigationLink(value: Route.set(sid)) {
                            HStack { Text(s.englishName); Spacer(); Text("\(bySet[sid]?.count ?? 0)/\(s.cardCount ?? 0)").monospacedDigit() }
                        }
                    }
                }
            }
        }
        .navigationTitle("Missing-card planner")
    }
}
