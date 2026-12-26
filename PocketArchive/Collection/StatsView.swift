import SwiftUI
import SwiftData

/// Collection statistics from the user's own holdings plus catalog facts. Market value uses live
/// prices only for copies whose exact variant has a price; the rest are counted as unpriced.
struct StatsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.portfolios) private var portfolios
    @Environment(\.collection) private var records
    @State private var value: CollectionValue?

    struct Slice: Identifiable, Equatable { let id: String; let count: Int }

    var body: some View {
        let catalog = model.catalog, shown = portfolios[model.portfolio]
        let holdings = shown == nil ? records.all : records.all.filter { $0.portfolioID == shown?.id }
        let cards = catalog?.cards(ids: Array(Set(holdings.map(\.cardID)))) ?? []
        let byID = Dictionary(cards.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        PageColumn(light: catalog.flatMap { c in cards.first(where: \.imageExact).map { PageLight.card($0, c, height: 360) } }) {
            PortfolioBar()
            if model.gates.isOpen(.prices) { ValuePanel(value: value) }
            VStack(alignment: .leading, spacing: 18) {
                StatRow([("\(holdings.reduce(0) { $0 + $1.quantity })", "copies"), ("\(Set(holdings.map(\.cardID)).count)", "different cards")])
                StatRow([("\(Set(cards.compactMap(\.paintingID)).count)", "artworks"), ("\(Set(cards.map(\.setID)).count)", "sets started")])
            }
            .surface()
            if holdings.isEmpty {
                EmptyStateView(symbol: "chart.bar.fill", title: "Nothing to count yet", message: shown == nil ? "Add cards to your collection to see what it's made of." : "Add cards to “\(shown?.name ?? "")” to see what it's made of.")
            } else {
                BarList(title: "Rarity", slices: slices(holdings, byID) { rarityName($0.rarity) })
                BarList(title: "Illustrator", slices: slices(holdings, byID) { $0.credit ?? "Not recorded" })
                BarList(title: "Condition", slices: CardCondition.allCases.map { c in Slice(id: c.title, count: holdings.filter { $0.condition == c }.reduce(0) { $0 + $1.quantity }) }.filter { $0.count > 0 })
                BarList(title: "Language", slices: slices(holdings, byID) { $0.language.label })
                let sets = catalog?.progress(owned: Set(holdings.map(\.cardID))) ?? []
                if !sets.isEmpty {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeader(title: "Set completion", subtitle: "Different cards you own, out of each set's catalog cards")
                        VStack(spacing: 18) {
                            ForEach(sets.prefix(12)) { p in
                                NavigationLink(value: Route.set(p.id)) { ProgressRow(title: p.set.englishName, have: p.have, total: p.total).contentShape(Rectangle()) }.buttonStyle(.plain)
                            }
                        }
                        .surface()
                        if sets.count > 12 {
                            NavigationLink(value: Screen.planner) { RowLabel(title: "All \(sets.count) sets you've started").surface(padding: 0) }.buttonStyle(.pressable).accessibilityIdentifier("open-all-started")
                        }
                    }
                }
            }
        }
        .navigationTitle("Statistics").navigationBarTitleDisplayMode(.inline)
        .task(id: "\(holdings.count) \(holdings.map(\.updatedAt).max()?.timeIntervalSince1970 ?? 0) \(model.pricesRenewed) \(shown?.id.uuidString ?? "")") { if model.gates.isOpen(.prices) { value = await CollectionValue.compute(holdings.map { ($0.cardID, $0.variantID, $0.quantity) }) } }
    }

    /// Japanese sets write the code after the name ("Common (C)"); both languages count as one rarity here.
    private func rarityName(_ rarity: String?) -> String {
        guard let rarity else { return "Not recorded" }
        return rarity.replacingOccurrences(of: "\\s\\([A-Z]+\\)$", with: "", options: .regularExpression)
    }

    func slices(_ hs: [Holding], _ byID: [String: Card], key: (Card) -> String) -> [Slice] {
        var d: [String: Int] = [:]
        for h in hs { if let c = byID[h.cardID] { d[key(c), default: 0] += h.quantity } }
        return d.map { Slice(id: $0.key, count: $0.value) }.sorted { ($0.count, $1.id) > ($1.count, $0.id) }
    }
}

/// Copies per category, longest bar first. Every bar carries its number, so there is no axis to read.
struct BarList: View {
    let title: String
    let slices: [StatsView.Slice]
    var limit = 8
    @Environment(\.theme) private var theme
    var body: some View {
        let top = Double(slices.map(\.count).max() ?? 1)
        let rest = slices.dropFirst(limit)
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: title)
            if slices.count == 1, let only = slices.first {
                Text("All \(plural(only.count, "copy", "copies")): \(only.id)").font(.body.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading).surface()
            } else {
                VStack(alignment: .leading, spacing: 13) {
                    ForEach(slices.prefix(limit)) { s in
                        VStack(alignment: .leading, spacing: 5) {
                            Text(s.id).font(.subheadline).lineLimit(2)
                            GeometryReader { g in
                                HStack(spacing: 8) {
                                    UnevenRoundedRectangle(bottomTrailingRadius: 4, topTrailingRadius: 4).fill(theme.chart)
                                        .frame(width: max(3, (g.size.width - 48) * Double(s.count) / top))
                                    Text(s.count.formatted()).font(.system(.footnote, design: .rounded).weight(.bold))
                                }
                            }
                            .frame(height: 14)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(s.id): \(plural(s.count, "copy", "copies"))")
                    }
                    if !rest.isEmpty { Note("\(plural(rest.reduce(0) { $0 + $1.count }, "more copy", "more copies")) in \(rest.count) others") }
                }
                .surface()
            }
        }
    }
}

struct CollectionValue: Equatable {
    var totals: [String: Double]      // currency -> total (TCGplayer market price by default)
    var priced: Int
    var unpriced: Int
    var day: String
    /// The copies it was worked out from. While the prices of new ones are on their way, that is fewer than there are.
    var copies: Int { priced + unpriced }

    /// "$34.20", or two amounts when some cards only have a price in euros.
    var text: String? {
        totals.isEmpty ? nil : totals.keys.sorted().reversed().map { (totals[$0] ?? 0).formatted(.currency(code: $0)) }.joined(separator: " + ")
    }

    /// Prefers TCGplayer (USD); falls back to Cardmarket (EUR) for a variant TCGplayer doesn't price.
    static func compute(_ items: [(card: String, variant: String?, qty: Int)]) async -> CollectionValue {
        var v = CollectionValue(totals: [:], priced: 0, unpriced: 0, day: "")
        for it in items {
            guard let variant = it.variant else { v.unpriced += it.qty; continue }
            if let p = await PriceService.shared.price(card: it.card, variant: variant), let price = p.price {
                v.totals[p.currency, default: 0] += price * Double(it.qty); v.priced += it.qty; v.day = max(v.day, p.day)
            } else { v.unpriced += it.qty }
        }
        return v
    }
}

struct ValuePanel: View {
    let value: CollectionValue?
    /// The figure and how much of the collection it covers; where the prices come from is on the statistics page.
    var short = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Market value").font(.eyebrow).foregroundStyle(.quiet)
            if let value {
                if value.totals.isEmpty { Text("No priced copies").font(.bigNumber) }
                ForEach(value.totals.keys.sorted().reversed(), id: \.self) { cur in
                    Text((value.totals[cur] ?? 0).formatted(.currency(code: cur))).font(.system(size: short ? 32 : 40, weight: .bold, design: .rounded)).fits(downTo: 0.5)
                }
                Text("\(plural(value.priced, "copy", "copies")) priced\(value.unpriced > 0 ? ", \(value.unpriced) without a price for their exact version" : "")\(value.day.isEmpty ? "" : ". Prices of \(longDate(value.day))").")
                    .font(.subheadline).foregroundStyle(.quiet)
                if !short { Note("TCGplayer's market price (USD), worked out from recent sales, or Cardmarket's (EUR) where it has none. Renewed every day by itself. Condition and grading are not priced.").padding(.top, 8) }
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: 60)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(padding: 18)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("collection-value")
    }
}
