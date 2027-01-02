// Based on the CardCorpus Scanner, Copyright 2026 The CardCorpus Authors, Apache License 2.0 (Resources/Licenses/Apache-2.0.txt).
// Changed for Pocket Archive: rewritten in Swift, to run on an iPhone.

import Foundation

/// A card the photo may show, with how alike the pictures are (cosine of the fingerprints).
struct ScanCandidate: Hashable, Identifiable {
    let print: Int            // line in ScanIndex.prints
    let id: String            // the catalog's card id
    let similarity: Double
}

/// How far a match can be trusted.
enum ScanQuality: String {
    case sure
    /// The card is right; which printing of it is not certain.
    case printingUnclear = "printing_unclear"
    case unsure
    case back
}

/// Stage 7: the candidates in the order everything read off the card supports. Similarity decides, and the number, the
/// other cards on the page, the print picker and the release dates tip it between lookalikes.
enum ScanFusion {
    struct Evidence { var num = 0.0, code = 0.0, set = 0.0, twin = 0.0, pick = 0.0, numfit = 0.0, prior = 0.0 }

    static let sureSimilarity = 0.88, sureMargin = 0.06, sureLead = 0.15, decidedLead = 0.05

    static func evidence(_ c: [ScanCandidate], index: ScanIndex, read: NumberReader.Read?, fit: [String: Double], pick: [Int: Double]?, page: [String: Int], own: String?) -> [Evidence] {
        let s = index.settings, p = c.map { index.prints[$0.print] }
        let votes = read?.votes ?? 0
        let nd = read.flatMap { r in r.n.flatMap { n in r.d.map { (n, $0) } } }
        let fold = { (t: String) in String(t.uppercased().unicodeScalars.filter { ("0"..."9").contains($0) || ("A"..."Z").contains($0) }) }
        let bestPick = pick?.values.max() ?? 0
        let printed = p.map { NumberReader.printed($0.number) }
        let fits = printed.compactMap { $0.flatMap { fit[$0] } }
        var bestFit: Double? = Set(printed.compactMap { $0 }.filter { fit[$0] != nil }).count >= 2 ? fits.max() : nil
        if let b = bestFit, b < s.number.numfit_gate || abstains(p, read: read, fit: fit, settings: s.number) { bestFit = nil }
        // Reprints of one painting that look alike: the earlier print, which is the commoner one in hand.
        var twins: Set<Int> = []
        for group in Dictionary(grouping: c.indices.filter { !p[$0].artwork.isEmpty }, by: { p[$0].artwork }).values {
            let top = group.map { c[$0].similarity }.max()!
            let tied = group.sorted().filter { top - c[$0].similarity <= s.twin_gap && !p[$0].released.isEmpty }
            if tied.count >= 2 { twins.insert(tied.min { p[$0].released < p[$1].released }!) }
        }
        return c.indices.map { i in
            var e = Evidence()
            if let nd, let n = NumberReader.anyFraction(p[i].number) {
                if n == nd && votes >= s.number.votes_gate { e.num = 1 }
            } else if nd == nil, let code = read?.code, votes >= s.number.votes_gate, !fold(p[i].number).isEmpty, fold(p[i].number) == fold(code) { e.code = 1 }
            let rel = p[i].release
            if !rel.isEmpty && (page[rel] ?? 0) - (rel == own ? 1 : 0) >= 1 { e.set = 1 }
            if twins.contains(i) { e.twin = 1 }
            if let v = pick?[c[i].print] { e.pick = v - bestPick }
            if let bestFit {
                if let n = printed[i] { if let f = fit[n] { e.numfit = max(-1, (f - bestFit) / s.number.numfit_scale) } } else { e.numfit = -1 }
            }
            e.prior = p[i].prior
            return e
        }
    }

    /// The strips plainly show a number that is none of the candidates' (often a neighboring card's): it then counts for none.
    private static func abstains(_ p: [ScanIndex.Print], read: NumberReader.Read?, fit: [String: Double], settings s: ScanSettings.Number) -> Bool {
        guard let read, let n = read.n, let d = read.d, read.votes >= s.numfit_abstain_votes, let own = fit["\(n)/\(d)"] else { return false }
        if p.contains(where: { NumberReader.anyFraction($0.number).map { $0 == (n, d) } ?? false }) { return false }
        guard let best = p.compactMap({ NumberReader.printed($0.number).flatMap { fit[$0] } }).max() else { return false }
        return own - best >= s.numfit_abstain_margin
    }

    typealias Ranked = (candidate: ScanCandidate, score: Double)

    /// Candidates by fused score, best first; ties keep their order.
    static func order(_ c: [ScanCandidate], _ e: [Evidence], _ w: ScanSettings.Fusion) -> [Ranked] {
        var ranked: [Ranked] = []
        for (c, e) in zip(c, e) {
            var score = c.similarity
            score += w.num * e.num
            score += w.code * e.code
            score += w.set * e.set
            score += w.twin * e.twin
            score += w.pick * e.pick
            score += w.numfit * e.numfit
            score += w.prior * e.prior
            ranked.append((candidate: c, score: score))
        }
        let order: [Int] = ranked.indices.sorted { (a: Int, b: Int) -> Bool in ranked[a].score != ranked[b].score ? ranked[a].score > ranked[b].score : a < b }
        return order.map { ranked[$0] }
    }

    /// A reprint that keeps the original's name and number gives way to the original, unless the picture clearly says
    /// otherwise: the original is the one most people have, and nothing printed on the card tells them apart.
    static func originalFirst(_ o: [Ranked], index: ScanIndex) -> [Ranked] {
        guard let best = o.first, let at = o.firstIndex(where: { $0.candidate.id == index.prints[best.candidate.print].original }),
              best.candidate.similarity - o[at].candidate.similarity <= index.settings.twin_gap else { return o }
        var out = o
        let first = out.remove(at: at)
        out.insert((candidate: first.candidate, score: max(first.score, best.score)), at: 0)
        return out
    }

    private static func sameNumber(_ a: ScanCandidate, _ b: ScanCandidate, _ index: ScanIndex) -> Bool {
        let p = index.prints[a.print], q = index.prints[b.print]
        return !p.number.isEmpty && p.name == q.name && p.number == q.number && p.language == q.language
    }

    static func quality(_ o: [Ranked], index: ScanIndex, back: Bool) -> ScanQuality {
        if back { return .back }
        guard let best = o.first, best.candidate.similarity >= sureSimilarity else { return .unsure }
        let rivals = o.dropFirst().filter { best.score - $0.score < sureLead }
        if rivals.isEmpty || !o.dropFirst().contains(where: { best.candidate.similarity - $0.candidate.similarity < sureMargin }) { return .sure }
        let name = index.prints[best.candidate.print].name
        return !name.isEmpty && rivals.allSatisfy { index.prints[$0.candidate.print].name == name } ? .printingUnclear : .unsure
    }

    /// Whether the best guess stands without asking, though something else came near.
    static func isDecided(_ q: ScanQuality, _ o: [Ranked], index: ScanIndex) -> Bool {
        guard q == .printingUnclear || q == .unsure, let best = o.first else { return false }
        // Reprints with the same number can't be told from the original by asking, either.
        let o = [best] + o.dropFirst().filter { !sameNumber($0.candidate, best.candidate, index) }
        if o.count > 1 && best.score - o[1].score < decidedLead { return false }
        let names = Set(o.enumerated().filter { $0.offset == 0 || best.score - $0.element.score < sureLead }.map { index.prints[$0.element.candidate.print].name })
        return names.count <= (q == .printingUnclear ? 1 : 2)
    }
}

/// The 1st Edition stamp on early English cards: looked for where each kind of card has it, by comparing with a picture
/// of the stamp. 0.6 or more is a stamp.
enum EditionStamp {
    static let threshold = 0.60

    static func score(_ card: RGBImage, index: ScanIndex) -> Double {
        let W = 600, frame = ScanGeometry.areaResize(ScanGeometry.cvGray(card), to: W, 825)
        var at = 0, best = -1.0
        for s in index.settings.stamps {
            let n = s.w * s.h, tpl = index.stamps[at..<at + n], mask = index.stamps[at + n..<at + 2 * n]
            at += 2 * n
            // The stamp's own strokes: where they are, and how each differs from their mean.
            let on = zip(mask, tpl).enumerated().filter { $0.element.0 > 0 }.map { (offset: ($0.offset / s.w) * W + $0.offset % s.w, value: Double($0.element.1)) }
            let mean = on.reduce(0) { $0 + $1.value } / Double(on.count)
            let places = on.map(\.offset), strokes = on.map { Float($0.value - mean) }
            let spread = on.reduce(0) { $0 + ($1.value - mean) * ($1.value - mean) }, count = Double(on.count)
            frame.withUnsafeBufferPointer { f in places.withUnsafeBufferPointer { places in strokes.withUnsafeBufferPointer { strokes in
                for y in s.y0...(s.y1 - s.h) { for x in s.x0...(s.x1 - s.w) {
                    let o = y * W + x
                    var sum: Float = 0, square: Float = 0, cross: Float = 0
                    for i in 0..<places.count { let v = f[o + places[i]]; sum += v; square += v * v; cross += v * strokes[i] }
                    let around = Double(square) - Double(sum) * Double(sum) / count
                    if around > 1 { best = max(best, Double(cross) / (around * spread).squareRoot()) }
                } }
            } } }
        }
        return best
    }
}

/// The language a card is printed in, read from its name, foot and text by a small model.
enum CardLanguage {
    static let codes = ["en", "fr", "de", "es", "it", "pt", "ja", "ko", "zh-Hans", "zh-Hant", "th", "id"]
    static let names = ["en": "English", "fr": "French", "de": "German", "es": "Spanish", "it": "Italian", "pt": "Portuguese", "ja": "Japanese", "ko": "Korean",
                        "zh-Hans": "Chinese", "zh-Hant": "Chinese", "th": "Thai", "id": "Indonesian"]
    /// How sure the model must be before the app says anything about it.
    static let sure = 0.94

    /// Three stretches of the card stacked: name bar, foot, rules text. 3 x 336 x 448.
    static func input(_ card: RGBImage) -> [Float] {
        var bytes: [UInt8] = []
        for (x0, y0, x1, y1, h) in [(0.0, 0.02, 0.75, 0.11, 80), (0.0, 0.88, 0.75, 0.99, 80), (0.04, 0.58, 0.96, 0.84, 176)] {
            let l = Int(x0 * Double(card.width)), t = Int(y0 * Double(card.height)), r = Int(x1 * Double(card.width)), b = Int(y1 * Double(card.height))
            bytes += ScanGeometry.resize(ScanGeometry.crop(card, x: l, y: t, width: r - l, height: b - t), to: 448, h, .bicubic).pixels
        }
        var out = [Float](repeating: 0, count: bytes.count)
        ScanGeometry.planes(bytes[...], into: &out, at: 0)
        return out
    }

    static func guess(_ logits: [Float]) -> (language: String, confidence: Double) {
        let best = logits.indices.max { logits[$0] < logits[$1] }!
        return (codes[best], 1 / logits.reduce(0) { $0 + exp(Double($1 - logits[best])) })
    }
}
