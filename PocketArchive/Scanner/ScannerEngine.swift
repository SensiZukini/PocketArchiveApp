import Foundation
import Accelerate
import CoreGraphics
import ImageIO
import Vision

/// The card scanner. It computes the same steps as pipeline/scanner_ref.py (the numpy reference that
/// ScannerParityTests compare it with): Vision finds the card's quad; both portrait turns are warped to 384 x 536,
/// resized to 224 x 312 (triangle filter), rows 44..267 kept, fingerprinted by the CardCorpus matcher (DINOv3
/// ViT-S/16, read from the pack's matcher.safetensors) and compared with the pack's English/Japanese index.
/// It never picks a card: it returns ranked catalog card ids with their cosine similarity.

/// An 8-bit RGB photo, rows top to bottom, no padding.
struct RGBImage {
    let width: Int, height: Int
    var pixels: [UInt8]

    init(width: Int, height: Int, pixels: [UInt8]) { self.width = width; self.height = height; self.pixels = pixels }

    init?(cgImage cg: CGImage) {
        let w = cg.width, h = cg.height
        var rgba = [UInt8](repeating: 0, count: w * h * 4)
        let drawn: Bool = rgba.withUnsafeMutableBytes { buf in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        var rgb = [UInt8](repeating: 0, count: w * h * 3)
        for i in 0..<(w * h) { rgb[i * 3] = rgba[i * 4]; rgb[i * 3 + 1] = rgba[i * 4 + 1]; rgb[i * 3 + 2] = rgba[i * 4 + 2] }
        self.init(width: w, height: h, pixels: rgb)
    }

    static func cgImage(contentsOf url: URL) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(src, 0, nil)
    }
}

enum ScannerError: Error, LocalizedError {
    case missingFile(String), badFile(String)
    var errorDescription: String? {
        switch self {
        case .missingFile(let f): "The scanner file \(f) is not installed. Install a pack built with --scanner."
        case .badFile(let f): "The scanner file \(f) could not be read."
        }
    }
}

struct ScanCandidate: Identifiable, Hashable {
    let cardID: String
    let similarity: Float
    var id: String { cardID }
}

struct ScanResult {
    let quad: [CGPoint]
    let turn: Int
    let candidates: [ScanCandidate]
    let embedding: [Float]
    /// The best similarity reaches the pack's floor. Below it the app says "no match" and lists nothing.
    let isMatch: Bool
}

// MARK: - Geometry and preprocessing (scanner_ref.py: homography, warp, aa_weights, resize_aa, preprocess)

enum ScanGeometry {
    static let cropW = 384, cropH = 536, resizedW = 224, resizedH = 312, cropTop = 44, side = 224
    static let mean: [Float] = [0.485, 0.456, 0.406], std: [Float] = [0.229, 0.224, 0.225]

    /// 3x3 row-major H with H * (x, y, 1) ~ dst, for 4 point pairs.
    static func homography(from src: [CGPoint], to dst: [CGPoint]) -> [Double] {
        var a = [[Double]](repeating: [Double](repeating: 0, count: 9), count: 8)
        for i in 0..<4 {
            let x = Double(src[i].x), y = Double(src[i].y), u = Double(dst[i].x), v = Double(dst[i].y)
            a[2 * i] = [x, y, 1, 0, 0, 0, -u * x, -u * y, u]
            a[2 * i + 1] = [0, 0, 0, x, y, 1, -v * x, -v * y, v]
        }
        for c in 0..<8 {   // Gaussian elimination, partial pivoting
            var p = c
            for r in (c + 1)..<8 where abs(a[r][c]) > abs(a[p][c]) { p = r }
            a.swapAt(c, p)
            for r in 0..<8 where r != c && a[c][c] != 0 {
                let f = a[r][c] / a[c][c]
                for k in c..<9 { a[r][k] -= f * a[c][k] }
            }
        }
        var h = (0..<8).map { a[$0][8] / a[$0][$0] }
        h.append(1)
        return h
    }

    /// The quad (card order TL TR BR BL, photo pixels) warped to w x h, bilinear, black outside the photo. HWC, 0...255.
    static func warp(_ img: RGBImage, quad: [CGPoint], w: Int = cropW, h: Int = cropH) -> [Float] {
        let m = homography(from: [CGPoint(x: 0, y: 0), CGPoint(x: w, y: 0), CGPoint(x: w, y: h), CGPoint(x: 0, y: h)], to: quad)
        var out = [Float](repeating: 0, count: w * h * 3)
        let iw = img.width, ih = img.height
        img.pixels.withUnsafeBufferPointer { src in
            out.withUnsafeMutableBufferPointer { dst in
                for v in 0..<h {
                    for u in 0..<w {
                        let uu = Double(u) + 0.5, vv = Double(v) + 0.5
                        let d = m[6] * uu + m[7] * vv + m[8]
                        let x = (m[0] * uu + m[1] * vv + m[2]) / d - 0.5
                        let y = (m[3] * uu + m[4] * vv + m[5]) / d - 0.5
                        let x0 = Int(x.rounded(.down)), y0 = Int(y.rounded(.down))
                        let fx = Float(x - Double(x0)), fy = Float(y - Double(y0))
                        for c in 0..<3 {
                            func tap(_ yy: Int, _ xx: Int) -> Float {
                                (xx >= 0 && xx < iw && yy >= 0 && yy < ih) ? Float(src[(yy * iw + xx) * 3 + c]) : 0
                            }
                            let top = tap(y0, x0) * (1 - fx) + tap(y0, x0 + 1) * fx
                            let bot = tap(y0 + 1, x0) * (1 - fx) + tap(y0 + 1, x0 + 1) * fx
                            dst[(v * w + u) * 3 + c] = top * (1 - fy) + bot * fy
                        }
                    }
                }
            }
        }
        return out
    }

    /// PIL's bilinear reduce: for each output index, its first input index and normalised triangle weights.
    static func aaWeights(input: Int, output: Int) -> [(Int, [Float])] {
        let scale = Double(input) / Double(output), support = max(scale, 1)
        return (0..<output).map { i in
            let c = (Double(i) + 0.5) * scale
            let lo = max(Int(c - support + 0.5), 0), hi = min(Int(c + support + 0.5), input)
            let w = (lo..<hi).map { max(0, 1 - abs((Double($0) - c + 0.5) / support)) }
            let s = w.reduce(0, +)
            return (lo, w.map { Float($0 / s) })
        }
    }

    /// HWC float image resized with aaWeights, horizontal pass then vertical.
    static func resize(_ img: [Float], w: Int, h: Int, to ow: Int, _ oh: Int) -> [Float] {
        let wx = aaWeights(input: w, output: ow), wy = aaWeights(input: h, output: oh)
        var rows = [Float](repeating: 0, count: h * ow * 3)
        for y in 0..<h {
            for (o, (lo, wt)) in wx.enumerated() {
                for c in 0..<3 {
                    var s: Float = 0
                    for (k, f) in wt.enumerated() { s += f * img[(y * w + lo + k) * 3 + c] }
                    rows[(y * ow + o) * 3 + c] = s
                }
            }
        }
        var out = [Float](repeating: 0, count: oh * ow * 3)
        for (o, (lo, wt)) in wy.enumerated() {
            for x in 0..<ow {
                for c in 0..<3 {
                    var s: Float = 0
                    for (k, f) in wt.enumerated() { s += f * rows[((lo + k) * ow + x) * 3 + c] }
                    out[(o * ow + x) * 3 + c] = s
                }
            }
        }
        return out
    }

    /// A 384 x 536 crop -> the matcher's input, CHW 3 x 224 x 224, ImageNet-normalised.
    static func preprocess(_ crop: [Float]) -> [Float] {
        let r = resize(crop, w: cropW, h: cropH, to: resizedW, resizedH)
        var x = [Float](repeating: 0, count: 3 * side * side)
        for y in 0..<side {
            for xx in 0..<side {
                for c in 0..<3 {
                    x[c * side * side + y * side + xx] = (r[((y + cropTop) * resizedW + xx) * 3 + c] / 255 - mean[c]) / std[c]
                }
            }
        }
        return x
    }

    /// Corners sorted by angle round the centre, rolled so the first edge is a short one; that turn and its half turn.
    static func portraitTurns(_ quad: [CGPoint]) -> [[CGPoint]] {
        let cx = quad.map(\.x).reduce(0, +) / 4, cy = quad.map(\.y).reduce(0, +) / 4
        let q = quad.enumerated().sorted { a, b in
            let ta = atan2(Double(a.element.y - cy), Double(a.element.x - cx)), tb = atan2(Double(b.element.y - cy), Double(b.element.x - cx))
            return ta != tb ? ta < tb : a.offset < b.offset
        }.map(\.element)
        func len(_ a: CGPoint, _ b: CGPoint) -> Double { hypot(Double(a.x - b.x), Double(a.y - b.y)) }
        let s = len(q[0], q[1]) <= len(q[1], q[2]) ? 0 : 1
        func roll(_ k: Int) -> [CGPoint] { (0..<4).map { q[($0 + k) % 4] } }
        return [roll(s), roll(s + 2)]
    }
}

// MARK: - The matcher (scanner_ref.py: Matcher)

final class Matcher {
    private let p: [String: [Float]]
    private let sin: [Float], cos: [Float]   // 196 x 64 RoPE tables
    static let dim = 384, heads = 6, headDim = 64, prefix = 5, grid = 14, tokens = 201, out = 512

    init(url: URL) throws {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), data.count > 8 else { throw ScannerError.missingFile(url.lastPathComponent) }
        let n = data.prefix(8).withUnsafeBytes { $0.loadUnaligned(as: UInt64.self) }.littleEndian
        guard let head = try? JSONSerialization.jsonObject(with: data.subdata(in: 8..<(8 + Int(n)))) as? [String: Any] else {
            throw ScannerError.badFile(url.lastPathComponent)
        }
        var p = [String: [Float]]()
        for (k, v) in head where k != "__metadata__" {
            guard let t = v as? [String: Any], t["dtype"] as? String == "F32", let off = t["data_offsets"] as? [Int], off.count == 2 else {
                throw ScannerError.badFile(url.lastPathComponent)
            }
            let start = 8 + Int(n) + off[0], count = (off[1] - off[0]) / 4
            var a = [Float](repeating: 0, count: count)
            a.withUnsafeMutableBytes { _ = data.copyBytes(to: $0, from: start..<(start + count * 4)) }
            p[k] = a
        }
        self.p = p
        // timm RotaryEmbeddingDinoV3: periods 100^(2i/32), 0.5-centred coords in [-1, 1], (h, w) angles, half layout
        var s = [Float](repeating: 0, count: 196 * 64), c = s
        let periods = (0..<16).map { powf(100, 2 * Float($0) / 32) }
        for r in 0..<Self.grid {
            for col in 0..<Self.grid {
                let ch = (Float(r) + 0.5) / Float(Self.grid) * 2 - 1, cw = (Float(col) + 0.5) / Float(Self.grid) * 2 - 1
                for i in 0..<16 {
                    let ah = 2 * Float.pi * ch / periods[i], aw = 2 * Float.pi * cw / periods[i]
                    for (j, a) in [(i, ah), (16 + i, aw), (32 + i, ah), (48 + i, aw)] {
                        s[(r * Self.grid + col) * 64 + j] = sinf(a); c[(r * Self.grid + col) * 64 + j] = cosf(a)
                    }
                }
            }
        }
        sin = s; cos = c
        for k in ["backbone.cls_token", "backbone.reg_token", "proj.weight", "backbone.patch_embed.proj.weight"] where p[k] == nil {
            throw ScannerError.badFile(url.lastPathComponent)
        }
    }

    private func w(_ k: String) -> [Float] { p[k]! }

    /// y (m x n) = x (m x k) * W^T + b, W row-major n x k (a torch Linear).
    private func linear(_ x: [Float], _ m: Int, _ k: Int, _ wk: String, _ bk: String?) -> [Float] {
        let wt = w(wk), n = wt.count / k
        var y = [Float](repeating: 0, count: m * n)
        if let bk { let b = w(bk); for i in 0..<m { for j in 0..<n { y[i * n + j] = b[j] } } }
        cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, Int32(m), Int32(n), Int32(k), 1, x, Int32(k), wt, Int32(k), bk == nil ? 0 : 1, &y, Int32(n))
        return y
    }

    private func layerNorm(_ x: [Float], _ g: String, _ b: String) -> [Float] {
        let gw = w(g), bw = w(b), d = Self.dim, rows = x.count / d
        var y = [Float](repeating: 0, count: x.count)
        for r in 0..<rows {
            var mean: Float = 0, sq: Float = 0
            for j in 0..<d { mean += x[r * d + j] }
            mean /= Float(d)
            for j in 0..<d { let t = x[r * d + j] - mean; sq += t * t }
            let inv = 1 / sqrtf(sq / Float(d) + 1e-5)
            for j in 0..<d { y[r * d + j] = (x[r * d + j] - mean) * inv * gw[j] + bw[j] }
        }
        return y
    }

    /// x: CHW 3 x 224 x 224 -> unit-length 512-d fingerprint.
    func embed(_ x: [Float]) -> [Float] {
        let d = Self.dim, n = Self.tokens, g = Self.grid, hd = Self.headDim
        var patches = [Float](repeating: 0, count: g * g * 768)
        for gy in 0..<g { for gx in 0..<g { for c in 0..<3 { for ky in 0..<16 { for kx in 0..<16 {
            patches[(gy * g + gx) * 768 + c * 256 + ky * 16 + kx] = x[c * 224 * 224 + (gy * 16 + ky) * 224 + gx * 16 + kx]
        } } } } }
        var t = w("backbone.cls_token") + w("backbone.reg_token") + linear(patches, g * g, 768, "backbone.patch_embed.proj.weight", "backbone.patch_embed.proj.bias")
        for i in 0..<12 {
            let b = "backbone.blocks.\(i)."
            let qkv = linear(layerNorm(t, b + "norm1.weight", b + "norm1.bias"), n, d, b + "attn.qkv.weight", nil)
            var att = [Float](repeating: 0, count: n * d)
            for h in 0..<Self.heads {
                var q = [Float](repeating: 0, count: n * hd), k = q, v = q
                for tok in 0..<n {
                    for e in 0..<hd {
                        q[tok * hd + e] = qkv[tok * 3 * d + h * hd + e]
                        k[tok * hd + e] = qkv[tok * 3 * d + d + h * hd + e]
                        v[tok * hd + e] = qkv[tok * 3 * d + 2 * d + h * hd + e]
                    }
                }
                for tok in Self.prefix..<n {   // RoPE on patch tokens: x * cos + rotate_half(x) * sin
                    let pos = (tok - Self.prefix) * 64, o = tok * hd
                    let q0 = Array(q[o..<(o + hd)]), k0 = Array(k[o..<(o + hd)])
                    for e in 0..<hd {
                        let r = e < 32 ? e + 32 : e - 32, sign: Float = e < 32 ? -1 : 1
                        q[o + e] = q0[e] * cos[pos + e] + sign * q0[r] * sin[pos + e]
                        k[o + e] = k0[e] * cos[pos + e] + sign * k0[r] * sin[pos + e]
                    }
                }
                var s = [Float](repeating: 0, count: n * n)
                cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, Int32(n), Int32(n), Int32(hd), 1 / sqrtf(Float(hd)), q, Int32(hd), k, Int32(hd), 0, &s, Int32(n))
                for r in 0..<n {   // clamped logits (the tower's logit_limit), then softmax
                    var mx = -Float.infinity
                    for j in 0..<n { let z = min(max(s[r * n + j], -64000), 64000); s[r * n + j] = z; mx = max(mx, z) }
                    var sum: Float = 0
                    for j in 0..<n { let e = expf(s[r * n + j] - mx); s[r * n + j] = e; sum += e }
                    for j in 0..<n { s[r * n + j] /= sum }
                }
                var o = [Float](repeating: 0, count: n * hd)
                cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasNoTrans, Int32(n), Int32(hd), Int32(n), 1, s, Int32(n), v, Int32(hd), 0, &o, Int32(hd))
                for tok in 0..<n { for e in 0..<hd { att[tok * d + h * hd + e] = o[tok * hd + e] } }
            }
            let proj = linear(att, n, d, b + "attn.proj.weight", b + "attn.proj.bias"), g1 = w(b + "gamma_1")
            for j in 0..<(n * d) { t[j] += g1[j % d] * proj[j] }
            var m = linear(layerNorm(t, b + "norm2.weight", b + "norm2.bias"), n, d, b + "mlp.fc1.weight", b + "mlp.fc1.bias")
            for j in 0..<m.count { m[j] = 0.5 * m[j] * (1 + erff(m[j] / Float(2).squareRoot())) }
            let m2 = linear(m, n, 4 * d, b + "mlp.fc2.weight", b + "mlp.fc2.bias"), g2 = w(b + "gamma_2")
            for j in 0..<(n * d) { t[j] += g2[j % d] * m2[j] }
        }
        t = layerNorm(t, "backbone.norm.weight", "backbone.norm.bias")
        var pooled = [Float](repeating: 0, count: d)
        for tok in Self.prefix..<n { for j in 0..<d { pooled[j] += t[tok * d + j] } }
        for j in 0..<d { pooled[j] /= Float(n - Self.prefix) }
        var f = linear(pooled, 1, d, "proj.weight", nil)
        let norm = sqrtf(f.reduce(0) { $0 + $1 * $1 })
        for j in 0..<f.count { f[j] /= norm }
        return f
    }
}

// MARK: - The index (scanner_ref.py: Index)

final class ScanIndex {
    let prints: [String]
    private let matrix: [Float]
    static let topRows = 20, maxCandidates = 10, dim = 512

    init(folder: URL) throws {
        guard let text = try? String(contentsOf: folder.appendingPathComponent("prints.txt"), encoding: .utf8) else { throw ScannerError.missingFile("prints.txt") }
        prints = text.components(separatedBy: "\n")
        guard let raw = try? Data(contentsOf: folder.appendingPathComponent("index.f16"), options: .mappedIfSafe) else { throw ScannerError.missingFile("index.f16") }
        guard raw.count == prints.count * Self.dim * 2 else { throw ScannerError.badFile("index.f16") }
        var m = [Float](repeating: 0, count: prints.count * Self.dim)
        let count = m.count
        raw.withUnsafeBytes { src in
            m.withUnsafeMutableBytes { dst in
                var s = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: src.baseAddress!), height: 1, width: vImagePixelCount(count), rowBytes: count * 2)
                var d = vImage_Buffer(data: dst.baseAddress!, height: 1, width: vImagePixelCount(count), rowBytes: count * 4)
                _ = vImageConvert_Planar16FtoPlanarF(&s, &d, 0)
            }
        }
        matrix = m
    }

    /// Best rows first (ties: lower row), one entry per card, at most maxCandidates.
    func search(_ f: [Float]) -> [ScanCandidate] {
        let rows = prints.count
        var sims = [Float](repeating: 0, count: rows)
        cblas_sgemv(CblasRowMajor, CblasNoTrans, Int32(rows), Int32(Self.dim), 1, matrix, Int32(Self.dim), f, 1, 0, &sims, 1)
        var top: [(Float, Int)] = []
        for r in 0..<rows where top.count < Self.topRows || sims[r] > top[top.count - 1].0 {
            let at = top.firstIndex { sims[r] > $0.0 } ?? top.count
            top.insert((sims[r], r), at: at)
            if top.count > Self.topRows { top.removeLast() }
        }
        var out: [ScanCandidate] = [], seen = Set<String>()
        for (s, r) in top where !seen.contains(prints[r]) {
            seen.insert(prints[r]); out.append(ScanCandidate(cardID: prints[r], similarity: s))
            if out.count == Self.maxCandidates { break }
        }
        return out
    }
}

// MARK: - The scanner

final class CardScanner {
    let matcher: Matcher
    let index: ScanIndex
    let floor: Float

    static var installedFolder: URL { CatalogLocation.active.appendingPathComponent("scanner", isDirectory: true) }
    static var isInstalled: Bool { FileManager.default.fileExists(atPath: installedFolder.appendingPathComponent("config.json").path) }

    init(folder: URL) throws {
        guard let cfg = try? JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("config.json"))) as? [String: Any],
              let floor = cfg["sim_floor"] as? Double else { throw ScannerError.missingFile("config.json") }
        self.floor = Float(floor)
        matcher = try Matcher(url: folder.appendingPathComponent("matcher.safetensors"))
        index = try ScanIndex(folder: folder)
    }

    /// Both portrait turns of the quad; the turn whose best index row is higher wins (upstream's rule without the
    /// orientation head).
    func scan(_ img: RGBImage, quad: [CGPoint]) -> ScanResult {
        var best: ScanResult?
        for (turn, q) in ScanGeometry.portraitTurns(quad).enumerated() {
            let f = matcher.embed(ScanGeometry.preprocess(ScanGeometry.warp(img, quad: q)))
            let c = index.search(f)
            if best == nil || (c.first?.similarity ?? -2) > (best!.candidates.first?.similarity ?? -2) {
                best = ScanResult(quad: q, turn: turn, candidates: c, embedding: f, isMatch: (c.first?.similarity ?? -2) >= floor)
            }
        }
        return best!
    }

    /// Vision's most confident card-shaped rectangle, in photo pixels (origin top left), or nil.
    static func detectQuad(_ cg: CGImage) -> [CGPoint]? {
        let req = VNDetectRectanglesRequest()
        req.minimumAspectRatio = 0.5      // cards are 63 x 88 (0.72); perspective moves it
        req.maximumAspectRatio = 0.95
        req.minimumSize = 0.15
        req.quadratureTolerance = 30
        req.minimumConfidence = 0.3
        req.maximumObservations = 1
        do { try VNImageRequestHandler(cgImage: cg, options: [:]).perform([req]) } catch { return nil }
        guard let r = req.results?.first else { return nil }
        let w = CGFloat(cg.width), h = CGFloat(cg.height)
        return [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft].map { CGPoint(x: $0.x * w, y: (1 - $0.y) * h) }
    }

    /// Detect, then scan. nil when no card is found.
    func scan(_ cg: CGImage) -> ScanResult? {
        guard let quad = Self.detectQuad(cg), let img = RGBImage(cgImage: cg) else { return nil }
        return scan(img, quad: quad)
    }
}
