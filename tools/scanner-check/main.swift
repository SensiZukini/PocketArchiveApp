import Foundation

// Runs the app's own scanner (PocketArchive/Scanner, minus the camera and Core ML) on a computer. check.py starts it,
// sends it photos and answers for the models with the release's original weights; see check.py for how to use it.
//
// In:  "photo <width> <height>\n" and width x height x 3 bytes of RGB; or an answer: 8 bytes of length and 32-bit numbers.
// Out: "<model> <numbers...>\n" and 32-bit numbers (bytes for "cells"), when a model is wanted; "result <json>\n".

setvbuf(stdout, nil, _IOFBF, 1 << 20)

func readExactly(_ n: Int) -> [UInt8] {
    var out = [UInt8](repeating: 0, count: n), got = 0
    while got < n {
        let k = out.withUnsafeMutableBytes { fread($0.baseAddress! + got, 1, n - got, stdin) }
        if k <= 0 { exit(0) }
        got += k
    }
    return out
}

final class PipedModels: ScanModels {
    private let turn = NSLock()   // the scanner asks for several things at once; there is one pipe
    private func ask<T>(_ line: String, _ payload: [T]) -> [Float] {
        turn.lock(); defer { turn.unlock() }
        fputs(line + "\n", stdout)
        payload.withUnsafeBytes { _ = fwrite($0.baseAddress!, 1, $0.count, stdout) }
        fflush(stdout)
        let n = readExactly(8).withUnsafeBytes { Int($0.loadUnaligned(as: UInt64.self)) }
        let bytes = readExactly(n)
        return [Float](unsafeUninitializedCapacity: n / 4) { b, c in c = bytes.copyBytes(to: b) / 4 }
    }
    func cells(_ c: RGBImage) -> [Float] { ask("cells \(c.width) \(c.height)", c.pixels) }
    func fingerprints(_ x: [Float]) -> [Float] { ask("fingerprints \(x.count)", x) }
    func printFingerprint(_ x: [Float]) -> [Float] { ask("print \(x.count)", x) }
    /// The number reader's second half is the app's own code when the scanner folder has it.
    let layers = try? NumberLayers(folder: URL(fileURLWithPath: CommandLine.arguments[1]))
    func characters(_ x: [Float]) -> [Float] {
        guard let layers else { return ask("characters \(x.count)", x) }
        return layers.scores(ask("strips \(x.count)", x))
    }
    func languages(_ x: [Float]) -> [Float] { ask("languages \(x.count)", x) }
    func finish(_ x: [Float]) -> [Float]? { let a = ask("finish \(x.count)", x); return a.isEmpty ? nil : a }
}

let scanner = CardScanner(index: try ScanIndex(folder: URL(fileURLWithPath: CommandLine.arguments[1])), models: PipedModels())
while let line = readLine() {
    let w = line.split(separator: " ").compactMap { Int($0) }
    let photo = RGBImage(width: w[0], height: w[1], pixels: readExactly(w[0] * w[1] * 3))
    let start = Date()
    let cards = try scanner.scan(photo, languages: ["en", "ja"]).map { c -> [String: Any] in
        ["quad": c.quad.map { [$0.x, $0.y] }, "candidates": c.candidates.prefix(5).map { ["print": $0.id, "sim": $0.similarity] }, "quality": c.quality.rawValue,
         "settled": c.isSettled, "number": c.number?.text ?? "", "votes": c.number?.votes ?? 0, "other": c.otherLanguage ?? "", "stamp": c.stamp, "finish": c.finish?.scores ?? []]
    }
    let json = try JSONSerialization.data(withJSONObject: ["cards": cards, "seconds": Date().timeIntervalSince(start)])
    fputs("result " + String(data: json, encoding: .utf8)! + "\n", stdout)
    fflush(stdout)
}
