// Based on the CardCorpus Scanner, Copyright 2026 The CardCorpus Authors, Apache License 2.0 (Resources/Licenses/Apache-2.0.txt).
// Changed for Pocket Archive: rewritten in Swift, to run on an iPhone.

import Foundation

/// Stage 1, finding the cards: what goes into the detector and what its answer means.
/// The model sees the photo with its long side at 1280, top left on a gray canvas, and answers per 4 x 4 cell.
enum CardDetector {
    struct Box { let quad: Quad; let confidence: Double; let cutOff: Bool }

    static let canvases = [(960, 1280), (1280, 960), (1280, 1280)]
    static let side = 1280.0, stride = 4.0

    static func canvas(_ img: RGBImage) -> (image: RGBImage, gainX: Double, gainY: Double) {
        let gain = side / Double(max(img.width, img.height))
        let w = max(1, Int((Double(img.width) * gain).rounded(.toNearestOrEven))), h = max(1, Int((Double(img.height) * gain).rounded(.toNearestOrEven)))
        let (cw, ch) = canvases.filter { $0.0 >= w && $0.1 >= h }.min { $0.0 * $0.1 < $1.0 * $1.1 } ?? canvases[2]
        let small = ScanGeometry.bilinear(img, to: w, h)
        var out = [UInt8](repeating: 114, count: cw * ch * 3)
        for y in 0..<h { out.replaceSubrange(y * cw * 3..<(y * cw + w) * 3, with: small.pixels[y * w * 3..<(y + 1) * w * 3]) }
        return (RGBImage(width: cw, height: ch, pixels: out), Double(w) / Double(img.width), Double(h) / Double(img.height))
    }

    /// The model's 15 planes (h x w cells) as quads on the canvas, best first: a card's center, its size and its four
    /// corners, each corner moved to the nearest place the model marked as a corner.
    static func decode(_ out: [Float], width w: Int, height h: Int, confidence: Double) -> [(Double, Quad)] {
        let n = w * h
        guard out.count == n * 15 else { return [] }
        return out.withUnsafeBufferPointer { o in
            var corners: [(x: Double, y: Double, score: Float)] = [], cells: [Int] = []
            for i in 0..<n {
                if o[12 * n + i] > 0.1 {
                    corners.append((x: (Double(i % w) + 0.5 + Double(o[13 * n + i])) * stride, y: (Double(i / w) + 0.5 + Double(o[14 * n + i])) * stride, score: o[12 * n + i]))
                }
                if Double(o[i]) > confidence { cells.append(i) }
            }
            cells.sort { o[$0] != o[$1] ? o[$0] > o[$1] : $0 < $1 }
            return cells.prefix(300).map { i in
                let r = { (k: Int) in Double(o[(k + 1) * n + i]) }
                let cx = (Double(i % w) + 0.5 + r(0)) * stride, cy = (Double(i / w) + 0.5 + r(1)) * stride
                let size = exp(min(max(r(2), -4), 8)) * stride
                let quad = (0..<4).map { k -> ScanPoint in
                    let p = ScanPoint(x: cx + r(3 + 2 * k) * size, y: cy + r(4 + 2 * k) * size)
                    var best: (x: Double, y: Double, score: Float)?
                    for c in corners where hypot(c.x - p.x, c.y - p.y) <= 0.08 * size && c.score > (best?.score ?? 0) { best = c }
                    return best.map { ScanPoint(x: $0.x, y: $0.y) } ?? p
                }
                return (Double(o[i]), quad)
            }
        }
    }

    /// Drops a box mostly inside a surer one (an artwork window boxed inside its card).
    static func contained(_ found: [(Double, Quad)], share: Double) -> [(Double, Quad)] {
        var keep: [(Double, Quad)] = []
        for d in found.sorted(by: { $0.0 > $1.0 }) where ScanGeometry.area(d.1) > 0 && !keep.contains(where: { ScanGeometry.covered(d.1, by: $0.1) >= share }) { keep.append(d) }
        return keep
    }

    /// Which boxes are slivers of cards cut off by the photo's edge: at the edge, and well under the usual size.
    static func cutOff(_ quads: [Quad], width: Int, height: Int) -> [Bool] {
        let margin = 0.005 * Double(max(width, height))
        let touching = quads.map { q in q.contains { $0.x < margin || $0.y < margin || $0.x > Double(width) - margin || $0.y > Double(height) - margin } }
        let areas = quads.map(ScanGeometry.area)
        let clear = zip(areas, touching).filter { !$0.1 }.map(\.0)
        let sizes = (clear.isEmpty ? areas : clear).sorted()
        guard !sizes.isEmpty else { return [] }
        let median = (sizes[(sizes.count - 1) / 2] + sizes[sizes.count / 2]) / 2
        return zip(areas, touching).map { $0.1 && $0.0 < 0.6 * median }
    }

    /// The boxes in a photo from the model's answer, down to `low`; sure boxes set the photo's usual card size.
    static func boxes(_ out: [Float], canvas: RGBImage, gainX: Double, gainY: Double, photo img: RGBImage, settings s: ScanSettings) -> [Box] {
        let raw = decode(out, width: canvas.width / 4, height: canvas.height / 4, confidence: min(s.rules.rescue_conf, s.conf))
            .map { ($0.0, $0.1.map { ScanPoint(x: $0.x / gainX, y: $0.y / gainY) }) }
        let found = contained(raw, share: s.contain)
        let sure = found.filter { $0.0 >= s.conf }.map(\.1)
        let sureFlags = cutOff(sure, width: img.width, height: img.height)
        var n = 0
        return found.map { conf, q in
            if conf >= s.conf { defer { n += 1 }; return Box(quad: q, confidence: conf, cutOff: sureFlags[n]) }
            return Box(quad: q, confidence: conf, cutOff: cutOff(sure + [q], width: img.width, height: img.height).last ?? false)
        }
    }
}
