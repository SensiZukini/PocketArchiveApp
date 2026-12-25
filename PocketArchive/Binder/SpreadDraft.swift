import Foundation

// A spread being designed. The binder itself isn't touched until you save: all of this is a copy of its two pages.

/// Where the cards for a spread come from.
enum SpreadSource: Codable, Hashable {
    case pages                      // the cards already there, arranged anew
    case seed                       // what the composer was opened with
    case collection, wishlist, picks
    case list(UUID)
    case art(ArtQuery)              // the whole catalog, by what an artwork shows and its colors
    case species(Int)
    case artist(String)
}

/// The two pages as they are at the moment, and everything needed to go back a step.
struct SpreadState: Codable, Hashable {
    var layout: BinderLayout            // one or two pages; its tray holds the cards taken out of them
    var suggested: Set<UUID> = []       // pockets filled by a suggestion
    var pinned: Set<UUID> = []          // pockets that stay as they are, whatever is suggested
    /// What the last suggestion was and why. It only holds until a card is moved by hand.
    var said: Said? = nil
    struct Said: Codable, Hashable { let idea: SpreadIdea; let reasons: [String]; let variation: Int }

    private func id(_ a: SlotAddress) -> UUID? { BinderEngine.slot(layout, a)?.id }
    func isSuggested(_ a: SlotAddress) -> Bool { id(a).map(suggested.contains) == true && BinderEngine.slot(layout, a)?.ref != nil }
    func isPinned(_ a: SlotAddress) -> Bool { id(a).map(pinned.contains) == true }

    /// The pockets a suggestion may change. New cards only go where there are none, or where the last suggestion put some;
    /// arranging what is there moves every card that isn't pinned. A locked pocket is never touched.
    func open(rearranging: Bool) -> [SlotAddress] {
        BinderEngine.addresses(layout).filter { a in
            guard let s = BinderEngine.slot(layout, a), !s.locked, !pinned.contains(s.id) else { return false }
            return rearranging ? s.ref != nil : s.ref == nil || suggested.contains(s.id)
        }
    }

    // MARK: By hand

    /// Puts a card into a pocket. What was there is set aside, never lost.
    @discardableResult
    mutating func put(_ ref: PocketRef, at a: SlotAddress, mode: PlaceMode = .swap) -> Bool {
        guard BinderEngine.place(&layout, ref: ref, at: a, mode: mode) else { return false }
        if let i = layout.tray.firstIndex(where: { $0.key == ref.key }) { layout.tray.remove(at: i) }   // it came back
        byHand(a)
        return true
    }
    @discardableResult
    mutating func move(_ from: SlotAddress, to: SlotAddress, mode: PlaceMode = .swap) -> Bool {
        guard let ref = BinderEngine.slot(layout, from)?.ref, BinderEngine.place(&layout, ref: ref, at: to, mode: mode, from: from) else { return false }
        // The pin travels with the card; the one that made room stays what it was.
        if let f = id(from), let t = id(to) {
            let pin = pinned.contains(f), other = pinned.contains(t)
            if pin { pinned.insert(t) } else { pinned.remove(t) }
            if other && mode == .swap { pinned.insert(f) } else { pinned.remove(f) }
            if suggested.contains(t) { suggested.insert(f) } else { suggested.remove(f) }
        }
        byHand(to)
        return true
    }
    mutating func takeOut(_ a: SlotAddress) {
        guard let s = BinderEngine.slot(layout, a), let ref = s.ref, !s.locked else { return }
        BinderEngine.remove(&layout, a)
        layout.tray.append(ref)
        suggested.remove(s.id); pinned.remove(s.id); said = nil
    }
    mutating func togglePin(_ a: SlotAddress) {
        guard let i = id(a) else { return }
        if pinned.remove(i) == nil { pinned.insert(i) }
    }
    private mutating func byHand(_ a: SlotAddress) { if let i = id(a) { suggested.remove(i) }; said = nil }

    /// The next free pocket in reading order, after `a` if there is one.
    func nextFree(after a: SlotAddress? = nil) -> SlotAddress? {
        let all = BinderEngine.addresses(layout).filter { BinderEngine.slot(layout, $0).map { $0.ref == nil && !$0.locked } == true }
        guard let a else { return all.first }
        return all.first { ($0.page, $0.slot) > (a.page, a.slot) } ?? all.first
    }

    // MARK: Suggestions

    /// The pages as the planner should see them: only what may change is unlocked.
    func planning(_ open: [SlotAddress]) -> [BinderPage] {
        let free = Set(open)
        return layout.pages.enumerated().map { p, page in
            var page = page
            for s in page.slots.indices { page.slots[s].locked = !free.contains(SlotAddress(page: p, slot: s)) }
            return page
        }
    }

    /// Carries out a plan. Cards that were moved and found no place in the plan go into what is left, so none disappears.
    mutating func apply(_ plan: SpreadPlan, open: [SlotAddress], rearranging: Bool, variation: Int = 0) {
        var left = rearranging ? open.compactMap { BinderEngine.slot(layout, $0)?.ref } : []
        for a in open {
            let ref = plan.placed[a]?.ref
            layout.pages[a.page].slots[a.slot].ref = ref
            if let ref, let i = left.firstIndex(where: { $0.key == ref.key }) { left.remove(at: i) }
        }
        for a in open where !left.isEmpty && BinderEngine.slot(layout, a)?.ref == nil { layout.pages[a.page].slots[a.slot].ref = left.removeFirst() }
        for a in open { if let i = id(a) { if rearranging { suggested.remove(i) } else { suggested.insert(i) } } }
        for a in open { if let r = BinderEngine.slot(layout, a)?.ref, let i = layout.tray.firstIndex(where: { $0.key == r.key }) { layout.tray.remove(at: i) } }
        said = Said(idea: plan.idea, reasons: plan.reasons, variation: variation)
    }

    /// Takes out whatever was suggested and not pinned.
    mutating func clearSuggested() {
        for a in open(rearranging: false) { layout.pages[a.page].slots[a.slot].ref = nil }
        suggested = suggested.intersection(pinned); said = nil
    }
}

/// A spread that isn't saved yet. It is written down after every change, so closing the app loses nothing.
struct SpreadDraft: Codable, Identifiable {
    var id = UUID()                 // its own: there can be several designs for one binder, even for the same pages
    var binder: UUID                // the binder, or the one that saving will make
    var name: String
    var isNew: Bool
    var mode: BinderMode
    var firstLeft: Bool
    var whole: BinderLayout         // the binder with the pages this spread needs
    var left: Int?, right: Int?
    var state: SpreadState
    var source: SpreadSource
    var seed: [String] = []         // the cards the composer was opened with
    var seedTitle = ""
    var changed = Date()

    var spread: Spread { Spread(left: left, right: right) }
    /// The pages as they were.
    var before: [BinderPage] { spread.pages.compactMap { whole.pages[safe: $0] } }
    var isChanged: Bool { state.layout.pages.map { $0.slots.map(\.ref) } != before.map { $0.slots.map(\.ref) } || state.layout.pages.map(\.capacity) != before.map(\.capacity) }

    /// The binder with this spread in it. Its other pages are taken as they are now, not as they were when the draft began.
    func saved(into now: BinderLayout) -> BinderLayout {
        var l = now
        while l.pages.count <= spread.pages.max() ?? 0, let next = whole.pages[safe: l.pages.count] { l.pages.append(next) }
        return BinderEngine.merge(l, spread: spread, pages: state.layout.pages)
    }

    /// The same design on the binder as it is now, so the review shows what saving really changes. Its pages are found by what
    /// they are, not by their numbers: others may have come in or moved since. One the binder doesn't have goes to the end.
    func onto(_ now: BinderLayout) -> (draft: SpreadDraft, added: Int) {
        var d = self
        d.whole = now
        let old = before
        var at = old.map { p in now.pages.firstIndex { $0.id == p.id } }
        if old.count == 2, at[1] == nil, old[1].slots.allSatisfy({ $0.ref == nil }), let l = at[0], let r = BinderEngine.spread(of: l, count: now.pages.count, firstLeft: firstLeft).right, r != l {
            at[1] = r   // it was to be added, and by now the binder has a page there
            d.state.layout.pages[1].id = now.pages[r].id; d.state.layout.pages[1].name = now.pages[r].name
        }
        // Cards that came onto the pages meanwhile lie beside the design until they are placed.
        let met = Set((old.flatMap(\.slots).compactMap(\.ref) + state.layout.placedRefs + state.layout.tray).map(\.key))
        d.state.layout.tray += at.compactMap { $0 }.flatMap { now.pages[$0].slots.compactMap(\.ref) }.filter { !met.contains($0.key) }
        // Two new pages only face each other if the first of them is a left-hand one.
        if old.count == 2, at.allSatisfy({ $0 == nil }), (now.pages.count % 2 == 0) != firstLeft { BinderEngine.addPage(&d.whole, columns: old[0].columns, rows: old[0].rows) }
        for i in at.indices where at[i] == nil {
            BinderEngine.addPage(&d.whole, columns: old[i].columns, rows: old[i].rows)
            let n = d.whole.pages.count - 1
            d.whole.pages[n].id = old[i].id; at[i] = n
            if old[i].name.hasPrefix("Page ") { d.state.layout.pages[i].name = d.whole.pages[n].name } else { d.whole.pages[n].name = old[i].name }
        }
        if left == nil { d.right = at.first ?? nil } else { d.left = at.first ?? nil; d.right = at.count > 1 ? at[1] : nil }
        return (d, d.whole.pages.count - now.pages.count)
    }

    /// Without the binder's other pages. They are looked up when the design is taken up again.
    fileprivate var alone: SpreadDraft {
        var d = self
        let pages = before
        d.whole = BinderLayout(pages: pages)
        if left == nil { d.right = 0 } else { d.left = 0; d.right = right.map { _ in 1 } }
        return d
    }

    /// The two pages side by side that hold page `page` of a binder. A last page without a facing one gets it: an empty
    /// page that only becomes part of the binder when the spread is saved.
    static func of(_ layout: BinderLayout, page: Int, firstLeft: Bool) -> (whole: BinderLayout, spread: Spread, added: Int) {
        var whole = layout, added = 0
        if whole.pages.isEmpty { BinderEngine.addPage(&whole); added += 1 }
        var s = BinderEngine.spread(of: page, count: whole.pages.count, firstLeft: firstLeft)
        if let l = s.left, s.right == nil {
            BinderEngine.addPage(&whole, columns: whole.pages[l].columns, rows: whole.pages[l].rows); added += 1
            s.right = whole.pages.count - 1
        }
        return (whole, s, added)
    }
}

/// Unsaved spreads, the latest first. Each is a file of its own, so writing one down never touches another.
struct SpreadDrafts {
    let folder: URL
    static var standard = SpreadDrafts(folder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Spreads"))

    func all() -> [SpreadDraft] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { f in (try? Data(contentsOf: f)).flatMap { try? JSONDecoder().decode(SpreadDraft.self, from: $0) } }.sorted { $0.changed > $1.changed }
    }
    func keep(_ d: SpreadDraft) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(d.isNew ? d : d.alone).write(to: file(d), options: .atomic)
    }
    func drop(_ d: SpreadDraft) { try? FileManager.default.removeItem(at: file(d)) }
    /// The binder is gone, and with it what was planned for it.
    func drop(binder: UUID) { for d in all() where d.binder == binder { drop(d) } }
    private func file(_ d: SpreadDraft) -> URL { folder.appendingPathComponent(d.id.uuidString + ".json") }

    /// The design that was begun on these pages, if they are still as they were then. `pages` are the ones the binder has;
    /// a facing page that the design added is not among them.
    func resume(_ binder: UUID, pages: [BinderPage]) -> SpreadDraft? {
        pages.isEmpty ? nil : all().first { d in d.binder == binder && Array(d.before.prefix(pages.count)) == pages }
    }
}
