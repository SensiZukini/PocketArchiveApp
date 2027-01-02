import SwiftUI
import Charts

/// What the chosen version sells for. Both marketplaces stand side by side, each in its own currency; tap one to see its history.
struct MarketPanel: View {
    let version: CardVariant?
    /// The card has no other version, so there is no need to say which one this is about.
    let single: Bool
    let pricesOpen: Bool
    /// There would be prices, but they were switched off.
    let switchedOff: Bool
    let prices: [String: [MarketPrice]]?
    let history: PriceHistory?
    @Environment(\.theme) private var theme
    @State private var market = "tcgplayer"
    @State private var picked: Date?

    var body: some View {
        let id = version?.variantID ?? ""
        let quotes = (prices?[id] ?? []).filter { $0.price != nil }.sorted { $0.market > $1.market }   // TCGplayer first
        let shown = quotes.contains { $0.market == market } ? market : quotes.first?.market ?? market
        let points = (history?.points[id] ?? []).filter { $0.market == shown }
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Market price", subtitle: single ? nil : version?.name)
            if switchedOff {
                RowPanel { NavigationLink(value: Screen.privacy) { RowLabel(title: "Prices are switched off", detail: "Turn them on under Privacy and data", symbol: "chart.line.uptrend.xyaxis") }.buttonStyle(.plain) }
            } else if !pricesOpen {
                Note("This catalog has no prices. We'd rather show none than guess.")
            } else if let prices {
                if quotes.isEmpty && points.isEmpty {
                    Note(prices.values.allSatisfy(\.isEmpty) ? "Nobody lists a price for this card today, so there's none here." : "Nobody lists a price for this version today, so there's none here.")
                } else {
                    VStack(alignment: .leading, spacing: 16) {
                        if !quotes.isEmpty {
                            SideBySide(spacing: 10) {
                                ForEach(quotes, id: \.market) { q in
                                    Button { withAnimation(.snappy) { market = q.market; picked = nil } } label: { quote(q, change: history?.change30d[id]?[q.market], on: q.market == shown && quotes.count > 1) }
                                        .buttonStyle(.pressable).accessibilityIdentifier("quote-\(q.market)").accessibilityAddTraits(q.market == shown ? .isSelected : [])
                                }
                            }
                        }
                        if points.count > 1 {
                            VStack(alignment: .leading, spacing: 8) {
                                reading(points, currency: quotes.first { $0.market == shown }?.currency ?? history?.currency[shown] ?? "USD", source: shown == "tcgplayer" ? "TCGplayer" : "Cardmarket")
                                PriceChart(points: points, currency: quotes.first { $0.market == shown }?.currency ?? history?.currency[shown] ?? "USD", picked: $picked)
                            }
                        }
                    }
                    .surface(padding: 14)
                    if !quotes.isEmpty { Note(PriceNote.text(quotes)).accessibilityIdentifier("price-note") }
                }
            } else {
                HStack(spacing: 10) { ProgressView(); Text("Loading prices").foregroundStyle(.quiet) }.font(.subheadline).frame(maxWidth: .infinity, minHeight: 84).surface()
            }
        }
        .onChange(of: id) { picked = nil }
    }

    private func quote(_ q: MarketPrice, change: Double?, on: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(q.source).font(.caption.weight(.semibold)).foregroundStyle(.quiet)
            Text(q.formatted(q.price)).font(.system(.title2, design: .rounded).weight(.bold)).fits(downTo: 0.6)
            if let change { ChangeLabel(change: change).font(.caption) }
            if let lo = q.low {
                Text(q.high.map { "Listed \(q.formatted(lo)) to \(q.formatted($0))" } ?? "Listed from \(q.formatted(lo))").font(.caption2).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.well, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.ink, lineWidth: on ? 1.5 : 0))
        .contentShape(Rectangle()).accessibilityElement(children: .combine)
    }

    /// What the finger is on, else what the line shows.
    private func reading(_ points: [PriceHistory.Point], currency: String, source: String) -> some View {
        let day = picked.flatMap { p in points.min { abs($0.day.timeIntervalSince(p)) < abs($1.day.timeIntervalSince(p)) } }
        return HStack {
            Text(day.map { $0.day.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: PriceHistory.zone)) } ?? "\(source), day by day").foregroundStyle(.quiet)
            Spacer(minLength: 8)
            if let day { Text(day.price.formatted(.currency(code: currency))).fontWeight(.bold).monospacedDigit() }
        }
        .font(.caption)
    }
}

/// "▲ 4.2% in 30 days". Rising is not good or bad to a collector, so it carries no color.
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
        .frame(height: 148)
        .sensoryFeedback(.selection, trigger: marked?.id)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Price history").accessibilityValue(SeriesWords.text(points.map { ($0.day, $0.price) }, currency: currency, zone: PriceHistory.zone))
    }
}

// MARK: Your copies, all versions, and where to buy

struct CopiesPanel: View {
    let variants: [CardVariant]
    let holdings: [Holding]
    @Environment(\.portfolios) private var portfolios
    var body: some View {
        if !holdings.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Your copies")
                RowPanel {
                    ForEach(holdings) { h in
                        NavigationLink(value: Screen.holding(h)) {
                            HStack(spacing: 13) {
                                OwnedSeal(count: h.quantity, size: 26).frame(width: 34)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(variants.first { $0.variantID == h.variantID }?.name ?? h.variantID ?? "Version not chosen").font(.body.weight(.medium))
                                    Text([h.gradingCompany.isEmpty ? h.condition.title : "\(h.gradingCompany) \(h.grade)", portfolios[h.portfolioID]?.name ?? "", h.storageLocation].filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.footnote).foregroundStyle(.quiet)
                                }
                                Spacer(minLength: 6)
                                ChevronMark()
                            }
                            .padding(.horizontal, 16).padding(.vertical, 10).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("copy-row")
                        if h != holdings.last { RowDivider() }
                    }
                }
                ForEach(holdings.filter(\.hasMemory)) { MemoryNote(holding: $0) }
            }
        }
    }
}

/// Every documented version with today's price, so they can be told apart and compared. Tap one to choose it for the whole page.
struct VersionTable: View {
    let variants: [CardVariant]
    let holdings: [Holding]
    let prices: [String: [MarketPrice]]
    let chosen: String?
    let choose: (String) -> Void
    let onAdd: (CardVariant) -> Void
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "All versions", subtitle: "The colored part is where each one shines")
            LongPanel(items: variants, inset: 59) { v in
                let q = holdings.filter { $0.variantID == v.variantID }.reduce(0) { $0 + $1.quantity }
                let price = MarketPrice.main(prices[v.variantID] ?? [])
                HStack(spacing: 8) {
                    Button { choose(v.variantID) } label: {
                        HStack(spacing: 13) {
                            FoilSwatch(foil: Foil(finish: v.finish), width: 30).overlay(alignment: .bottomTrailing) { if q > 0 { OwnedSeal(count: q, size: 17).offset(x: 6, y: 4) } }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(v.name).font(.body.weight(v.variantID == chosen ? .bold : .medium)).fixedSize(horizontal: false, vertical: true)
                                Text([v.editionLabel, v.finishLabel, v.stamp, v.distribution].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.footnote).foregroundStyle(.quiet)
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 4)
                            if let price { Text(price.formatted(price.price)).font(.subheadline.weight(.semibold).monospacedDigit()) }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(v.variantID == chosen ? .isSelected : [])
                    Button { onAdd(v) } label: {
                        Image(systemName: "plus").font(.subheadline.weight(.bold)).frame(width: 34, height: 34).background(theme.well, in: Circle())
                    }
                    .buttonStyle(.pressable).hitTarget()
                    .accessibilityLabel("Add \(v.name) to collection").accessibilityIdentifier("add-\(v.variantID)")
                }
                .padding(.leading, 16).padding(.trailing, 10).padding(.vertical, 8)
                .background(v.variantID == chosen ? theme.well : .clear)
            }
        }
    }
}

struct MarketLinks: View {
    let card: Card
    let version: CardVariant?
    let setName: String
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Site: Identifiable { let name: String; let detail: String; let url: String; var id: String { url } }

    var body: some View {
        let sites = sites(PriceService.queryValue("\(card.language == .ja ? card.name : card.englishName) \(card.number ?? "") \(setName)"))
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Find one", subtitle: "Searches may show other printings too.")
            LongGrid(items: sites.filter { URL(string: $0.url) != nil }, columns: typeSize.isAccessibilitySize ? 1 : 2, spacing: 10, about: 58) { s in
                if let url = URL(string: s.url) {
                    Link(destination: url) {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(s.name).font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary).fits(downTo: 0.8)
                                Text(s.detail).font(.caption).foregroundStyle(.quiet).fits(downTo: 0.8)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "arrow.up.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary)
                        }
                        .surface(padding: 12).contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                }
            }
        }
    }

    private func sites(_ enc: String) -> [Site] {
        var out: [Site] = []
        // Nearly every version has product pages of its own. Where one doesn't, the card's main version is offered by name.
        let own = version.flatMap { model.catalog?.marketIDs(card: card.id, variant: $0.variantID) }
        let ids = own ?? model.catalog?.marketIDs(card: card.id, variant: card.defaultVariant)
        let page = own != nil || version?.variantID == card.defaultVariant ? "Product page" : "Page of the main version"
        if let t = ids?.tcgplayer { out.append(Site(name: "TCGplayer", detail: page, url: "https://www.tcgplayer.com/product/\(t)")) }
        if let m = ids?.cardmarket { out.append(Site(name: "Cardmarket", detail: page, url: "https://www.cardmarket.com/en/Pokemon/Products?idProduct=\(m)")) }
        out.append(Site(name: "eBay", detail: "Recently sold", url: "https://www.ebay.com/sch/i.html?_nkw=\(enc)&LH_Sold=1&LH_Complete=1&_sop=13"))
        out.append(Site(name: "eBay", detail: "For sale", url: "https://www.ebay.com/sch/i.html?_nkw=\(enc)"))
        out.append(Site(name: "TCGplayer", detail: "Search", url: "https://www.tcgplayer.com/search/pokemon/product?q=\(enc)"))
        if card.language == .ja {
            out.append(Site(name: "Mercari", detail: "Search", url: "https://jp.mercari.com/search?keyword=\(enc)"))
            out.append(Site(name: "Yahoo Auctions", detail: "Search", url: "https://auctions.yahoo.co.jp/search/search?p=\(enc)"))
            out.append(Site(name: "pokemon-card.com", detail: "Official database",
                            url: "https://www.pokemon-card.com/card-search/index.php?keyword=\(card.name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")"))
        }
        return out
    }
}

// MARK: Where the artwork leads

/// Three different kinds of relatives, told apart by how they look and what they are called: the same illustration printed
/// again (whole cards), one picture spread over several cards, and other illustrations that merely look alike (artwork only).
struct CardArtwork: View {
    let card: Card
    let onCompare: () -> Void
    @Environment(AppModel.self) private var model
    @ScaledMetric(relativeTo: .caption) private var labelSize: CGFloat = 12

    var body: some View {
        if let catalog = model.catalog {
            let g = model.gates
            banner(catalog)
            if card.paintingID != nil { same(catalog.printings(like: card, documented: g.isOpen(.familyTree))) }
            if g.isOpen(.connectingArt) {
                let groups = catalog.connections(with: card)
                if !groups.isEmpty {
                    block("Connecting cards", groups.count == 1 ? groups[0].group.section.detail : "This artwork belongs with others in \(groups.count) ways") {
                        VStack(spacing: 12) {
                            ForEach(groups) { c in NavigationLink(value: Route.connecting(c.id)) { ConnectionTile(connected: c) }.buttonStyle(.pressable).accessibilityIdentifier("connection-\(c.id)") }
                        }
                    }
                }
            }
            inThePicture(catalog, g)
            if g.isOpen(.visualSimilarity) { alike(catalog) }
        }
    }

    @ViewBuilder private func banner(_ catalog: CatalogStore) -> some View {
        let artists = model.gates.isOpen(.artists) ? catalog.artists(ofCard: card.id) : []
        VStack(alignment: .leading, spacing: 12) {
            if catalog.crop(card) != nil { ArtFrame(card: card, maxPixel: 1100, radius: 18).frame(maxWidth: .infinity).frame(maxHeight: 300) }
            // Nearly every card has one illustrator. Two get a row of their own, so that both names fit; a few cards have six or seven.
            if artists.count == 2 { SideBySide(spacing: 10, alignment: .center) { ForEach(artists) { by($0) } } }
            SideBySide(spacing: 10, alignment: .center) {
                if artists.count == 1 { ForEach(artists) { by($0) } }
                if artists.count > 2 {
                    Menu {
                        ForEach(artists) { a in Button(a.name) { model.open(.artist(a.id)) } }
                    } label: { Label("\(artists.count) illustrators", systemImage: "paintbrush.pointed.fill").fits(downTo: 0.75).frame(maxWidth: .infinity) }
                    .buttonStyle(PillStyle(kind: .soft, fills: true)).accessibilityIdentifier("open-illustrators")
                }
                PickButton(card: card)
            }
        }
    }
    private func by(_ a: ArtistInfo) -> some View {
        NavigationLink(value: Route.artist(a.id)) {
            Label(a.name, systemImage: "paintbrush.pointed.fill").fits(downTo: 0.75).frame(maxWidth: .infinity)
        }
        .buttonStyle(PillStyle(kind: .soft, fills: true)).accessibilityLabel("All cards by \(a.name)")
    }

    @ViewBuilder private func same(_ all: [Printing]) -> some View {
        if !all.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Same artwork", subtitle: "The very same illustration on \(all.count == 1 ? "another card" : "\(all.count) other cards")") {
                    Button("Compare", action: onCompare).font(.subheadline.weight(.semibold)).hitTarget().accessibilityLabel("Compare printings")
                }
                Carousel(spacing: 12, uneven: true) {
                    ForEach(all.prefix(10)) { PrintingTile(printing: $0).frame(width: 112) }
                    if all.count > 10 {
                        NavigationLink(value: Route.familyTree(card.id)) {
                            CardShape().fill(.quaternary).aspectRatio(63.0 / 88.0, contentMode: .fit).overlay { Text("All \(all.count)").font(.headline) }.frame(width: 112)
                        }
                        .buttonStyle(.pressable)
                    }
                }
                NavigationLink(value: Route.familyTree(card.id)) {
                    HStack(spacing: 4) { Text("How they relate"); ChevronMark() }.font(.subheadline.weight(.semibold)).contentShape(Rectangle())
                }
                .buttonStyle(.pressable).hitTarget().accessibilityIdentifier("open-family-tree")
            }
        }
    }

    @ViewBuilder private func inThePicture(_ catalog: CatalogStore, _ g: FeatureGates) -> some View {
        let cameos = g.isOpen(.cameos) ? catalog.cameos(onCard: card.id) : []
        let scenes = g.isOpen(.artworkExplorer) ? (catalog.knowsArtwork ? catalog.artScenes(of: card).map { ($0.id, $0.label) } : catalog.tags(card: card.id).map { ($0.id, $0.label) }) : []
        let colors = g.isOpen(.paletteSearch) ? catalog.colors(of: card) : []
        let named = g.isOpen(.paletteSearch) ? catalog.mainColors(of: card) : []
        if !cameos.isEmpty || !scenes.isEmpty || !colors.isEmpty {
            block("In the picture", "Tap anything to see more artwork with it") {
                VStack(alignment: .leading, spacing: 16) {
                    if !cameos.isEmpty {
                        kind("Also in it, documented by TCGdex") {
                            ForEach(cameos) { s in NavigationLink(value: Route.cameos(s.dex)) { Chip(title: s.nameEN, energy: s.energy, onPanel: true) }.buttonStyle(.pressable) }
                        }
                    }
                    if !scenes.isEmpty {
                        kind("Scene, recognized by an image model") {
                            ForEach(scenes, id: \.0) { s in NavigationLink(value: Route.gallery(ArtQuery(scenes: [s.0]))) { Chip(title: s.1, onPanel: true) }.buttonStyle(.pressable) }
                        }
                    }
                    if !colors.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Colors, measured on the illustration").font(.caption).foregroundStyle(.quiet)
                            PaletteStrip(swatches: colors)
                            if !named.isEmpty {
                                FlowLayout(spacing: 8) {
                                    ForEach(named) { c in
                                        NavigationLink(value: Route.gallery(ArtQuery(colors: [c.rawValue]))) { ColorChip(color: c) }.buttonStyle(.pressable)
                                    }
                                }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).surface()
            }
        }
    }

    @ViewBuilder private func alike(_ catalog: CatalogStore) -> some View {
        let cards = catalog.knowsArtwork ? catalog.lookalikes(of: card).map(\.card) : catalog.similar(to: card.id)
        if !cards.isEmpty {
            let lines = min(2, LetterWidths.labels(labelSize).lines(cards.map(\.title), at: 150))   // the same for all, so that the shelf keeps its height
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Looks similar", subtitle: "Other art that reminds us of this one") {
                    NavigationLink("Follow", value: Route.lookalikes(card.id)).font(.subheadline.weight(.semibold)).hitTarget().accessibilityLabel("Follow look-alikes from here")
                }
                Carousel(spacing: 12) {
                    ForEach(cards) { c in
                        NavigationLink(value: Route.card(c.id)) {
                            VStack(alignment: .leading, spacing: 5) {
                                ArtFill(card: c, energy: catalog.energy(of: c)).frame(width: 150, height: 108).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                Text(c.title).font(.caption.weight(.semibold)).lineLimit(lines, reservesSpace: true)
                            }
                            .frame(width: 150).contentShape(Rectangle())
                        }
                        .buttonStyle(.pressable).accessibilityLabel(c.title)
                    }
                }
            }
        }
    }

    private func kind<C: View>(_ title: String, @ViewBuilder _ chips: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.caption).foregroundStyle(.quiet)
            FlowLayout(spacing: 8) { chips() }
        }
    }
    private func block<C: View>(_ title: String, _ subtitle: String? = nil, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) { SectionHeader(title: title, subtitle: subtitle); content() }
    }
}

/// Another card with the same illustration: what it is to this one, where it's from, and what is documented to differ.
struct PrintingTile: View {
    let printing: Printing
    @Environment(AppModel.self) private var model
    var body: some View {
        NavigationLink(value: Route.card(printing.card.id)) {
            VStack(alignment: .leading, spacing: 5) {
                CardPicture(card: printing.card, maxPixel: 360)
                VStack(alignment: .leading, spacing: 1) {
                    Text(printing.label).font(.caption.weight(.bold)).lineLimit(2)
                    Text([model.catalog?.set(printing.card.setID)?.englishName, printing.card.number].compactMap { $0 }.joined(separator: " · ")).font(.caption2).foregroundStyle(.quiet).lineLimit(3)
                    if let d = printing.differsText { Text(d).font(.caption2).foregroundStyle(.quiet).lineLimit(3) }
                }
                .multilineTextAlignment(.leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine).accessibilityIdentifier("printing-\(printing.card.id)")
    }
}

struct ColorChip: View {
    let color: NamedColor
    var selected = false
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(color.color).frame(width: 16, height: 16).overlay(Circle().strokeBorder(Color.primary.opacity(0.2), lineWidth: 0.5))
            Text(color.title).lineLimit(1)
        }
        .font(.subheadline.weight(.medium)).padding(.horizontal, 12).frame(minHeight: 36)
        .background(selected ? theme.ink : theme.well, in: Capsule()).foregroundStyle(selected ? theme.onInk : Color.primary).contentShape(Capsule())
        .accessibilityElement(children: .combine).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The illustration's colors, each as wide as its share.
struct PaletteStrip: View {
    let swatches: [PaletteSwatch]
    var body: some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                ForEach(swatches, id: \.self) { s in
                    Rectangle().fill(Color(hex: s.hex)).frame(width: g.size.width * s.weight / max(swatches.reduce(0) { $0 + $1.weight }, 0.001))
                }
            }
        }
        .frame(height: 28).clipShape(Capsule())
        .accessibilityElement(children: .ignore).accessibilityLabel("Color palette of the artwork")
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
