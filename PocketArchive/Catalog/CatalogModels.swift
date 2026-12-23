import Foundation

enum CatalogLanguage: String, CaseIterable, Codable, Identifiable {
    case en, ja
    var id: String { rawValue }
    var label: String { self == .en ? "English" : "Japanese" }
    var short: String { self == .en ? "EN" : "JP" }
    var catalog: String { self == .en ? "english" : "japanese" }
}

/// Global EN / JP / EN + JP filter.
enum LanguageScope: String, CaseIterable, Codable, Identifiable {
    case en, ja, both
    var id: String { rawValue }
    var label: String { switch self { case .en: "EN"; case .ja: "JP"; case .both: "EN + JP" } }
    var languages: [CatalogLanguage] { switch self { case .en: [.en]; case .ja: [.ja]; case .both: [.en, .ja] } }
    func includes(_ l: CatalogLanguage) -> Bool { languages.contains(l) }
}

struct CardSet: Identifiable, Hashable {
    let id: String
    let language: CatalogLanguage
    let name: String
    let englishName: String
    let eraID: String?
    let eraName: String?
    let type: String?
    let printedTotal: Int?
    let cardCount: Int?
    let released: String
    let code: String?
}

extension CardSet {
    /// Short badge text when the set has no logo: its code ("BS", "SV2a"), else the initials of its English name.
    var monogram: String {
        if let code, !code.isEmpty { return String(code.prefix(5)) }
        let initials = englishName.split(separator: " ").compactMap { $0.first(where: \.isLetter) ?? $0.first }
        return String(initials.prefix(3)).uppercased()
    }
}

struct Era: Identifiable, Hashable {
    let id: String
    let name: String
    let language: CatalogLanguage
    let setCount: Int
}

struct Card: Identifiable, Hashable {
    let id: String              // canonical: "<catalog>/<set>/<card>"
    let setID: String
    let language: CatalogLanguage
    let name: String            // printed-language name
    let englishName: String     // from CardCorpus englishName (source-reviewed mapping)
    let number: String?
    let rarity: String?
    let cardType: String?
    let credit: String?
    let paintingID: String?
    let defaultVariant: String?
    let imageID: String?
    let imageVariant: String?
    let imageExact: Bool

    /// English first and largest; Japanese printed name beneath (for JA cards).
    var title: String { englishName.isEmpty ? name : englishName }
    var subtitle: String? { language == .ja && name != englishName ? name : nil }
}

struct CardVariant: Identifiable, Hashable {
    var id: String { cardID + "#" + variantID }
    let cardID: String
    let variantID: String
    let name: String
    let role: String?
    let finish: String?
    let edition: String?
    let stamp: String?
    let distribution: String?
    let tell: String?
    let imageID: String?
    let imageExact: Bool

    var finishLabel: String { (finish ?? "unspecified").asLabel }
    var editionLabel: String? { edition.map(\.asLabel) }
}

struct Species: Identifiable, Hashable {
    var id: Int { dex }
    let dex: Int
    let nameEN: String
    let nameJA: String
    let generation: Int?
    let category: String?
    let types: [String]
    let familyID: String?
    let evolvesFrom: Int?
    let heightDM: Int?
    let weightHG: Int?
    let artwork: String?
}

struct Artist: Identifiable, Hashable {
    let id: String
    let name: String
    let cardCount: Int
}

struct Gate: Identifiable, Hashable {
    var id: String { section }
    let section: String
    let enabled: Bool
    let reason: String
    let evidence: String
}

extension String {
    /// A catalog code as words: "reverse_holo" → "Reverse holo", "4th_print" → "4th print".
    var asLabel: String {
        let words = replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}
