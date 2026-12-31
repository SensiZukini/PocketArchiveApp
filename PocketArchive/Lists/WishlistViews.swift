import SwiftUI
import SwiftData

/// The cards you look for: each on its own terms, the most wanted first.
struct WishlistView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Query(sort: WishlistEntry.order) private var entries: [WishlistEntry]
    @Query(sort: \Binder.createdAt, order: .reverse) private var binders: [Binder]
    @State private var stateFilter = "wanted"
    @State private var language = "all"
    @State private var kind = "all"
    @State private var adding = false
    @State private var removing: WishlistEntry?
    @State private var composing: BinderSeed?

    var body: some View {
        let shown = entries.filter {
            (stateFilter == "all" || $0.stateRaw == stateFilter) && (kind == "all" || $0.kindRaw == kind) && speaks($0)
        }
        let wanted = entries.filter { $0.state == .wanted }, canAdd = app.gates.isOpen(.catalog)
        PageColumn(spacing: 18) {
            if entries.isEmpty {
                EmptyStateView(symbol: "star.fill", title: "Nothing on your wishlist", message: "Add the cards you're looking for. On a card's page you can also ask for one version, or for any printing of its artwork.", action: canAdd ? "Add cards" : nil) { adding = true }
            } else {
                CameTrue()
                SegmentBar(selection: $stateFilter, segments: [Segment(value: "wanted", title: "Wanted"), Segment(value: "fulfilled", title: "Found"), Segment(value: "all", title: "All")])
                if shown.isEmpty {
                    EmptyStateView(symbol: "star.fill", title: stateFilter == "fulfilled" ? "None found yet" : "Nothing here", message: "No entry matches these filters.",
                                   action: "Show everything") { stateFilter = "all"; language = "all"; kind = "all" }
                } else {
                    LongPanel(items: shown) { w in
                        NavigationLink(value: Screen.wish(w)) { WishRow(entry: w) }.buttonStyle(.plain).accessibilityIdentifier("wish-row")
                            .contextMenu {
                                Button(w.state == .wanted ? "Mark as found" : "Mark as wanted again", systemImage: w.state == .wanted ? "checkmark.circle" : "star") { withAnimation { w.toggle() } }
                                Button("Remove…", systemImage: "trash", role: .destructive) { removing = w }
                            }
                    }
                }
            }
            if app.gates.isOpen(.prices) { Note("When a card's market price drops to your top price, its row says so. That's for ungraded cards, and it isn't a listing.") }
        }
        .navigationTitle("Wishlist").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if canAdd { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Add cards").accessibilityIdentifier("wish-add") }
            if !entries.isEmpty {
                Menu {
                    Picker("Language", selection: $language) { Text("Any language").tag("all"); Text("English").tag("en"); Text("Japanese").tag("ja") }
                    Picker("Target", selection: $kind) { Text("Any target").tag("all"); Text("Exact printing").tag("printing"); Text("Any printing of an artwork").tag("artwork") }
                } label: { Image(systemName: language == "all" && kind == "all" ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill") }
                .accessibilityLabel("Filter")
            }
            if !wanted.isEmpty {
                Menu { uses(wanted) } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Use your wishlist").accessibilityIdentifier("wish-menu")
            }
        }
        .sheet(isPresented: $adding) { CardPickerSheet(.wishlist) }
        .spreadComposer($composing)
        .confirmationDialog("Remove “\(removing?.displayName ?? "")” from your wishlist?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { w in
            Button("Remove", role: .destructive) { app.remove(w) }
        }
        .accessibilityIdentifier("wishlist")
    }

    /// A wish for any printing of an artwork counts for every language, unless it names one.
    private func speaks(_ w: WishlistEntry) -> Bool {
        guard language != "all" else { return true }
        if w.kind == .artwork { return w.languageLimit == nil || w.languageLimit == language }
        return w.cardID.flatMap { app.catalog?.card($0) }?.language.rawValue == language
    }

    /// The same things you can make of any list, and the wishlist in large type for a dealer's table.
    @ViewBuilder private func uses(_ wanted: [WishlistEntry]) -> some View {
        let binder = binders.first { $0.source?.kind == .wishlist }
        let missing = binder.map { b in wanted.filter { !b.layout.has($0) } } ?? wanted
        Button("Card-show mode", systemImage: "person.2") { app.open(.cardShow) }
        Section {
            Button("Design a spread", systemImage: "book.pages") { composing = BinderSeed(title: "Wishlist", cards: app.catalog?.cards(ids: wanted.compactMap(\.cardID)) ?? [], source: .wishlist) }
            if let binder {
                if !missing.isEmpty { Button("Add \(cardCount(missing.count)) to “\(binder.name)”", systemImage: "plus.rectangle.on.rectangle") { fill(binder, with: missing) } }
                Button("Open “\(binder.name)”", systemImage: "book.closed") { app.open(binder) }
            } else { Button("Make a binder", systemImage: "book.closed") { makeBinder(missing) } }
        }
    }

    private func makeBinder(_ wishes: [WishlistEntry]) {
        let b = Binder(name: "Wishlist".free(among: binders.map(\.name)), mode: .custom)
        b.layout = BinderEngine.build(refs: wishes.compactMap(\.pocket))
        b.source = BinderSource(kind: .wishlist, parameter: "", languages: [])
        context.insert(b)
        app.made = Made(text: "Created the binder “\(b.name)”", binder: b)
    }
    private func fill(_ b: Binder, with wishes: [WishlistEntry]) {
        var l = b.layout
        BinderEngine.fill(&l, refs: wishes.compactMap(\.pocket))
        b.layout = l
        app.made = Made(text: "Added \(cardCount(wishes.count)) to “\(b.name)”", binder: b)
    }
}

/// Wishes that came true, with the two things there are to say about them. Nothing at all while there are none.
struct CameTrue: View {
    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }, sort: WishlistEntry.order) private var wanted: [WishlistEntry]
    @Query(sort: \Holding.createdAt, order: .reverse) private var holdings: [Holding]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var landed = false
    var body: some View {
        let mine = app.catalog.map { WishMatcher.cameTrue(wanted, holdings, catalog: $0) } ?? []
        if !mine.isEmpty {
            let cards = (app.catalog?.cards(ids: mine.compactMap(\.cardID)) ?? []).faces()
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    if !cards.isEmpty { CardFan(cards: cards, width: 38).scaleEffect(landed || reduceMotion ? 1 : 1.5).rotationEffect(.degrees(landed || reduceMotion ? 0 : -14)) }
                    VStack(alignment: .leading, spacing: 3) {
                        Lettering(mine.count == 1 ? "A wish came true" : "\(mine.count) wishes came true", .row)
                        Text("\(names(mine)) \(mine.count == 1 ? "is" : "are") in your collection now.").font(.footnote).foregroundStyle(.quiet)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                HStack(spacing: 10) {
                    Button("Mark as found") { withAnimation { mine.forEach { $0.setState(.fulfilled, note: "It came into your collection") } } }.buttonStyle(.pill).accessibilityIdentifier("wish-found")
                    Button("Keep looking") { withAnimation { mine.forEach { $0.setState(.wanted, note: "Still looking") } } }.buttonStyle(.softPill).accessibilityHint("Copies you have by now no longer count")
                }
            }
            .surface(padding: 14)
            .onAppear { withAnimation(.spring(duration: 0.6, bounce: 0.45)) { landed = true } }
            .sensoryFeedback(.success, trigger: landed)
        }
    }
    private func names(_ w: [WishlistEntry]) -> String {
        let all = w.map { app.catalog?.card($0.cardID ?? "")?.title ?? $0.displayName }
        return (all.count > 3 ? Array(all.prefix(2)) + ["\(all.count - 2) more"] : all).formatted(.list(type: .and))
    }
}

struct WishRow: View {
    let entry: WishlistEntry
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    /// Today's price, once it is no more than you would pay.
    @State private var within: String?
    var body: some View {
        let card = entry.cardID.flatMap { app.catalog?.card($0) }
        HStack(spacing: 13) {
            Group {
                if let card { CardPicture(card: card, maxPixel: 160) } else { CardShape().fill(theme.well).aspectRatio(63.0 / 88.0, contentMode: .fit) }
            }
            .frame(width: 45)
            VStack(alignment: .leading, spacing: 3) {
                Lettering(card?.title ?? entry.displayName, .row).lineLimit(2).multilineTextAlignment(.leading)
                Text(target(card))
                    .font(.footnote).foregroundStyle(.quiet).multilineTextAlignment(.leading).lineLimit(2)
                if entry.state == .fulfilled { Label("Found", systemImage: "checkmark.circle.fill").font(.footnote.weight(.semibold)).foregroundStyle(theme.goldText) }
                else { PriorityStars(priority: entry.priority) }
            }
            Spacer(minLength: 6)
            VStack(alignment: .trailing, spacing: 2) {
                if let p = entry.targetPrice { Text(p.formatted(.currency(code: entry.currency).precision(.fractionLength(0...2)))).font(.subheadline.weight(.semibold).monospacedDigit()) }
                if let within { Text("\(within) now").font(.footnote.weight(.semibold).monospacedDigit()).foregroundStyle(theme.goldText) }
            }
            .fixedSize()
            ChevronMark()
        }
        .task(id: "\(entry.targetPrice ?? 0) \(entry.currency) \(entry.stateRaw) \(app.pricesRenewed)") { await look(card) }
        .padding(.horizontal, 16).padding(.vertical, 10).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    /// Only for a wish in the currency the market quotes; nothing is converted.
    private func look(_ card: Card?) async {
        guard entry.state == .wanted, let most = entry.targetPrice, app.gates.isOpen(.prices), !app.launch.inMemory, let card, let v = entry.variantID ?? card.defaultVariant,
              let p = await PriceService.shared.price(card: card.id, variant: v), let price = p.price, p.currency == entry.currency, price <= most else { within = nil; return }
        within = p.formatted(price)
    }

    private func target(_ card: Card?) -> String {
        if entry.kind == .artwork {
            let language = entry.languageLimit.flatMap { CatalogLanguage(rawValue: $0) }
            return language.map { "Any \($0.label) printing of this artwork" } ?? "Any printing of this artwork"
        }
        guard let card, let set = app.catalog?.set(card.setID) else { return "This printing" }
        return set.englishName
    }
}

struct WishEditor: View {
    @Bindable var entry: WishlistEntry
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var removing = false
    @FocusState private var field: Field?
    private enum Field { case price, notes }
    var body: some View {
        Form {
            Section { FormCardHeader(card: entry.cardID.flatMap { app.catalog?.card($0) }, fallback: entry.displayName) }
            Section {
                if entry.kind == .printing, let id = entry.cardID {
                    MenuRow("Version", $entry.variantID, [("Any version", nil)] + (app.catalog?.variants(card: id) ?? []).map { ($0.name, $0.variantID) })
                } else {
                    MenuRow("Language", $entry.languageLimit, [("Any", nil), ("English", "en"), ("Japanese", "ja")])
                }
            } header: { Text("Looking for") } footer: { Text(entry.kind == .artwork ? "Any printing of this artwork counts." : entry.variantID == nil ? "Only this card counts, in any version." : "Only this version of the card counts.") }
            .listRowBackground(theme.surface)
            Section("Details") {
                MenuRow("Condition at least", $entry.minConditionRaw, CardCondition.choices)
                Stepper("Copies: \(entry.quantity)", value: $entry.quantity, in: 1...99)
                MenuRow("Priority", $entry.priority, [("High", 1), ("Medium", 2), ("Low", 3)])
                LabeledContent("Top price") { PriceField(prompt: "No limit", price: $entry.targetPrice, typing: field == .price).focused($field, equals: .price).multilineTextAlignment(.trailing).accessibilityIdentifier("wish-price") }
                MenuRow("Currency", $entry.currency, Money.menu(with: entry.currency))
                TextField("Notes", text: $entry.notes, axis: .vertical).focused($field, equals: .notes)
            }
            .listRowBackground(theme.surface)
            Section {
                Button(entry.state == .wanted ? "Mark as found" : "Mark as wanted again") {
                    entry.toggle()
                }
                ForEach(entry.history, id: \.self) { h in
                    LabeledContent(h.state == WishState.fulfilled.rawValue ? "Found" : "Wanted") {
                        VStack(alignment: .trailing) { Text(h.date.formatted(date: .abbreviated, time: .shortened)); Text(h.note).font(.footnote) }
                    }
                }
                Button("Remove from wishlist", role: .destructive) { removing = true }
            }
            .listRowBackground(theme.surface)
        }
        .tint(theme.accent)
        .navigationTitle("Wishlist target").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { if let id = entry.cardID { NavigationLink("Open card", value: Route.card(id)) } }
            ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { field = nil } }
        }
        .onAppear { if entry.targetPrice == nil { entry.currency = Money.yours } }
        .confirmationDialog("Remove “\(entry.displayName)” from your wishlist?", isPresented: $removing, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { app.remove(entry, leaving: dismiss) }
        }
    }
}
