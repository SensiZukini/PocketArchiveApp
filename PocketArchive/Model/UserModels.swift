import Foundation
import SwiftData

// Private, user-owned data. Every stored property has a default so later schema versions migrate.

enum CardCondition: String, CaseIterable, Codable, Identifiable {
    case nm = "NM", lp = "LP", mp = "MP", hp = "HP", damaged = "Damaged"
    var id: String { rawValue }
    var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}

@Model final class Holding {
    var id: UUID = UUID()
    var cardID: String = ""
    var variantID: String? = nil          // nil = needs a variant chosen (Quality Center)
    var conditionRaw: String = CardCondition.nm.rawValue
    var quantity: Int = 1
    var gradingCompany: String = ""
    var grade: String = ""
    var certNumber: String = ""
    var purchasePrice: Double? = nil
    var currency: String = "USD"
    var purchaseDate: Date? = nil
    var seller: String = ""
    var storageLocation: String = ""
    var notes: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init(cardID: String, variantID: String?, condition: CardCondition = .nm, quantity: Int = 1) {
        self.cardID = cardID; self.variantID = variantID; self.conditionRaw = condition.rawValue; self.quantity = quantity
    }
    var condition: CardCondition { get { CardCondition(rawValue: conditionRaw) ?? .nm } set { conditionRaw = newValue.rawValue } }
    var targetKey: String { cardID + "#" + (variantID ?? "?") }
}

enum WishTargetKind: String, Codable, CaseIterable { case printing, artwork }
enum WishState: String, Codable, CaseIterable { case wanted, fulfilled }

@Model final class WishlistEntry {
    var id: UUID = UUID()
    var kindRaw: String = WishTargetKind.printing.rawValue
    var cardID: String? = nil             // printing target
    var variantID: String? = nil          // optional exact variant
    var paintingID: String? = nil         // artwork target
    var languageLimit: String? = nil      // "en" / "ja" / nil = any
    var minConditionRaw: String = CardCondition.lp.rawValue
    var quantity: Int = 1
    var priority: Int = 2                 // 1 high ... 3 low
    var targetPrice: Double? = nil
    var currency: String = "USD"
    var notes: String = ""
    var stateRaw: String = WishState.wanted.rawValue
    var historyJSON: String = "[]"        // [{date, state, note}]
    var displayName: String = ""
    var createdAt: Date = Date()

    init(printing cardID: String, variantID: String?, name: String) {
        self.kindRaw = WishTargetKind.printing.rawValue; self.cardID = cardID; self.variantID = variantID; self.displayName = name
    }
    init(artwork paintingID: String, language: String?, name: String, sampleCardID: String?) {
        self.kindRaw = WishTargetKind.artwork.rawValue; self.paintingID = paintingID; self.languageLimit = language
        self.displayName = name; self.cardID = sampleCardID
    }
    var kind: WishTargetKind { WishTargetKind(rawValue: kindRaw) ?? .printing }
    var state: WishState { WishState(rawValue: stateRaw) ?? .wanted }
    var minCondition: CardCondition { get { CardCondition(rawValue: minConditionRaw) ?? .lp } set { minConditionRaw = newValue.rawValue } }

    struct HistoryItem: Codable, Hashable { let date: Date; let state: String; let note: String }
    var history: [HistoryItem] { (try? JSONDecoder().decode([HistoryItem].self, from: Data(historyJSON.utf8))) ?? [] }
    func setState(_ s: WishState, note: String) {
        var h = history; h.append(HistoryItem(date: Date(), state: s.rawValue, note: note))
        historyJSON = String(data: (try? JSONEncoder().encode(h)) ?? Data("[]".utf8), encoding: .utf8) ?? "[]"
        stateRaw = s.rawValue
    }
}

@Model final class Binder {
    var id: UUID = UUID()
    var name: String = "Binder"
    var modeRaw: String = BinderMode.custom.rawValue
    var representativeRaw: String = RepresentativePreference.ownedFirst.rawValue
    var includeWorldChampionship: Bool = false
    var includeJumbo: Bool = false
    var includeErrors: Bool = false
    var sourceJSON: String = ""           // BinderSource, for "check for new cards"
    var layoutData: Data = Data()         // encoded BinderLayout (pages + tray)
    var firstPageLeft: Bool = false       // false: page 1 faces the inside of the cover, pages 2 and 3 lie side by side
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    init(name: String, mode: BinderMode) { self.name = name; self.modeRaw = mode.rawValue }
    var mode: BinderMode { get { BinderMode(rawValue: modeRaw) ?? .custom } set { modeRaw = newValue.rawValue } }
    var representative: RepresentativePreference {
        get { RepresentativePreference(rawValue: representativeRaw) ?? .ownedFirst } set { representativeRaw = newValue.rawValue }
    }
    var layout: BinderLayout {
        get { LayoutMemory.layout(layoutData, of: id) }
        set {
            let data = (try? JSONEncoder().encode(newValue)) ?? Data()
            LayoutMemory.keep(newValue, data, of: id)
            layoutData = data; updatedAt = Date()
        }
    }
    var source: BinderSource? {
        get { try? JSONDecoder().decode(BinderSource.self, from: Data(sourceJSON.utf8)) }
        set { sourceJSON = newValue.flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) } ?? "" }
    }
}

enum ListKind: String, Codable, CaseIterable { case manual, species, illustrator, language, masterSet }

@Model final class UserList {
    var id: UUID = UUID()
    var name: String = "List"
    var kindRaw: String = ListKind.manual.rawValue
    var parameter: String = ""            // dex / artist id / language
    var cardIDs: [String] = []            // manual lists
    var createdAt: Date = Date()
    init(name: String, kind: ListKind, parameter: String = "") { self.name = name; self.kindRaw = kind.rawValue; self.parameter = parameter }
    var kind: ListKind { ListKind(rawValue: kindRaw) ?? .manual }
}

@Model final class ActivityEvent {
    var id: UUID = UUID()
    var date: Date = Date()
    var kind: String = ""
    var summary: String = ""
    var cardID: String? = nil
    init(kind: String, summary: String, cardID: String? = nil) { self.kind = kind; self.summary = summary; self.cardID = cardID }
}

@Model final class UserProfile {
    var id: UUID = UUID()
    var name: String = ""
    var bio: String = ""
    @Attribute(.externalStorage) var avatarData: Data? = nil
    @Attribute(.externalStorage) var bannerData: Data? = nil
    var preferredLanguage: String = LanguageScope.both.rawValue
    init() {}
}

@Model final class ImageReport {
    var id: UUID = UUID()
    var cardID: String = ""
    var variantID: String? = nil
    var imageID: String? = nil
    var reason: String = ""
    var date: Date = Date()
    init(cardID: String, variantID: String?, imageID: String?, reason: String) {
        self.cardID = cardID; self.variantID = variantID; self.imageID = imageID; self.reason = reason
    }
}

enum ArtPickState: String, Codable, CaseIterable { case saved, skipped }

/// An artwork you decided about, blind or while browsing. One record per artwork, whichever of its printings was on screen.
@Model final class ArtPick {
    var id: UUID = UUID()
    var artKey: String = ""               // CatalogStore.artKey
    var cardID: String = ""               // the printing that stood for it
    var stateRaw: String = ArtPickState.saved.rawValue
    var blind: Bool = false               // chosen without knowing the card
    var revealedAt: Date? = nil           // nil while the card behind a blind pick is still a secret
    var decidedAt: Date = Date()

    init(artKey: String, cardID: String, state: ArtPickState, blind: Bool) {
        self.artKey = artKey; self.cardID = cardID; self.stateRaw = state.rawValue; self.blind = blind
        self.revealedAt = blind ? nil : Date()
    }
    var state: ArtPickState { get { ArtPickState(rawValue: stateRaw) ?? .saved } set { stateRaw = newValue.rawValue; decidedAt = Date() } }
    var isSecret: Bool { revealedAt == nil }
}

enum UserSchema {
    static let models: [any PersistentModel.Type] = [Holding.self, WishlistEntry.self, Binder.self, UserList.self, ActivityEvent.self, UserProfile.self, ImageReport.self, ArtPick.self]
}
