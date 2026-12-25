import Foundation

// A binder is an arrangement only: pockets point at printings or artworks and never
// create or delete collection items. All edits go through BinderEngine (pure, unit-tested).

enum BinderMode: String, Codable, CaseIterable, Identifiable {
    case artwork, printing, custom
    var id: String { rawValue }
    var title: String { switch self { case .artwork: "Unique Artwork"; case .printing: "Every Printing"; case .custom: "Custom" } }
}

enum RepresentativePreference: String, Codable, CaseIterable, Identifiable {
    case japanese, english, ownedFirst
    var id: String { rawValue }
    var title: String { switch self { case .japanese: "Japanese"; case .english: "English"; case .ownedFirst: "Owned printing first" } }
}

struct PocketRef: Codable, Hashable {
    enum Kind: String, Codable { case printing, artwork }
    var kind: Kind
    var cardID: String              // printing, or the artwork's representative printing
    var variantID: String? = nil    // printing mode: exact documented variant
    var paintingID: String? = nil   // artwork mode

    var key: String { kind == .artwork ? "art:" + (paintingID ?? cardID) : "print:" + cardID + "#" + (variantID ?? "") }
}

struct PocketSlot: Codable, Hashable, Identifiable {
    var id = UUID()
    var ref: PocketRef? = nil
    var locked = false
}

struct BinderPage: Codable, Hashable, Identifiable {
    var id = UUID()
    var name: String
    var columns: Int
    var rows: Int
    var slots: [PocketSlot]

    init(name: String, columns: Int, rows: Int) {
        self.name = name
        self.columns = min(max(columns, 1), 4); self.rows = min(max(rows, 1), 4)
        slots = (0..<(self.columns * self.rows)).map { _ in PocketSlot() }
    }
    var capacity: Int { columns * rows }
    /// The app named it, after its place at the time.
    var isNumbered: Bool { name.hasPrefix("Page ") && name.count > 5 && name.dropFirst(5).allSatisfy(\.isNumber) }
    /// What it is called: the name you gave it, or else the number of its place.
    func title(at place: Int) -> String { isNumbered ? "Page \(place + 1)" : name }
}

struct BinderLayout: Codable, Hashable {
    var pages: [BinderPage] = []
    var tray: [PocketRef] = []      // Unplaced: nothing is ever silently deleted

    var placedRefs: [PocketRef] { pages.flatMap { $0.slots.compactMap(\.ref) } }
    var pocketCount: Int { pages.reduce(0) { $0 + $1.capacity } }

    func title(_ page: Int) -> String { pages[safe: page]?.title(at: page) ?? "Page \(page + 1)" }
}

struct BinderSource: Codable, Hashable {
    enum Kind: String, Codable { case species, artist, set, painting, wishlist, cards }
    var kind: Kind
    var parameter: String
    var languages: [String]
}

struct SlotAddress: Hashable, Codable { var page: Int; var slot: Int }

enum PlaceMode: String, CaseIterable, Identifiable { case swap, insertShift; var id: String { rawValue }
    var title: String { self == .swap ? "Swap" : "Insert and shift" } }

struct ModeChangePreview: Equatable {
    let beforePockets: Int
    let afterPockets: Int
    let toTray: Int
    let added: Int
    let lockedKept: Int
}

enum BinderEngine {
    static let layouts: [(Int, Int)] = (1...4).flatMap { c in (1...4).map { r in (c, r) } }   // 16 layouts

    // MARK: Pages
    /// A new page has as many pockets as the one before it, unless they are given.
    static func addPage(_ l: inout BinderLayout, columns: Int? = nil, rows: Int? = nil, at index: Int? = nil) {
        let i = min(index ?? l.pages.count, l.pages.count), like = l.pages[safe: max(i - 1, 0)]
        l.pages.insert(BinderPage(name: "Page \(l.pages.count + 1)", columns: columns ?? like?.columns ?? 3, rows: rows ?? like?.rows ?? 3), at: i)
    }

    static func duplicatePage(_ l: inout BinderLayout, _ i: Int) {
        guard l.pages.indices.contains(i) else { return }
        var copy = l.pages[i]; copy.id = UUID()
        if !copy.isNumbered { copy.name += " copy" }
        copy.slots = copy.slots.map { PocketSlot(ref: $0.ref, locked: $0.locked) }
        l.pages.insert(copy, at: i + 1)
    }

    /// Deleting a page sends its cards to the tray.
    static func deletePage(_ l: inout BinderLayout, _ i: Int) {
        guard l.pages.indices.contains(i) else { return }
        l.tray += l.pages[i].slots.compactMap(\.ref)
        l.pages.remove(at: i)
    }

    static func movePage(_ l: inout BinderLayout, from: Int, to: Int) {
        guard l.pages.indices.contains(from), to >= 0, to < l.pages.count else { return }
        let p = l.pages.remove(at: from); l.pages.insert(p, at: to)
    }

    static func renamePage(_ l: inout BinderLayout, _ i: Int, _ name: String) {
        guard l.pages.indices.contains(i) else { return }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        l.pages[i].name = name.isEmpty ? "Page \(i + 1)" : name
    }

    /// Changing a page's grid keeps pockets in reading order; overflow goes to the tray.
    static func setLayout(_ l: inout BinderLayout, page i: Int, columns: Int, rows: Int) {
        guard l.pages.indices.contains(i) else { return }
        let old = l.pages[i].slots
        var p = BinderPage(name: l.pages[i].name, columns: columns, rows: rows); p.id = l.pages[i].id
        for (k, s) in old.enumerated() {
            if k < p.capacity { p.slots[k] = s } else if let r = s.ref { l.tray.append(r) }
        }
        l.pages[i] = p
    }

    // MARK: Pockets
    static func slot(_ l: BinderLayout, _ a: SlotAddress) -> PocketSlot? {
        guard l.pages.indices.contains(a.page), l.pages[a.page].slots.indices.contains(a.slot) else { return nil }
        return l.pages[a.page].slots[a.slot]
    }

    static func toggleLock(_ l: inout BinderLayout, _ a: SlotAddress) {
        guard slot(l, a) != nil else { return }
        l.pages[a.page].slots[a.slot].locked.toggle()
    }

    /// Removes the card from the binder only. The collection is never touched.
    static func remove(_ l: inout BinderLayout, _ a: SlotAddress) {
        guard let s = slot(l, a), !s.locked else { return }
        l.pages[a.page].slots[a.slot].ref = nil
    }

    /// Flat list of addresses in reading order across all pages.
    static func addresses(_ l: BinderLayout) -> [SlotAddress] {
        l.pages.indices.flatMap { p in l.pages[p].slots.indices.map { SlotAddress(page: p, slot: $0) } }
    }

    /// Place a ref (from the tray, picker, or another pocket) at `to`.
    /// swap: exchanges with the occupant. insertShift: pushes later unlocked pockets forward;
    /// whatever falls off the end goes to the tray. Locked pockets never move.
    @discardableResult
    static func place(_ l: inout BinderLayout, ref: PocketRef, at to: SlotAddress, mode: PlaceMode, from: SlotAddress? = nil) -> Bool {
        guard let target = slot(l, to), !target.locked else { return false }
        if let f = from {
            guard let src = slot(l, f), !src.locked, src.ref == ref else { return false }
            if f == to { return true }
        }
        switch mode {
        case .swap:
            let displaced = target.ref
            l.pages[to.page].slots[to.slot].ref = ref
            if let f = from { l.pages[f.page].slots[f.slot].ref = displaced }
            else if let d = displaced { l.tray.append(d) }
        case .insertShift:
            if let f = from { l.pages[f.page].slots[f.slot].ref = nil }
            let all = addresses(l)
            guard let start = all.firstIndex(of: to) else { return false }
            var carry: PocketRef? = ref
            for a in all[start...] where carry != nil {
                if l.pages[a.page].slots[a.slot].locked { continue }
                let existing = l.pages[a.page].slots[a.slot].ref
                l.pages[a.page].slots[a.slot].ref = carry
                carry = existing
            }
            if let c = carry { l.tray.append(c) }
        }
        return true
    }

    static func placeFromTray(_ l: inout BinderLayout, trayIndex: Int, at to: SlotAddress, mode: PlaceMode) {
        guard l.tray.indices.contains(trayIndex) else { return }
        let ref = l.tray[trayIndex]
        var copy = l
        copy.tray.remove(at: trayIndex)
        if place(&copy, ref: ref, at: to, mode: mode) { l = copy }
    }

    /// "Move to…" another page: first free unlocked pocket there, else the tray.
    static func move(_ l: inout BinderLayout, from: SlotAddress, toPage p: Int) {
        guard let s = slot(l, from), let ref = s.ref, !s.locked, l.pages.indices.contains(p) else { return }
        l.pages[from.page].slots[from.slot].ref = nil
        if let k = l.pages[p].slots.firstIndex(where: { $0.ref == nil && !$0.locked }) { l.pages[p].slots[k].ref = ref }
        else { l.tray.append(ref) }
    }

    // MARK: Filling and mode changes
    static func build(refs: [PocketRef], columns: Int? = nil, rows: Int? = nil) -> BinderLayout {
        var l = BinderLayout()
        fill(&l, refs: refs, columns: columns, rows: rows)
        return l
    }

    /// Puts one card into the first free pocket, on a new page if there is none, and tells where that is.
    static func add(_ ref: PocketRef, to l: inout BinderLayout) -> SlotAddress {
        func free() -> SlotAddress? { addresses(l).first { a in slot(l, a).map { $0.ref == nil && !$0.locked } == true } }
        let a = free() ?? { addPage(&l); return SlotAddress(page: l.pages.count - 1, slot: 0) }()
        l.pages[a.page].slots[a.slot].ref = ref
        return a
    }

    /// Puts refs into empty unlocked pockets in order, adding pages as needed.
    static func fill(_ l: inout BinderLayout, refs: [PocketRef], columns: Int? = nil, rows: Int? = nil) {
        var queue = refs[...]
        for a in addresses(l) where !queue.isEmpty {
            let s = l.pages[a.page].slots[a.slot]
            if s.ref == nil && !s.locked { l.pages[a.page].slots[a.slot].ref = queue.removeFirst() }
        }
        while !queue.isEmpty {
            addPage(&l, columns: columns, rows: rows)
            let i = l.pages.count - 1
            for k in l.pages[i].slots.indices where !queue.isEmpty { l.pages[i].slots[k].ref = queue.removeFirst() }
        }
    }

    /// Re-targets the binder to `targets`: refs no longer wanted go to the tray (locked pockets stay),
    /// kept refs stay where they are, new refs fill free pockets. Returns the new layout and a preview.
    static func retarget(_ l: BinderLayout, to targets: [PocketRef], columns: Int? = nil, rows: Int? = nil) -> (BinderLayout, ModeChangePreview) {
        var out = l
        let wanted = Set(targets.map(\.key))
        var present = Set<String>()
        var toTray = 0, lockedKept = 0
        for a in addresses(out) {
            let s = out.pages[a.page].slots[a.slot]
            guard let r = s.ref else { continue }
            if s.locked { lockedKept += 1; present.insert(r.key); continue }
            if wanted.contains(r.key) && !present.contains(r.key) { present.insert(r.key) }
            else { out.tray.append(r); out.pages[a.page].slots[a.slot].ref = nil; toTray += 1 }
        }
        let new = targets.filter { !present.contains($0.key) }
        fill(&out, refs: new, columns: columns, rows: rows)
        return (out, ModeChangePreview(beforePockets: l.placedRefs.count, afterPockets: out.placedRefs.count,
                                       toTray: toTray, added: new.count, lockedKept: lockedKept))
    }

    /// Sorts unlocked pockets by a key; locked pockets keep their place. Cards with the same key stay in the order they are in.
    static func sort(_ l: inout BinderLayout, by key: (PocketRef) -> String) {
        let all = addresses(l).filter { !l.pages[$0.page].slots[$0.slot].locked }
        let refs = all.compactMap { l.pages[$0.page].slots[$0.slot].ref }.enumerated().map { (key: key($0.element), n: $0.offset, ref: $0.element) }
            .sorted { ($0.key, $0.n) < ($1.key, $1.n) }.map(\.ref)
        for (i, a) in all.enumerated() { l.pages[a.page].slots[a.slot].ref = i < refs.count ? refs[i] : nil }
    }
}

/// Undo/redo over snapshots.
struct History<State> {
    private(set) var past: [State] = []
    private(set) var future: [State] = []
    mutating func record(_ l: State) { past.append(l); if past.count > 100 { past.removeFirst() }; future.removeAll() }
    mutating func undo(_ current: State) -> State? {
        guard let prev = past.popLast() else { return nil }; future.append(current); return prev
    }
    mutating func redo(_ current: State) -> State? {
        guard let next = future.popLast() else { return nil }; past.append(current); return next
    }
    var canUndo: Bool { !past.isEmpty }
    var canRedo: Bool { !future.isEmpty }
}
typealias UndoHistory = History<BinderLayout>

extension Array { subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil } }

/// Reading a binder of 100 pages takes several milliseconds, and screens ask for the pages each time they redraw.
/// This remembers what was last read of each binder. It counts only as long as the stored data is the same.
enum LayoutMemory {
    private static let lock = NSLock()
    private static var last: [UUID: (data: Data, layout: BinderLayout)] = [:]

    static func layout(_ data: Data, of id: UUID) -> BinderLayout {
        lock.lock(); defer { lock.unlock() }
        if let l = last[id], l.data == data { return l.layout }
        guard let read = try? JSONDecoder().decode(BinderLayout.self, from: data) else { return BinderLayout() }
        put(read, data, id)
        return read
    }
    static func keep(_ layout: BinderLayout, _ data: Data, of id: UUID) {
        lock.lock(); defer { lock.unlock() }
        put(layout, data, id)
    }
    private static func put(_ layout: BinderLayout, _ data: Data, _ id: UUID) {
        if last.count >= 40 && last[id] == nil { last.removeAll() }
        last[id] = (data, layout)
    }
}
