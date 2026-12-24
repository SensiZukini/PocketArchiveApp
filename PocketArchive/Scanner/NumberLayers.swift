import Foundation
#if canImport(Accelerate)
import Accelerate
#endif

/// The number reader's second half: two two-way LSTM layers and the scores per character, as PyTorch computes them. Core ML
/// keeps such layers off the neural engine and takes far longer over them than over the rest of the reader, so they are
/// worked out here, as matrix products over many strips at once.
struct NumberLayers {
    static let file = "number-layers.f32"
    static let input = 192, hidden = 128, frames = 96, layers = 2

    /// One direction of one layer: weights turned so that a row of numbers times them gives a row.
    private struct Way { let fromInput: [Float], fromHidden: [Float], bias: [Float], inputs: Int }
    private let ways: [Way]              // layer 0 forward, layer 0 backward, layer 1 forward, layer 1 backward
    private let head: [Float], headBias: [Float]
    let classes: Int

    /// From a scanner folder of a pack.
    init(folder: URL) throws {
        struct Reader: Decodable { let charset: String }
        guard let d = try? Data(contentsOf: folder.appendingPathComponent(Self.file)) else { throw ScannerError.missingFile(Self.file) }
        guard let r = try? JSONDecoder().decode(Reader.self, from: Data(contentsOf: folder.appendingPathComponent("config.json"))) else { throw ScannerError.badFile("config.json") }
        var w = [Float](repeating: 0, count: d.count / 4)
        _ = w.withUnsafeMutableBytes { d.copyBytes(to: $0) }
        try self.init(w, classes: r.charset.count + 1)
    }

    /// The weights in the order pipeline/build_scanner.py writes them.
    init(_ w: [Float], classes: Int) throws {
        var at = 0
        func take(_ n: Int) throws -> [Float] {
            guard at + n <= w.count else { throw ScannerError.badFile(Self.file) }
            defer { at += n }
            return Array(w[at..<at + n])
        }
        let h = Self.hidden
        var ways: [Way] = []
        for layer in 0..<Self.layers { for _ in 0..<2 {
            let n = layer == 0 ? Self.input : 2 * h
            ways.append(Way(fromInput: try take(n * 4 * h), fromHidden: try take(h * 4 * h), bias: try take(4 * h), inputs: n))
        } }
        self.ways = ways
        head = try take(2 * h * classes); headBias = try take(classes)
        guard at == w.count else { throw ScannerError.badFile(Self.file) }
        self.classes = classes
    }

    /// strips x 192 x 96 (what the first half makes of them) -> strips x 96 x classes
    func scores(_ x: [Float]) -> [Float] {
        let strips = x.count / (Self.frames * Self.input), bands = min(max(strips, 1), 6)
        var out = [Float](repeating: 0, count: strips * Self.frames * classes)
        out.withUnsafeMutableBufferPointer { o in
            let o = UncheckedBuffer(o)
            DispatchQueue.concurrentPerform(iterations: bands) { b in
                let mine = strips * b / bands..<strips * (b + 1) / bands
                band(x, mine, into: o.base + mine.lowerBound * Self.frames * classes)
            }
        }
        return out
    }

    private func band(_ x: [Float], _ strips: Range<Int>, into out: UnsafeMutablePointer<Float>) {
        let n = strips.count, T = Self.frames, h = Self.hidden
        // Frame by frame, each with all strips, as the layers go through them.
        var now = [Float](repeating: 0, count: T * n * Self.input)
        for s in 0..<n { for i in 0..<Self.input {
            let from = ((strips.lowerBound + s) * Self.input + i) * T
            for t in 0..<T { now[(t * n + s) * Self.input + i] = x[from + t] }
        } }
        for layer in 0..<Self.layers {
            var next = [Float](repeating: 0, count: T * n * 2 * h)
            run(ways[layer * 2], now, n, backward: false, into: &next, at: 0)
            run(ways[layer * 2 + 1], now, n, backward: true, into: &next, at: h)
            now = next
        }
        var scores = [Float](repeating: 0, count: T * n * classes)
        now.withUnsafeBufferPointer { a in head.withUnsafeBufferPointer { b in scores.withUnsafeMutableBufferPointer { c in
            Self.product(a.baseAddress!, b.baseAddress!, c.baseAddress!, rows: T * n, inner: 2 * h, columns: classes)
        } } }
        for t in 0..<T { for s in 0..<n { for k in 0..<classes { out[(s * T + t) * classes + k] = scores[(t * n + s) * classes + k] + headBias[k] } } }
    }

    private func run(_ w: Way, _ x: [Float], _ n: Int, backward: Bool, into out: inout [Float], at place: Int) {
        let T = Self.frames, h = Self.hidden, g = 4 * h
        var fromInput = [Float](repeating: 0, count: T * n * g), gates = [Float](repeating: 0, count: n * g)
        var state = [Float](repeating: 0, count: n * h), cell = state, shown = state
        x.withUnsafeBufferPointer { a in w.fromInput.withUnsafeBufferPointer { b in fromInput.withUnsafeMutableBufferPointer { c in
            Self.product(a.baseAddress!, b.baseAddress!, c.baseAddress!, rows: T * n, inner: w.inputs, columns: g)
        } } }
        w.fromHidden.withUnsafeBufferPointer { weights in w.bias.withUnsafeBufferPointer { bias in fromInput.withUnsafeBufferPointer { fromInput in
        gates.withUnsafeMutableBufferPointer { gates in state.withUnsafeMutableBufferPointer { state in cell.withUnsafeMutableBufferPointer { cell in
        shown.withUnsafeMutableBufferPointer { shown in out.withUnsafeMutableBufferPointer { out in
            for step in 0..<T {
                let t = backward ? T - 1 - step : step
                Self.product(state.baseAddress!, weights.baseAddress!, gates.baseAddress!, rows: n, inner: h, columns: g)
                // In, forget, new, out. The logistic function is a tanh of half the number.
                for s in 0..<n {
                    let r = s * g, f = (t * n + s) * g
                    for i in 0..<g { gates[r + i] += fromInput[f + i] + bias[i] }
                    for i in 0..<2 * h { gates[r + i] *= 0.5 }
                    for i in 3 * h..<g { gates[r + i] *= 0.5 }
                }
                Self.tanh(gates.baseAddress!, n * g)
                for s in 0..<n {
                    let r = s * g, c = s * h
                    for i in 0..<h { cell[c + i] = (gates[r + h + i] * 0.5 + 0.5) * cell[c + i] + (gates[r + i] * 0.5 + 0.5) * gates[r + 2 * h + i]; shown[c + i] = cell[c + i] }
                }
                Self.tanh(shown.baseAddress!, n * h)
                for s in 0..<n {
                    let r = s * g + 3 * h, c = s * h, o = (t * n + s) * 2 * h + place
                    for i in 0..<h { let v = (gates[r + i] * 0.5 + 0.5) * shown[c + i]; state[c + i] = v; out[o + i] = v }
                }
            }
        } } } } } } } }
    }

    private static func tanh(_ v: UnsafeMutablePointer<Float>, _ n: Int) {
        #if canImport(Accelerate)
        var count = Int32(n)
        vvtanhf(v, v, &count)
        #else
        for i in 0..<n { v[i] = Foundation.tanh(v[i]) }
        #endif
    }

    /// c = a · b
    private static func product(_ a: UnsafePointer<Float>, _ b: UnsafePointer<Float>, _ c: UnsafeMutablePointer<Float>, rows: Int, inner: Int, columns: Int) {
        #if canImport(Accelerate)
        vDSP_mmul(a, 1, b, 1, c, 1, vDSP_Length(rows), vDSP_Length(columns), vDSP_Length(inner))
        #else
        for r in 0..<rows {
            let to = c + r * columns
            for k in 0..<columns { to[k] = 0 }
            for j in 0..<inner { let f = a[r * inner + j], from = b + j * columns; for k in 0..<columns { to[k] += f * from[k] } }
        }
        #endif
    }
}
