// Based on the CardCorpus Scanner, Copyright 2026 The CardCorpus Authors, Apache License 2.0 (Resources/Licenses/Apache-2.0.txt).
// Changed for Pocket Archive: rewritten in Swift, to run on an iPhone.

import Foundation

/// Stage 5, the collector number. A small reader looks at 180 strips cut from where numbers are printed. The free read is
/// the number most strips agree on; the fit says how well the strips show each of a few known numbers, which still works
/// on strips too blurry to read freely.
struct NumberReader {
    struct Read: Equatable { let text: String; let n: Int?; let d: Int?; let votes: Int; var code: String? { n == nil ? text : nil } }

    static let stripW = 384, stripH = 48, frames = 96
    let charset: [Character]
    let slots: [ScanSettings.Slot]
    let denominators: Set<Int>
    var classes: Int { charset.count + 1 }

    init(_ s: ScanSettings) { charset = Array(s.charset); slots = s.slots; denominators = Set(s.denominators) }

    /// 180 gray strips of an upright card, 48 x 384 each, padded with mid gray.
    func strips(_ card: RGBImage) -> [Float] {
        let g = ScanGeometry.luma(card), W = Double(g.width), H = Double(g.height)
        var places: [(Int, Int, Int, Int)] = []
        for s in slots {
            for dy in [-0.025, -0.012, 0, 0.012, 0.025] { for dx in [-0.04, 0, 0.04] { for scale in [0.92, 1.12] {
                let bw = s.w * W * 1.55 * scale, bh = s.h * H * 2.1 * scale, cx = (s.cx + dx) * W, cy = (s.cy + dy) * H
                places.append((Int(cx - bw / 2), Int(cy - bh / 2), Int(cx + bw / 2), Int(cy + bh / 2)))
            } } }
        }
        var out = [Float](repeating: 0.5, count: places.count * Self.stripW * Self.stripH)
        out.withUnsafeMutableBufferPointer { out in
            let out = UncheckedBuffer(out)
            DispatchQueue.concurrentPerform(iterations: places.count) { i in
                let (l, t, r, b) = places[i], w = r - l, h = max(1, b - t)
                var cut = [UInt8](repeating: 0, count: max(1, w) * h)
                for y in max(0, t)..<max(max(0, t), min(b, g.height)) { for x in max(0, l)..<max(max(0, l), min(r, g.width)) { cut[(y - t) * w + x - l] = g.pixels[y * g.width + x] } }
                let nw = min(Self.stripW, max(16, Int(Double(w * Self.stripH) / Double(h))))
                let small = ScanGeometry.resize(cut, width: max(1, w), height: h, channels: 1, to: nw, Self.stripH, .bicubic)
                for y in 0..<Self.stripH { for x in 0..<nw { out.base[(i * Self.stripH + y) * Self.stripW + x] = Float(small[y * nw + x]) / 255 } }
            }
        }
        return out
    }

    /// The model's scores as probabilities per strip, frame and character (0 is "nothing").
    func probabilities(_ logits: [Float]) -> [Float] {
        var p = logits
        let c = classes
        p.withUnsafeMutableBufferPointer { p in
            let p = UncheckedBuffer(p), rows = logits.count / c
            ScanGeometry.inBands(rows, of: c * 8) { mine in
                for i in Swift.stride(from: mine.lowerBound * c, to: mine.upperBound * c, by: c) {
                    var top = -Float.infinity, sum: Float = 0
                    for k in i..<i + c { top = max(top, p.base[k]) }
                    for k in i..<i + c { p.base[k] = exp(p.base[k] - top); sum += p.base[k] }
                    for k in i..<i + c { p.base[k] /= sum }
                }
            }
        }
        return p
    }

    func read(_ probs: [Float]) -> Read? {
        struct Vote { var text: String; var n: Int?; var d: Int?; var count = 0; var confidence: Float = 0; let order: Int }
        let c = classes, per = Self.frames * c
        var votes: [String: Vote] = [:]
        for s in 0..<probs.count / per {
            var text = "", last = 0, sure: Float = 0
            for t in 0..<Self.frames {
                let row = s * per + t * c
                var best = 0
                for k in 1..<c where probs[row + k] > probs[row + best] { best = k }
                sure += probs[row + best]
                if best != 0 && best != last { text.append(charset[best - 1]) }
                last = best
            }
            let nd = Self.fraction(text)
            guard nd != nil || Self.plausibleCode(text) else { continue }
            let key = nd.map { "\($0.0)/\($0.1)" } ?? "code " + text
            var v = votes[key] ?? Vote(text: text, n: nd?.0, d: nd?.1, order: votes.count)
            v.count += 1; v.confidence = max(v.confidence, sure / Float(Self.frames))
            votes[key] = v
        }
        let weight = { (v: Vote) in v.count + (v.d.map { denominators.contains($0) ? 6 : 0 } ?? 0) + (v.n != nil ? 2 : 0) }
        return votes.values.max { a, b in
            let x = weight(a), y = weight(b)
            return x != y ? x < y : a.confidence != b.confidence ? a.confidence < b.confidence : a.order > b.order
        }.map { Read(text: $0.text, n: $0.n, d: $0.d, votes: $0.count) }
    }

    /// Log-likelihood of the strips showing each number: best strip, best spelling.
    func fit(_ probs: [Float], numbers: [String]) -> [String: Double] {
        let c = classes, per = Self.frames * c, strips = probs.count / per
        var out: [String: Double] = [:]
        for number in numbers {
            let spelled = spellings(number)
            if spelled.isEmpty { continue }
            // Every core tries its own strips; which finds the best one first makes no difference to how good it is.
            var found = [Double](repeating: -.infinity, count: 8)
            probs.withUnsafeBufferPointer { p in found.withUnsafeMutableBufferPointer { found in
                let found = UncheckedBuffer(found)
                DispatchQueue.concurrentPerform(iterations: 8) { b in
                    var best = -Double.infinity
                    for s in strips * b / 8..<strips * (b + 1) / 8 { for t in spelled { best = max(best, Self.logLikelihood(p, at: s * per, classes: c, text: t, atLeast: best)) } }
                    found.base[b] = best
                }
            } }
            let best = found.max()!
            out[number] = (best * 1000).rounded() / 1000
        }
        return out
    }

    /// How likely the frames spell the text (CTC's forward pass, rescaled at every frame). Stops once it can't reach `atLeast`.
    private static func logLikelihood(_ p: UnsafeBufferPointer<Float>, at start: Int, classes c: Int, text: [Int], atLeast: Double) -> Double {
        let n = text.count * 2 + 1
        var a = [Double](repeating: 0, count: n), b = a, log = 0.0
        let label = { (i: Int) in i % 2 == 0 ? 0 : text[i / 2] }
        a[0] = Double(p[start]); a[1] = Double(p[start + text[0]])
        for t in 1..<frames {
            let row = start + t * c
            var sum = 0.0
            for i in 0..<n {
                var v = a[i] + (i > 0 ? a[i - 1] : 0)
                if i > 1 && i % 2 == 1 && label(i) != label(i - 2) { v += a[i - 2] }
                v *= Double(p[row + label(i)])
                b[i] = v; sum += v
            }
            if sum <= 0 { return -.infinity }
            for i in 0..<n { a[i] = b[i] / sum }
            log += Foundation.log(sum)
            if log < atLeast { return -.infinity }   // it only ever goes down
        }
        let end = a[n - 1] + a[n - 2]
        return end > 0 ? log + Foundation.log(end) : -.infinity
    }

    /// How a number may be printed: as listed, unpadded, and padded to the set size's width, in the reader's characters.
    private func spellings(_ number: String) -> [[Int]] {
        let t = number.filter { !$0.isWhitespace }
        var all: Set<String> = [t]
        let half = t.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if half.count == 2, let n = Int(half[0]), Self.printed(t) != nil {
            all.insert("\(n)/\(half[1])")
            all.insert(String(repeating: "0", count: max(0, half[1].count - String(n).count)) + "\(n)/\(half[1])")
        }
        return all.sorted().compactMap { s in
            let k = s.compactMap { charset.firstIndex(of: $0).map { $0 + 1 } }
            return k.count == s.count && !k.isEmpty ? k : nil
        }
    }

    // MARK: Numbers as text

    private static func digits(_ s: Substring) -> Int? { (1...3).contains(s.count) && s.utf8.allSatisfy { (48...57).contains($0) } ? Int(s) : nil }

    /// "17/64" as (17, 64), when it could be a card's number.
    static func fraction(_ s: String) -> (Int, Int)? {
        let h = s.split(separator: "/", omittingEmptySubsequences: false)
        guard h.count == 2, let n = digits(h[0]), let d = digits(h[1]), (10...300).contains(d), n >= 1, n <= d + 60 else { return nil }
        return (n, d)
    }

    /// Letter-coded numbers: "TG14/TG30", "SM-P123", "016".
    static func plausibleCode(_ s: String) -> Bool {
        let u = Array(s.utf8), letter = { (c: UInt8) in (48...57).contains(c) || (65...90).contains(c) }
        return (3...12).contains(u.count) && letter(u[0]) && u.allSatisfy { letter($0) || $0 == 47 || $0 == 46 || $0 == 45 } && u.contains { (48...57).contains($0) }
    }

    /// A catalogue number as printed at the card's foot ("17/64"); nil for the others (a Pokédex number, a promo code).
    static func printed(_ number: String) -> String? {
        let t = number.filter { !$0.isWhitespace }, h = t.split(separator: "/", omittingEmptySubsequences: false)
        return h.count == 2 && digits(h[0]) != nil && digits(h[1]) != nil ? t : nil
    }

    /// The first n/d anywhere in a catalogue number.
    static func anyFraction(_ number: String) -> (Int, Int)? {
        let c = Array(number)
        for i in c.indices where c[i] == "/" {
            var l = i - 1, r = i + 1
            while l >= 0, c[l].isWhitespace { l -= 1 }
            while r < c.count, c[r].isWhitespace { r += 1 }
            var a = "", b = ""
            while l >= 0, a.count < 3, let v = c[l].asciiValue, (48...57).contains(v) { a = String(c[l]) + a; l -= 1 }
            while r < c.count, b.count < 3, let v = c[r].asciiValue, (48...57).contains(v) { b.append(c[r]); r += 1 }
            if let n = Int(a), let d = Int(b) { return (n, d) }
        }
        return nil
    }
}

/// A buffer several cores write to, each its own part.
struct UncheckedBuffer<T>: @unchecked Sendable {
    let base: UnsafeMutablePointer<T>
    init(_ b: UnsafeMutableBufferPointer<T>) { base = b.baseAddress! }
}
