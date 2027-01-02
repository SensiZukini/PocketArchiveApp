import Foundation

// Which versions there are, and how many. An installed catalog never changes, so what was looked up once is kept.

/// How many versions of the same kinds there are.
struct KindCount { let kinds: VersionKinds, count: Int }

/// How much of a Pokémon's master set you have.
struct SpeciesProgress: Identifiable, Equatable {
    let species: Species
    /// Versions that count (`Collected`).
    let have: Int, total: Int
    var id: Int { species.dex }
}

extension CatalogStore {
    /// What tells the kinds of a version, for a query over the variants `v` of the cards `c` in the sets `s`. A card of which no
    /// version is documented counts as one version itself.
    private var kindColumns: String {
        let origin = hasTable("variant_distributions") && hasTable("distributions")
            ? "COALESCE((SELECT d.category FROM variant_distributions x JOIN distributions d ON d.id=x.distribution_id WHERE x.card_id=v.card_id AND x.variant_id=v.id ORDER BY d.id LIMIT 1), 'other')"
            : "'other'"
        return "v.role, v.finish, v.edition, COALESCE(v.stamp, '')<>'', CASE WHEN v.distribution IS NULL THEN NULL ELSE \(origin) END"
    }
    private static func kinds(_ r: SQLiteDB.Row, from i: Int32, type: String?, set: String) -> VersionKinds {
        VersionKinds(role: r.string(i), finish: r.string(i + 1), edition: r.string(i + 2), stamped: r.int(i + 3) == 1, origin: r.string(i + 4), setType: type, setName: set)
    }

    /// Looks up the versions of all of these cards at once, for a page that is about to ask for each.
    func learnVersions(of ids: [String]) {
        versionLock.lock(); let missing = Array(Set(ids.filter { knownVersions[$0] == nil })); versionLock.unlock()
        guard !missing.isEmpty else { return }
        let columns = once("kind columns") { kindColumns }
        for i in stride(from: 0, to: missing.count, by: 500) {
            let some = missing[i..<min(i + 500, missing.count)]
            var found = Dictionary(uniqueKeysWithValues: some.map { ($0, [CardVersion]()) })
            // An answer that couldn't be read is asked for again, and not kept as "no versions".
            guard let rows = (try? db.query("""
                SELECT c.id, v.id, v.name, v.image_id, v.image_exact, s.type, s.english_name, \(columns)
                FROM cards c JOIN sets s ON s.id=c.set_id LEFT JOIN variants v ON v.card_id=c.id
                WHERE c.id IN (\(some.map { _ in "?" }.joined(separator: ","))) ORDER BY c.id, v.sort, v.id
                """, some.map { .text($0) }) { r in
                CardVersion(cardID: r.text(0), variantID: r.text(1), name: r.text(2), kinds: Self.kinds(r, from: 7, type: r.string(5), set: r.text(6)),
                            imageID: r.int(4) == 1 ? r.string(3) : nil)
            }) else { continue }
            for v in rows { found[v.cardID, default: []].append(v) }
            versionLock.lock(); knownVersions.merge(found) { _, new in new }; versionLock.unlock()
        }
    }
    /// The documented versions of these cards, and of any others that were asked for before.
    func versions(of ids: [String]) -> [String: [CardVersion]] {
        learnVersions(of: ids)
        versionLock.lock(); defer { versionLock.unlock() }
        return knownVersions
    }
    /// The documented versions of a card, in the order of its version picker (`variants(card:)`).
    func versions(_ card: String) -> [CardVersion] {
        versionLock.lock(); let known = knownVersions[card]; versionLock.unlock()
        if let known { return known }
        learnVersions(of: [card])
        versionLock.lock(); defer { versionLock.unlock() }
        return knownVersions[card] ?? []
    }

    /// Counts the versions of every set, a few sets at a time, so that whoever needs the catalog meanwhile gets their turn.
    func countVersions() {
        let all = CatalogLanguage.allCases.flatMap { sets(language: $0).map(\.id) }
        for i in stride(from: 0, to: all.count, by: 40) { _ = versionTotals(sets: Array(all[i..<min(i + 40, all.count)]), Counting()) }
    }

    /// How many versions that count each of these sets has.
    func versionTotals(sets ids: [String], _ counting: Counting) -> [String: Int] {
        versionLock.lock(); let missing = Array(Set(ids.filter { knownSets[$0] == nil })); versionLock.unlock()
        let columns = once("kind columns") { kindColumns }
        for i in stride(from: 0, to: missing.count, by: 500) {
            let some = missing[i..<min(i + 500, missing.count)]
            var found = Dictionary(uniqueKeysWithValues: some.map { ($0, [KindCount]()) })
            guard let rows = (try? db.query("""
                SELECT s.id, s.type, s.english_name, COUNT(*), \(columns) FROM sets s JOIN cards c ON c.set_id=s.id LEFT JOIN variants v ON v.card_id=c.id
                WHERE s.id IN (\(some.map { _ in "?" }.joined(separator: ","))) GROUP BY 1, 5, 6, 7, 8, 9
                """, some.map { .text($0) }) { r in
                (r.text(0), KindCount(kinds: Self.kinds(r, from: 4, type: r.string(1), set: r.text(2)), count: r.int(3) ?? 0))
            }) else { continue }
            for (set, n) in rows { found[set, default: []].append(n) }
            versionLock.lock(); knownSets.merge(found) { _, new in new }; versionLock.unlock()
        }
        versionLock.lock(); defer { versionLock.unlock() }
        return Dictionary(Set(ids).map { ($0, (knownSets[$0] ?? []).reduce(0) { $0 + (counting.counts($1.kinds) ? $1.count : 0) }) }, uniquingKeysWith: { a, _ in a })
    }

    /// How many versions that count there are of each Pokémon.
    private func versionsBySpecies(_ counting: Counting, scope: LanguageScope) -> [Int: Int] {
        let all = once("versions by species \(scope.rawValue)") {
            let langs = scope.languages.map { "'\($0.rawValue)'" }.joined(separator: ",")
            return (try? db.query("""
                SELECT cs.dex, s.type, CASE WHEN s.english_name LIKE '%World Championships%' THEN s.english_name ELSE '' END, COUNT(*), \(kindColumns)
                FROM card_species cs JOIN cards c ON c.id=cs.card_id JOIN sets s ON s.id=c.set_id LEFT JOIN variants v ON v.card_id=c.id
                WHERE s.language IN (\(langs)) GROUP BY 1, 2, 3, 5, 6, 7, 8, 9
                """) { r in (r.int(0) ?? 0, KindCount(kinds: Self.kinds(r, from: 4, type: r.string(1), set: r.text(2)), count: r.int(3) ?? 0)) }) ?? []
        }
        return all.reduce(into: [:]) { if counting.counts($1.1.kinds) { $0[$1.0, default: 0] += $1.1.count } }
    }

    /// The master set of every Pokémon that has a version that counts, in the order of their numbers.
    func masterSets(_ owned: Owned, _ counting: Counting, scope: LanguageScope) -> [SpeciesProgress] {
        let all = versionsBySpecies(counting, scope: scope), mine = Collected(owned: owned, counting: counting, catalog: self)
        let cards = cards(ids: owned.cards).filter { scope.languages.contains($0.language) }.map(\.id), shown = dexes(of: cards)
        learnVersions(of: cards)
        var have: [Int: Int] = [:]
        for c in cards { let n = mine.standing(c).have; for dex in shown[c] ?? [] { have[dex, default: 0] += n } }
        return allSpecies().compactMap { s in all[s.dex].map { SpeciesProgress(species: s, have: have[s.dex] ?? 0, total: $0) } }
    }

    /// Every set you have a card of, furthest along first.
    func progress(_ owned: Owned, _ counting: Counting) -> [SetProgress] {
        progressLock.lock(); let last = lastProgress; progressLock.unlock()
        if let last, last.counting == counting, last.owned == owned { return last.sets }   // several screens ask this on every keystroke of a search
        let mine = Collected(owned: owned, counting: counting, catalog: self), groups = Dictionary(grouping: cards(ids: owned.cards), by: \.setID)
        learnVersions(of: owned.cards)
        let totals = versionTotals(sets: Array(groups.keys), counting)
        let sets = groups.compactMap { id, cards in
            set(id).map { SetProgress(set: $0, have: cards.reduce(0) { $0 + mine.standing($1.id).have }, total: totals[id] ?? 0, cards: cards.count) }
        }
        .sorted { ($0.fraction, $0.have, $1.set.englishName) > ($1.fraction, $1.have, $0.set.englishName) }
        progressLock.lock(); lastProgress = (owned, counting, sets); progressLock.unlock()
        return sets
    }
}
