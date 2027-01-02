import SwiftData
import SwiftUI

struct SpeciesProgress: Identifiable {
    let species: Species
    let have: Int, total: Int
    var id: Int { species.dex }
}

extension CatalogStore {
    /// How many cards there are of each Pokémon.
    func cardsBySpecies(scope: LanguageScope) -> [Int: Int] {
        once("cards by species \(scope.rawValue)") {
            let langs = scope.languages.map { "'\($0.rawValue)'" }.joined(separator: ",")
            let rows = (try? db.query("""
                SELECT cs.dex, COUNT(DISTINCT cs.card_id) FROM card_species cs JOIN cards c ON c.id=cs.card_id JOIN sets s ON s.id=c.set_id
                WHERE s.language IN (\(langs)) GROUP BY cs.dex
                """) { ($0.int(0) ?? 0, $0.int(1) ?? 0) }) ?? []
            return Dictionary(rows, uniquingKeysWith: { a, _ in a })
        }
    }
    /// How many of these cards show each Pokémon.
    func cardsBySpecies(owned: Set<String>, scope: LanguageScope) -> [Int: Int] {
        let langs = scope.languages.map { "'\($0.rawValue)'" }.joined(separator: ","), ids = Array(owned)
        var out: [Int: Int] = [:]
        for i in stride(from: 0, to: ids.count, by: 500) {
            let chunk = ids[i..<min(i + 500, ids.count)], marks = chunk.map { _ in "?" }.joined(separator: ",")
            let rows = (try? db.query("""
                SELECT cs.dex, COUNT(DISTINCT cs.card_id) FROM card_species cs JOIN cards c ON c.id=cs.card_id JOIN sets s ON s.id=c.set_id
                WHERE s.language IN (\(langs)) AND cs.card_id IN (\(marks)) GROUP BY cs.dex
                """, chunk.map { .text($0) }) { ($0.int(0) ?? 0, $0.int(1) ?? 0) }) ?? []
            for (dex, n) in rows { out[dex, default: 0] += n }
        }
        return out
    }
    /// The master set of every Pokémon that has a card, in the order of their numbers.
    func masterSets(owned: Set<String>, scope: LanguageScope) -> [SpeciesProgress] {
        let all = cardsBySpecies(scope: scope), have = cardsBySpecies(owned: owned, scope: scope)
        return allSpecies().compactMap { s in all[s.dex].map { SpeciesProgress(species: s, have: have[s.dex] ?? 0, total: $0) } }
    }
}

/// Every Pokémon's master set at once. Nothing has to be made for it: it counts what you have.
struct MasterSetsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.owned) private var owned
    @Kept private var binders: [Binder]
    @State private var query = ""
    @State private var show = Show.all
    @State private var asking = false
    @State private var last = LastAnswer<Question, [SpeciesProgress]>()
    private enum Show: String, CaseIterable { case all, started, complete }
    private struct Question: Equatable { let cards: Set<String>, scope: LanguageScope, pack: String }

    var body: some View {
        let sets = last.to(Question(cards: Set(owned.copies.keys), scope: model.scope, pack: model.catalog?.meta["built_at"] ?? "")) {
            model.catalog?.masterSets(owned: Set(owned.copies.keys), scope: model.scope) ?? []
        }
        let typed = Typed(query)
        let shown = sets.filter { s in
            (typed.fits(s.species.nameEN, s.species.nameJA) || String(s.species.dex) == typed.text)
                && (show == .all || (show == .started ? s.have > 0 && s.have < s.total : s.have == s.total))
        }
        let open = unmade(sets)
        PageColumn(spacing: 18, about: query) {
            if typed.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("You've started \(sets.filter { $0.have > 0 }.count) of \(sets.count.formatted()), and finished \(sets.filter { $0.have == $0.total }.count).").font(.body)
                    Note("One master set is every card of a Pokémon in the languages you collect. Tap one to see what's missing.")
                }
            }
            HStack(spacing: 8) {
                SegmentBar(selection: $show, segments: Show.allCases.map { Segment(value: $0, title: $0.rawValue.capitalized) })
                ScopePicker()
            }
            if shown.isEmpty {
                EmptyStateView(symbol: "square.grid.3x3", title: "None here", message: show == .complete ? "No Pokémon is finished yet." : "Add a card, and its Pokémon shows up.", action: "Show all") { show = .all; query = "" }
            } else {
                LongPanel(items: shown) { s in
                    NavigationLink(value: Route.species(s.species.dex)) { row(s) }.buttonStyle(.plain).accessibilityIdentifier("master-\(s.species.dex)")
                }
            }
        }
        .searchable(text: $query, prompt: "Name, 名前 or number")
        .navigationTitle("Master sets").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !open.isEmpty { Menu { Button("Make binders for the ones I've started…", systemImage: "book.closed") { asking = true } } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("Master set options").accessibilityIdentifier("master-menu") }
        }
        .confirmationDialog("Make \(plural(open.count, "binder"))?", isPresented: $asking, titleVisibility: .visible) {
            Button("Make \(plural(open.count, "binder"))") { make(open) }
        } message: { Text("One for each Pokémon you've started, with a pocket for every printing. The ones you have already are left alone.") }
    }

    private func row(_ s: SpeciesProgress) -> some View {
        HStack(spacing: 14) {
            SpeciesThumb(species: s.species)
            VStack(alignment: .leading, spacing: 2) {
                Lettering(s.species.nameEN, .row)
                Text(s.have == s.total ? "All \(s.total)" : "\(s.have) of \(s.total)").font(.footnote.monospacedDigit()).foregroundStyle(.quiet)
            }
            Spacer(minLength: 6)
            if s.have > 0 { ProgressRing(value: Double(s.have) / Double(max(s.total, 1)), size: 30, line: 4) }
            ChevronMark()
        }
        .padding(.horizontal, 16).padding(.vertical, 8).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }

    /// Started, and without a binder that holds every printing.
    private func unmade(_ sets: [SpeciesProgress]) -> [Species] {
        let made = Set(binders.filter { $0.mode == .printing }.compactMap(\.source).filter { $0.kind == .species }.map(\.parameter))
        return sets.filter { $0.have > 0 && !made.contains(String($0.species.dex)) }.map(\.species)
    }

    private func make(_ species: [Species]) {
        guard let catalog = model.catalog else { return }
        var names = binders.map(\.name), new: [Binder] = []
        for s in species {
            let b = Binder(name: "\(s.nameEN) master set".free(among: names), mode: .printing)
            b.source = BinderSource(kind: .species, parameter: String(s.dex), languages: model.scope.languages.map(\.rawValue))
            b.layout = BinderEngine.build(refs: BinderTargets.refs(cards: catalog.cards(species: s.dex, scope: model.scope), mode: .printing, binder: b, catalog: catalog, owned: owned))
            context.insert(b); names.append(b.name); new.append(b)
        }
        model.made = Made(text: "Made \(plural(new.count, "binder"))", undo: { [model] in for b in new { model.remove(b) } })
    }
}
