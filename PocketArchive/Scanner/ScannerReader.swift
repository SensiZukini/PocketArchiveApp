import Foundation

/// The CardCorpus scanner as a `CardReader`.
final class ScannerReader: CardReader {
    let scanner: CardScanner
    /// The languages to look for ("en", "ja").
    var languages: Set<String>

    init(_ scanner: CardScanner, languages: Set<String>) { self.scanner = scanner; self.languages = languages }

    func places(in picture: RGBImage) throws -> [Quad] {
        // Faint boxes are only worth reading in a still photo, where there is no next frame.
        try scanner.boxes(picture).filter { !$0.cutOff && $0.confidence >= scanner.index.settings.rules.junk_conf }.map(\.quad)
    }

    func read(_ quad: Quad, in picture: RGBImage, beside: [String]) throws -> CardReading {
        let spotted = try scanner.fingerprint(picture, box: quad, languages: languages), prints = scanner.index.prints
        // Its own first match counts too, as it does for a page read in one go.
        let near = beside.compactMap { scanner.index.byID[$0] } + [spotted.candidates.first?.print].compactMap { $0 }
        var page: [String: Int] = [:]
        for p in near where !prints[p].release.isEmpty { page[prints[p].release, default: 0] += 1 }
        return reading(try scanner.name(spotted, in: picture, page: page, languages: languages))
    }

    func look(_ upright: [Quad], finishes: [Bool], in picture: RGBImage) throws -> [CardLook] { try scanner.look(picture, upright: upright, finishes: finishes) }

    /// Every card in a still photo.
    func readAll(in photo: RGBImage) throws -> [CardReading] { try scanner.scan(photo, languages: languages).map(reading) }

    private func reading(_ c: ScannedCard) -> CardReading {
        var agrees = false
        if let read = c.number, let n = read.n, let d = read.d, let best = c.best, let own = NumberReader.anyFraction(scanner.index.prints[best.print].number) {
            agrees = own == (n, d) && read.votes >= scanner.index.settings.number.votes_gate
        }
        return CardReading(quad: c.quad, matches: c.candidates.map { .init(cardID: $0.id, similarity: $0.similarity) }, quality: c.quality, isSettled: c.isSettled,
                           numberAgrees: agrees, otherLanguage: c.otherLanguage, isFirstEdition: c.stamp >= EditionStamp.threshold, finish: c.finish, picture: c.picture, fingerprint: c.fingerprint)
    }
}
