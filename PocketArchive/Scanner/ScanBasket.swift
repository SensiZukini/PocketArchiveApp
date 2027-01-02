import Foundation
import Observation
import UIKit

/// One scanned card, not yet in the collection.
struct ScanItem: Identifiable, Codable, Hashable {
    var id = UUID()
    var cardID: String
    var variantID: String?
    var condition = CardCondition.nm
    var quantity = 1
    /// Other cards it could be, likeliest first.
    var alternatives: [String] = []
    /// The scanner wasn't certain: the user should have a look.
    var check = false
    /// The language it seems to be printed in, when that is neither English nor Japanese ("it").
    var otherLanguage: String?
    var firstEdition = false
    /// Where it shone when the camera saw it.
    var finish: CardFinish?
    /// Which of the card's versions it is couldn't be told: the user should say.
    var askVersion: Bool?
    /// The user chose the version, so the scanner leaves it alone.
    var versionChosen: Bool?
    /// The binder it was scanned for; nil: the collection.
    var binder: UUID?
    /// Where its copies lay on the binder pages held in front of the camera, by copy.
    var spots: [Int: ScanSpot]?
    /// The pockets the user chose, by copy.
    var pockets: [Int: ScanPocket]?
    /// Copies that get a pocket of their own although the binder has the card already.
    var another: Set<Int>?

    /// Whether another copy of this card says the same: its version, condition and language, and nobody has to look at either.
    func records(asMuchAs o: ScanItem) -> Bool {
        func settled(_ i: ScanItem) -> Bool { !i.check && i.askVersion != true }
        return settled(self) && settled(o) && variantID == o.variantID && condition == o.condition && otherLanguage == o.otherLanguage
    }
}

/// The cards scanned so far. They wait here until they are added to the collection or placed in a binder, also when the app
/// is closed. Cards for the collection and for each binder are kept apart.
@Observable @MainActor
final class ScanBasket {
    private(set) var items: [ScanItem] = []        // newest first
    /// The binder the next cards go into; nil: the collection.
    var target: ScanTarget? { didSet { if target != oldValue { saveTarget() } } }
    @ObservationIgnored private let folder: URL?   // nil: nothing is kept (tests)
    @ObservationIgnored private var photos: [UUID: UIImage] = [:]

    init(folder: URL?) {
        self.folder = folder
        if let folder, let d = try? Data(contentsOf: folder.appendingPathComponent("items.json")), let kept = try? JSONDecoder().decode([ScanItem].self, from: d) { items = kept }
        if let folder, let d = try? Data(contentsOf: folder.appendingPathComponent("target.json")) { target = try? JSONDecoder().decode(ScanTarget.self, from: d) }
    }
    static var defaultFolder: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Scans", isDirectory: true) }

    /// The cards for where scans go now, newest first.
    var current: [ScanItem] { items.filter { $0.binder == target?.binder } }
    /// Every card waiting, wherever it is meant to go.
    var count: Int { items.reduce(0) { $0 + $1.quantity } }
    var currentCount: Int { count(for: target?.binder) }
    func count(for binder: UUID?) -> Int { items.reduce(0) { $0 + ($1.binder == binder ? $1.quantity : 0) } }
    var unchecked: [ScanItem] { current.filter { $0.check || $0.askVersion == true } }

    enum Taken: Equatable {
        case new(UUID)
        /// A second copy of a card already here.
        case copy(UUID)
        /// The same card seen again: not counted, the user can say it is another copy.
        case again(UUID)
        var id: UUID { switch self { case .new(let i), .copy(let i), .again(let i): i } }
    }

    /// Takes one recognized card. `another`: it is certainly not the copy that is already here.
    @discardableResult
    func take(_ r: CardReading, check: Bool, another: Bool, condition: CardCondition, photo: UIImage?, catalog: CatalogStore) -> Taken? {
        guard let id = r.matches.first(where: { catalog.card($0.cardID) != nil })?.cardID else { return nil }
        let version = ScanVersion.pick(catalog.variants(card: id), usual: catalog.card(id)?.defaultVariant, firstEdition: r.isFirstEdition, finish: r.finish)
        // Its normal and its reverse holo are two cards to a collector, once that is certain.
        let own = items.indices.filter { items[$0].cardID == id && items[$0].firstEdition == r.isFirstEdition && items[$0].binder == target?.binder }
        let same = own.first { items[$0].variantID == version.id }
            ?? (version.share < ScanVersion.apart ? own.first : own.first { items[$0].askVersion == true || items[$0].finish == nil })
        if let i = same, !another { return .again(items[i].id) }
        let item = ScanItem(cardID: id, variantID: version.id, condition: condition,
                            alternatives: r.matches.map(\.cardID).filter { $0 != id }, check: check, otherLanguage: r.otherLanguage, firstEdition: r.isFirstEdition,
                            finish: r.finish, askVersion: version.ask, binder: target?.binder)
        // Two copies share a line only when the same would be recorded for both.
        if let i = own.first(where: { items[$0].records(asMuchAs: item) }) {
            var both = items.remove(at: i)
            both.quantity += 1
            items.insert(both, at: 0); save()
            return .copy(both.id)
        }
        items.insert(item, at: 0)
        if let photo { keep(photo, for: item.id) }
        save()
        return .new(item.id)
    }

    /// Another look at the foil of a card taken a moment ago. A version the user chose stays.
    func look(_ id: UUID, _ finish: CardFinish, catalog: CatalogStore) {
        guard let i = items.firstIndex(where: { $0.id == id }), items[i].versionChosen != true else { return }
        var item = items[i]
        if item.finish == nil { item.finish = finish } else { item.finish?.add(finish) }
        decideVersion(&item, catalog)
        items[i] = item; save()
    }
    private func decideVersion(_ item: inout ScanItem, _ catalog: CatalogStore) {
        let v = ScanVersion.pick(catalog.variants(card: item.cardID), usual: catalog.card(item.cardID)?.defaultVariant, firstEdition: item.firstEdition, finish: item.finish)
        item.variantID = v.id; item.askVersion = v.ask
    }
    func chooseVersion(_ variantID: String?, for id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].variantID = variantID; items[i].askVersion = false; items[i].versionChosen = true
        save()
    }

    func update(_ item: ScanItem) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[i] = item; save()
    }
    func setCondition(_ c: CardCondition) { for i in items.indices where items[i].binder == target?.binder { items[i].condition = c }; save() }
    func remove(_ id: UUID) { items.removeAll { $0.id == id }; drop([id]); save() }
    func removeAll() { let ids = items.map(\.id); items = []; drop(ids); save() }

    /// Cards that were taken out, with their photos, so they can come back.
    struct Taking { let items: [(at: Int, item: ScanItem)]; let photos: [UUID: UIImage] }
    /// Takes out everything for where scans go now.
    @discardableResult
    func takeCurrent() -> Taking {
        takeOut(Set(current.map(\.id)))
    }
    @discardableResult
    func takeOut(_ ids: Set<UUID>) -> Taking {
        let out = items.enumerated().filter { ids.contains($0.element.id) }.map { (at: $0.offset, item: $0.element) }
        var pictures: [UUID: UIImage] = [:]
        for (_, i) in out { pictures[i.id] = photo(i.id) }
        items.removeAll { ids.contains($0.id) }; drop(out.map(\.item.id)); save()
        return Taking(items: out, photos: pictures)
    }
    func putBack(_ t: Taking) {
        for (at, i) in t.items { items.insert(i, at: min(at, items.count)) }
        for (id, p) in t.photos { keep(p, for: id) }
        save()
    }

    /// Scans go somewhere else from now on, and the ones already waiting come along if `taking`.
    func aim(at new: ScanTarget?, taking: Bool = false) {
        if taking { for i in items.indices where items[i].binder == target?.binder { items[i].binder = new?.binder; items[i].pockets = nil; items[i].another = nil }; save() }
        target = new
    }
    /// Back to where cards are waiting, the newest first; with none anywhere, scans go to the collection.
    func resume() {
        guard current.isEmpty else { return }
        target = items.first?.binder.map { ScanTarget(binder: $0) }
    }
    /// Cards meant for a binder that is gone wait for the collection.
    func keep(binders: Set<UUID>) {
        var changed = false
        for i in items.indices { if let b = items[i].binder, !binders.contains(b) { items[i].binder = nil; items[i].pockets = nil; items[i].spots = nil; changed = true } }
        if changed { save() }
        if let t = target, !binders.contains(t.binder) { target = nil }
    }
    /// Where a card lies on the page in front of the camera.
    func lay(_ c: ScanPlan.Copy, _ spot: ScanSpot) {
        guard let i = items.firstIndex(where: { $0.id == c.item }), items[i].spots?[c.number] != spot else { return }
        items[i].spots = (items[i].spots ?? [:]).merging([c.number: spot]) { $1 }; save()
    }
    /// Two views turned out to be of the same page.
    func join(_ shot: Int, into old: Int) {
        for i in items.indices { for (n, s) in items[i].spots ?? [:] where s.shot == shot { items[i].spots?[n]?.shot = old } }
        save()
    }
    var nextShot: Int { (items.flatMap { ($0.spots ?? [:]).values.map(\.shot) }.max() ?? -1) + 1 }

    // MARK: Pockets

    /// The user picks the pocket for one copy; nil lets the app find one again.
    func choose(_ pocket: ScanPocket?, for c: ScanPlan.Copy) {
        guard let i = items.firstIndex(where: { $0.id == c.item }) else { return }
        // A pocket holds one card: whoever was meant for it finds another.
        if let pocket { for j in items.indices where items[j].binder == items[i].binder { for (n, p) in items[j].pockets ?? [:] where p == pocket { items[j].pockets?[n] = nil } } }
        items[i].pockets = items[i].pockets ?? [:]; items[i].pockets?[c.number] = pocket
        save()
    }
    /// Whether a copy gets a pocket of its own, or shares the one the binder already has for the card.
    func setAnother(_ on: Bool, for c: ScanPlan.Copy) {
        guard let i = items.firstIndex(where: { $0.id == c.item }) else { return }
        var a = items[i].another ?? []; if on { a.insert(c.number) } else { a.remove(c.number); items[i].pockets?[c.number] = nil }
        items[i].another = a; save()
    }
    /// Takes away one copy, and with the last one the scan.
    func remove(_ c: ScanPlan.Copy) {
        guard let i = items.firstIndex(where: { $0.id == c.item }) else { return }
        guard items[i].quantity > 1 else { remove(c.item); return }
        func without<T>(_ d: [Int: T]?) -> [Int: T]? {
            d.map { Dictionary(uniqueKeysWithValues: $0.compactMap { n, v in n == c.number ? nil : (n > c.number ? n - 1 : n, v) }) }
        }
        items[i].spots = without(items[i].spots); items[i].pockets = without(items[i].pockets)
        items[i].another = items[i].another.map { Set($0.compactMap { $0 == c.number ? nil : $0 > c.number ? $0 - 1 : $0 }) }
        items[i].quantity -= 1; save()
    }

    /// The user says which card it is.
    func choose(_ cardID: String, version: String? = nil, for id: UUID, catalog: CatalogStore) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        if items[i].cardID != cardID {
            items[i].alternatives = [items[i].cardID] + items[i].alternatives.filter { $0 != cardID }
            items[i].cardID = cardID
            items[i].versionChosen = nil
            decideVersion(&items[i], catalog)
        } else { items[i].versionChosen = true; items[i].askVersion = false }   // looked at and found right
        if let version { items[i].variantID = version; items[i].versionChosen = true; items[i].askVersion = false }
        items[i].check = false
        save()
    }

    // MARK: Photos of the scanned cards, for comparing in the review

    func photo(_ id: UUID) -> UIImage? {
        if let p = photos[id] { return p }
        guard let folder, let p = UIImage(contentsOfFile: folder.appendingPathComponent("\(id.uuidString).jpg").path) else { return nil }
        photos[id] = p
        return p
    }
    private func keep(_ photo: UIImage, for id: UUID) {
        photos[id] = photo
        guard let folder else { return }
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? photo.jpegData(compressionQuality: 0.8)?.write(to: folder.appendingPathComponent("\(id.uuidString).jpg"), options: .atomic)   // whole or not at all
        }
    }
    private func drop(_ ids: [UUID]) {
        for id in ids {
            photos[id] = nil
            if let folder { try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(id.uuidString).jpg")) }
        }
    }
    private func save() {
        guard let folder, let d = try? JSONEncoder().encode(items) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? d.write(to: folder.appendingPathComponent("items.json"), options: .atomic)
    }
    private func saveTarget() {
        guard let folder else { return }
        let file = folder.appendingPathComponent("target.json")
        guard let target, let d = try? JSONEncoder().encode(target) else { try? FileManager.default.removeItem(at: file); return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? d.write(to: file, options: .atomic)
    }
}
