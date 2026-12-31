import SwiftData
import SwiftUI

/// Everything you keep cards in: all your cards, portfolios to put them in as you like, and binders that have a place for every card.
struct PortfoliosHome: View {
    @Environment(AppModel.self) private var model
    @Environment(\.portfolios) private var portfolios
    @Environment(\.collection) private var records
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.modelContext) private var context
    @Query(sort: \Binder.updatedAt, order: .reverse) private var binders: [Binder]
    @State private var drafts: [SpreadDraft] = []
    @State private var naming: PortfolioNaming?
    @State private var deleting: PortfolioName?
    @State private var creating = false

    var body: some View {
        let mine = records.all.filter { !model.gone.contains($0.persistentModelID) }, inside = Dictionary(grouping: mine) { $0.portfolioID }
        PageColumn(spacing: 30) {
            Button { show(nil) } label: { hero(mine) }.buttonStyle(.pressable).accessibilityIdentifier("open-all-cards")
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "Portfolios", subtitle: "Put any cards together, in no fixed order") {
                    Button { naming = PortfolioNaming() } label: { Label("New", systemImage: "plus") }.font(.subheadline.weight(.semibold)).hitTarget()
                        .accessibilityLabel("New portfolio").accessibilityIdentifier("make-portfolio")
                }
                if portfolios.isEmpty {
                    Button { naming = PortfolioNaming() } label: { RowLabel(title: "Start a portfolio", detail: "Your favorites, cards to trade, one for each child: whatever you want to keep apart.", symbol: "folder.badge.plus").surface(padding: 0) }.buttonStyle(.pressable)
                } else {
                    LongGrid(items: portfolios, columns: typeSize.isAccessibilitySize ? 1 : 2, spacing: 12, about: 210) { p in
                        Button { show(p.id) } label: { tile(p, inside[p.id] ?? []) }.buttonStyle(.pressable).accessibilityIdentifier("open-portfolio")
                            .contextMenu {
                                Button("Rename…", systemImage: "pencil") { naming = PortfolioNaming(renames: p) }
                                Button("Delete…", systemImage: "trash", role: .destructive) { deleting = p }
                            }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "Binders", subtitle: "Pages with a pocket for every card") {
                    Button { creating = true } label: { Label("New", systemImage: "plus") }.font(.subheadline.weight(.semibold)).hitTarget()
                        .accessibilityLabel("New binder").accessibilityIdentifier("new-binder")
                }
                if !drafts.isEmpty { UnfinishedSpreads(drafts: $drafts) }
                BinderShelf(creating: $creating, drafts: $drafts)
            }
            FanNotice()
        }
        .navigationTitle("Portfolios").navigationBarTitleDisplayMode(.large)
        .toolbar {
            Menu {
                if model.gates.isOpen(.scanner) { Button("Scan cards", systemImage: "camera.viewfinder") { model.scanForCollection() } }
                if model.gates.isOpen(.catalog) { Button("Find a card to add", systemImage: "magnifyingglass") { model.open(.search) } }
                Section {
                    Button("New portfolio", systemImage: "folder.badge.plus") { naming = PortfolioNaming() }
                    Button("New binder", systemImage: "book.closed") { creating = true }
                }
                if model.gates.isOpen(.catalog) { Section { Button("Import from Collectr", systemImage: "square.and.arrow.down") { model.open(.collectr) } } }
            } label: { Image(systemName: "plus").hitTarget() }
            .accessibilityLabel("Add").accessibilityIdentifier("portfolios-add")
        }
        .modifier(AsksPortfolioName(asked: $naming) { show(model.portfolio) })
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { p in
            Button("Delete it, keep the cards", role: .destructive) { model.dissolve(p, in: context); if model.portfolio == p.id { model.portfolio = nil } }
        } message: { _ in Text("Its cards stay in your collection.") }
        .task(id: model.pricesKey(records.all)) { await model.appraise(records.all) }
        .onAppear { drafts = UnfinishedSpreads.load(binders) }
        .onChange(of: model.selectedTab) { if $1 == .binders { drafts = UnfinishedSpreads.load(binders) } }   // begun on another tab
        .accessibilityIdentifier("portfolios-home")
    }

    private func show(_ portfolio: UUID?) { model.portfolio = portfolio; model.open(.collection) }
    private func count(_ copies: [Holding]) -> Int { copies.reduce(0) { $0 + $1.quantity } }
    private func worth(_ copies: [Holding]) -> String? { model.appraisal?.value(copies).text }
    /// Until the prices are there the most expensive cards aren't known, and none are shown in their place.
    private var waits: Bool { model.gates.isOpen(.prices) && model.appraisal == nil }

    private func hero(_ mine: [Holding]) -> some View {
        let faces = waits ? [] : model.faces(of: mine), n = count(mine)
        return VStack(spacing: 14) {
            Group {
                if mine.isEmpty { PocketFan(symbol: "square.stack.fill", width: 92) }
                else if faces.isEmpty { Color.clear }
                else { CardFan(cards: faces, width: 116, ranked: true) }
            }
            .frame(height: 188).frame(maxWidth: .infinity)
            HStack(alignment: .lastTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Lettering("All cards", .title).fits(downTo: 0.7)
                    Text(n == 0 ? "Scan or add the cards you own" : cardCount(n)).font(.subheadline).foregroundStyle(.quiet).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                if let worth = worth(mine) { Text(worth).font(.system(.title2, design: .rounded).weight(.bold)).fits(downTo: 0.6) }
            }
        }
        .padding(18).frame(maxWidth: .infinity)
        .background { if let first = faces.first, let c = model.catalog, theme.glow > 0 { LinearGradient(colors: c.glow(of: first).map { $0.lit(theme.light) }, startPoint: .topLeading, endPoint: .bottomTrailing) } else { theme.surface } }
        .clipShape(RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
        .contentShape(Rectangle()).accessibilityElement(children: .combine)
    }

    private func tile(_ p: PortfolioName, _ copies: [Holding]) -> some View {
        let faces = waits ? [] : model.faces(of: copies)
        return VStack(alignment: .leading, spacing: 12) {
            Group {
                if copies.isEmpty { PocketFan(symbol: "plus", width: 50) } else if faces.isEmpty { Color.clear } else { CardFan(cards: faces, width: 62, ranked: true) }
            }
            .frame(height: 104).frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 1) {
                Lettering(p.name, .row).lineLimit(2, reservesSpace: !typeSize.isAccessibilitySize).multilineTextAlignment(.leading)
                Text(copies.isEmpty ? "Empty" : cardCount(count(copies))).font(.footnote).foregroundStyle(.quiet)
                if let worth = worth(copies) { Text(worth).font(.system(.subheadline, design: .rounded).weight(.bold)).foregroundStyle(theme.goldText).fits(downTo: 0.7) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).surface(padding: 14).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}
