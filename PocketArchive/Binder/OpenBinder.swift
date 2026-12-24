import SwiftUI

// A binder lying open: two facing pages, the rings between them, every pocket of both the same size.

/// Gives every pocket on both pages the same size, as large as the space allows.
struct PagesLayout: Layout {
    let grids: [(columns: Int, rows: Int)]
    var gap: CGFloat = 4
    var ring: CGFloat = 15          // the edge with the holes
    var edge: CGFloat = 6           // the other three
    var seam: CGFloat = 3

    private func pocket(_ p: ProposedViewSize) -> CGFloat {
        let columns = CGFloat(grids.reduce(0) { $0 + $1.columns }), rows = CGFloat(grids.map(\.rows).max() ?? 1)
        let fixed = grids.reduce(seam * CGFloat(grids.count - 1)) { $0 + ring + edge + gap * CGFloat($1.columns - 1) }
        let wide = ((p.width ?? 360) - fixed) / columns
        guard let h = p.height, h.isFinite else { return max(wide, 4) }
        return max(4, min(wide, (h - 2 * edge - gap * (rows - 1)) / rows * 63 / 88))
    }
    private func size(_ g: (columns: Int, rows: Int), _ w: CGFloat) -> CGSize {
        let rows = CGFloat(grids.map(\.rows).max() ?? 1)
        return CGSize(width: ring + edge + w * CGFloat(g.columns) + gap * CGFloat(g.columns - 1), height: 2 * edge + rows * w * 88 / 63 + gap * (rows - 1))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = pocket(proposal), all = grids.map { size($0, w) }
        return CGSize(width: all.reduce(seam * CGFloat(all.count - 1)) { $0 + $1.width }, height: all.map(\.height).max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let w = pocket(ProposedViewSize(width: bounds.width, height: bounds.height))
        var x = bounds.minX
        for (v, g) in zip(subviews, grids) {
            let s = size(g, w)
            v.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(s))
            x += s.width + seam
        }
    }
}

struct OpenBinder<Pocket: View>: View {
    let pages: [BinderPage]
    let spread: Spread
    /// Only this one of the pages, larger.
    var only: Int? = nil
    var small = false
    @ViewBuilder let pocket: (SlotAddress, PocketSlot) -> Pocket
    @Environment(\.theme) private var theme

    private enum Leaf: Hashable { case page(Int, left: Bool), cover(left: Bool) }

    var body: some View {
        let shown = leaves
        PagesLayout(grids: shown.map(grid), gap: small ? 2 : only == nil ? 4 : 8, ring: small ? 5 : only == nil ? 14 : 24, edge: small ? 3 : only == nil ? 6 : 11, seam: small ? 1 : 2) {
            ForEach(shown, id: \.self) { leaf in
                switch leaf {
                case .page(let i, let left): sheet(i, left)
                case .cover(let left): cover(left)
                }
            }
        }
        .shadow(color: theme.shadow, radius: small ? 4 : 12, y: small ? 2 : 6)
    }

    private var leaves: [Leaf] {
        if let only, pages.indices.contains(only) { return [.page(only, left: spread.left == spread.pages[safe: only] && spread.left != nil)] }
        var out: [Leaf] = [], i = 0
        if spread.left != nil { out.append(.page(i, left: true)); i += 1 } else { out.append(.cover(left: true)) }
        out.append(pages.indices.contains(i) && spread.right != nil ? .page(i, left: false) : .cover(left: false))
        return out
    }
    private func grid(_ l: Leaf) -> (columns: Int, rows: Int) {
        switch l {
        case .page(let i, _): (pages[i].columns, pages[i].rows)
        case .cover: (pages.first?.columns ?? 3, pages.first?.rows ?? 3)
        }
    }

    private func sheet(_ p: Int, _ left: Bool) -> some View {
        let page = pages[p], gap: CGFloat = small ? 2 : only == nil ? 4 : 8, ring: CGFloat = small ? 5 : only == nil ? 14 : 24, edge: CGFloat = small ? 3 : only == nil ? 6 : 11
        return Grid(horizontalSpacing: gap, verticalSpacing: gap) {
            ForEach(0..<page.rows, id: \.self) { r in
                GridRow { ForEach(0..<page.columns, id: \.self) { c in let s = r * page.columns + c; pocket(SlotAddress(page: p, slot: s), page.slots[s]).id(page.slots[s].id) } }
            }
        }
        .padding(.vertical, edge).padding(left ? .trailing : .leading, ring).padding(left ? .leading : .trailing, edge)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { shape(left).fill(theme.surface) }
        .overlay(alignment: left ? .trailing : .leading) { if !small { holes(ring) } }
    }
    private func shape(_ left: Bool) -> UnevenRoundedRectangle {
        let out: CGFloat = small ? 5 : 14, inside: CGFloat = small ? 1 : 3
        return UnevenRoundedRectangle(topLeadingRadius: left ? out : inside, bottomLeadingRadius: left ? out : inside, bottomTrailingRadius: left ? inside : out, topTrailingRadius: left ? inside : out, style: .continuous)
    }
    private func holes(_ width: CGFloat) -> some View {
        let d = width * 0.48
        return VStack {
            ForEach(0..<3, id: \.self) { i in
                if i > 0 { Spacer() }
                Circle().fill(theme.paper).overlay(Circle().strokeBorder(Color.primary.opacity(0.16), lineWidth: 0.75)).frame(width: d, height: d)
            }
        }
        .padding(.vertical, width * 1.3).frame(width: width).allowsHitTesting(false).accessibilityHidden(true)
    }
    /// The inside of the binder's cover, where a page has none facing it.
    private func cover(_ left: Bool) -> some View {
        shape(left).fill(theme.well).overlay {
            if !small { Text(left ? "Inside of the\nfront cover" : "Inside of the\nback cover").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(8) }
        }
        .accessibilityHidden(true)
    }
}

/// A pocket as the composer shows it: every card in full colour, since colour is what you are arranging.
struct SpreadPocket: View {
    let slot: PocketSlot
    let card: Card?
    var owned = false
    var suggested = false
    var pinned = false
    var selected = false
    var targeted = false
    /// Cards you don't have yet as ghosts: what the page looks like today.
    var ghosts = false
    var plain = false
    var maxPixel: CGFloat = 260
    @Environment(\.theme) private var theme
    var body: some View {
        ZStack {
            if let card { CardPicture(card: card, maxPixel: maxPixel).saturation(ghosts && !owned ? 0 : 1).opacity(ghosts && !owned ? 0.3 : 1) }
            else {
                CardShape().fill(theme.well).aspectRatio(63.0 / 88.0, contentMode: .fit)
                    .overlay { if slot.locked { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.tertiary) } else if slot.ref != nil { Image(systemName: "questionmark").font(.caption).foregroundStyle(.tertiary) } }
            }
        }
        .overlay(alignment: .bottomTrailing) { if owned && !plain && !ghosts { OwnedSeal(count: 1, size: 15).padding(2) } }
        .overlay(alignment: .topTrailing) { if slot.ref != nil && !plain { if pinned { badge("pin.fill") } else if slot.locked { badge("lock.fill") } else if suggested { badge("sparkle") } } }
        .overlay {
            if selected { CardShape(inset: -2).strokeBorder(theme.accent, lineWidth: 2.5) }
            else if targeted { CardShape().strokeBorder(theme.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1.2, dash: [3, 2.5])) }
        }
        .contentShape(Rectangle())
    }
    private func badge(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 7.5, weight: .bold)).foregroundStyle(theme.onInk).frame(width: 14, height: 14).background(theme.ink.opacity(0.88), in: Circle()).padding(2)
    }
}
