// Based on the CardCorpus Scanner, Copyright 2026 The CardCorpus Authors, Apache License 2.0 (Resources/Licenses/Apache-2.0.txt).
// Changed for Pocket Archive: rewritten in Swift, to run on an iPhone.

import Foundation
#if canImport(Accelerate)
import Accelerate
#endif

/// The numbers every stage works with, as the scanner release sets them (scanner/config.json).
struct ScanSettings: Decodable {
    struct Slot: Decodable { let cx: Double, cy: Double, w: Double, h: Double }
    struct Stamp: Decodable { let x0: Int, x1: Int, y0: Int, y1: Int, w: Int, h: Int }
    struct Fusion: Decodable { let num: Double, code: Double, set: Double, twin: Double, pick: Double, numfit: Double, prior: Double }
    struct Number: Decodable { let votes_gate: Int, numfit_gate: Double, numfit_scale: Double, numfit_abstain_votes: Int, numfit_abstain_margin: Double }
    struct Orientation: Decodable { let match_margin: Double, match_floor: Double }
    struct Rules: Decodable { let rescue_conf: Double, rescue_sim: Double, rescue_overlap: Double, junk_conf: Double, junk_sim: Double, back_sim: Double }
    let format: Int, release: String, rows: Int, prints: Int, picker_rows: Int
    let charset: String, slots: [Slot], denominators: [Int], stamps: [Stamp]
    let fusion: Fusion, number: Number, conf: Double, contain: Double, twin_gap: Double, orientation: Orientation, rules: Rules
}

enum ScannerError: Error, LocalizedError {
    case missingFile(String), badFile(String), model(String)
    var errorDescription: String? {
        switch self {
        case .missingFile(let f): "The scanner file \(f) is not installed."
        case .badFile(let f): "The scanner file \(f) could not be read."
        case .model(let m): "The scanner could not start: \(m)"
        }
    }
}

/// Everything the scanner compares a card with: a fingerprint of every English and Japanese reference picture, the print
/// picker's gallery, and what is known of each card. Fingerprints stay on disk as 16-bit numbers, mapped into memory.
final class ScanIndex {
    struct Print {
        let id: String, name: String, number: String, language: String, release: String, artwork: String, sameCard: String, released: String
        let prior: Double, pickerGroup: String
        /// The card this one repeats, name and number unchanged; nothing printed on it says which of the two it is.
        let original: String
    }

    static let dim = 512
    let settings: ScanSettings
    let prints: [Print]
    let byID: [String: Int]
    let rowPrint: [Int32]
    private let rows: Fingerprints
    private let picker: Fingerprints
    private let pickerRows: [Int: [Int]]          // print -> its rows in the picker's gallery
    private let pickerGroups: [String: [Int]]     // group -> its prints
    let backPrototype: [Float]
    private let orientHidden: [Float], orientProbe: [Float]
    let stamps: [Float]

    init(folder: URL) throws {
        func data(_ name: String, count: Int? = nil) throws -> Data {
            let url = folder.appendingPathComponent(name)
            guard let d = try? Data(contentsOf: url, options: .alwaysMapped) else { throw ScannerError.missingFile(name) }
            if let count, d.count != count { throw ScannerError.badFile(name) }
            return d
        }
        guard let s = try? JSONDecoder().decode(ScanSettings.self, from: data("config.json")), s.format == 2 else { throw ScannerError.badFile("config.json") }
        settings = s
        guard let text = String(data: try data("prints.tsv"), encoding: .utf8) else { throw ScannerError.badFile("prints.tsv") }
        prints = text.split(separator: "\n", omittingEmptySubsequences: true).map { line in
            let c = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            let at = { (i: Int) in i < c.count ? c[i] : "" }
            return Print(id: at(0), name: at(1), number: at(2), language: at(3), release: at(4), artwork: at(5), sameCard: at(6), released: at(7), prior: Double(at(8)) ?? 0, pickerGroup: at(9), original: at(10))
        }
        guard prints.count == s.prints else { throw ScannerError.badFile("prints.tsv") }
        byID = Dictionary(prints.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { a, _ in a })
        let owner = Self.array(try data("index.u32", count: s.rows * 4), of: Int32.self), pickerOwner = Self.array(try data("picker.u32", count: s.picker_rows * 4), of: Int32.self)
        let limit = Int32(s.prints)
        guard owner.allSatisfy({ $0 >= 0 && $0 < limit }), pickerOwner.allSatisfy({ $0 >= 0 && $0 < limit }) else { throw ScannerError.badFile("index.u32") }
        rowPrint = owner
        rows = Fingerprints(try data("index.f16", count: s.rows * Self.dim * 2), rows: s.rows)
        picker = Fingerprints(try data("picker.f16", count: s.picker_rows * Self.dim * 2), rows: s.picker_rows)
        pickerRows = Dictionary(grouping: pickerOwner.indices, by: { Int(pickerOwner[$0]) })
        pickerGroups = Dictionary(grouping: pickerRows.keys.sorted(), by: { [prints] in prints[$0].pickerGroup })
        let heads = Self.array(try data("heads.f32", count: (512 + 256 * 513 + 4 * 257) * 4), of: Float.self)
        backPrototype = Array(heads[0..<512]); orientHidden = Array(heads[512..<512 + 256 * 513]); orientProbe = Array(heads[(512 + 256 * 513)...])
        stamps = Self.array(try data("stamp.f32", count: s.stamps.reduce(0) { $0 + $1.w * $1.h * 8 }), of: Float.self)
    }

    private static func array<T>(_ d: Data, of: T.Type) -> [T] {
        [T](unsafeUninitializedCapacity: d.count / MemoryLayout<T>.stride) { b, n in n = d.copyBytes(to: b) / MemoryLayout<T>.stride }
    }

    /// Cosine of each fingerprint with every reference picture: `count` lists of `rows`, one after the other.
    func similarities(_ f: [Float], count: Int) -> [Float] { rows.times(f, count: count) }

    /// The probability that a fingerprint is of an upright card.
    func upright(_ f: ArraySlice<Float>) -> Float {
        let x = Array(f)
        func layer(_ w: [Float], _ v: [Float], _ out: Int) -> [Float] {
            let n = v.count + 1
            return (0..<out).map { r in var s = w[r * n + n - 1]; for i in 0..<v.count { s += w[r * n + i] * v[i] }; return s }
        }
        let logits = layer(orientProbe, layer(orientHidden, x, 256).map { max($0, 0) }, 4), top = logits.max()!
        let e = logits.map { exp($0 - top) }
        return e[0] / e.reduce(0, +)
    }

    /// The print picker's say among the printings of one painting: each one's best cosine with the card's fingerprint.
    func rivals(of print: Int) -> [Int]? {
        let g = prints[print].pickerGroup
        guard !g.isEmpty, pickerRows[print] != nil, let members = pickerGroups[g], members.count > 1 else { return nil }
        return members
    }

    func pick(_ f: [Float], among members: [Int]) -> [Int: Double] {
        Dictionary(uniqueKeysWithValues: members.map { p in (p, Double(pickerRows[p]!.map { picker.dot(f, row: $0) }.max()!)) })
    }
}

/// Rows of 512 16-bit numbers.
private final class Fingerprints {
    private let data: Data, rows: Int
    init(_ d: Data, rows: Int) { data = d; self.rows = rows }

    private func floats(_ from: Int, _ count: Int, into out: UnsafeMutablePointer<Float>) {
        let n = count * ScanIndex.dim
        data.withUnsafeBytes { raw in
            let src = raw.baseAddress!.advanced(by: from * ScanIndex.dim * 2)
            #if canImport(Accelerate)
            var a = vImage_Buffer(data: UnsafeMutableRawPointer(mutating: src), height: 1, width: vImagePixelCount(n), rowBytes: n * 2)
            var b = vImage_Buffer(data: out, height: 1, width: vImagePixelCount(n), rowBytes: n * 4)
            vImageConvert_Planar16FtoPlanarF(&a, &b, 0)
            #else
            let half = src.assumingMemoryBound(to: Float16.self)
            for i in 0..<n { out[i] = Float(half[i]) }
            #endif
        }
    }

    func dot(_ f: [Float], row: Int) -> Float {
        var v = [Float](repeating: 0, count: ScanIndex.dim)
        v.withUnsafeMutableBufferPointer { floats(row, 1, into: $0.baseAddress!) }
        var s: Float = 0
        for i in 0..<ScanIndex.dim { s += v[i] * f[i] }
        return s
    }

    /// (count x 512) · (rows x 512)ᵀ, a stretch of rows at a time on every core.
    func times(_ f: [Float], count: Int) -> [Float] {
        let dim = ScanIndex.dim, chunk = 2048, chunks = (rows + chunk - 1) / chunk, rows = rows
        var out = [Float](repeating: 0, count: count * rows)
        out.withUnsafeMutableBufferPointer { o in
            let o = UncheckedBuffer(o)
            DispatchQueue.concurrentPerform(iterations: chunks) { c in
                let from = c * chunk, n = min(chunk, rows - from)
                let m = UnsafeMutablePointer<Float>.allocate(capacity: n * dim), r = UnsafeMutablePointer<Float>.allocate(capacity: n * count)
                defer { m.deallocate(); r.deallocate() }
                floats(from, n, into: m)
                f.withUnsafeBufferPointer { f in
                    #if canImport(Accelerate)
                    var t = [Float](repeating: 0, count: dim * count)
                    vDSP_mtrans(f.baseAddress!, 1, &t, 1, vDSP_Length(dim), vDSP_Length(count))
                    vDSP_mmul(m, 1, t, 1, r, 1, vDSP_Length(n), vDSP_Length(count), vDSP_Length(dim))
                    #else
                    for i in 0..<n { for k in 0..<count {
                        var s = SIMD16<Float>.zero
                        for j in Swift.stride(from: 0, to: dim, by: 16) {
                            s += UnsafeRawPointer(m + i * dim + j).loadUnaligned(as: SIMD16<Float>.self) * UnsafeRawPointer(f.baseAddress! + k * dim + j).loadUnaligned(as: SIMD16<Float>.self)
                        }
                        r[i * count + k] = s.sum()
                    } }
                    #endif
                }
                for k in 0..<count { for i in 0..<n { o.base[k * rows + from + i] = r[i * count + k] } }
            }
        }
        return out
    }
}
