import SwiftUI
import Charts

/// Card History Museum: the release timeline, documented distributions (how cards reached people),
/// curated collections and documented error cards. Everything comes from CardCorpus records.
struct MuseumView: View {
    @State private var section = MuseumSection.timeline
    enum MuseumSection: String, CaseIterable, Identifiable { case timeline = "Timeline", releases = "Releases", collections = "Exhibits", errors = "Errors"; var id: String { rawValue } }

    var body: some View {
        PageColumn(light: PageLight(colors: Energy.ground.glow, height: 300), spacing: 24) {
            SegmentBar(selection: $section, segments: MuseumSection.allCases.map { Segment(value: $0, title: $0.rawValue) })
                .accessibilityElement(children: .contain).accessibilityIdentifier("museum-sections")
            switch section {
            case .timeline: TimelineSection()
            case .releases: ReleasesSection()
            case .collections: ExhibitsSection()
            case .errors: ErrorsSection()
            }
        }
        .navigationTitle("History museum").navigationBarTitleDisplayMode(.inline)
    }
}

private struct TimelineSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var picked: Int?
    var body: some View {
        let years = model.catalog?.timeline(scope: model.scope) ?? []
        let shown = years.first { Int($0.year) == picked }
        let numbers = years.compactMap { Int($0.year) }
        let first = (numbers.min() ?? 1996) - 1, last = (numbers.max() ?? 2026) + 1
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(shown.map { $0.cards.formatted() } ?? years.reduce(0) { $0 + $1.cards }.formatted()).font(.bigNumber)
                        Text(shown.map { "cards released in \($0.year)" } ?? "cards released, year by year").font(.subheadline).foregroundStyle(.quiet)
                    }
                    Spacer()
                    ScopePicker()
                }
                if years.count > 1 {
                    Chart(years) { y in
                        BarMark(x: .value("Year", Int(y.year) ?? first), y: .value("Cards", y.cards), width: .fixed(min(18, 210 / CGFloat(last - first))))
                            .foregroundStyle(theme.chart.opacity(shown == nil || shown?.year == y.year ? 1 : 0.35))
                            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4))
                    }
                    .chartXSelection(value: $picked)
                    .chartXScale(domain: first...last, range: .plotDimension(startPadding: 0, endPadding: 14))   // room for the last year's label
                    .chartXAxis {
                        AxisMarks(values: (first...last).filter { $0 % 5 == 0 }) { v in AxisValueLabel { if let y = v.as(Int.self) { Text(verbatim: String(y)).fixedSize() } } }
                    }
                    .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(theme.hairline); AxisValueLabel() } }
                    .frame(height: 170)
                    .sensoryFeedback(.selection, trigger: picked)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Cards released per year").accessibilityValue("From \(years.first?.year ?? "") to \(years.last?.year ?? ""). The list below has the number for every year.")
                }
            }
            .surface()
            RowPanel {
                ForEach(years.reversed()) { y in
                    NavigationLink(value: Screen.year(y.year)) {
                        HStack {
                            Lettering(y.year, .section)
                            Spacer()
                            Text("\(plural(y.sets, "set")) · \(cardCount(y.cards))").font(.subheadline).foregroundStyle(.quiet)
                            ChevronMark()
                        }
                        .padding(.horizontal, 16).frame(minHeight: 52).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("year-\(y.year)")
                    if y != years.first { RowDivider(inset: 16) }
                }
            }
        }
    }
}

struct YearView: View {
    let year: String
    @Environment(AppModel.self) private var model
    var body: some View {
        let sets = model.catalog?.sets(year: year, scope: model.scope) ?? []
        PageColumn(spacing: 18) {
            HStack(alignment: .firstTextBaseline) { Lettering(year, .hero).accessibilityAddTraits(.isHeader).pageHeading(); Spacer(); ScopePicker() }
            SetGrid(sets: sets)
            if sets.isEmpty { EmptyStateView(symbol: "calendar", title: "No sets that year", message: "None in the chosen language.") }
        }
        .pageTitle(year)
    }
}

private struct ReleasesSection: View {
    @Environment(AppModel.self) private var model
    @State private var category: String?
    @State private var words = ""
    var body: some View {
        let cats = model.catalog?.distributionCategories() ?? []
        let rows = model.catalog?.distributions(category: category, words: words) ?? []
        VStack(alignment: .leading, spacing: 18) {
            Text("How cards reached collectors: boosters, decks, promotions, events and prizes.").font(.callout).foregroundStyle(.quiet)
            VStack(alignment: .leading, spacing: 12) {
                SearchField(text: $words, prompt: "Find a release")
                Carousel(spacing: 8) {
                    Button { category = nil } label: { Chip(title: "All \(cats.reduce(0) { $0 + $1.count }.formatted())", selected: category == nil) }.buttonStyle(.pressable)
                    ForEach(cats) { c in Button { category = c.id } label: { Chip(title: "\(c.label) \(c.count.formatted())", selected: category == c.id) }.buttonStyle(.pressable) }
                }
            }
            if rows.isEmpty { EmptyStateView(symbol: "shippingbox.fill", title: "No release with that name", message: category == nil ? "Try fewer words." : "Try fewer words, or look in all of them.") }
            else {
                LongPanel(items: rows, inset: 16) { d in
                    NavigationLink(value: Route.distribution(d.id)) { RowLabel(title: d.name, detail: d.contents) }.buttonStyle(.plain).accessibilityIdentifier("release-\(d.id)")
                }
            }
        }
    }
}

extension Distribution {
    /// "3 cards from 2003–2004". The years are the cards' own.
    var contents: String { plural(cardCount, "card") + (years.map { " from \($0)" } ?? "") }
}

struct DistributionView: View {
    let id: String
    @Environment(AppModel.self) private var model
    var body: some View {
        if let catalog = model.catalog, let d = catalog.distribution(id) {
            let cards = catalog.distributionCards(id)
            PageColumn(light: cards.first.map { PageLight.card($0, catalog, height: 380) }) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(catalog.vocab("distribution", d.category)?.label ?? d.category) · \(d.contents)")
                        .font(.eyebrow).foregroundStyle(.quiet)
                    Lettering(d.name, .title).accessibilityAddTraits(.isHeader).pageHeading()
                    if let t = d.description, !t.isEmpty { ExpandableText(text: t, lines: 4) }
                }
                FilteredCards(cards: cards, scoped: false)
            }
            .pageTitle(d.name)
            .toolbar { GridMenu() }
        } else {
            EmptyStateView(symbol: "shippingbox.fill", title: "Not found", message: id)
        }
    }
}

private struct ExhibitsSection: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let cols = model.catalog?.curatedCollections() ?? []
        VStack(alignment: .leading, spacing: 14) {
            Text("Curated exhibits from the CardCorpus editors.").font(.callout).foregroundStyle(.quiet)
            if cols.isEmpty { EmptyStateView(symbol: "building.columns.fill", title: "No exhibits", message: "This catalog has no curated collections.") }
            ForEach(cols) { c in
                NavigationLink(value: Route.curated(c.id)) {
                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 5) {
                            Lettering(c.title, .section).multilineTextAlignment(.leading)
                            Text(c.description).font(.footnote).foregroundStyle(.quiet).lineLimit(3).multilineTextAlignment(.leading)
                            Text(cardCount(c.count)).font(.footnote.weight(.semibold))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        CardFan(cards: model.catalog?.cards(ids: (model.catalog?.collectionItems(c.id) ?? []).prefix(24).map(\.cardID)) ?? [], width: 52)
                    }
                    .surface().contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
            }
        }
    }
}

struct CuratedView: View {
    let id: String
    @Environment(AppModel.self) private var model
    var body: some View {
        let col = model.catalog?.curatedCollections().first { $0.id == id }
        let items = model.catalog?.collectionItems(id) ?? []
        let sections = Array(NSOrderedSet(array: items.map(\.section))) as? [String] ?? []
        let first = items.first.flatMap { model.catalog?.card($0.cardID) }
        PageColumn(light: model.catalog.flatMap { c in first.map { PageLight.card($0, c, height: 420) } }) {
            if let col {
                VStack(alignment: .leading, spacing: 10) {
                    Lettering(col.title, .hero).accessibilityAddTraits(.isHeader).pageHeading()
                    Text(col.description).font(.callout).foregroundStyle(.quiet)
                    if !col.coverage.isEmpty { Note(col.coverage) }
                }
            }
            ForEach(sections, id: \.self) { s in
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: s)
                    CardGrid(cards: model.catalog?.cards(ids: items.filter { $0.section == s }.map(\.cardID)) ?? [])
                }
            }
        }
        .pageTitle(col?.title ?? "Exhibit")
        .toolbar { GridMenu() }
    }
}

private struct ErrorsSection: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let rows = model.catalog?.errorCards(scope: model.scope) ?? []
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 12) {
                Text("Documented misprints and their corrected versions. Only the ones our catalog knows.").font(.callout).foregroundStyle(.quiet)
                Spacer(minLength: 0)
                ScopePicker()
            }
            if rows.isEmpty { EmptyStateView(symbol: "exclamationmark.triangle.fill", title: "No documented errors", message: "None in the chosen language.") }
            else {
                LongPanel(items: rows) { r in
                    NavigationLink(value: Route.card(r.card.id)) { CardRow(card: r.card, detail: r.errors.joined(separator: " · ")) }.buttonStyle(.plain)
                }
            }
        }
    }
}
