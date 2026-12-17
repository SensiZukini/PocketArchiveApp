import SwiftUI
import Charts

/// Live prices for each documented variant, with source, currency and date; history chart for one variant.
struct MarketPanel: View {
    let card: Card
    let variants: [CardVariant]
    let pricesOpen: Bool
    @Environment(\.theme) private var theme
    @State private var prices: [String: [MarketPrice]]?
    @State private var history: PriceHistory?
    @State private var selected: String?
    @State private var market = "tcgplayer"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !pricesOpen {
                Text("Market prices are not connected in this build. Prices and history are never estimated or invented.").font(.caption).foregroundStyle(.secondary)
            } else if let prices {
                ForEach(variants) { v in
                    let ps = prices[v.variantID] ?? []
                    Button { selected = v.variantID } label: {
                        HStack(alignment: .firstTextBaseline) {
                            Image(systemName: selected == v.variantID ? "largecircle.fill.circle" : "circle").font(.caption).foregroundStyle(theme.accent)
                            Text(v.name).font(.callout).foregroundStyle(.primary)
                            Spacer()
                            if ps.isEmpty { Text("No price").font(.caption).foregroundStyle(.secondary) }
                            VStack(alignment: .trailing, spacing: 1) {
                                ForEach(ps, id: \.market) { p in
                                    Text("\(p.formatted(p.price)) \(p.source)").font(.callout.monospacedDigit().weight(.semibold))
                                }
                            }
                        }
                        .frame(minHeight: 36)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("price-\(v.variantID)")
                }
                if let day = prices.values.flatMap({ $0 }).first?.day {
                    Text("Market prices from TCGplayer (USD) and Cardmarket (EUR) via prices.cardcorpus.com, as of \(day). Prices are for ungraded copies.").font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text("No marketplace currently lists a price for this card. Nothing is estimated.").font(.caption).foregroundStyle(.secondary)
                }
                if let selected, let pts = history?.points[selected], !pts.isEmpty {
                    let markets = Array(Set(pts.map(\.market))).sorted()
                    Picker("Market", selection: $market) { ForEach(markets, id: \.self) { Text($0 == "tcgplayer" ? "TCGplayer" : "Cardmarket").tag($0) } }
                        .pickerStyle(.segmented)
                    let shown = pts.filter { $0.market == market }
                    Chart(shown) { p in
                        LineMark(x: .value("Day", p.day), y: .value("Price", p.price)).foregroundStyle(theme.accent).interpolationMethod(.monotone)
                        AreaMark(x: .value("Day", p.day), y: .value("Price", p.price)).foregroundStyle(theme.accent.opacity(0.12).gradient)
                    }
                    .frame(height: 180)
                    .accessibilityLabel("Price history")
                    let cur = history?.currency[market] ?? ""
                    let change = history?.change30d[selected]?[market]
                    Text("Daily \(cur) price history\(change.map { " · 30-day change \(($0 * 100).formatted(.number.precision(.fractionLength(1))))%" } ?? "")")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                ProgressView("Loading prices").frame(maxWidth: .infinity)
            }
        }
        .task(id: card.id) {
            guard pricesOpen else { return }
            let p = await PriceService.shared.prices(card: card.id)
            prices = p
            selected = selected ?? variants.first { !(p[$0.variantID] ?? []).isEmpty }?.variantID ?? variants.first?.variantID
            history = await PriceService.shared.history(card: card.id)
            if let s = selected, let m = history?.points[s]?.first?.market, history?.points[s]?.contains(where: { $0.market == market }) != true { market = m }
        }
    }
}

/// Connections from the card to the rest of the archive. Each block appears only when its section is open and has data.
struct CardDiscovery: View {
    let card: Card
    @Environment(AppModel.self) private var model
    var body: some View {
        if let catalog = model.catalog {
            let g = model.gates
            VStack(alignment: .leading, spacing: 20) {
                if let d = catalog.cardDescription(card.id), !d.isEmpty {
                    Text(d).font(.callout).italic().foregroundStyle(.secondary)
                }
                if g.isOpen(.artists) {
                    let artists = catalog.artists(ofCard: card.id)
                    if !artists.isEmpty {
                        block("Illustrated by") {
                            FlowChips(items: artists.map { ($0.name, Route.artist($0.id)) }, symbol: "paintbrush.pointed")
                        }
                    }
                }
                if g.isOpen(.cameos) {
                    let cameos = catalog.cameos(onCard: card.id)
                    if !cameos.isEmpty {
                        block("Cameos in this artwork", "Pokémon in the background, documented by TCGdex") {
                            FlowChips(items: cameos.map { ($0.nameEN, Route.cameos($0.dex)) }, symbol: "eye")
                        }
                    }
                }
                if g.isOpen(.connectingArt), let group = catalog.pieceGroup(containing: card.id) {
                    block("Connecting card", "One of \(group.cardIDs.count) pieces of a larger picture") {
                        NavigationLink(value: Route.connecting(group.id)) { PieceGroupRow(group: group) }.buttonStyle(.plain)
                    }
                }
                if g.isOpen(.familyTree) {
                    let links = catalog.links(card: card.id)
                    if !links.isEmpty {
                        NavigationLink(value: Route.familyTree(card.id)) {
                            Label("Family tree · \(links.count) related printings", systemImage: "point.3.connected.trianglepath.dotted")
                                .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .surface(padding: 12)
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("open-family-tree")
                    }
                }
                if g.isOpen(.historyMuseum) {
                    let ds = catalog.distributions(ofCard: card.id)
                    if !ds.isEmpty {
                        block("How it was released") {
                            FlowChips(items: ds.prefix(12).map { ($0.name, Route.distribution($0.id)) }, symbol: "shippingbox")
                        }
                    }
                }
                if g.isOpen(.paletteSearch) {
                    let pal = catalog.palette(card: card.id)
                    if !pal.isEmpty { block("Colour palette") { PaletteStrip(swatches: pal) } }
                }
                if g.isOpen(.artworkExplorer) {
                    let tags = catalog.tags(card: card.id)
                    if !tags.isEmpty {
                        block("In the artwork", "Image-model tags, hand-checked at 80% precision or better") {
                            FlowChips(items: tags.map { ($0.label, Route.page(.artwork)) }, symbol: "tag")
                        }
                    }
                }
                if g.isOpen(.visualSimilarity) {
                    let sim = catalog.similar(to: card.id)
                    if !sim.isEmpty { block("Looks like this", "Similar illustrations, never the same artwork") { CardStrip(cards: sim, width: 100) } }
                }
            }
        }
    }

    @ViewBuilder func block<C: View>(_ title: String, _ subtitle: String? = nil, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: title, subtitle: subtitle)
            content()
        }
    }
}

/// Wrapping row of navigation chips.
struct FlowChips: View {
    let items: [(String, Route)]
    var symbol: String? = nil
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                NavigationLink(value: it.1) { Chip(title: it.0, symbol: symbol) }.buttonStyle(.plain)
            }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let r = rows(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? (r.map(\.maxX).max() ?? 0), height: r.map(\.maxY).max() ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
    }
    private func rows(_ width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, out: [CGRect] = []
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > width, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            out.append(CGRect(x: x, y: y, width: s.width, height: s.height))
            x += s.width + spacing; rowH = max(rowH, s.height)
        }
        return out
    }
}
