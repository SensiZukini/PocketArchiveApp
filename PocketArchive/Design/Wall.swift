import SwiftUI

// Pages as long as a collection. Only what is near the screen exists, so ten thousand cards take no more memory than fifty, and
// everything keeps its place: when it comes up, when the page shows something else, and when one comes back to it.

/// Cards or artwork in rows, each where its plan says, before any of them is drawn.
struct Wall<Item: Identifiable, Tile: View>: View {
    let items: [Item]
    let plan: WallPlan
    @ViewBuilder let tile: (Item) -> Tile
    var body: some View {
        Near(items: items, arrangement: WallLayout(plan: plan), tiles: { plan.tiles(from: $0, to: $1, plan.tops($2)) }, tile: tile)
    }
}

/// A long list, or a grid of tiles, whose rows are as tall as what is in them.
struct LongGrid<Item: Identifiable, Tile: View>: View {
    let items: [Item]
    var columns = 1
    var spacing: CGFloat = 0
    /// Between the rows, when it isn't the same as between the tiles beside each other.
    var between: CGFloat?
    /// How tall a row is, more or less. Only counts until the first have been drawn.
    var about: CGFloat = 60
    @ViewBuilder let tile: (Item) -> Tile
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var heights = RowHeights<Item.ID>()
    var body: some View {
        let shown = heights.show(items.map(\.id), columns: columns, between: between ?? spacing, guess: about, size: typeSize)
        Near(items: items, arrangement: RowsLayout(heights: heights, shown: shown, columns: columns, spacing: spacing, between: between ?? spacing), tiles: { from, to, page in
            let rows = WallPlan.rows(heights.tops(page), from: from, to: to)
            return rows.lowerBound * columns..<min(rows.upperBound * columns, items.count)
        }) { item in VStack(spacing: 0) { tile(item) }.frame(maxWidth: .infinity) }   // always one view, whatever is in it
    }
}

/// A panel for a list that grows with the collection, with a line between its rows.
struct LongPanel<Item: Identifiable, Row: View>: View {
    let items: [Item]
    /// Where the lines begin.
    var inset: CGFloat = 74
    @ViewBuilder let row: (Item) -> Row
    @Environment(\.theme) private var theme
    var body: some View {
        LongGrid(items: items) { i in
            row(i)
            if i.id != items.last?.id { RowDivider(inset: inset) }
        }
        .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
    }
}

// MARK: Near the screen

/// Scrolling this far asks for other tiles, and they reach this far beyond the screen.
private let step: CGFloat = 240, ahead: CGFloat = 600, tallest: CGFloat = 1000

/// A list this short has all of its tiles from the start, and needn't know where on the page it is.
private let few = 12

/// Has only those of its tiles that are near the screen. `arrangement` is as tall as if it had them all.
private struct Near<Item: Identifiable, Tile: View, Arrangement: Layout>: View {
    let items: [Item]
    let arrangement: Arrangement
    /// The tiles that reach into a stretch, given its beginning, its end and the width of the page. Never none as long as there are any.
    let tiles: (CGFloat, CGFloat, CGFloat) -> Range<Int>
    @ViewBuilder let tile: (Item) -> Tile
    @State private var spot: Spot?

    /// `nth`: how many with the same id stand before it. Without that, SwiftUI draws the first of them over and over in one place,
    /// and the page stays blank where the others belong.
    private struct Placed: Identifiable {
        struct ID: Hashable { let item: Item.ID, nth: Int }
        let place: Int, item: Item, nth: Int
        var id: ID { ID(item: item.id, nth: nth) }
    }
    private func placed(_ range: Range<Int>) -> [Placed] {
        var before: [Item.ID: Int] = [:]
        return range.map { i in
            let id = items[i].id, nth = before[id, default: 0]
            before[id] = nth + 1
            return Placed(place: i, item: items[i], nth: nth)
        }
    }

    /// Until this knows where it is, one row will do: it may be far down the page.
    private var near: Range<Int> {
        guard items.count > few else { return items.indices }
        guard let spot else { return tiles(0, 1, 360).clamped(to: items.indices) }
        let y = CGFloat(spot.steps) * step
        return tiles(y - ahead, y + step + tallest + ahead, spot.width).clamped(to: items.indices)
    }

    var body: some View {
        arrangement {
            ForEach(placed(near)) { p in tile(p.item).layoutValue(key: Place.self, value: p.place) }
        }
        .onGeometryChange(for: Spot?.self) { [long = items.count > few] g in
            guard long else { return nil }
            // Out of reach it makes no difference how far.
            let first = -Int((step + tallest + ahead) / step) - 1, last = Int((g.size.height + ahead) / step) + 1
            return Spot(steps: min(max(Int((-g.frame(in: .global).minY / step).rounded(.down)), first), last), width: g.size.width)
        } action: { spot = $0 }
    }
}

/// How far below the top of a list the top of the screen is, in steps, and how wide the list is.
private struct Spot: Equatable { let steps: Int, width: CGFloat }

private struct Place: LayoutValueKey { static let defaultValue = 0 }

private struct WallLayout: Layout {
    let plan: WallPlan
    struct Cache { var plan: WallPlan?, width = 0.0, tops: [Double] = [] }
    func makeCache(subviews: Subviews) -> Cache { Cache() }

    private func tops(_ width: Double, _ cache: inout Cache) -> [Double] {
        if cache.width != width || cache.plan != plan { cache = Cache(plan: plan, width: width, tops: plan.tops(width)) }
        return cache.tops
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let width = proposal.page
        return CGSize(width: width, height: plan.height(tops(width, &cache)))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let tops = tops(bounds.width, &cache)
        for v in subviews {
            let p = plan.place(v[Place.self], bounds.width, tops)
            v.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: ProposedViewSize(width: p.width, height: nil))
        }
    }
    // Nothing lines up with a tile. Without saying so, all of them would be laid out again to find out.
    func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGFloat? { nil }
    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGFloat? { nil }
}

private struct RowsLayout<ID: Hashable>: Layout {
    let heights: RowHeights<ID>
    /// Which rows `heights` knows about: with others, this is another layout.
    let shown: Int
    let columns: Int
    let spacing: CGFloat, between: CGFloat

    private func width(_ page: CGFloat) -> CGFloat { max(0, (page - spacing * CGFloat(columns - 1)) / CGFloat(columns)) }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let page = proposal.page, w = width(page)
        if proposal.width.map({ $0 > 0 && $0.isFinite }) == true {   // the page's own width, not a question about others
            for v in subviews { heights.learn(v.sizeThatFits(ProposedViewSize(width: w, height: nil)).height, tile: v[Place.self], page: page) }
        }
        let tops = heights.tops(page)
        return CGSize(width: page, height: tops.count > 1 ? tops[tops.count - 1] - between : 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let w = width(bounds.width), tops = heights.tops(bounds.width)
        for v in subviews {
            let row = v[Place.self] / columns, column = v[Place.self] % columns
            guard row + 1 < tops.count else { continue }
            // A tile that likes to fill its row can. A hair more than that, so that no text in the tallest one has to give way.
            let height: CGFloat? = columns > 1 ? CGFloat(tops[row + 1] - tops[row]) - between + 0.1 : nil
            v.place(at: CGPoint(x: bounds.minX + CGFloat(column) * (w + spacing), y: bounds.minY + tops[row]), proposal: ProposedViewSize(width: w, height: height))
        }
    }
    func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
}

private extension ProposedViewSize {
    /// The width of the page, when it is asked for one.
    var page: CGFloat { width.flatMap { $0.isFinite ? $0 : nil } ?? 360 }
}

// MARK: Lines under a card

/// The lines under the picture of a card. Each is as high as its text style makes it, whatever is written there, so that a wall
/// knows how tall its rows are.
struct CaptionLines: DynamicProperty {
    /// A name in the lettering of cards.
    @ScaledMetric(relativeTo: .subheadline) var name: CGFloat = 18
    /// A name in a gallery.
    @ScaledMetric(relativeTo: .caption) var label: CGFloat = 16
    /// The printed name of a Japanese card.
    @ScaledMetric(relativeTo: .caption2) var second: CGFloat = 14
    /// Number, rarity and language.
    @ScaledMetric(relativeTo: .caption2) var number: CGFloat = 16
    /// How large the letters of both kinds of names are.
    @ScaledMetric(relativeTo: .subheadline) private var nameSize: CGFloat = LetteringStyle.card.size
    @ScaledMetric(relativeTo: .caption) var labelSize: CGFloat = 12
    @ScaledMetric(relativeTo: .caption2) var secondSize: CGFloat = 11

    /// How many lines a name may take. In three columns one card in eight needs two, and one in a hundred needs three.
    static let most = 3
    /// What all of this depends on: at another text size, a wall is planned anew.
    var sizes: [CGFloat] { [name, label, second, number, nameSize, labelSize, secondSize] }

    /// Lines as high as `height`, under a picture that may be too narrow for this name in the lettering of cards.
    @MainActor func caption(_ height: CGFloat, name title: String) -> WallPlan.Caption {
        let needs = LetterWidths.names(nameSize).needs(title)
        return .init(height: height, line: name, one: needs.one, two: needs.two)
    }
    /// One more text below it, such as a version's name, in lines as high as `second`.
    @MainActor func add(_ text: String, to caption: inout WallPlan.Caption) {
        let needs = LetterWidths.labels(secondSize).needs(text)
        caption.height += 1 + second
        caption.line2 = second; caption.one2 = needs.one; caption.two2 = needs.two
    }
    /// The same for a name in a gallery, with something as wide as `beside` on its line.
    @MainActor func caption(_ height: CGFloat, label title: String, beside: CGFloat) -> WallPlan.Caption {
        let needs = LetterWidths.labels(labelSize).needs(title)
        return .init(height: height, line: label, one: needs.one + beside, two: needs.two + beside)
    }
}

extension LetterWidths {
    /// Drawn names come out a hair wider than their letters added up. Where it is that close, a wall leaves room for one more line.
    static let spare = 1.01
    @MainActor private static var known: [String: LetterWidths] = [:]
    @MainActor private static func at(_ key: String, _ font: @escaping (Unicode.Scalar) -> UIFont) -> LetterWidths {
        if let there = known[key] { return there }
        let new = LetterWidths { NSAttributedString(string: String($0), attributes: [.font: font($0)]).size().width * spare }
        known[key] = new
        return new
    }
    /// In the lettering of card names, whose figures come from another font than its letters. In whole points: at 15.5 the names
    /// were drawn some three percent wider than such letters add up to.
    @MainActor static func names(_ size: CGFloat) -> LetterWidths {
        let faces = LetteringStyle.card.faces, whole = size.rounded(.up)
        let letters = UIFont(name: faces.letters, size: whole) ?? .systemFont(ofSize: whole, weight: .semibold)
        let figures = UIFont(name: faces.figures, size: (size * LetteringStyle.figureScale).rounded(.up)) ?? letters
        return at("names \(size)") { ("0"..."9").contains($0) ? figures : letters }
    }
    /// In the small letters under a gallery's pictures.
    @MainActor static func labels(_ size: CGFloat) -> LetterWidths {
        let font = UIFont.systemFont(ofSize: size, weight: .semibold)
        return at("labels \(size)") { _ in font }
    }
}
