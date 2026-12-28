import Foundation
import SwiftData

// Private, user-owned data. Every stored property has a default so later schema versions migrate.

enum CardCondition: String, CaseIterable, Codable, Identifiable {
    case nm = "NM", lp = "LP", mp = "MP", hp = "HP", damaged = "Damaged"
    var id: String { rawValue }
    var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    /// For a menu, as they are saved.
    static var choices: [(name: String, value: String)] { allCases.map { ($0.title, $0.rawValue) } }
}

/// Amounts you note down: what you paid for a copy, and the most you would pay for a card you want.
enum Money {
    /// The currency chosen in Settings.
    static var yours: String { UserDefaults.standard.string(forKey: "currency") ?? "USD" }
    static let usual = ["USD", "EUR", "GBP", "JPY", "CAD", "AUD", "CHF", "SEK", "NOK", "DKK", "PLN", "CZK", "NZD", "SGD", "HKD", "TWD", "KRW", "CNY", "THB", "IDR",
                        "MYR", "PHP", "INR", "MXN", "BRL"]
    /// What there is to choose from. A code typed in an older version stays, whatever it is.
    static func choices(with code: String) -> [String] { usual.contains(code) ? usual : usual + [code] }
    static func menu(with code: String) -> [(name: String, value: String)] { choices(with: code).map { (name($0), $0) } }
    /// "Euro (EUR)"
    static func name(_ code: String) -> String {
        code.isEmpty ? "None" : Locale.current.localizedString(forCurrencyCode: code).map { "\($0) (\(code))" } ?? code
    }

    /// The price in what someone typed: "12.50", "12,50", "1,234.50" and "1 234,50" alike. Nil when there is no number in it.
    static func typed(_ text: String, locale: Locale = .current) -> Double? {
        var digits = "", signs: [(sign: Character, after: Int)] = []
        for c in text {
            if c.unicodeScalars.first?.properties.numericType == .decimal, let n = c.wholeNumberValue { digits += "\(n)" }
            else if c == "." || c == "," { signs.append((c, digits.count)) }
        }
        guard !digits.isEmpty else { return nil }
        guard let last = signs.last else { return Double(digits) }
        let cents = digits.count - last.after, alike = signs.allSatisfy { $0.sign == last.sign }
        // The last sign stands before the cents, unless it only groups the thousands.
        let groups = alike && cents == 3 && (signs.count > 1 || String(last.sign) == locale.groupingSeparator)
        return groups ? Double(digits) : Double("0" + digits.prefix(last.after) + "." + digits.suffix(cents) + "0")
    }
    /// A price as it stands in a field where it can be changed.
    static func written(_ price: Double?, locale: Locale = .current) -> String {
        guard let price else { return "" }
        let f = NumberFormatter()
        f.locale = locale; f.numberStyle = .decimal; f.usesGroupingSeparator = false
        f.minimumFractionDigits = price == price.rounded() ? 0 : 2; f.maximumFractionDigits = 6
        return f.string(from: NSNumber(value: price)) ?? ""
    }
}

/// What was paid for some copies, all in one currency. A copy without a purchase date counts toward the total; only the chart needs the day.
struct Spending {
    struct Point: Identifiable { let id: Int; let date: Date; let total: Double }
    let total: Double
    let points: [Point]
    init(_ copies: [Holding]) {
        func paid(_ h: Holding) -> Double { (h.purchasePrice ?? 0) * Double(h.quantity) }
        total = copies.reduce(0) { $0 + paid($1) }
        var sum = 0.0
        points = copies.filter { $0.purchaseDate != nil }.sorted { ($0.purchaseDate ?? .distantPast) < ($1.purchaseDate ?? .distantPast) }.enumerated().map { i, h in
            sum += paid(h); return Point(id: i, date: h.purchaseDate ?? .distantPast, total: sum)
        }
    }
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
    var portfolioID: UUID? = nil          // nil = in none (since build 76)
    // The story of this copy, in your own words.
    var memory: String = ""
    var memoryDate: Date? = nil
    @Attribute(.externalStorage) var memoryPhoto: Data? = nil

    init(cardID: String, variantID: String?, condition: CardCondition = .nm, quantity: Int = 1) {
        self.cardID = cardID; self.variantID = variantID; self.conditionRaw = condition.rawValue; self.quantity = quantity
        self.currency = Money.yours
    }
    var condition: CardCondition { get { CardCondition(rawValue: conditionRaw) ?? .nm } set { conditionRaw = newValue.rawValue } }
    var targetKey: String { Self.key(cardID, variantID) }
    static func key(_ card: String, _ variant: String?) -> String { card + "#" + (variant ?? "?") }
    var hasMemory: Bool { !memory.isEmpty || memoryDate != nil || memoryPhoto != nil }
}

/// Copies kept together under a name of your own. A copy is in one portfolio or in none, and belongs to the collection either way.
@Model final class Portfolio {
    var id: UUID = UUID()
    var name: String = "Portfolio"
    var createdAt: Date = Date()
    init(name: String) { self.name = name }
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
        self.currency = Money.yours
    }
    init(artwork paintingID: String, language: String?, name: String, sampleCardID: String?) {
        self.kindRaw = WishTargetKind.artwork.rawValue; self.paintingID = paintingID; self.languageLimit = language
        self.displayName = name; self.cardID = sampleCardID
        self.currency = Money.yours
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
    /// The most wanted first, then the latest.
    static var order: [SortDescriptor<WishlistEntry>] { [SortDescriptor(\.priority), SortDescriptor(\.createdAt, order: .reverse)] }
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
    var coverRaw: String = ""             // Energy, the color of the cover; empty = the color of its first card
    var stickerRaw: String = ""           // CoverSticker; empty = none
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
    /// Holds cards of its own, in an order of its own. The others follow the catalog or your collection.
    var holdsCards: Bool { kind == .manual || kind == .masterSet }
    /// Cards in the order of their keys, which are read as text with numbers in it. Those without a key go last, equal ones stay as they are.
    static func sorted(_ ids: [String], by keys: [String: String]) -> [String] {
        ids.enumerated().sorted { a, b in
            switch (keys[a.element], keys[b.element]) {
            case let (x?, y?): let c = x.localizedStandardCompare(y); return c == .orderedSame ? a.offset < b.offset : c == .orderedAscending
            case (nil, nil): return a.offset < b.offset
            case (_, nil): return true
            case (nil, _): return false
            }
        }.map(\.element)
    }
}

extension String {
    /// This name, or with a number behind it if there is one like it already: "Trades 2".
    func free(among used: [String]) -> String { used.contains(self) ? (2...).lazy.map { "\(self) \($0)" }.first { !used.contains($0) }! : self }
    /// A typed name without the blanks around it, or another one if nothing was typed.
    func typed(or usual: String) -> String { let n = trimmingCharacters(in: .whitespacesAndNewlines); return n.isEmpty ? usual : n }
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
    static let models: [any PersistentModel.Type] = [Holding.self, WishlistEntry.self, Binder.self, UserList.self, ActivityEvent.self, UserProfile.self, ImageReport.self, ArtPick.self, Portfolio.self]
}
