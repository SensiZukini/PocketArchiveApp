// Temporary: one prediction of the card finder. <model.mlpackage> <cpu|gpu|neural|all> <width> <height> <none|frequent|infrequent|fast>
// The numbers go to stdout, anything to say to stderr.
import CoreML
import CoreVideo
import Foundation

let a = CommandLine.arguments
func say(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }
let config = MLModelConfiguration()
config.computeUnits = ["cpu": .cpuOnly, "gpu": .cpuAndGPU, "neural": .cpuAndNeuralEngine, "all": .all][a[2]]!
if a[5] != "none" {
    var h = MLOptimizationHints()
    if a[5] == "fast" { h.specializationStrategy = .fastPrediction } else { h.reshapeFrequency = a[5] == "frequent" ? .frequent : .infrequent }
    config.optimizationHints = h
}
let w = Int(a[3])!, h = Int(a[4])!
do {
    let model = try MLModel(contentsOf: try await MLModel.compileModel(at: URL(fileURLWithPath: a[1])), configuration: config)
    let value: MLFeatureValue
    if a[1].hasSuffix("tensor.mlpackage") {
        var x = [Float](repeating: 0, count: 3 * w * h)
        for i in 0..<w * h { for c in 0..<3 { x[c * w * h + i] = Float((i * 3 + c) % 251) / 255 } }
        value = MLFeatureValue(shapedArray: MLShapedArray<Float>(scalars: x, shape: [1, 3, h, w]))
    } else {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, w, h, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &made)
        let p = made!
        CVPixelBufferLockBaseAddress(p, [])
        let to = CVPixelBufferGetBaseAddress(p)!.assumingMemoryBound(to: UInt8.self), row = CVPixelBufferGetBytesPerRow(p)
        for y in 0..<h { for x in 0..<w { for c in 0..<3 { to[y * row + x * 4 + 2 - c] = UInt8(((y * w + x) * 3 + c) % 251) }; to[y * row + x * 4 + 3] = 255 } }
        CVPixelBufferUnlockBaseAddress(p, [])
        value = MLFeatureValue(pixelBuffer: p)
    }
    var numbers: [Float] = [], took: [String] = []
    for _ in 1...3 {
        let start = Date()
        let out = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["image": value]))
        took.append(String(format: "%.2f", Date().timeIntervalSince(start)))
        numbers = MLShapedArray<Float>(converting: out.featureValue(for: "cells")!.multiArrayValue!).scalars
    }
    say("\(took.joined(separator: ", ")) s")
    numbers.withUnsafeBytes { FileHandle.standardOutput.write(Data($0)) }
} catch { say("\(error)"); exit(3) }
