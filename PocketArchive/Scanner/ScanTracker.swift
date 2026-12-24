import Foundation

/// What reading one card in a picture gave, in the catalog's terms.
struct CardReading {
    struct Match: Hashable, Codable { let cardID: String; let similarity: Double }
    var quad: Quad                    // from the card's own top left, clockwise
    var matches: [Match]              // best first
    var quality: ScanQuality
    /// The first match can be taken without asking.
    var isSettled: Bool
    /// The number printed on the card was read and is the first match's.
    var numberAgrees: Bool
    /// A language the card seems to be printed in that isn't its match's ("it").
    var otherLanguage: String?
    var isFirstEdition: Bool
    /// Where it shines; nil when the installed scanner can't say.
    var finish: CardFinish?
    var picture: RGBImage             // the card flattened
    var fingerprint: [Float]
    var best: Match? { matches.first }

    /// Below this the picture is of nothing the scanner knows: every right answer in the photo tests was above it.
    static let known = 0.70
    var isKnown: Bool { quality != .back && (best?.similarity ?? 0) >= Self.known }
}

/// Finds and reads cards in one picture: the scanner, or a stand-in for it.
protocol CardReader: AnyObject {
    /// Where whole cards are.
    func places(in picture: RGBImage) throws -> [Quad]
    /// Reads the card in one place. `beside`: the cards already recognised next to it, which tend to share its set.
    func read(_ quad: Quad, in picture: RGBImage, beside: [String]) throws -> CardReading
    /// Another look at up to four cards whose upright corners are known; at the foil only of those `finishes` marks.
    func look(_ upright: [Quad], finishes: [Bool], in picture: RGBImage) throws -> [CardLook]
}

/// Follows the cards in the live picture and takes each one once, as soon as its reading can be trusted.
///
/// A reading that is sure, with the number printed on the card agreeing, is taken at once. Anything less has to come out
/// the same twice. A card that still isn't settled after `patience` readings is taken with a mark to look at it.
final class ScanTracker {
    enum State: Hashable {
        case looking, back, unknown
        /// Taken; `check` when it needs a look.
        case found(String, check: Bool)
    }
    struct Place: Identifiable, Equatable {
        let id: Int
        var quad: Quad
        var state = State.looking
        fileprivate(set) var still = 0        // frames in a row it has hardly moved
        fileprivate(set) var missed = 0
        fileprivate(set) var age = 0
        fileprivate(set) var turn = 0         // which corner of the box is the card's own top left
        fileprivate(set) var rest = 0         // frames to leave it alone
        fileprivate(set) var changed = 0
        fileprivate(set) var glances = 0
        fileprivate var votes: [String: Int] = [:]
        fileprivate var reads = 0
        fileprivate var fingerprint: [Float] = []
        fileprivate var finish: CardFinish?
        static func == (a: Place, b: Place) -> Bool { a.id == b.id && a.quad == b.quad && a.state == b.state }
    }
    struct Find {
        let place: Int
        let reading: CardReading
        let check: Bool
        /// Another card in view is the same printing, so this is a second copy and not the same one again.
        let isSecondCopy: Bool
    }

    static let patience = 5
    /// How often the foil of a card already taken is looked at again: it shines differently as the hand moves.
    static let glances = 8
    /// How alike two views of one card are at least; two cards are less.
    static let sameCard: Float = 0.85

    private(set) var places: [Place] = []
    /// What this frame said about the foil of cards taken before.
    private(set) var seen: [(place: Int, finish: CardFinish)] = []
    private var next = 0, frame = 0
    private var bestReading: [Int: CardReading] = [:]

    /// Forgets what is in view, so every card is read again.
    func reset() { places = []; bestReading = [:] }

    /// One frame. `isVisible` says whether a point of it is on the screen; `onPlaces` hears where the cards are before they
    /// are read. At most `readings` cards are read.
    func step(_ picture: RGBImage, with reader: CardReader, readings: Int = 2, isVisible: (ScanPoint) -> Bool = { _ in true }, onPlaces: ([Place]) -> Void = { _ in }) throws -> [Find] {
        frame += 1; seen = []
        follow(try reader.places(in: picture).filter { isVisible(ScanGeometry.centre($0)) })
        try lookForSwaps(picture, reader)
        onPlaces(places)

        // The cards read least so far, biggest first.
        let waiting: [Int] = places.indices.filter { i in
            let p = places[i]
            if case .found = p.state { return false }
            return p.missed == 0 && p.rest == 0 && (p.still >= 1 || p.age >= 4)
        }
        let order: [Int] = waiting.sorted { (a: Int, b: Int) -> Bool in
            let p = places[a], q = places[b]
            return p.reads != q.reads ? p.reads < q.reads : ScanGeometry.area(p.quad) > ScanGeometry.area(q.quad)
        }
        var finds: [Find] = []
        for i in order.prefix(readings) {
            let beside: [String] = places.indices.compactMap { j in
                if j != i, case .found(let id, check: false) = places[j].state { return id }
                return nil
            }
            if let f = take(try reader.read(places[i].quad, in: picture, beside: beside), at: i) { finds.append(f) }
        }
        return finds
    }

    /// Matches this frame's boxes to the places being followed.
    private func follow(_ quads: [Quad]) {
        var pairs: [(place: Int, quad: Int, overlap: Double)] = []
        for (i, p) in places.enumerated() { for (j, q) in quads.enumerated() {
            let o = ScanGeometry.overlap(p.quad, q)
            if o >= 0.2 { pairs.append((i, j, o)) }
        } }
        pairs.sort { $0.overlap > $1.overlap }
        var placed = Set<Int>(), used = Set<Int>()
        for (i, j, _) in pairs where !placed.contains(i) && !used.contains(j) {
            placed.insert(i); used.insert(j)
            let new = ScanGeometry.ordered(quads[j]), old = ScanGeometry.ordered(places[i].quad)
            let size = ScanGeometry.area(new).squareRoot()
            let moved = zip(new, old).reduce(0) { $0 + ($1.0 - $1.1).length } / 4
            places[i].quad = new
            places[i].still = moved < size * 0.06 ? places[i].still + 1 : 0
            places[i].missed = 0
            places[i].age += 1
            places[i].rest = max(0, places[i].rest - 1)
        }
        for i in places.indices where !placed.contains(i) { places[i].missed += 1; places[i].still = 0 }
        for p in places where p.missed > 3 { bestReading[p.id] = nil }
        places.removeAll { $0.missed > 3 }
        for j in quads.indices where !used.contains(j) {
            places.append(Place(id: next, quad: ScanGeometry.ordered(quads[j]))); next += 1
        }
    }

    /// Whether the card in a place was exchanged for another, as when going through a pile: every other frame the cards
    /// already taken are compared with how they looked.
    private func lookForSwaps(_ picture: RGBImage, _ reader: CardReader) throws {
        let taken = places.indices.filter { i in
            guard case .found = places[i].state else { return false }
            return places[i].missed == 0 && (places[i].changed > 0 || (frame + places[i].id) % 2 == 0)
        }
        guard !taken.isEmpty else { return }
        let some = Array(taken.prefix(4))
        let upright = some.map { i in (0..<4).map { places[i].quad[($0 + places[i].turn) % 4] } }
        let steady = some.map { places[$0].still >= 1 && places[$0].glances < Self.glances }
        for (i, look) in zip(some, try reader.look(upright, finishes: steady, in: picture)) {
            let alike = zip(look.fingerprint, places[i].fingerprint).reduce(0) { $0 + $1.0 * $1.1 }
            places[i].changed = alike < Self.sameCard ? places[i].changed + 1 : 0
            if places[i].changed == 0, let f = look.finish { places[i].glances += 1; seen.append((places[i].id, f)) }
            if places[i].changed >= 2 {
                bestReading[places[i].id] = nil
                places[i] = Place(id: next, quad: places[i].quad); next += 1
                places[i].still = 1
            }
        }
    }

    private func take(_ r: CardReading, at i: Int) -> Find? {
        places[i].reads += 1
        places[i].turn = places[i].quad.indices.min { (places[i].quad[$0] - r.quad[0]).length < (places[i].quad[$1] - r.quad[0]).length } ?? 0
        guard r.isKnown, let best = r.best else {
            // A back, or nothing the scanner knows: say so after a few looks, and look again now and then.
            if places[i].reads >= 3 {
                places[i].state = r.quality == .back ? .back : .unknown
                places[i].rest = 5
            }
            return nil
        }
        if let f = r.finish { if places[i].finish == nil { places[i].finish = f } else { places[i].finish?.add(f) } }
        let id = places[i].id
        places[i].votes[best.cardID, default: 0] += 1
        if (bestReading[id]?.best?.similarity ?? 0) <= best.similarity || r.isSettled { bestReading[id] = r }
        let agreed = places[i].votes[best.cardID]! >= 2
        if r.isSettled && (r.quality == .sure && r.numberAgrees || agreed) { return finish(i, r, check: false) }
        guard places[i].reads >= Self.patience else { places[i].state = .looking; return nil }
        // Undecided: the card it was most often taken for, with the readings' own order for ties.
        let votes = places[i].votes, most = votes.values.max()!
        let chosen = votes[best.cardID] == most ? r : (bestReading[id] ?? r)
        return finish(i, chosen, check: true)
    }

    private func finish(_ i: Int, _ r: CardReading, check: Bool) -> Find? {
        guard let best = r.best else { return nil }
        let second = places.contains { p in
            if p.id != places[i].id, p.missed == 0, case .found(let other, _) = p.state { return other == best.cardID }
            return false
        }
        places[i].state = .found(best.cardID, check: check)
        places[i].fingerprint = r.fingerprint
        places[i].changed = 0
        bestReading[places[i].id] = nil
        var r = r
        r.finish = places[i].finish   // of every reading, not only this one
        return Find(place: places[i].id, reading: r, check: check, isSecondCopy: second)
    }
}
