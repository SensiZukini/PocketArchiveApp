import Foundation

// A spread being designed. The binder itself isn't touched until you save: all of this is a copy of its two pages.

/// Where the cards for a spread come from.
enum SpreadSource: Codable, Hashable {
    case pages                      // the cards already there, arranged anew
    case seed                       // what the composer was opened with
    case collection, wishlist, picks
    case list(UUID)
    case art(ArtQuery)              // the whole catalog, by what an artwork shows and its colours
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
    var id: UUID                    // of the binder, or of the one that saving will make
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
    var key: String { "\(id) \(left ?? -1) \(right ?? -1)" }
    /// The pages as they were.
    var before: [BinderPage] { spread.pages.compactMap { whole.pages[safe: $0] } }
    var isChanged: Bool { state.layout.pages.map { $0.slots.map(\.ref) } != before.map { $0.slots.map(\.ref) } || state.layout.pages.map(\.capacity) != before.map(\.capacity) }

    /// The binder with this spread in it. Its other pages are taken as they are now, not as they were when the draft began.
    func saved(into now: BinderLayout) -> BinderLayout {
        var l = now
        while l.pages.count <= spread.pages.max() ?? 0, let next = whole.pages[safe: l.pages.count] { l.pages.append(next) }
        return BinderEngine.merge(l, spread: spread, pages: state.layout.pages)
    }

    /// The same draft on the binder as it is now, so the review shows what saving really changes.
    func onto(_ now: BinderLayout) -> (draft: SpreadDraft, added: Int) {
        var d = self
        d.whole = now
        while d.whole.pages.count <= spread.pages.max() ?? 0, let next = whole.pages[safe: d.whole.pages.count] { d.whole.pages.append(next) }
        return (d, d.whole.pages.count - now.pages.count)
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

/// Unsaved spreads, one for each pair of pages.
struct SpreadDrafts {
    let url: URL
    static var standard = SpreadDrafts(url: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("spread-drafts.json"))

    func all() -> [SpreadDraft] {
        guard let d = try? Data(contentsOf: url), let list = try? JSONDecoder().decode([SpreadDraft].self, from: d) else { return [] }
        return list.sorted { $0.changed > $1.changed }
    }
    func keep(_ d: SpreadDraft) { write([d] + all().filter { $0.id != d.id || $0.spread != d.spread }) }
    func drop(_ d: SpreadDraft) { write(all().filter { $0.id != d.id || $0.spread != d.spread }) }
    /// The binder is gone, and with it what was planned for it.
    func drop(binder id: UUID) { write(all().filter { $0.id != id }) }
    private func write(_ list: [SpreadDraft]) {
        if list.isEmpty { try? FileManager.default.removeItem(at: url); return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(Array(list.prefix(12))).write(to: url, options: .atomic)
    }
    /// A draft can only be taken up again while the pages it started from are still what is in the binder.
    /// `pages` are the ones the binder has; a facing page that the draft added is not among them.
    func resume(_ id: UUID, spread: Spread, pages: [BinderPage]) -> SpreadDraft? {
        all().first { d in d.id == id && d.spread == spread && Array(d.before.prefix(pages.count)) == pages }
    }
}
