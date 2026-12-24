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
}

/// The cards scanned so far. They wait here until they are added to the collection, also when the app is closed.
@Observable @MainActor
final class ScanBasket {
    private(set) var items: [ScanItem] = []        // newest first
    @ObservationIgnored private let folder: URL?   // nil: nothing is kept (tests)
    @ObservationIgnored private var photos: [UUID: UIImage] = [:]

    init(folder: URL?) {
        self.folder = folder
        if let folder, let d = try? Data(contentsOf: folder.appendingPathComponent("items.json")), let kept = try? JSONDecoder().decode([ScanItem].self, from: d) { items = kept }
    }
    static var defaultFolder: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Scans", isDirectory: true) }

    var count: Int { items.reduce(0) { $0 + $1.quantity } }
    var unchecked: [ScanItem] { items.filter { $0.check || $0.askVersion == true } }

    enum Taken: Equatable {
        case new(UUID)
        /// A second copy of a card already here.
        case copy(UUID)
        /// The same card seen again: not counted, the user can say it is another copy.
        case again(UUID)
        var id: UUID { switch self { case .new(let i), .copy(let i), .again(let i): i } }
    }

    /// Takes one recognised card. `another`: it is certainly not the copy that is already here.
    @discardableResult
    func take(_ r: CardReading, check: Bool, another: Bool, condition: CardCondition, photo: UIImage?, catalog: CatalogStore) -> Taken? {
        guard let id = r.matches.first(where: { catalog.card($0.cardID) != nil })?.cardID else { return nil }
        let version = ScanVersion.pick(catalog.variants(card: id), usual: catalog.card(id)?.defaultVariant, firstEdition: r.isFirstEdition, finish: r.finish)
        // Its normal and its reverse holo are two cards to a collector, once that is certain.
        let own = items.indices.filter { items[$0].cardID == id && items[$0].firstEdition == r.isFirstEdition }
        let same = own.first { items[$0].variantID == version.id }
            ?? (version.share < ScanVersion.apart ? own.first : own.first { items[$0].askVersion == true || items[$0].finish == nil })
        if let i = same {
            guard another else { return .again(items[i].id) }
            var item = items.remove(at: i)
            item.quantity += 1
            items.insert(item, at: 0); save()
            return .copy(item.id)
        }
        let item = ScanItem(cardID: id, variantID: version.id, condition: condition,
                            alternatives: r.matches.map(\.cardID).filter { $0 != id }, check: check, otherLanguage: r.otherLanguage, firstEdition: r.isFirstEdition,
                            finish: r.finish, askVersion: version.ask)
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
    func setCondition(_ c: CardCondition) { for i in items.indices { items[i].condition = c }; save() }
    func remove(_ id: UUID) { items.removeAll { $0.id == id }; drop([id]); save() }
    func removeAll() { let ids = items.map(\.id); items = []; drop(ids); save() }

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
            try? photo.jpegData(compressionQuality: 0.8)?.write(to: folder.appendingPathComponent("\(id.uuidString).jpg"))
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
}
