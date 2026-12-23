import SwiftUI
import Charts

/// Card History Museum: the release timeline, documented distributions (how cards reached people),
/// curated collections and documented error cards. Everything comes from CardCorpus records.
struct MuseumView: View {
    @Environment(AppModel.self) private var model
    @State private var section = MuseumSection.timeline
    enum MuseumSection: String, CaseIterable, Identifiable { case timeline = "Timeline", releases = "Releases", collections = "Exhibits", errors = "Errors"; var id: String { rawValue } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Section", selection: $section) { ForEach(MuseumSection.allCases) { Text($0.rawValue).tag($0) } }
                    .pickerStyle(.segmented).accessibilityIdentifier("museum-sections")
                switch section {
                case .timeline: TimelineSection()
                case .releases: ReleasesSection()
                case .collections: ExhibitsSection()
                case .errors: ErrorsSection()
                }
            }
            .padding(16)
        }
        .navigationTitle("History museum")
    }
}

private struct TimelineSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        let years = model.catalog?.timeline(scope: model.scope) ?? []
        VStack(alignment: .leading, spacing: 14) {
            ScopePicker()
            Chart(years) { y in
                BarMark(x: .value("Year", y.year), y: .value("Cards", y.cards)).foregroundStyle(theme.accent.gradient)
            }
            .chartXAxis { AxisMarks(values: years.map(\.year).filter { (Int($0) ?? 1) % 5 == 0 }) }
            .frame(height: 180)
            .accessibilityLabel("Cards released per year")
            ForEach(years.reversed()) { y in
                NavigationLink { YearView(year: y.year).screenBackground() } label: {
                    HStack {
                        Text(y.year).font(.title3.weight(.bold)).monospacedDigit()
                        Spacer()
                        Text("\(y.sets) set\(y.sets == 1 ? "" : "s") · \(cardCount(y.cards))").font(.caption).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                Divider()
            }
        }
    }
}

struct YearView: View {
    let year: String
    @Environment(AppModel.self) private var model
    var body: some View {
        List(model.catalog?.sets(year: year, scope: model.scope) ?? []) { s in
            NavigationLink(value: Route.set(s.id)) { SetRow(set: s) }
        }
        .navigationTitle(year)
    }
}

private struct ReleasesSection: View {
    @Environment(AppModel.self) private var model
    @State private var category: String?
    var body: some View {
        let cats = model.catalog?.distributionCategories() ?? []
        let rows = model.catalog?.distributions(category: category) ?? []
        VStack(alignment: .leading, spacing: 12) {
            Text("How cards reached collectors: boosters, decks, promotions, events and prizes.").font(.callout).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button { category = nil } label: { Chip(title: "All", selected: category == nil) }.buttonStyle(.plain)
                    ForEach(cats) { c in
                        Button { category = c.id } label: { Chip(title: "\(c.label) \(c.count)", selected: category == c.id) }.buttonStyle(.plain)
                    }
                }
            }
            ForEach(rows.prefix(300)) { d in
                NavigationLink(value: Route.distribution(d.id)) {
                    HStack(alignment: .top, spacing: 12) {
                        Text(d.year ?? "—").font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(.secondary).frame(width: 40, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.name).font(.subheadline.weight(.medium)).multilineTextAlignment(.leading)
                            Text(cardCount(d.cardCount)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                Divider()
            }
            if rows.count > 300 { Text("Showing the 300 most recent. Pick a category to narrow.").font(.caption).foregroundStyle(.secondary) }
        }
    }
}

struct DistributionView: View {
    let id: String
    @Environment(AppModel.self) private var model
    var body: some View {
        if let d = model.catalog?.distribution(id) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(model.catalog?.vocab("distribution", d.category)?.label ?? d.category).font(.eyebrow).foregroundStyle(.secondary).textCase(.uppercase)
                    Text(d.name).font(.title.weight(.bold))
                    if let y = d.year { Text("First appeared \(y)").font(.caption).foregroundStyle(.secondary) }
                    if let t = d.description, !t.isEmpty { Text(t).font(.callout) }
                    CardGrid(cards: model.catalog?.distributionCards(id) ?? [])
                }
                .padding(16)
            }
            .navigationTitle(d.name).navigationBarTitleDisplayMode(.inline)
        } else {
            EmptyStateView(symbol: "shippingbox", title: "Not found", message: id)
        }
    }
}

private struct ExhibitsSection: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let cols = model.catalog?.curatedCollections() ?? []
        VStack(alignment: .leading, spacing: 12) {
            Text("Curated exhibits from the CardCorpus editors.").font(.callout).foregroundStyle(.secondary)
            if cols.isEmpty { EmptyStateView(symbol: "building.columns", title: "No exhibits", message: "This catalog has no curated collections.") }
            ForEach(cols) { c in
                NavigationLink(value: Route.curated(c.id)) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(c.title).font(.headline)
                        Text(c.description).font(.caption).foregroundStyle(.secondary).lineLimit(3).multilineTextAlignment(.leading)
                        Text(cardCount(c.count)).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .surface(padding: 14)
                }
                .buttonStyle(.plain)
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
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let col {
                    Text(col.title).font(.title.weight(.bold))
                    Text(col.description).font(.callout).foregroundStyle(.secondary)
                    if !col.coverage.isEmpty { Text(col.coverage).font(.caption).foregroundStyle(.secondary) }
                }
                ForEach(sections, id: \.self) { s in
                    SectionHeader(title: s)
                    CardGrid(cards: model.catalog?.cards(ids: items.filter { $0.section == s }.map(\.cardID)) ?? [])
                }
            }
            .padding(16)
        }
        .navigationTitle(col?.title ?? "Exhibit").navigationBarTitleDisplayMode(.inline)
    }
}

private struct ErrorsSection: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let rows = model.catalog?.errorCards(scope: model.scope) ?? []
        VStack(alignment: .leading, spacing: 12) {
            Text("Documented misprints and their corrected versions. Only errors the catalog records are listed; none are inferred.").font(.callout).foregroundStyle(.secondary)
            ScopePicker()
            if rows.isEmpty { EmptyStateView(symbol: "exclamationmark.triangle", title: "No documented errors", message: "None in this language scope.") }
            ForEach(rows) { r in
                NavigationLink(value: Route.card(r.card.id)) {
                    HStack(spacing: 12) {
                        if let catalog = model.catalog {
                            CatalogImage(url: r.card.imageExact ? catalog.imageURL(r.card.imageID) : nil, absence: catalog.isFixture ? .fixture : .notPublished, maxPixel: 160).frame(width: 44)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            CardTitle(card: r.card)
                            Text(r.errors.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .frame(minHeight: 52)
                }
                .buttonStyle(.plain)
                Divider()
            }
        }
    }
}

/// One set row with logo (when published) or symbol, used by era lists and the timeline.
struct SetRow: View {
    let set: CardSet
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(spacing: 12) {
            SetMark(setID: set.id, fallback: set.monogram).frame(width: 64, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(set.englishName).font(.subheadline.weight(.semibold))
                if set.language == .ja && set.name != set.englishName { Text(set.name).font(.caption).foregroundStyle(.secondary) }
                Text([set.released, set.cardCount.map(cardCount), set.code].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .frame(minHeight: 48, alignment: .leading)
    }
}

/// Set logo, else symbol, else the fallback badge (the set code) if one is given, else nothing.
struct SetMark: View {
    let setID: String
    var prefersSymbol = false
    var fallback: String? = nil
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else if let fallback {
                RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.accent.opacity(0.11))
                    .overlay {
                        Text(fallback).font(.system(.subheadline, design: .rounded).weight(.bold))
                            .foregroundStyle(theme.accent).lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, 6)
                    }
            } else {
                Color.clear
            }
        }
        .task(id: setID) {
            guard model.gates.isOpen(.setLogos), let c = model.catalog else { return }
            let url = prefersSymbol ? (c.setSymbolURL(setID) ?? c.setLogoURL(setID)) : (c.setLogoURL(setID) ?? c.setSymbolURL(setID))
            if let url { image = await ImageLoader.shared.image(at: url, maxPixel: 240) }
        }
        .accessibilityHidden(true)
    }
}
