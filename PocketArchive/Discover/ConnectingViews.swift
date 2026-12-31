import SwiftData
import SwiftUI

// Cards whose pictures belong together: an overview by kind, the groups of one kind, and a page for each group.

/// Where the cards of a group lie, for a picture `shapes` describes: rows of cards, each with its width for a height of 1. Rows are as
/// wide as the picture; a row with fewer cards than the others doesn't make them larger than those.
struct LaidPlan {
    let shapes: [[Double]]
    /// Between two cards, as a part of the picture's width.
    var gap = 0.0

    private var heights: [Double] {
        let most = shapes.map(\.count).max() ?? 1
        var full: [Double] = [], tallest = 0.0
        for row in shapes {
            let gaps: Double = gap * Double(row.count - 1), wide: Double = row.reduce(0, +)
            let height: Double = (1 - gaps) / max(wide, 0.01)
            full.append(height)
            if row.count == most { tallest = max(tallest, height) }
        }
        return full.map { min($0, tallest) }
    }
    /// Width for a height of 1.
    var shape: Double {
        let gaps: Double = gap * Double(max(shapes.count - 1, 0)), high: Double = heights.reduce(0, +)
        return 1 / max(high + gaps, 0.01)
    }

    func frames(width: Double) -> [[CGRect]] {
        var y = 0.0, out: [[CGRect]] = []
        for (row, h) in zip(shapes, heights) {
            let gaps: Double = gap * Double(row.count - 1), wide: Double = row.reduce(0, +) * h
            var x: Double = (1 - wide - gaps) / 2, line: [CGRect] = []
            for a in row {
                line.append(CGRect(x: x * width, y: y * width, width: a * h * width, height: h * width))
                x += a * h + gap
            }
            out.append(line); y += h + gap
        }
        return out
    }
}

/// The cards of a group laid out. Pictures that continue each other touch; everything else keeps a gap, so nothing looks joined that isn't.
struct LaidCards: View {
    let connected: ConnectedCards
    /// The cards as a whole instead of their pictures alone.
    var whole = false
    /// At most so many, in rows that suit a tile.
    var most: Int? = nil
    var opens = false
    var maxPixel: CGFloat = 420
    @Environment(AppModel.self) private var model

    private struct Piece: Identifiable { let id: Int, card: Card, crop: Crop?, frame: CGRect }

    var body: some View {
        let group = connected.group, legend = group.section == .legend || group.section == .vunion
        let rows = group.laid ? connected.rows : Self.arranged(connected.cards, most: most ?? connected.cards.count)
        let crops = whole || legend ? [:] : self.crops(rows.flatMap { $0 }, all: group.joined)
        let touch = group.joined && (legend || whole || !crops.isEmpty)
        let plan = LaidPlan(shapes: rows.map { row in row.map { crops[$0.id]?.aspect ?? 63.0 / 88 } }, gap: touch ? 0 : 0.014)
        Color.clear.aspectRatio(plan.shape, contentMode: .fit).overlay {
            GeometryReader { g in
                let pieces = Self.pieces(rows, crops, plan.frames(width: g.size.width))
                ForEach(pieces) { p in
                    Group {
                        if opens { NavigationLink(value: Route.card(p.card.id)) { picture(p) }.buttonStyle(.pressable).accessibilityLabel([p.card.title, p.card.number].compactMap { $0 }.joined(separator: ", ")) }
                        else { picture(p) }
                    }
                    .frame(width: p.frame.width, height: p.frame.height).offset(x: p.frame.minX, y: p.frame.minY)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: crops.isEmpty ? 0 : 10, style: .continuous))
    }

    private static func pieces(_ rows: [[Card]], _ crops: [String: Crop], _ frames: [[CGRect]]) -> [Piece] {
        var out: [Piece] = []
        for (row, places) in zip(rows, frames) { for (card, frame) in zip(row, places) { out.append(Piece(id: out.count, card: card, crop: crops[card.id], frame: frame)) } }
        return out
    }
    @ViewBuilder private func picture(_ p: Piece) -> some View {
        if let crop = p.crop { ArtPicture(card: p.card, crop: crop, maxPixel: maxPixel) } else { CardPicture(card: p.card, maxPixel: maxPixel, fills: true) }
    }
    /// The pictures alone. Of a joined picture either all of them or none.
    private func crops(_ cards: [Card], all: Bool) -> [String: Crop] {
        var out: [String: Crop] = [:]
        for c in cards { if let crop = model.catalog?.crop(c) { out[c.id] = crop } else if all { return [:] } }
        return out
    }
    private static func arranged(_ cards: [Card], most: Int) -> [[Card]] {
        let some = Array(cards.prefix(most)), across = some.count == 4 ? 2 : min(3, some.count)
        return stride(from: 0, to: some.count, by: max(across, 1)).map { Array(some[$0..<min($0 + across, some.count)]) }
    }
}

/// A group in a list: its cards, its name, and how much of it you have.
struct ConnectionTile: View {
    let connected: ConnectedCards
    /// All pictures get the same room, for tiles beside each other.
    var height: CGFloat? = nil
    @Environment(\.owned) private var owned
    @Environment(\.theme) private var theme
    var body: some View {
        let n = connected.cards.count, have = connected.have(owned)
        VStack(alignment: .leading, spacing: 10) {
            LaidCards(connected: connected, most: 6).frame(maxWidth: .infinity).frame(minHeight: height, maxHeight: height ?? 300)
            VStack(alignment: .leading, spacing: 2) {
                Lettering(connected.group.title, .row).lineLimit(2, reservesSpace: height != nil).multilineTextAlignment(.leading)
                HStack(spacing: 6) {
                    Text(have > 0 ? connected.group.section.single : "\(connected.group.section.single) · \(cardCount(n))").foregroundStyle(.quiet)
                    Spacer(minLength: 0)
                    if have > 0 { Label("\(have) of \(n)", systemImage: "checkmark.circle.fill").foregroundStyle(theme.goldText).labelStyle(.titleAndIcon).fixedSize() }
                }
                .font(.footnote).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(padding: 14)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(connected.group.title), \(connected.group.section.single), \(have) of \(cardCount(n)) collected")
    }
}

/// `Route.connecting`: a group, or `section:` and the name of a kind.
struct ConnectingPage: View {
    let key: String
    var body: some View {
        if key.hasPrefix("section:"), let s = Connection.Section(rawValue: String(key.dropFirst(8))) { ConnectingIndexView(section: s) } else { ConnectingGroupView(groupKey: key) }
    }
}

/// Every kind with a few of its groups; or all the groups of one kind, or of a search.
struct ConnectingIndexView: View {
    var section: Connection.Section? = nil
    @Environment(AppModel.self) private var model
    @Environment(\.owned) private var owned
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var query = ""
    @State private var filter = ConnectionFilter()
    @State private var all: [ConnectedCards] = []
    @State private var loaded = false
    @ScaledMetric(relativeTo: .subheadline) private var wide: CGFloat = 236

    var body: some View {
        let typed = Typed(query), here: [ConnectedCards] = ofSection, shown: [ConnectedCards] = fitting(here, typed)
        let overview = section == nil && typed.isEmpty && !filter.isOn
        PageColumn(spacing: 22, about: query) {
            VStack(alignment: .leading, spacing: 12) {
                if typed.isEmpty { Text(section?.detail ?? "Cards whose pictures belong together. These are the ones known so far; there are surely more.").font(.callout).foregroundStyle(.quiet) }
                HStack(spacing: 8) {
                    if loaded { Text(count(shown)).font(.subheadline.weight(.medium)).foregroundStyle(.quiet).fits(2, downTo: 0.8).accessibilityIdentifier("connecting-count") }
                    Spacer(minLength: 0)
                    ScopePicker()
                }
            }
            if overview {
                ForEach(Connection.Section.allCases) { s in
                    let some = shown.filter { $0.group.isIn(s) }
                    if !some.isEmpty { shelf(s, some) }
                }
            } else {
                LongGrid(items: shown, spacing: 18, about: 250) { c in link(c) { ConnectionTile(connected: c) } }
            }
            if loaded && shown.isEmpty {
                if filter.isOn { EmptyStateView(symbol: "puzzlepiece.fill", title: "Nothing fits", message: "No group fits everything you chose.", action: "Clear filters") { filter = ConnectionFilter() } }
                else { EmptyStateView(symbol: "puzzlepiece.fill", title: "No connecting cards", message: typed.isEmpty ? "None in this language in the installed catalog." : "None found. Try a Pokémon, a set, an illustrator or a card number.") }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Pokémon, set, illustrator or number")
        .navigationTitle(section?.title ?? "Connecting cards").navigationBarTitleDisplayMode(.inline)
        .toolbar { filters(here) }
        .task(id: [model.scope.rawValue, model.catalog?.meta["built_at"] ?? ""]) {
            guard let c = model.catalog else { return }
            let scope = model.scope
            all = await Task.detached(priority: .userInitiated) { c.connections(scope) }.value
            loaded = true
        }
    }

    private var ofSection: [ConnectedCards] {
        guard let section else { return all }
        return all.filter { $0.group.isIn(section) }
    }
    private func fitting(_ groups: [ConnectedCards], _ typed: Typed) -> [ConnectedCards] {
        groups.filter { g in (typed.isEmpty || typed.fits(g.words)) && (!filter.isOn || filter.fits(g, owned)) }
    }
    private func count(_ groups: [ConnectedCards]) -> String {
        var cards = Set<String>()
        for g in groups { for c in g.cards { cards.insert(c.id) } }
        return "\(plural(groups.count, "group")), \(plural(cards.count, "different card"))"
    }

    private func link<L: View>(_ c: ConnectedCards, @ViewBuilder label: () -> L) -> some View {
        NavigationLink(value: Route.connecting(c.id), label: label).buttonStyle(.pressable).accessibilityIdentifier("connection-\(c.id)")
    }

    private func shelf(_ s: Connection.Section, _ some: [ConnectedCards]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: s.title, subtitle: s.detail) {
                NavigationLink("All \(some.count)", value: Route.connecting("section:\(s.rawValue)")).font(.subheadline.weight(.semibold)).hitTarget()
                    .accessibilityLabel("All \(some.count) of \(s.title)").accessibilityIdentifier("connecting-\(s.rawValue)")
            }
            Carousel(spacing: 12) { ForEach(some.prefix(8)) { c in link(c) { ConnectionTile(connected: c, height: 150) }.frame(width: min(wide, 310)) } }
        }
    }

    private func filters(_ here: [ConnectedCards]) -> some View {
        // Illustrators and eras to choose from: only those with more than one group, or the list would be endless.
        var often: [String: Int] = [:], seen = Set<String>()
        for g in here { for a in g.artists { often[a, default: 0] += 1 }; for e in g.eras { seen.insert(e) } }
        let artists: [String] = often.filter { $0.value > 1 }.keys.sorted(), eras: [String] = seen.sorted()
        return Menu {
            Picker("Size", selection: $filter.size) { ForEach(ConnectionFilter.Size.allCases) { Text($0.title).tag($0) } }.pickerStyle(.menu)
            Picker("Collection", selection: $filter.have) { ForEach(ConnectionFilter.Have.allCases) { Text($0.title).tag($0) } }.pickerStyle(.menu)
            Picker("Illustrator", selection: $filter.artist) { Text("Any illustrator").tag(String?.none); ForEach(artists, id: \.self) { Text($0).tag(Optional($0)) } }.pickerStyle(.menu)
            Picker("Era", selection: $filter.era) { Text("Any era").tag(String?.none); ForEach(eras, id: \.self) { Text($0).tag(Optional($0)) } }.pickerStyle(.menu)
            if model.scope != .en { Toggle("Not complete in English", isOn: $filter.onlyJapanese) }
            if filter.isOn { Button("Clear filters", systemImage: "xmark") { filter = ConnectionFilter() } }
        } label: { Image(systemName: filter.isOn ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle") }
        .accessibilityLabel(filter.isOn ? "Filters, on" : "Filters").accessibilityIdentifier("connecting-filters")
    }
}

/// One group: its cards as they lie, what connects them, and what you can do with them.
struct ConnectingGroupView: View {
    let groupKey: String
    @Environment(AppModel.self) private var model
    @State private var language: CatalogLanguage?
    @State private var whole = false
    /// Printings chosen instead of those the list names.
    @State private var swapped: [String: String] = [:]

    private var scope: LanguageScope { language.map { $0 == .ja ? .ja : .en } ?? model.scope }

    var body: some View {
        if let catalog = model.catalog, let first = catalog.connection(groupKey, scope) {
            let shown = exchange(first, catalog)
            PageColumn(light: shown.cards.first.map { PageLight.card($0, catalog, height: 420) }) {
                VStack(alignment: .leading, spacing: 14) {
                    picture(shown, catalog)
                    heading(shown)
                    notes(shown.group)
                    languages(shown, catalog)
                    GroupPanel(connected: shown)
                }
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: shown.group.section == .story ? "The cards in order" : "The cards")
                    CardGrid(cards: shown.cards)
                }
                others(first, catalog)
            }
            .pageTitle(shown.group.title)
        } else {
            EmptyStateView(symbol: "puzzlepiece.fill", title: "Not in this catalog", message: "The installed catalog doesn't have all of these cards.")
        }
    }

    @ViewBuilder private func picture(_ c: ConnectedCards, _ catalog: CatalogStore) -> some View {
        let fused = c.group.section == .legend || c.group.section == .vunion
        LaidCards(connected: c, whole: whole, opens: true, maxPixel: c.cards.count > 6 ? 560 : 900).frame(maxWidth: .infinity)
            .shadow(color: .black.opacity(0.25), radius: 14, y: 8).padding(.top, 8).id("\(whole) \(c.cards.map(\.id).joined())")
        if !fused && c.cards.contains(where: { catalog.crop($0) != nil }) {
            SegmentBar(selection: $whole, segments: [Segment(value: false, title: "Artwork"), Segment(value: true, title: "Whole cards")])
        }
    }
    private func heading(_ c: ConnectedCards) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(c.group.section.single).font(.eyebrow).foregroundStyle(.quiet)
            Lettering(c.group.title, .title).fits(3, downTo: 0.7).accessibilityAddTraits(.isHeader).pageHeading()
            if !c.artists.isEmpty && c.artists.count < 4 {
                let names: String = c.artists.formatted(.list(type: .and))
                Text("Art by \(names)").font(.subheadline).foregroundStyle(.quiet)
            }
        }
    }
    @ViewBuilder private func notes(_ g: Connection) -> some View {
        Text(g.text).font(.callout)
        if g.incomplete { Note("More of this picture is known to exist. How all of it lies isn't written down anywhere, so the cards are shown without places.") }
        if g.section == .story { Note("The cards are in the order of the story.") }
    }
    /// English and Japanese beside each other, or which of the two it is known in.
    @ViewBuilder private func languages(_ c: ConnectedCards, _ catalog: CatalogStore) -> some View {
        let now: CatalogLanguage = c.cards.first?.language ?? .en
        if inBoth(c.group, catalog) {
            let chosen = Binding<CatalogLanguage>(get: { now }, set: { language = $0; swapped = [:] })
            SegmentBar(selection: chosen, segments: CatalogLanguage.allCases.map { Segment(value: $0, title: $0.label) })
        } else if c.group.mixed == nil {
            let this = now == .ja ? "Japanese" : "English", other = now == .ja ? "English" : "Japanese"
            Note("Known only with \(this) cards: the catalog doesn't have each of these pictures in \(other).")
        }
    }
    private func inBoth(_ g: Connection, _ catalog: CatalogStore) -> Bool {
        guard g.en != nil && g.ja != nil else { return false }
        return catalog.connections(.en).contains { $0.id == g.id } && catalog.connections(.ja).contains { $0.id == g.id }
    }

    private func exchange(_ c: ConnectedCards, _ catalog: CatalogStore) -> ConnectedCards {
        guard !swapped.isEmpty else { return c }
        func now(_ card: Card) -> Card { swapped[card.id].flatMap { catalog.card($0) } ?? card }
        return ConnectedCards(group: c.group, rows: c.rows.map { row in row.map(now) }, eras: c.eras, words: c.words)
    }

    private static func again(_ c: ConnectedCards, _ catalog: CatalogStore) -> [String: [Card]] {
        var out: [String: [Card]] = [:]
        for card in c.cards where card.paintingID != nil && out[card.id] == nil {
            let others = catalog.printings(like: card, documented: false).map(\.card)
            if !others.isEmpty { out[card.id] = others }
        }
        return out
    }
    /// The same pictures on other cards, to look at the group with those.
    @ViewBuilder private func others(_ c: ConnectedCards, _ catalog: CatalogStore) -> some View {
        let again: [String: [Card]] = Self.again(c, catalog)
        let cards: [Card] = Self.once(c.cards).filter { again[$0.id] != nil }
        if !cards.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Other printings", subtitle: "The same artwork on another card. Choose one to see the group with it.")
                RowPanel {
                    ForEach(cards) { card in
                        printing(of: card, choices: Self.choices([card] + (again[card.id] ?? []), catalog))
                        if card.id != cards.last?.id { RowDivider(inset: 16) }
                    }
                }
            }
        }
    }
    private func printing(of card: Card, choices: [(name: String, value: String)]) -> some View {
        let chosen = Binding<String>(get: { swapped[card.id] ?? card.id }, set: { new in swapped[card.id] = new == card.id ? nil : new })
        return MenuRow(card.title, chosen, choices).font(.subheadline).padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 50)
    }
    private static func once(_ cards: [Card]) -> [Card] {
        var seen = Set<String>()
        return cards.filter { seen.insert($0.id).inserted }
    }
    private static func choices(_ cards: [Card], _ catalog: CatalogStore) -> [(name: String, value: String)] {
        cards.map { c -> (name: String, value: String) in
            var parts: [String] = []
            if let set = catalog.set(c.setID)?.englishName { parts.append(set) }
            if let number = c.number { parts.append(number) }
            if c.language == .ja { parts.append("JP") }
            return (name: parts.joined(separator: " "), value: c.id)
        }
    }
}

/// How much of a group you have, and what to do with it: a binder page laid out like it, or the missing cards on the wishlist.
private struct GroupPanel: View {
    let connected: ConnectedCards
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.owned) private var owned
    @Environment(\.wanted) private var wanted
    @Query(sort: \Binder.updatedAt, order: .reverse) private var binders: [Binder]

    var body: some View {
        let n = connected.cards.count, have = connected.have(owned)
        let missing: [Card] = self.missing
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ProgressRing(value: Double(have) / Double(max(n, 1)))
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(have) of \(n)").font(.headline.monospacedDigit())
                    Text(have == n ? "You have them all" : "in your collection, in any printing").font(.footnote).foregroundStyle(.quiet)
                }
            }
            .accessibilityElement(children: .combine)
            SideBySide(spacing: 10) {
                Menu {
                    IntoBinderChoices(binders: binders.filter { !model.gone.contains($0.persistentModelID) }, new: make, into: add)
                } label: { PillLabel(title: "Binder page", soft: true) }.accessibilityLabel("Put on a binder page").accessibilityIdentifier("connecting-binder")
                if have < n {
                    Button(missing.isEmpty ? "On your wishlist" : "Wish for \(missing.count == n ? "all" : "the other \(missing.count)")") {
                        for c in missing { context.insert(WishlistEntry(printing: c.id, variantID: nil, name: c.title)) }
                        model.made = Made(text: "Added \(cardCount(missing.count)) to your wishlist")
                    }
                    .buttonStyle(.softPill).disabled(missing.isEmpty).accessibilityIdentifier("connecting-wish")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).surface(padding: 14)
    }

    /// Not owned, not wished for yet, each once.
    private var missing: [Card] {
        var out: [Card] = []
        for c in connected.cards where !owned.has(c) && !out.contains(c) {
            if !wanted.contains(PocketRef(kind: .artwork, cardID: c.id, paintingID: c.paintingID)) { out.append(c) }
        }
        return out
    }
    private func make() {
        let b = Binder(name: connected.group.title.free(among: binders.map(\.name)), mode: .custom)
        b.source = BinderSource(kind: .cards, parameter: "pieces:\(connected.id)", languages: [])
        b.layout = connected.binderLayout()
        context.insert(b)
        model.made = Made(text: "Created the binder “\(b.name)”", binder: b)
    }
    private func add(to b: Binder) {
        var l = b.layout
        for p in connected.binderLayout().pages {
            BinderEngine.addPage(&l, columns: p.columns, rows: p.rows)
            l.pages[l.pages.count - 1].slots = p.slots
        }
        b.layout = l
        model.made = Made(text: "Added \(cardCount(connected.cards.count)) to “\(b.name)”", binder: b)
    }
}

extension ConnectedCards {
    /// Binder pages with the cards where they belong: in the rows of their picture, otherwise one after another.
    func binderLayout(columns: Int = 3, rows down: Int = 3) -> BinderLayout {
        func ref(_ c: Card) -> PocketRef { PocketRef(kind: .printing, cardID: c.id, variantID: c.defaultVariant) }
        let across = rows.map(\.count).max() ?? 0
        guard group.laid, across <= 4, rows.count <= 4 else { return BinderEngine.build(refs: cards.map(ref), columns: columns, rows: down) }
        var l = BinderLayout()
        let wide = max(columns, across)
        BinderEngine.addPage(&l, columns: wide, rows: max(down, rows.count))
        for (r, row) in rows.enumerated() { for (c, card) in row.enumerated() { l.pages[0].slots[r * wide + c].ref = ref(card) } }
        return l
    }
}

/// On an illustrator's page: the groups they drew.
struct ArtistConnections: View {
    let name: String
    let artistID: String
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .subheadline) private var wide: CGFloat = 236
    var body: some View {
        let groups = (model.catalog?.connections(model.scope) ?? []).filter { $0.artists.contains(name) }
        if !groups.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Connecting cards", subtitle: "\(plural(groups.count, "group")) with cards by \(name)")
                Carousel(spacing: 12) {
                    ForEach(groups) { c in NavigationLink(value: Route.connecting(c.id)) { ConnectionTile(connected: c, height: 150) }.buttonStyle(.pressable).frame(width: min(wide, 310)).accessibilityIdentifier("connection-\(c.id)") }
                }
            }
        }
    }
}

/// Which connecting cards a new binder is filled with: one group, or every group of a kind.
struct ConnectionChooser: View {
    @Binding var key: String
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    var body: some View {
        let all = model.catalog?.connections(model.scope) ?? [], typed = Typed(query)
        List {
            ForEach(Connection.Section.allCases) { s in
                let some = all.filter { $0.group.section == s && typed.fits($0.words) }
                if !some.isEmpty {
                    Section(s.title) {
                        if typed.isEmpty { row("All of them", plural(some.count, "group"), "section:\(s.rawValue)") }
                        ForEach(some) { row($0.group.title, cardCount($0.cards.count), $0.id) }
                    }
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Pokémon, set or illustrator")
        .navigationTitle("Choose connecting cards").navigationBarTitleDisplayMode(.inline)
        .screenBackground()
    }
    private func row(_ title: String, _ detail: String, _ id: String) -> some View {
        Button { key = id; dismiss() } label: {
            HStack {
                Text(title).foregroundStyle(.primary).multilineTextAlignment(.leading)
                Spacer()
                if key == id { Image(systemName: "checkmark").fontWeight(.semibold) }
                Text(detail).font(.footnote).foregroundStyle(.quiet)
            }
        }
        .listRowBackground(theme.surface)
    }
}

extension CatalogStore {
    /// What a `ConnectionChooser` answered with, as groups.
    func connections(chosen key: String, _ scope: LanguageScope) -> [ConnectedCards] {
        if key.hasPrefix("section:") { return connections(scope).filter { $0.group.section.rawValue == key.dropFirst(8) } }
        return key.isEmpty ? [] : connection(key, scope).map { [$0] } ?? []
    }
}
