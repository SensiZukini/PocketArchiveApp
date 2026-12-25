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
        Near(items: items, arrangement: RowsLayout(heights: heights, shown: shown, columns: columns, spacing: spacing, between: between ?? spacing), tiles: { from, to, _ in
            let rows = WallPlan.rows(heights.tops, from: from, to: to)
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

/// Has only those of its tiles that are near the screen. `arrangement` is as tall as if it had them all.
private struct Near<Item: Identifiable, Tile: View, Arrangement: Layout>: View {
    let items: [Item]
    let arrangement: Arrangement
    /// The tiles that reach into a stretch, given its beginning, its end and the width of the page. Never none as long as there are any.
    let tiles: (CGFloat, CGFloat, CGFloat) -> Range<Int>
    @ViewBuilder let tile: (Item) -> Tile
    @State private var spot: Spot?

    private struct Placed: Identifiable { let place: Int, item: Item; var id: Item.ID { item.id } }

    /// Until this knows where it is, one row will do: it may be far down the page.
    private var near: Range<Int> {
        guard let spot else { return tiles(0, 1, 360).clamped(to: items.indices) }
        let y = CGFloat(spot.steps) * step
        return tiles(y - ahead, y + step + tallest + ahead, spot.width).clamped(to: items.indices)
    }

    var body: some View {
        arrangement {
            ForEach(near.map { Placed(place: $0, item: items[$0]) }) { p in tile(p.item).layoutValue(key: Place.self, value: p.place) }
        }
        .onGeometryChange(for: Spot.self) { g in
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
}

private struct RowsLayout<ID: Hashable>: Layout {
    let heights: RowHeights<ID>
    /// Which rows `heights` knows about: with others, this is another layout.
    let shown: Int
    let columns: Int
    let spacing: CGFloat, between: CGFloat

    private func width(_ page: CGFloat) -> CGFloat { max(0, (page - spacing * CGFloat(columns - 1)) / CGFloat(columns)) }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = width(proposal.page)
        if proposal.width.map({ $0 > 0 && $0.isFinite }) == true {   // the page's own width, not a question about others
            for v in subviews { heights.learn(v.sizeThatFits(ProposedViewSize(width: w, height: nil)).height, tile: v[Place.self], width: w) }
        }
        let tops = heights.tops
        return CGSize(width: proposal.page, height: tops.count > 1 ? tops[tops.count - 1] - between : 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let w = width(bounds.width), tops = heights.tops
        for v in subviews {
            let row = v[Place.self] / columns, column = v[Place.self] % columns
            guard row < tops.count else { continue }
            v.place(at: CGPoint(x: bounds.minX + CGFloat(column) * (w + spacing), y: bounds.minY + tops[row]), proposal: ProposedViewSize(width: w, height: nil))
        }
    }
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
}
