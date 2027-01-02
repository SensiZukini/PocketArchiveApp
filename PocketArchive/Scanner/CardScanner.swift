// Based on the CardCorpus Scanner, Copyright 2026 The CardCorpus Authors, Apache License 2.0 (Resources/Licenses/Apache-2.0.txt).
// Changed for Pocket Archive: rewritten in Swift, to run on an iPhone.

import Foundation

/// The models, however they run (each on one thread at a time, but several of them at once): Core ML on the iPhone, anything else in a test. Pictures go in as 0...1.
protocol ScanModels: AnyObject {
    /// A canvas (960 x 1280, 1280 x 960 or 1280 x 1280) -> 15 planes of a quarter of its size.
    func cells(_ canvas: RGBImage) throws -> [Float]
    /// 4 x 3 x 224 x 224 -> 4 x 512
    func fingerprints(_ cards: [Float]) throws -> [Float]
    /// 3 x 448 x 320 -> 512
    func printFingerprint(_ card: [Float]) throws -> [Float]
    /// 180 x 48 x 384 -> 180 x 96 x characters
    func characters(_ strips: [Float]) throws -> [Float]
    /// 3 x 336 x 448 -> 12
    func languages(_ card: [Float]) throws -> [Float]
    /// 3 x 320 x 224 -> 6 (`CardFinish.Kind`); nil when the installed pack came before this model.
    func finish(_ card: [Float]) throws -> [Float]?
}
extension ScanModels { func finish(_ card: [Float]) throws -> [Float]? { nil } }

/// A card found in a photo and where it stands, before its details are read.
struct SpottedCard {
    let quad: Quad                 // from the card's own top left, clockwise, in photo pixels
    let confidence: Double
    let fingerprint: [Float]
    let isBack: Bool
    let candidates: [ScanCandidate]    // by picture alone
}

/// A card in a photo, named.
struct ScannedCard {
    let quad: Quad
    let candidates: [ScanCandidate]    // best first, at most 10
    let quality: ScanQuality
    /// The first candidate can be taken without asking.
    let isSettled: Bool
    let number: NumberReader.Read?
    /// The language the card is printed in, when the model is sure and it isn't the match's.
    let otherLanguage: String?
    /// How much like a 1st Edition stamp the best place for one looks (0.6 or more is one).
    let stamp: Double
    /// Where it shines; nil without the finish model.
    let finish: CardFinish?
    /// The card flattened, 960 x 1340.
    let picture: RGBImage
    let fingerprint: [Float]
    var best: ScanCandidate? { candidates.first }
}

/// A photo in, every card in it named: the CardCorpus scanner's pipeline (SPEC.md there), without its print verifier.
/// tools/scanner-check runs this same code against labeled photos; docs/SCANNER_RESEARCH.md has the results.
final class CardScanner {
    let index: ScanIndex
    let models: ScanModels
    let numbers: NumberReader

    init(index: ScanIndex, models: ScanModels) { self.index = index; self.models = models; numbers = NumberReader(index.settings) }

    /// Every card in the photo. `languages` keeps the answers to cards printed in them ("en", "ja"); nil means any.
    func scan(_ img: RGBImage, languages: Set<String>? = nil) throws -> [ScannedCard] {
        let spotted = try spot(img, boxes: boxes(img), languages: languages)
        let page = Self.releases(spotted, index)
        return try spotted.map { try name($0, in: img, page: page, languages: languages) }
    }

    /// Stage 1.
    func boxes(_ img: RGBImage) throws -> [CardDetector.Box] {
        let c = CardDetector.canvas(img)
        return CardDetector.boxes(try models.cells(c.image), canvas: c.image, gainX: c.gainX, gainY: c.gainY, photo: img, settings: index.settings)
    }

    /// The first candidates' releases: cards on one page tend to share a set.
    static func releases(_ cards: [SpottedCard], _ index: ScanIndex) -> [String: Int] {
        cards.reduce(into: [:]) { n, c in if let p = c.candidates.first?.print, !index.prints[p].release.isEmpty { n[index.prints[p].release, default: 0] += 1 } }
    }

    /// Stages 2 and 3 for each box, and the boxes that are no card left out.
    func spot(_ img: RGBImage, boxes: [CardDetector.Box], languages: Set<String>? = nil) throws -> [SpottedCard] {
        let r = index.settings.rules
        var kept: [SpottedCard] = []
        for b in boxes where !b.cutOff {   // surest first
            let c = try fingerprint(img, box: b.quad, confidence: b.confidence, languages: languages)
            let top = c.candidates.first?.similarity ?? 0
            if b.confidence >= index.settings.conf {
                if !c.isBack && b.confidence < r.junk_conf && top < r.junk_sim { continue }
            } else if top < r.rescue_sim || kept.contains(where: { ScanGeometry.covered(c.quad, by: $0.quad) >= r.rescue_overlap || ScanGeometry.covered($0.quad, by: c.quad) >= r.rescue_overlap }) { continue }
            kept.append(c)
        }
        return kept
    }

    /// The card turned upright and fingerprinted, and the reference pictures nearest to it.
    func fingerprint(_ img: RGBImage, box: Quad, confidence: Double = 1, languages: Set<String>? = nil) throws -> SpottedCard {
        let q = ScanGeometry.ordered(box), turns = (0..<4).map { k in (0..<4).map { q[($0 + k) % 4] } }
        var input = [Float](repeating: 0, count: 4 * 3 * 224 * 224)
        for (k, t) in turns.enumerated() { Self.prepare(ScanGeometry.straighten(img, t, width: 384, height: 536), into: &input, at: k) }
        let f = Self.unit(try models.fingerprints(input)), n = index.settings.rows
        let sims = index.similarities(f, count: 4)
        let nearest = (0..<4).map { k in Self.top(sims[k * n..<(k + 1) * n], 1)[0] }
        let upright = (0..<4).map { index.upright(f[$0 * 512..<($0 + 1) * 512]) }
        let probe = upright.indices.max { upright[$0] < upright[$1] }!
        var best = probe
        // Another turn whose best match is clearly better wins (a card printed sideways).
        let o = index.settings.orientation, alt = nearest.indices.max { nearest[$0].value < nearest[$1].value }!
        if alt != best && Double(nearest[alt].value - nearest[best].value) >= o.match_margin && Double(nearest[alt].value) >= o.match_floor { best = alt }
        if best == probe {   // a card that reads alike both ways up: the half turn, when it is the same card there and better
            let turned = (best + 2) % 4, a = nearest[best], b = nearest[turned]
            let name = index.prints[Int(index.rowPrint[a.row])].name
            if !name.isEmpty && index.prints[Int(index.rowPrint[b.row])].name == name && b.value >= a.value + 0.02 && b.value >= 0.80 { best = turned }
        }
        let own = Array(f[best * 512..<(best + 1) * 512])
        let back = zip(own, index.backPrototype).reduce(0) { $0 + $1.0 * $1.1 }
        return SpottedCard(quad: turns[best], confidence: confidence, fingerprint: own, isBack: Double(back) >= index.settings.rules.back_sim,
                           candidates: candidates(sims[best * n..<(best + 1) * n], languages: languages))
    }

    /// Another look at up to four cards, already upright: to see whether the card in a place is still the same one, and,
    /// where `finishes` says so, how its foil catches the light now.
    func look(_ img: RGBImage, upright quads: [Quad], finishes: [Bool]) throws -> [CardLook] {
        var input = [Float](repeating: 0, count: 4 * 3 * 224 * 224)
        let cards = quads.prefix(4).map { ScanGeometry.straighten(img, $0, width: 384, height: 536) }
        for (k, c) in cards.enumerated() { Self.prepare(c, into: &input, at: k) }
        let f = Self.unit(try models.fingerprints(input))
        return try cards.indices.map { CardLook(fingerprint: Array(f[$0 * 512..<($0 + 1) * 512]), finish: finishes[$0] ? try finish(cards[$0]) : nil) }
    }

    func finish(_ card: RGBImage) throws -> CardFinish? { try models.finish(CardFinish.input(card)).flatMap(CardFinish.init) }

    /// Stages 4 to 8: the card at full size, its number, its printing, its language, and the order all of that supports.
    func name(_ c: SpottedCard, in img: RGBImage, page: [String: Int] = [:], languages: Set<String>? = nil) throws -> ScannedCard {
        let card = ScanGeometry.straighten(img, c.quad, width: 960, height: 1340), s = index.settings
        // Five looks at the same card, each with a model of its own (or none), at the same time.
        var read: NumberReader.Read?, fit: [String: Double] = [:], pick: [Int: Double]?, guess = (language: "", confidence: 0.0), stamp = 0.0, finish: CardFinish?
        try ScanGeometry.atOnce([
            { [self] in
                let probs = numbers.probabilities(try models.characters(numbers.strips(card)))
                read = numbers.read(probs)
                var wanted = Set(c.candidates.compactMap { NumberReader.printed(index.prints[$0.print].number) })
                guard wanted.count >= 2 else { return }
                if let read, let n = read.n, let d = read.d { wanted.insert("\(n)/\(d)") }
                fit = numbers.fit(probs, numbers: wanted.sorted())
            },
            { [self] in
                guard let top = c.candidates.first, let members = index.rivals(of: top.print) else { return }
                var input = [Float](repeating: 0, count: 3 * 448 * 320)
                ScanGeometry.planes(ScanGeometry.resize(card, to: 320, 448, .bicubic).pixels[...], into: &input, at: 0)
                pick = index.pick(Self.unit(try models.printFingerprint(input)), among: members)
            },
            { [self] in guess = CardLanguage.guess(try models.languages(CardLanguage.input(card))) },
            { [self] in stamp = EditionStamp.score(card, index: index) },
            { [self] in finish = try self.finish(card) },
        ])
        let own = c.candidates.first.map { index.prints[$0.print].release }
        let e = ScanFusion.evidence(c.candidates, index: index, read: read, fit: fit, pick: pick, page: page, own: own)
        var order = ScanFusion.originalFirst(ScanFusion.order(c.candidates, e, s.fusion), index: index)
        var other: String?
        if let best = order.first, guess.confidence >= CardLanguage.sure, guess.language != index.prints[best.candidate.print].language {
            // Printed in the other of the two languages kept here: that language's print of the same card, when the picture agrees.
            if languages?.contains(guess.language) ?? true, let twin = order.firstIndex(where: { o in
                let a = index.prints[o.candidate.print], b = index.prints[best.candidate.print]
                return a.language == guess.language && (!a.sameCard.isEmpty && a.sameCard == b.sameCard || !a.artwork.isEmpty && a.artwork == b.artwork)
                    && o.candidate.similarity >= best.candidate.similarity - 0.03
            }) { let t = order.remove(at: twin); order.insert((t.candidate, max(t.score, best.score)), at: 0) } else { other = guess.language }
        }
        let quality = ScanFusion.quality(order, index: index, back: c.isBack)
        return ScannedCard(quad: c.quad, candidates: order.map(\.candidate), quality: quality,
                           isSettled: quality == .sure || ScanFusion.isDecided(quality, order, index: index),
                           number: read, otherLanguage: other, stamp: stamp, finish: finish, picture: card, fingerprint: c.fingerprint)
    }

    // MARK: Helpers

    /// A flattened 384 x 536 card as the matcher takes it: shorter side to 224, the middle square, color planes.
    static func prepare(_ card: RGBImage, into out: inout [Float], at place: Int) {
        let small = ScanGeometry.resize(card, to: 224, 312, .bilinear)
        ScanGeometry.planes(small.pixels[44 * 224 * 3..<268 * 224 * 3], into: &out, at: place * 3 * 224 * 224)
    }

    /// Each 512 numbers scaled to length 1.
    static func unit(_ v: [Float]) -> [Float] {
        var out = v
        for s in stride(from: 0, to: v.count, by: 512) {
            let len = v[s..<s + 512].reduce(0) { $0 + $1 * $1 }.squareRoot()
            for i in s..<s + 512 { out[i] = v[i] / max(len, 1e-12) }
        }
        return out
    }

    static func top(_ sims: ArraySlice<Float>, _ k: Int, where keep: ((Int) -> Bool)? = nil) -> [(row: Int, value: Float)] {
        var best: [(row: Int, value: Float)] = []
        sims.withUnsafeBufferPointer { s in
            var floor = -Float.infinity
            for i in 0..<s.count where s[i] > floor || best.count < k {
                if let keep, !keep(i) { continue }
                let at = best.firstIndex { $0.value < s[i] } ?? best.count
                best.insert((i, s[i]), at: at)
                if best.count > k { best.removeLast() }
                if best.count == k { floor = best[k - 1].value }
            }
        }
        return best
    }

    /// The 20 nearest pictures, one candidate per card, at most 10.
    private func candidates(_ sims: ArraySlice<Float>, languages: Set<String>?) -> [ScanCandidate] {
        let owner = index.rowPrint, prints = index.prints
        let keep: ((Int) -> Bool)? = languages.map { l in { l.contains(prints[Int(owner[$0])].language) } }
        var seen: Set<Int> = [], out: [ScanCandidate] = []
        for (row, v) in Self.top(sims, 20, where: keep) where out.count < 10 {
            let p = Int(owner[row])
            if seen.insert(p).inserted { out.append(ScanCandidate(print: p, id: prints[p].id, similarity: (Double(v) * 10_000).rounded() / 10_000)) }
        }
        return out
    }
}
