import Foundation

/// Where a card shines, as far as pictures of it show: a holo in its artwork, a reverse holo everywhere else. One picture
/// can catch the foil at a bad angle, so what several looks at the same card say is averaged.
struct CardFinish: Hashable, Codable, Sendable {
    /// In the order of the finish model's answers.
    enum Kind: Int, CaseIterable, Codable, Sendable {
        case plain, artwork, reverse, pokeBall, masterBall, symbols

        /// The kind a catalog finish belongs to; nil for finishes a picture can't show or the model never saw.
        init?(finish: String?) {
            switch finish {
            case "non_holo": self = .plain
            case "holo", "cosmos_holo", "pixel_cosmos_holo", "cracked_ice_holo", "mirror_holo", "tinsel_holo", "crosshatch_holo", "confetti_holo", "mirage_holo": self = .artwork
            case "reverse_holo", "reverse_cosmos_holo": self = .reverse
            case "poke_ball": self = .pokeBall
            case "master_ball": self = .masterBall
            case "energy_symbol", "dusk_ball", "love_ball", "friend_ball", "quick_ball", "team_rocket_logo_mirror_holo": self = .symbols
            default: return nil
            }
        }
    }

    static let width = 224, height = 320
    /// The mean log-probability of each kind.
    private(set) var scores: [Double]
    private(set) var looks = 1

    init?(logits: [Float]) {
        guard logits.count == Kind.allCases.count, logits.allSatisfy(\.isFinite) else { return nil }
        let top = Double(logits.max()!), sum = logits.reduce(0) { $0 + exp(Double($1) - top) }
        scores = logits.map { Double($0) - top - log(sum) }
    }

    /// Another look at the same card.
    mutating func add(_ o: CardFinish) {
        let n = Double(looks), m = Double(o.looks)
        scores = zip(scores, o.scores).map { ($0 * n + $1 * m) / (n + m) }
        looks += o.looks
    }

    /// The likeliest of the kinds a card comes in, and how likely it is among them.
    func best(of kinds: Set<Kind>) -> (kind: Kind, share: Double)? {
        guard let k = kinds.max(by: { scores[$0.rawValue] != scores[$1.rawValue] ? scores[$0.rawValue] < scores[$1.rawValue] : $0.rawValue > $1.rawValue }) else { return nil }
        return (k, 1 / kinds.reduce(0) { $0 + exp(scores[$1.rawValue] - scores[k.rawValue]) })
    }

    /// A flattened card as the finish model takes it.
    static func input(_ card: RGBImage) -> [Float] {
        var x = [Float](repeating: 0, count: 3 * width * height)
        ScanGeometry.planes(ScanGeometry.resize(card, to: width, height, .bilinear).pixels[...], into: &x, at: 0)
        return x
    }
}

/// A later look at a card already read.
struct CardLook { let fingerprint: [Float]; let finish: CardFinish? }
