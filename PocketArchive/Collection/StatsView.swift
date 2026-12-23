import SwiftUI
import SwiftData
import Charts

/// Collection statistics from the user's own holdings plus catalog facts. Market value uses live
/// prices only for copies whose exact variant has a price; the rest are counted as unpriced.
struct StatsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Query private var holdings: [Holding]
    @State private var value: CollectionValue?

    struct Slice: Identifiable { let id: String; let count: Int }

    var body: some View {
        let catalog = model.catalog
        let cards = catalog?.cards(ids: Array(Set(holdings.map(\.cardID)))) ?? []
        let byID = Dictionary(cards.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let copies = holdings.reduce(0) { $0 + $1.quantity }
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    StatTile(value: "\(copies)", label: "copies", symbol: "square.stack.3d.up")
                    StatTile(value: "\(Set(holdings.map(\.cardID)).count)", label: "different cards", symbol: "rectangle.portrait.on.rectangle.portrait")
                    StatTile(value: "\(Set(cards.compactMap(\.paintingID)).count)", label: "unique artworks", symbol: "photo.on.rectangle")
                    StatTile(value: "\(Set(cards.map(\.setID)).count)", label: "sets started", symbol: "books.vertical")
                }
                if model.gates.isOpen(.prices) { ValuePanel(value: value) }
                if holdings.isEmpty {
                    EmptyStateView(symbol: "chart.pie", title: "Nothing to chart yet", message: "Add cards to your collection to see statistics.")
                } else {
                    chart("By language", slices(holdings, byID) { $0.language.label })
                    chart("By rarity", slices(holdings, byID) { $0.rarity ?? "Unknown" }, limit: 8)
                    chart("By illustrator", slices(holdings, byID) { $0.credit ?? "Unknown" }, limit: 8)
                    chart("By condition", Dictionary(grouping: holdings, by: \.condition.rawValue).map { Slice(id: $0.key, count: $0.value.reduce(0) { $0 + $1.quantity }) }.sorted { $0.count > $1.count })
                    SectionHeader(title: "Set completion", subtitle: "Different cards owned out of the set's catalog cards")
                    let bySet = Dictionary(grouping: cards, by: \.setID)
                    ForEach(bySet.keys.sorted { (bySet[$0]?.count ?? 0) > (bySet[$1]?.count ?? 0) }.prefix(12), id: \.self) { sid in
                        NavigationLink(value: Route.set(sid)) {
                            ProgressRow(title: catalog?.set(sid)?.englishName ?? sid, have: bySet[sid]?.count ?? 0, total: catalog?.cardCount(set: sid) ?? 0)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle("Statistics")
        .task(id: holdings.count) { if model.gates.isOpen(.prices) { value = await CollectionValue.compute(holdings.map { ($0.cardID, $0.variantID, $0.quantity) }) } }
    }

    func slices(_ hs: [Holding], _ byID: [String: Card], key: (Card) -> String) -> [Slice] {
        var d: [String: Int] = [:]
        for h in hs { if let c = byID[h.cardID] { d[key(c), default: 0] += h.quantity } }
        return d.map { Slice(id: $0.key, count: $0.value) }.sorted { $0.count > $1.count }
    }

    @ViewBuilder func chart(_ title: String, _ data: [Slice], limit: Int = 12) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionHeader(title: title)
            Chart(data.prefix(limit)) { s in
                BarMark(x: .value("Copies", s.count), y: .value(title, s.id)).foregroundStyle(theme.accent.gradient)
                    .annotation(position: .trailing) { Text("\(s.count)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary) }
            }
            .chartXAxis(.hidden)
            .frame(height: CGFloat(min(data.count, limit)) * 30 + 10)
        }
        .surface(padding: 14)
    }
}

struct CollectionValue: Equatable {
    var totals: [String: Double]      // currency -> total (TCGplayer market price by default)
    var priced: Int
    var unpriced: Int
    var day: String

    /// Prefers TCGplayer (USD); falls back to Cardmarket (EUR) for a variant TCGplayer doesn't price.
    static func compute(_ items: [(card: String, variant: String?, qty: Int)]) async -> CollectionValue {
        var v = CollectionValue(totals: [:], priced: 0, unpriced: 0, day: "")
        for it in items {
            guard let variant = it.variant else { v.unpriced += it.qty; continue }
            let ps = await PriceService.shared.prices(card: it.card)[variant] ?? []
            if let p = ps.first(where: { $0.market == "tcgplayer" && $0.price != nil }) ?? ps.first(where: { $0.price != nil }), let price = p.price {
                v.totals[p.currency, default: 0] += price * Double(it.qty); v.priced += it.qty; v.day = max(v.day, p.day)
            } else { v.unpriced += it.qty }
        }
        return v
    }
}

struct ValuePanel: View {
    let value: CollectionValue?
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Market value").font(.eyebrow).foregroundStyle(.secondary).textCase(.uppercase)
            if let value {
                if value.totals.isEmpty { Text("No priced copies").font(.title2.weight(.bold)) }
                ForEach(value.totals.keys.sorted(), id: \.self) { cur in
                    Text((value.totals[cur] ?? 0).formatted(.currency(code: cur))).font(.title.weight(.bold)).monospacedDigit()
                }
                Text("\(plural(value.priced, "copy", "copies")) priced\(value.unpriced > 0 ? ", \(value.unpriced) without a price for their exact variant" : "")\(value.day.isEmpty ? "" : " · prices of \(value.day)")")
                    .font(.caption).foregroundStyle(.secondary)
                Text("TCGplayer market price (USD), or Cardmarket (EUR) where TCGplayer has none. Condition and grading are not priced.").font(.caption2).foregroundStyle(.secondary)
            } else {
                ProgressView().frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
        .accessibilityIdentifier("collection-value")
    }
}
