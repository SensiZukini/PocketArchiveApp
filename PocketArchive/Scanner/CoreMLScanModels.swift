import CoreML
import CoreVideo
import Foundation

/// The scanner's five models on the iPhone's own chip. The pack brings them as Core ML packages; they are compiled for
/// this phone once and the result is kept.
final class CoreMLScanModels: ScanModels {
    static let names = ["detector", "matcher", "picker", "number-reader", "language"]
    private let detector: MLModel, matcher: MLModel, picker: MLModel, reader: MLModel, language: MLModel

    /// The models in `folder` (a scanner folder from a pack), compiled into `cache` unless they already are.
    init(folder: URL, cache: URL) async throws {
        var loaded: [MLModel] = []
        let config = MLModelConfiguration()
        #if targetEnvironment(simulator)
        config.computeUnits = .cpuOnly
        #else
        config.computeUnits = .all
        #endif
        for name in Self.names {
            do { loaded.append(try await MLModel.load(contentsOf: Self.compiled(name, folder, cache), configuration: config)) }
            catch let e as ScannerError { throw e }
            catch { throw ScannerError.model("\(name): \(error.localizedDescription)") }
        }
        detector = loaded[0]; matcher = loaded[1]; picker = loaded[2]; reader = loaded[3]; language = loaded[4]
    }

    /// Compiled models are named after the hash the pack gives them, so a newer model never meets an old copy.
    private static func compiled(_ name: String, _ folder: URL, _ cache: URL) async throws -> URL {
        struct Listed: Decodable { let models: [String: String] }
        guard let list = try? JSONDecoder().decode(Listed.self, from: Data(contentsOf: folder.appendingPathComponent("config.json"))), let hash = list.models[name]
        else { throw ScannerError.badFile("config.json") }
        let fm = FileManager.default, kept = cache.appendingPathComponent("\(name)-\(hash).mlmodelc")
        if fm.fileExists(atPath: kept.path) { return kept }
        let source = folder.appendingPathComponent("\(name).mlpackage")
        guard fm.fileExists(atPath: source.path) else { throw ScannerError.missingFile(source.lastPathComponent) }
        let made = try await MLModel.compileModel(at: source)
        try fm.createDirectory(at: cache, withIntermediateDirectories: true)
        for old in (try? fm.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil)) ?? [] where old.lastPathComponent.hasPrefix("\(name)-") { try? fm.removeItem(at: old) }
        try fm.moveItem(at: made, to: kept)
        return kept
    }

    // MARK: ScanModels

    func cells(_ c: RGBImage) throws -> [Float] {
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, c.width, c.height, kCVPixelFormatType_32BGRA, [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &made)
        guard let made else { throw ScannerError.model("no memory for the photo") }
        c.write(to: made)
        return try run(detector, "image", MLFeatureValue(pixelBuffer: made), "cells", count: 15 * (c.width / 4) * (c.height / 4))
    }
    func fingerprints(_ x: [Float]) throws -> [Float] { try run(matcher, "cards", array(x, [4, 3, 224, 224]), "fingerprints", count: 4 * 512) }
    func printFingerprint(_ x: [Float]) throws -> [Float] { try run(picker, "card", array(x, [1, 3, 448, 320]), "fingerprint", count: 512) }
    func characters(_ x: [Float]) throws -> [Float] { try run(reader, "strips", array(x, [180, 1, 48, 384]), "logits", count: nil) }
    func languages(_ x: [Float]) throws -> [Float] { try run(language, "card", array(x, [1, 3, 336, 448]), "logits", count: CardLanguage.codes.count) }

    private func array(_ x: [Float], _ shape: [Int]) throws -> MLFeatureValue {
        MLFeatureValue(shapedArray: MLShapedArray<Float>(scalars: x, shape: shape))
    }

    private func run(_ model: MLModel, _ input: String, _ value: MLFeatureValue, _ output: String, count: Int?) throws -> [Float] {
        let out = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: [input: value]))
        guard let a = out.featureValue(for: output)?.multiArrayValue else { throw ScannerError.model("no \(output)") }
        let numbers = MLShapedArray<Float>(converting: a).scalars   // in order, whatever padding the chip left between rows
        guard count == nil || numbers.count == count else { throw ScannerError.model("\(output) has \(numbers.count) numbers") }
        return numbers
    }
}
