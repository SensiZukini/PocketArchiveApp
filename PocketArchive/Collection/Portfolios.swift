import SwiftData
import SwiftUI

private struct PortfoliosKey: EnvironmentKey { static let defaultValue: [PortfolioName] = [] }
extension EnvironmentValues {
    /// Your portfolios, the oldest first.
    var portfolios: [PortfolioName] { get { self[PortfoliosKey.self] } set { self[PortfoliosKey.self] = newValue } }
}

/// Tells every page which portfolios there are.
struct CountsPortfolios: ViewModifier {
    @Kept(sort: \Portfolio.createdAt) private var portfolios: [Portfolio]
    func body(content: Content) -> some View {
        content.environment(\.portfolios, portfolios.map { PortfolioName(id: $0.id, name: $0.name) })
    }
}

// MARK: What can be done with them

extension AppModel {
    @discardableResult func makePortfolio(_ name: String, among: [PortfolioName], in context: ModelContext) -> PortfolioName {
        let p = Portfolio(name: name.typed(or: "Portfolio").free(among: among.map(\.name)))
        context.insert(p); try? context.save()
        return PortfolioName(id: p.id, name: p.name)
    }
    func rename(_ p: PortfolioName, to name: String, among: [PortfolioName], in context: ModelContext) {
        record(p, context)?.name = name.typed(or: p.name).free(among: among.filter { $0.id != p.id }.map(\.name))
        try? context.save()
    }
    private func record(_ p: PortfolioName, _ context: ModelContext) -> Portfolio? { (try? context.fetch(FetchDescriptor<Portfolio>()))?.first { $0.id == p.id } }

    /// Moves copies into a portfolio, or out of the one they are in.
    func move(_ copies: [Holding], to p: PortfolioName?) {
        let moving = copies.filter { $0.portfolioID != p?.id }, before = moving.map { ($0, $0.portfolioID) }
        guard !moving.isEmpty else { made = Made(text: p.map { "They are in “\($0.name)” already" } ?? "They are in no portfolio"); return }
        for h in moving { h.portfolioID = p?.id }
        try? moving.first?.modelContext?.save()
        let n = cardCount(moving.reduce(0) { $0 + $1.quantity })
        made = Made(text: p.map { "Moved \(n) to “\($0.name)”" } ?? "Took \(n) out of the portfolio") {
            for (h, old) in before where h.modelContext != nil { h.portfolioID = old }
        }
    }

    /// Removes copies from the collection, all at once, and a portfolio with them if it goes too. Before that, everything there is now
    /// is saved to a file. If that fails, nothing is removed.
    /// `named`: what they are called, when they aren't cards.
    func remove(_ copies: [Holding], and portfolio: PortfolioName? = nil, named: String? = nil, in context: ModelContext) {
        let shelf = portfolio.flatMap { record($0, context) }
        guard !copies.isEmpty || shelf != nil else { return }
        do {
            try context.save()   // new ones get their lasting identity
            if !copies.isEmpty { _ = try BackupService.write(BackupService.snapshot(context), prefix: BackupService.beforeRemoving) }
        } catch { made = Made(text: "Nothing was removed, because no backup could be saved: \(error.localizedDescription)"); return }
        let old = copies.map(BackupService.HoldingDTO.init), oldShelf = shelf.map(BackupService.PortfolioDTO.init)
        let n = named ?? cardCount(copies.reduce(0) { $0 + $1.quantity })
        let told = copies.isEmpty ? "Deleted “\(portfolio?.name ?? "")”" : "Removed \(n)" + (portfolio.map { " and “\($0.name)”" } ?? "")
        // Pages let go of them first: none may read a record that isn't there any more.
        withAnimation { gone.formUnion(copies.map(\.persistentModelID)); if let shelf { gone.insert(shelf.persistentModelID) } }
        made = nil
        Task {
            try? await Task.sleep(for: .seconds(0.6))
            for h in copies where h.modelContext != nil { context.delete(h) }
            if let shelf, shelf.modelContext != nil { context.delete(shelf) }
            let note = copies.isEmpty ? nil : ActivityEvent(kind: "remove", summary: "Removed \(n)")
            if let note { context.insert(note) }
            try? context.save()
            made = Made(text: told) {
                for h in old { context.insert(h.record) }
                if let oldShelf { context.insert(oldShelf.record) }
                if let note, note.modelContext != nil { context.delete(note) }
                try? context.save()
            }
        }
    }

    /// Removes what is saved as a copy but names no card. The store itself says which those are, not the records pages hold.
    func removeEmptyEntries(in context: ModelContext) {
        let empty = (try? context.fetch(FetchDescriptor<Holding>(predicate: #Predicate<Holding> { $0.cardID == "" }))) ?? []
        remove(empty, named: plural(empty.count, "empty entry", "empty entries"), in: context)
    }

    /// Deletes a portfolio. Its cards stay in the collection.
    func dissolve(_ p: PortfolioName, in context: ModelContext) {
        guard let shelf = record(p, context) else { return }
        let copies = ((try? context.fetch(FetchDescriptor<Holding>())) ?? []).filter { $0.portfolioID == p.id }, old = BackupService.PortfolioDTO(shelf)
        // Saved once: every page that is open reads the collection again after each time.
        withAnimation { _ = gone.insert(shelf.persistentModelID) }
        for h in copies { h.portfolioID = nil }
        context.delete(shelf); try? context.save()
        made = Made(text: "Deleted “\(p.name)”. Its cards are still in your collection.") {
            context.insert(old.record)
            for h in copies where h.modelContext != nil && h.portfolioID == nil { h.portfolioID = p.id }
            try? context.save()
        }
    }

    /// The pockets copies would take in a binder.
    func pockets(_ copies: [Holding]) -> [PocketRef] {
        OwnedPockets.refs(copies.map { ($0.cardID, $0.variantID) }, places: catalog?.shelfPlaces(Array(Set(copies.map(\.cardID)))) ?? [:])
    }
    func missing(_ copies: [Holding], in l: BinderLayout) -> [PocketRef] {
        let refs = pockets(copies), art = Dictionary((catalog?.cards(ids: refs.map(\.cardID)) ?? []).map { ($0.id, $0.paintingID) }, uniquingKeysWith: { a, _ in a })
        return OwnedPockets.missing(refs, in: l) { art[$0] ?? nil }
    }
    /// Puts them into a binder's free pockets, and on new pages after them.
    func put(_ copies: [Holding], into b: Binder) {
        let new = missing(copies, in: b.layout)
        guard !new.isEmpty else { made = Made(text: "“\(b.name)” has them all already", binder: b); return }
        var l = b.layout
        BinderEngine.fill(&l, refs: new)
        b.layout = l
        made = Made(text: "Added \(cardCount(new.count)) to “\(b.name)”", binder: b)
    }
    func makeBinder(of copies: [Holding], named name: String, among used: [String], in context: ModelContext) {
        let b = Binder(name: name.free(among: used), mode: .custom)
        b.layout = BinderEngine.build(refs: pockets(copies))
        context.insert(b)
        made = Made(text: "Created the binder “\(b.name)”", binder: b)
    }
}

// MARK: Pieces of pages

/// The whole collection and each portfolio, side by side. The one that is on is what the page shows.
struct PortfolioBar: View {
    /// Makes a new one. Without it there is only the choice, and nothing at all while there is nothing to choose.
    var onNew: (() -> Void)? = nil
    @Environment(AppModel.self) private var app
    @Environment(\.portfolios) private var portfolios
    var body: some View {
        if onNew != nil || !portfolios.isEmpty {
            let on = portfolios[app.portfolio]?.id
            ScrollViewReader { proxy in
                Carousel(spacing: 8) {
                    chip("All", nil, on: on == nil).id("all")
                    ForEach(portfolios) { p in chip(p.name, p.id, on: on == p.id).id(p.id) }
                    if let onNew {
                        Button(action: onNew) { Chip(title: "New portfolio", symbol: "plus") }.buttonStyle(.pressable).accessibilityIdentifier("new-portfolio")
                    }
                }
                .onAppear { if let on { proxy.scrollTo(on, anchor: .center) } }
                .onChange(of: on) { withAnimation(.snappy) { if let on { proxy.scrollTo(on, anchor: .center) } else { proxy.scrollTo("all") } } }
            }
            .sensoryFeedback(.selection, trigger: app.portfolio)
        }
    }
    private func chip(_ title: String, _ id: UUID?, on: Bool) -> some View {
        Button { withAnimation(.snappy) { app.portfolio = id } } label: { Chip(title: title, selected: on) }
            .buttonStyle(.pressable).accessibilityIdentifier(id == nil ? "portfolio-all" : "portfolio")
    }
}

/// Which portfolio new copies go into. It remembers the last answer, and isn't there as long as you have no portfolios.
struct PortfolioChoice: View {
    @AppStorage(PortfolioChoice.key) private var stored = ""
    @Environment(\.portfolios) private var portfolios
    static let key = "addTo"
    var body: some View {
        if !portfolios.isEmpty {
            RowPanel {
                MenuRow("Portfolio", Binding(get: { portfolios.chosen(stored)?.id }, set: { stored = $0?.uuidString ?? "" }), portfolios.choices)
                    .font(.body).padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 50).accessibilityIdentifier("add-to-portfolio")
            }
        }
    }
}

/// What each portfolio is worth, and how many cards are in it.
struct PortfolioList: View {
    let holdings: [Holding]
    @Environment(AppModel.self) private var app
    @Environment(\.portfolios) private var portfolios
    @State private var values: [UUID: CollectionValue] = [:]
    var body: some View {
        let copies = Dictionary(grouping: holdings) { $0.portfolioID }
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Portfolios")
            RowPanel {
                ForEach(portfolios) { p in
                    let mine = copies[p.id] ?? [], n = mine.reduce(0) { $0 + $1.quantity }
                    Button { withAnimation(.snappy) { app.portfolio = p.id } } label: {
                        RowLabel(title: p.name, detail: cardCount(n), symbol: "folder.fill", value: n == 0 ? nil : values[p.id]?.text)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("portfolio-row")
                    if p != portfolios.last { RowDivider() }
                }
            }
        }
        .task(id: "\(holdings.count) \(portfolios.map { "\(copies[$0.id]?.count ?? 0)" }.joined(separator: " ")) \(app.pricesRenewed)") {
            guard app.gates.isOpen(.prices) else { return }
            for p in portfolios { values[p.id] = await CollectionValue.compute((copies[p.id] ?? []).map { ($0.cardID, $0.variantID, $0.quantity) }) }
        }
    }
}

/// Binders to put cards into: a new one, or one you have.
struct IntoBinderChoices: View {
    let binders: [Binder]
    let new: () -> Void
    let into: (Binder) -> Void
    var body: some View {
        Button("New binder", systemImage: "plus", action: new)
        if !binders.isEmpty { Section { ForEach(binders) { b in Button(b.name) { into(b) } } } }
    }
}

/// A question for a name, for a portfolio that is made or gets another one.
struct PortfolioNaming: Identifiable {
    var id = UUID()
    var renames: PortfolioName? = nil
    /// Copies that move into the new one.
    var takes: [Holding] = []
}

struct AsksPortfolioName: ViewModifier {
    @Binding var asked: PortfolioNaming?
    var done: () -> Void = {}
    @Environment(AppModel.self) private var app
    @Environment(\.portfolios) private var portfolios
    @Environment(\.modelContext) private var context
    @State private var name = ""
    func body(content: Content) -> some View {
        let old = asked?.renames
        content
            .alert(old == nil ? "New portfolio" : "Rename portfolio", isPresented: Binding(get: { asked != nil }, set: { if !$0 { asked = nil } }), presenting: asked) { a in
                TextField("Name", text: $name)
                Button("Cancel", role: .cancel) {}
                Button(a.renames == nil ? "Create" : "Save") { answer(a) }
            }
            .onChange(of: asked?.id) { if let asked { name = asked.renames?.name ?? "" } }
    }
    private func answer(_ a: PortfolioNaming) {
        if let p = a.renames { return app.rename(p, to: name, among: portfolios, in: context) }
        let p = app.makePortfolio(name, among: portfolios, in: context)
        if a.takes.isEmpty { withAnimation(.snappy) { app.portfolio = p.id } } else { app.move(a.takes.filter { $0.modelContext != nil }, to: p) }
        done()
    }
}
