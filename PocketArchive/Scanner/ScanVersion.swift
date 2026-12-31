import Foundation

/// Which version of a card was scanned.
enum ScanVersion {
    /// One of the finishes a card comes in, and the version of the card that has it.
    struct Choice: Identifiable {
        let kind: CardFinish.Kind
        var variant: CardVariant
        var id: CardFinish.Kind { kind }
    }
    struct Pick {
        let id: String?
        let ask: Bool
        /// How likely this finish is among those the card comes in; 0 when nothing was seen of it.
        let share: Double
    }
    /// How likely a finish must be, among those the card comes in, to be taken without asking.
    static let sure = 0.80
    /// How likely, for a card scanned before to be another copy of it in another finish and not the same one in other light.
    static let apart = 0.95

    /// The 1st Edition when its stamp was seen, else the version whose foil the pictures show, else the card's usual one.
    /// `ask`: the card comes in more than one finish and the pictures don't settle which this is.
    static func pick(_ all: [CardVariant], usual usualID: String?, firstEdition: Bool, finish: CardFinish?) -> Pick {
        let usual = all.first { $0.variantID == usualID } ?? all.first
        let first = all.filter { $0.edition?.hasPrefix("first_edition") == true }
        let rest = all.filter { $0.edition?.hasPrefix("first_edition") != true }
        let group = firstEdition && !first.isEmpty ? first : rest.contains { $0.variantID == usual?.variantID } ? rest : all
        let normal = (group.first { $0.variantID == usual?.variantID } ?? group.first { $0.finish == usual?.finish } ?? group.first)?.variantID
        guard let finish else { return Pick(id: normal, ask: false, share: 0) }
        let choices = Self.choices(group, usual: normal)
        guard choices.count > 1, let best = finish.best(of: Set(choices.map(\.kind))) else { return Pick(id: normal, ask: false, share: 0) }
        // Several patterns the model lumps together: it can't say which.
        let one = best.kind != .symbols || Set(group.filter { CardFinish.Kind(finish: $0.finish) == .symbols }.map(\.finish)).count < 2
        return Pick(id: choices.first { $0.kind == best.kind }?.variant.variantID, ask: best.share < sure || !one, share: best.share)
    }

    /// A version for every finish the card comes in: its usual one, or the first without a stamp.
    static func choices(_ all: [CardVariant], usual: String?) -> [Choice] {
        var out: [Choice] = []
        for v in all {
            guard let k = CardFinish.Kind(finish: v.finish) else { continue }
            guard let i = out.firstIndex(where: { $0.kind == k }) else { out.append(Choice(kind: k, variant: v)); continue }
            let old = out[i].variant
            if old.variantID != usual, v.variantID == usual || (old.stamp?.isEmpty == false && v.stamp?.isEmpty != false) { out[i].variant = v }
        }
        return out
    }
}
