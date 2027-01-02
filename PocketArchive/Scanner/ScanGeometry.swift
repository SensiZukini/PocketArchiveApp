// Based on the CardCorpus Scanner, Copyright 2026 The CardCorpus Authors, Apache License 2.0 (Resources/Licenses/Apache-2.0.txt).
// Changed for Pocket Archive: rewritten in Swift, to run on an iPhone.

import Foundation

// The scanner's picture arithmetic. It repeats, pixel for pixel, what the CardCorpus scanner does with Pillow and
// OpenCV (its SPEC.md), because the models were trained on pictures cut and resized that way. Plain Swift, no Apple
// frameworks, so the same code can be run on a computer against thousands of photos.

/// An 8-bit RGB picture, rows top to bottom, no padding.
struct RGBImage {
    let width: Int, height: Int
    var pixels: [UInt8]
    init(width: Int, height: Int, pixels: [UInt8]) { self.width = width; self.height = height; self.pixels = pixels }
}

/// An 8-bit gray picture.
struct GrayImage {
    let width: Int, height: Int
    var pixels: [UInt8]
}

struct ScanPoint: Hashable, Codable {
    var x: Double, y: Double
    static func - (a: ScanPoint, b: ScanPoint) -> ScanPoint { ScanPoint(x: a.x - b.x, y: a.y - b.y) }
    var length: Double { (x * x + y * y).squareRoot() }
}

/// Four corners. Upright quads start at the card's own top left and go clockwise.
typealias Quad = [ScanPoint]

enum ScanGeometry {
    static func area(_ q: [ScanPoint]) -> Double {
        var s = 0.0
        for i in q.indices { let a = q[i], b = q[(i + 1) % q.count]; s += a.x * b.y - a.y * b.x }
        return abs(s) / 2
    }

    static func center(_ q: Quad) -> ScanPoint {
        ScanPoint(x: q.reduce(0) { $0 + $1.x } / Double(q.count), y: q.reduce(0) { $0 + $1.y } / Double(q.count))
    }

    /// The corners in turning order around their center, so every quad can be compared with every other.
    static func ordered(_ q: Quad) -> Quad {
        let c = center(q)
        let angle: [Double] = q.map { atan2($0.y - c.y, $0.x - c.x) }
        let order: [Int] = q.indices.sorted { (a: Int, b: Int) -> Bool in angle[a] != angle[b] ? angle[a] < angle[b] : a < b }
        return order.map { q[$0] }
    }

    /// The shared area of two convex quads.
    static func overlap(_ a: Quad, _ b: Quad) -> Double {
        var poly: [ScanPoint] = ordered(a)
        let clip = ordered(b)
        for i in clip.indices {
            let p = clip[i], q = clip[(i + 1) % clip.count]
            let side = { (s: ScanPoint) in (q.x - p.x) * (s.y - p.y) - (q.y - p.y) * (s.x - p.x) }
            var out: [ScanPoint] = []
            for j in poly.indices {
                let s = poly[j], e = poly[(j + 1) % poly.count], ds = side(s), de = side(e)
                if ds >= 0 { out.append(s) }
                if (ds >= 0) != (de >= 0) {
                    let t = ds / (ds - de)
                    out.append(ScanPoint(x: s.x + (e.x - s.x) * t, y: s.y + (e.y - s.y) * t))
                }
            }
            poly = out
            if poly.count < 3 { return 0 }
        }
        return area(poly)
    }

    /// How much of `a` lies inside `b`, as a share of `a`.
    static func covered(_ a: Quad, by b: Quad) -> Double {
        let s = area(a)
        return s > 0 ? overlap(a, b) / s : 0
    }

    /// The eight numbers that send a w x h picture's points to the quad's, perspective included.
    static func perspective(width w: Double, height h: Double, to quad: Quad) -> [Double]? {
        let src = [ScanPoint(x: 0, y: 0), ScanPoint(x: w, y: 0), ScanPoint(x: w, y: h), ScanPoint(x: 0, y: h)]
        var a: [[Double]] = []
        for (s, d) in zip(src, quad) {
            a.append([s.x, s.y, 1, 0, 0, 0, -d.x * s.x, -d.x * s.y, d.x])
            a.append([0, 0, 0, s.x, s.y, 1, -d.y * s.x, -d.y * s.y, d.y])
        }
        for c in 0..<8 {
            let p = (c..<8).max { abs(a[$0][c]) < abs(a[$1][c]) }!
            if abs(a[p][c]) < 1e-12 { return nil }
            a.swapAt(c, p)
            for r in 0..<8 where r != c {
                let f = a[r][c] / a[c][c]
                if f != 0 { for k in c..<9 { a[r][k] -= f * a[c][k] } }
            }
        }
        return (0..<8).map { a[$0][8] / a[$0][$0] }
    }

    /// The card inside the quad, flattened to w x h (Pillow's perspective transform with its bicubic; black outside the photo).
    static func straighten(_ img: RGBImage, _ quad: Quad, width w: Int, height h: Int) -> RGBImage {
        guard let m = perspective(width: Double(w), height: Double(h), to: quad) else { return RGBImage(width: w, height: h, pixels: [UInt8](repeating: 0, count: w * h * 3)) }
        let iw = img.width, ih = img.height
        let out = filled(w * h * 3) { dst in
            img.pixels.withUnsafeBufferPointer { src in
                inBands(h) { rows in
                    for v in rows {
                        let vv = Double(v) + 0.5
                        var o = v * w * 3
                        for u in 0..<w {
                            defer { o += 3 }
                            let uu = Double(u) + 0.5
                            let d = m[6] * uu + m[7] * vv + 1
                            var x = (m[0] * uu + m[1] * vv + m[2]) / d, y = (m[3] * uu + m[4] * vv + m[5]) / d
                            if !(x >= 0 && x < Double(iw) && y >= 0 && y < Double(ih)) { continue }
                            x -= 0.5; y -= 0.5
                            let fx = x.rounded(.down), fy = y.rounded(.down)
                            let dx = Float(x - fx), dy = Float(y - fy)
                            let x0 = Int(fx) - 1, y0 = Int(fy) - 1
                            let c0 = min(max(x0, 0), iw - 1) * 3, c1 = min(max(x0 + 1, 0), iw - 1) * 3
                            let c2 = min(max(x0 + 2, 0), iw - 1) * 3, c3 = min(max(x0 + 3, 0), iw - 1) * 3
                            @inline(__always) func at(_ i: Int) -> SIMD4<Float> { SIMD4(Float(src[i]), Float(src[i + 1]), Float(src[i + 2]), 0) }
                            @inline(__always) func row(_ yy: Int) -> SIMD4<Float> {
                                let r = yy * iw * 3
                                return cubic(at(r + c0), at(r + c1), at(r + c2), at(r + c3), dx)
                            }
                            // Pillow repeats the row before wherever the next one is outside the photo.
                            let r0 = row(min(max(y0, 0), ih - 1))
                            let r1 = y0 + 1 >= 0 && y0 + 1 < ih ? row(y0 + 1) : r0
                            let r2 = y0 + 2 >= 0 && y0 + 2 < ih ? row(y0 + 2) : r1
                            let r3 = y0 + 3 >= 0 && y0 + 3 < ih ? row(y0 + 3) : r2
                            let p = cubic(r0, r1, r2, r3, dy).clamped(lowerBound: .zero, upperBound: SIMD4(repeating: 255))
                            dst[o] = UInt8(p.x); dst[o + 1] = UInt8(p.y); dst[o + 2] = UInt8(p.z)
                        }
                    }
                }
            }
        }
        return RGBImage(width: w, height: h, pixels: out)
    }

    @inline(__always) private static func cubic(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ c: SIMD4<Float>, _ d: SIMD4<Float>, _ t: Float) -> SIMD4<Float> {
        let p2 = c - a, p3 = 2 * (a - b) + c - d, p4 = b - a + d - c
        return b + t * (p2 + t * (p3 + t * p4))
    }

    // MARK: Resizing as Pillow does it

    enum Filter { case bilinear, bicubic }

    /// Pillow's resize weights in 22-bit fixed point: for each output place, its first input place and weights.
    private static func weights(_ input: Int, _ output: Int, _ filter: Filter) -> (first: [Int], count: [Int], weights: [Int32], stride: Int) {
        let scale = Double(input) / Double(output), wide = max(scale, 1), support = (filter == .bilinear ? 1.0 : 2.0) * wide
        let stride = Int(support.rounded(.up)) * 2 + 1
        var first = [Int](repeating: 0, count: output), count = first, all = [Int32](repeating: 0, count: output * stride)
        for i in 0..<output {
            let c = (Double(i) + 0.5) * scale
            let lo = max(Int(c - support + 0.5), 0), hi = min(Int(c + support + 0.5), input)
            var w = (lo..<hi).map { k -> Double in
                let x = abs((Double(k) - c + 0.5) / wide)
                switch filter {
                case .bilinear: return x < 1 ? 1 - x : 0
                case .bicubic: return x < 1 ? ((1.5 * x - 2.5) * x) * x + 1 : x < 2 ? (((x - 5) * x + 8) * x - 4) * -0.5 : 0
                }
            }
            let sum = w.reduce(0, +)
            if sum != 0 { w = w.map { $0 / sum } }
            first[i] = lo; count[i] = hi - lo
            for (k, v) in w.enumerated() { all[i * stride + k] = Int32((v * 4_194_304 + (v < 0 ? -0.5 : 0.5)).rounded(.towardZero)) }
        }
        return (first, count, all, stride)
    }

    /// `channels` interleaved bytes per pixel, resized to w x h: first across, then down, rounded to bytes in between.
    static func resize(_ pixels: [UInt8], width iw: Int, height ih: Int, channels n: Int, to w: Int, _ h: Int, _ filter: Filter) -> [UInt8] {
        var across = pixels
        if w != iw {
            let k = weights(iw, w, filter)
            across = filled(w * ih * n) { dst in
                pixels.withUnsafeBufferPointer { src in k.weights.withUnsafeBufferPointer { ws in
                    inBands(ih, of: iw * n) { rows in
                        for y in rows {
                            for x in 0..<w {
                                let from = (y * iw + k.first[x]) * n, at = x * k.stride
                                for c in 0..<n {
                                    var s: Int32 = 2_097_152
                                    for j in 0..<k.count[x] { s &+= Int32(src[from + j * n + c]) &* ws[at + j] }
                                    dst[(y * w + x) * n + c] = UInt8(min(max(s >> 22, 0), 255))
                                }
                            }
                        }
                    }
                } }
            }
        }
        if h == ih { return across }
        let k = weights(ih, h, filter), row = w * n
        return filled(row * h) { dst in
            across.withUnsafeBufferPointer { src in k.weights.withUnsafeBufferPointer { ws in
                inBands(h, of: row * k.stride) { rows in
                    var sum = [Int32](repeating: 0, count: row)
                    sum.withUnsafeMutableBufferPointer { sum in
                        for y in rows {
                            for i in 0..<row { sum[i] = 2_097_152 }
                            for j in 0..<k.count[y] {
                                let f = ws[y * k.stride + j], from = (k.first[y] + j) * row
                                for i in 0..<row { sum[i] &+= Int32(src[from + i]) &* f }
                            }
                            for i in 0..<row { dst[y * row + i] = UInt8(min(max(sum[i] >> 22, 0), 255)) }
                        }
                    }
                }
            } }
        }
    }

    static func resize(_ img: RGBImage, to w: Int, _ h: Int, _ filter: Filter) -> RGBImage {
        RGBImage(width: w, height: h, pixels: resize(img.pixels, width: img.width, height: img.height, channels: 3, to: w, h, filter))
    }

    /// A piece of a picture; what lies outside it is black.
    static func crop(_ img: RGBImage, x: Int, y: Int, width w: Int, height h: Int) -> RGBImage {
        var out = [UInt8](repeating: 0, count: w * h * 3)
        for r in max(0, -y)..<max(max(0, -y), min(h, img.height - y)) {
            let a = max(0, x), b = min(img.width, x + w)
            if a < b { out.replaceSubrange((r * w + a - x) * 3..<(r * w + b - x) * 3, with: img.pixels[((y + r) * img.width + a) * 3..<((y + r) * img.width + b) * 3]) }
        }
        return RGBImage(width: w, height: h, pixels: out)
    }

    /// OpenCV's plain bilinear resize (no smoothing when shrinking), as the detector was trained with.
    static func bilinear(_ img: RGBImage, to w: Int, _ h: Int) -> RGBImage {
        func taps(_ count: Int, _ source: Int) -> [(Int, Int, Float)] {
            (0..<count).map { i in
                let p = (Double(i) + 0.5) * (Double(source) / Double(count)) - 0.5, f = p.rounded(.down)
                if f < 0 { return (0, min(1, source - 1), 0) }
                if Int(f) >= source - 1 { return (source - 1, source - 1, 0) }
                return (Int(f), Int(f) + 1, Float(p - f))
            }
        }
        let xs = taps(w, img.width), ys = taps(h, img.height), iw = img.width
        return RGBImage(width: w, height: h, pixels: filled(w * h * 3) { dst in
            img.pixels.withUnsafeBufferPointer { src in xs.withUnsafeBufferPointer { xs in
                inBands(h) { rows in
                    for y in rows {
                        let (a, b, fy) = ys[y], top = a * iw, bottom = b * iw
                        for x in 0..<w {
                            let (l, r, fx) = xs[x], o = (y * w + x) * 3
                            for c in 0..<3 {
                                let tl = Float(src[(top + l) * 3 + c]), bl = Float(src[(bottom + l) * 3 + c])
                                let up = tl + (Float(src[(top + r) * 3 + c]) - tl) * fx, low = bl + (Float(src[(bottom + r) * 3 + c]) - bl) * fx
                                dst[o + c] = UInt8(up + (low - up) * fy + 0.5)
                            }
                        }
                    }
                }
            } }
        })
    }

    // MARK: Gray

    /// Pillow's gray (for the number strips).
    static func luma(_ img: RGBImage) -> GrayImage { gray(img, 19595, 38470, 7471, 16) }
    /// OpenCV's gray (for the 1st Edition stamp).
    static func cvGray(_ img: RGBImage) -> GrayImage { gray(img, 9798, 19235, 3735, 15) }

    private static func gray(_ img: RGBImage, _ r: Int, _ g: Int, _ b: Int, _ shift: Int) -> GrayImage {
        GrayImage(width: img.width, height: img.height, pixels: filled(img.width * img.height) { dst in
            img.pixels.withUnsafeBufferPointer { s in
                let half = 1 << (shift - 1)
                inBands(img.height, of: img.width) { rows in
                    for i in rows.lowerBound * img.width..<rows.upperBound * img.width {
                        var v = Int(s[i * 3]) * r
                        v += Int(s[i * 3 + 1]) * g
                        v += Int(s[i * 3 + 2]) * b + half
                        dst[i] = UInt8(v >> shift)
                    }
                }
            }
        })
    }

    /// OpenCV's INTER_AREA: each new pixel is the mean of the area it covers.
    static func areaResize(_ g: GrayImage, to w: Int, _ h: Int) -> [Float] {
        func cover(_ input: Int, _ output: Int) -> [[(Int, Float)]] {
            let s = Double(input) / Double(output)
            return (0..<output).map { i in
                let a = Double(i) * s, b = min(Double(i + 1) * s, Double(input))
                return (Int(a)..<min(Int(b.rounded(.up)), input)).compactMap { k in
                    let part = min(b, Double(k + 1)) - max(a, Double(k))
                    return part > 1e-3 ? (k, Float(part / (b - a))) : nil
                }
            }
        }
        let xs = cover(g.width, w), ys = cover(g.height, h)
        var across = [Float](repeating: 0, count: w * g.height)
        g.pixels.withUnsafeBufferPointer { src in
            across.withUnsafeMutableBufferPointer { across in
                let across = UncheckedBuffer(across)
                inBands(g.height) { rows in
                    for y in rows { for x in 0..<w { var s: Float = 0; for (k, f) in xs[x] { s += Float(src[y * g.width + k]) * f }; across.base[y * w + x] = s } }
                }
            }
        }
        var out = [Float](repeating: 0, count: w * h)
        for y in 0..<h {
            for (k, f) in ys[y] { for x in 0..<w { out[y * w + x] += across[k * w + x] * f } }
            for x in 0..<w { out[y * w + x] = out[y * w + x].rounded(.toNearestOrEven) }
        }
        return out
    }

    // MARK: Helpers

    /// Bytes written in place by `body`.
    static func filled(_ count: Int, _ body: (UnsafeMutableBufferPointer<UInt8>) -> Void) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: count)
        out.withUnsafeMutableBufferPointer { body($0) }
        return out
    }

    /// The rows 0..<n shared out among the processor's cores. Little work (`of`: how much a row is) stays on this one.
    static func inBands(_ n: Int, of work: Int = 1 << 20, _ body: (Range<Int>) -> Void) {
        let bands = min(n, 8)
        if bands < 2 || n * work < 100_000 { return body(0..<n) }
        DispatchQueue.concurrentPerform(iterations: bands) { b in body(n * b / bands..<n * (b + 1) / bands) }
    }

    /// Interleaved bytes as the models want them: a plane per color, 0...1.
    static func planes(_ pixels: ArraySlice<UInt8>, into out: inout [Float], at start: Int) {
        let n = pixels.count / 3
        precondition(start >= 0 && start + 3 * n <= out.count)
        out.withUnsafeMutableBufferPointer { out in pixels.withUnsafeBufferPointer { src in
            for i in 0..<n {
                out[start + i] = Float(src[i * 3]) / 255
                out[start + n + i] = Float(src[i * 3 + 1]) / 255
                out[start + 2 * n + i] = Float(src[i * 3 + 2]) / 255
            }
        } }
    }

    /// Jobs that don't need each other, at the same time.
    static func atOnce(_ jobs: [() throws -> Void]) throws {
        var errors = [Error?](repeating: nil, count: jobs.count)
        errors.withUnsafeMutableBufferPointer { e in
            let e = UncheckedBuffer(e)
            DispatchQueue.concurrentPerform(iterations: jobs.count) { i in do { try jobs[i]() } catch { e.base[i] = error } }
        }
        if let first = errors.compactMap({ $0 }).first { throw first }
    }
}
