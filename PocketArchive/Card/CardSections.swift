import SwiftUI
import Charts

/// What the card sells for: today's price large, how it moved in 30 days, and its daily history. One version and one
/// marketplace at a time, because TCGplayer is in dollars and Cardmarket in euros.
struct MarketPanel: View {
    let card: Card
    let variants: [CardVariant]
    let pricesOpen: Bool
    /// Shared with the list of versions below, which shows each one's price.
    @Binding var prices: [String: [MarketPrice]]?
    @Environment(\.theme) private var theme
    @State private var history: PriceHistory?
    @State private var selected: String?
    @State private var market = "tcgplayer"
    @State private var picked: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Market price")
            if !pricesOpen {
                Note("Market prices are not connected in this build. Prices and history are never estimated or invented.")
            } else if let prices {
                if prices.values.allSatisfy(\.isEmpty) {
                    Note("No marketplace currently lists a price for this card. Nothing is estimated.")
                } else {
                    panel(prices)
                }
            } else {
                HStack(spacing: 10) { ProgressView(); Text("Loading prices").foregroundStyle(.secondary) }.font(.subheadline).frame(maxWidth: .infinity, minHeight: 84).surface()
            }
        }
        .task(id: card.id) {
            guard pricesOpen else { return }
            let p = await PriceService.shared.prices(card: card.id)
            prices = p
            selected = selected ?? variants.first { !(p[$0.variantID] ?? []).isEmpty }?.variantID ?? variants.first?.variantID
            history = await PriceService.shared.history(card: card.id)
            settleMarket()
        }
        .onChange(of: selected) { settleMarket(); picked = nil }
    }

    /// Keeps the chosen marketplace when the version has it, else switches to one it does have.
    private func settleMarket() {
        guard let s = selected else { return }
        let has = Set((prices?[s] ?? []).map(\.market)).union((history?.points[s] ?? []).map(\.market))
        if !has.contains(market), let m = has.sorted().last { market = m }
    }

    @ViewBuilder private func panel(_ prices: [String: [MarketPrice]]) -> some View {
        let id = selected ?? ""
        let quotes = prices[id] ?? []
        let points = (history?.points[id] ?? []).filter { $0.market == market }
        let markets = Array(Set(quotes.map(\.market)).union((history?.points[id] ?? []).map(\.market))).sorted().reversed().map { $0 }
        if variants.count > 1 {
            Carousel(spacing: 8) {
                ForEach(variants) { v in
                    Button { selected = v.variantID } label: { Chip(title: v.name, selected: selected == v.variantID) }
                        .buttonStyle(.pressable).accessibilityIdentifier("price-\(v.variantID)")
                }
            }
        }
        VStack(alignment: .leading, spacing: 16) {
            figures(quotes.first { $0.market == market }, points)
            if points.count > 1 { PriceChart(points: points, currency: currency(quotes), picked: $picked) }
            if markets.count > 1 {
                SegmentBar(selection: $market, segments: markets.map { Segment(value: $0, title: $0 == "tcgplayer" ? "TCGplayer" : "Cardmarket") })
            }
        }
        .surface()
        if let day = prices.values.flatMap({ $0 }).first?.day {
            Note("Market prices worked out from recent sales, as of \(longDate(day)): TCGplayer (USD) and Cardmarket (EUR), via prices.cardcorpus.com. For ungraded copies. Renewed every day.")
        }
    }

    private func currency(_ quotes: [MarketPrice]) -> String {
        quotes.first { $0.market == market }?.currency ?? history?.currency[market] ?? (market == "tcgplayer" ? "USD" : "EUR")
    }

    @ViewBuilder private func figures(_ q: MarketPrice?, _ points: [PriceHistory.Point]) -> some View {
        let code = q?.currency ?? currency([])
        if let picked, let p = points.min(by: { abs($0.day.timeIntervalSince(picked)) < abs($1.day.timeIntervalSince(picked)) }) {
            VStack(alignment: .leading, spacing: 2) {
                Text(p.price.formatted(.currency(code: code))).font(.bigNumber)
                Text(p.day.formatted(date: .abbreviated, time: .omitted)).font(.subheadline).foregroundStyle(.secondary)
            }
        } else if let q {
            VStack(alignment: .leading, spacing: 2) {
                Text(q.formatted(q.price)).font(.bigNumber)
                HStack(spacing: 10) {
                    if let c = selected.flatMap({ history?.change30d[$0]?[market] }) { ChangeLabel(change: c) }
                    if let lo = q.low, let hi = q.high { Text("Listed \(q.formatted(lo)) to \(q.formatted(hi))") }
                    else if let lo = q.low { Text("Listed from \(q.formatted(lo))") }
                }
                .font(.subheadline).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text("No price").font(.number)
                Text("Nobody lists this version there today.").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

/// "▲ 4.2% in 30 days". Rising is not good or bad to a collector, so it carries no colour.
struct ChangeLabel: View {
    let change: Double
    var body: some View {
        let flat = abs(change) < 0.0005
        HStack(spacing: 3) {
            Image(systemName: flat ? "equal" : change > 0 ? "arrow.up.right" : "arrow.down.right").imageScale(.small).fontWeight(.bold)
            Text("\((abs(change) * 100).formatted(.number.precision(.fractionLength(1))))% in 30 days")
        }
        .foregroundStyle(.primary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(flat ? "Unchanged" : change > 0 ? "Up" : "Down") \((abs(change) * 100).formatted(.number.precision(.fractionLength(1)))) percent in 30 days")
    }
}

/// Daily prices of one version on one marketplace. Drag along it to read a day.
struct PriceChart: View {
    let points: [PriceHistory.Point]
    let currency: String
    @Binding var picked: Date?
    @Environment(\.theme) private var theme
    var body: some View {
        let days = points.sorted { $0.day < $1.day }
        let marked = picked.flatMap { p in days.min { abs($0.day.timeIntervalSince(p)) < abs($1.day.timeIntervalSince(p)) } }
        Chart {
            ForEach(days) { p in
                LineMark(x: .value("Day", p.day), y: .value("Price", p.price))
                    .foregroundStyle(theme.chart).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)).interpolationMethod(.monotone)
            }
            if let m = marked { RuleMark(x: .value("Day", m.day)).foregroundStyle(Color.primary.opacity(0.25)).lineStyle(StrokeStyle(lineWidth: 1)) }
            if let e = marked ?? days.last {
                PointMark(x: .value("Day", e.day), y: .value("Price", e.price)).foregroundStyle(theme.surface).symbolSize(170)
                PointMark(x: .value("Day", e.day), y: .value("Price", e.price)).foregroundStyle(theme.chart).symbolSize(72)
            }
        }
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXSelection(value: $picked)
        .chartXScale(range: .plotDimension(startPadding: 0, endPadding: 9))   // keeps the last dot off the axis labels
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { v in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(theme.hairline)
                AxisValueLabel { if let d = v.as(Double.self) { Text(d.formatted(.currency(code: currency).precision(.fractionLength(d < 10 ? 2 : 0)))) } }
            }
        }
        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisValueLabel(format: .dateTime.month(.abbreviated).year(.twoDigits)) } }
        .frame(height: 170)
        .sensoryFeedback(.selection, trigger: marked?.id)
        .accessibilityLabel("Price history")
    }
}

/// Where this card leads: its artist, relatives, look-alikes. Each block appears only when its section is open and has data.
struct CardDiscovery: View {
    let card: Card
    @Environment(AppModel.self) private var model
    var body: some View {
        if let catalog = model.catalog {
            let g = model.gates
            let artists = g.isOpen(.artists) ? catalog.artists(ofCard: card.id) : []
            let links = g.isOpen(.familyTree) ? catalog.links(card: card.id) : []
            let releases = g.isOpen(.historyMuseum) ? catalog.distributions(ofCard: card.id) : []
            if !artists.isEmpty || !links.isEmpty || !releases.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Follow this card")
                    RowPanel {
                        ForEach(artists) { a in
                            NavigationLink(value: Route.artist(a.id)) { RowLabel(title: a.name, detail: "\(cardCount(a.cardCount)) illustrated", symbol: "paintbrush.pointed.fill", energy: .psychic) }.buttonStyle(.plain)
                            if a != artists.last || !links.isEmpty || !releases.isEmpty { RowDivider() }
                        }
                        if !links.isEmpty {
                            NavigationLink(value: Route.familyTree(card.id)) {
                                RowLabel(title: "Family tree", detail: plural(links.count, "related printing"), symbol: "point.3.connected.trianglepath.dotted", energy: .grass)
                            }
                            .buttonStyle(.plain).accessibilityIdentifier("open-family-tree")
                            if !releases.isEmpty { RowDivider() }
                        }
                        ForEach(releases.prefix(12)) { d in
                            NavigationLink(value: Route.distribution(d.id)) { RowLabel(title: d.name, detail: "How it was released", symbol: "shippingbox.fill", energy: .ground) }.buttonStyle(.plain)
                            if d != releases.prefix(12).last { RowDivider() }
                        }
                    }
                }
            }
            if g.isOpen(.cameos) {
                let cameos = catalog.cameos(onCard: card.id)
                if !cameos.isEmpty {
                    block("Cameos", "Pokémon in the background, documented by TCGdex") {
                        FlowLayout(spacing: 8) {
                            ForEach(cameos) { s in NavigationLink(value: Route.cameos(s.dex)) { Chip(title: s.nameEN, energy: s.energy) }.buttonStyle(.pressable) }
                        }
                    }
                }
            }
            if g.isOpen(.connectingArt), let group = catalog.pieceGroup(containing: card.id) {
                block("Part of a larger picture", "One of \(group.cardIDs.count) pieces") {
                    NavigationLink(value: Route.connecting(group.id)) { PieceGroupRow(group: group) }.buttonStyle(.pressable)
                }
            }
            if g.isOpen(.artworkExplorer) {
                let tags = catalog.tags(card: card.id)
                if !tags.isEmpty {
                    block("In the artwork", "Image-model tags, hand-checked at 80% precision or better") {
                        FlowChips(items: tags.map { ($0.label, Route.page(.artwork)) })
                    }
                }
            }
            if g.isOpen(.paletteSearch) {
                let pal = catalog.palette(card: card.id)
                if !pal.isEmpty { block("Its colours") { PaletteStrip(swatches: pal) } }
            }
            if g.isOpen(.visualSimilarity) {
                let sim = catalog.similar(to: card.id)
                if !sim.isEmpty { block("Looks like this", "Similar illustrations, never the same artwork") { CardStrip(cards: sim) } }
            }
        }
    }

    private func block<C: View>(_ title: String, _ subtitle: String? = nil, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 14) {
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
                NavigationLink(value: it.1) { Chip(title: it.0, symbol: symbol) }.buttonStyle(.pressable)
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
