import Foundation

/// A portfolio as pages know it: a value, so that none of them holds on to a record that may be gone.
struct PortfolioName: Identifiable, Hashable { let id: UUID; let name: String }

extension [PortfolioName] {
    /// Every portfolio, and none, for a menu.
    var choices: [(name: String, value: UUID?)] { [("None", nil)] + map { ($0.name, Optional($0.id)) } }
    /// The one new copies go into, unless it is gone by now.
    func chosen(_ stored: String) -> PortfolioName? { first { $0.id.uuidString == stored } }
    subscript(_ id: UUID?) -> PortfolioName? { id.flatMap { id in first { $0.id == id } } }
}

/// Pockets for cards you own.
enum OwnedPockets {
    /// One pocket for each card and version, by set and number.
    static func refs(_ copies: [(card: String, version: String?)], places: [String: String]) -> [PocketRef] {
        var seen = Set<String>()
        let refs = copies.map { PocketRef(kind: .printing, cardID: $0.card, variantID: $0.version) }.filter { seen.insert($0.key).inserted }
        return refs.map { (places[$0.cardID] ?? "9999 " + $0.cardID, $0.variantID ?? "", $0) }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
    }
    /// Those the binder has no pocket for yet. One for any version of a card, or for its artwork, is a pocket for this one too.
    static func missing(_ refs: [PocketRef], in l: BinderLayout, painting: (String) -> String?) -> [PocketRef] {
        let there = l.placedRefs + l.tray, keys = Set(there.map(\.key)), cards = Set(there.map(\.cardID))
        let any = Set(there.filter { $0.kind == .artwork || $0.variantID == nil }.map(\.cardID)), art = Set(there.compactMap { $0.kind == .artwork ? $0.paintingID : nil })
        return refs.filter { r in
            !keys.contains(r.key) && !any.contains(r.cardID) && !(r.variantID == nil && cards.contains(r.cardID)) && !(painting(r.cardID).map(art.contains) ?? false)
        }
    }
}
