import CoreML
import CoreVideo
import Foundation

/// The scanner's models on the iPhone's own chip. The pack brings them as Core ML packages; they are compiled for
/// this phone once and the result is kept.
final class CoreMLScanModels: ScanModels {
    private let detector: SafeModel<MLModel>, matcher: SafeModel<MLModel>, picker: SafeModel<MLModel>, language: SafeModel<MLModel>, finish: SafeModel<MLModel>?
    /// The number reader: whole in the first packs; since then its first half, with the second in `layers`.
    private let reader: SafeModel<MLModel>, layers: NumberLayers?
    private static let halfBatch = 60
    /// The models that this phone's fast chips got wrong and its processor took over.
    var moved: [String] { [("detector", detector), ("matcher", matcher), ("picker", picker), ("language", language), ("number-reader", reader)].filter(\.1.moved).map(\.0) + (finish?.moved == true ? ["finish"] : []) }

    /// The models a scanner folder brings that this app runs, and what their compiled copies are called.
    static func needed(in folder: URL) throws -> [(name: String, copy: String)] {
        struct Listed: Decodable { let models: [String: String] }
        guard let l = try? JSONDecoder().decode(Listed.self, from: Data(contentsOf: folder.appendingPathComponent("config.json"))).models else { throw ScannerError.badFile("config.json") }
        let names = ["detector", "matcher", "picker", "language", l["number-strips"] == nil ? "number-reader" : "number-strips"] + (l["finish"] == nil ? [] : ["finish"])
        return try names.map { n in
            guard let hash = l[n] else { throw ScannerError.badFile("config.json") }
            return (n, "\(n)-\(hash).mlmodelc")
        }
    }

    /// The models in `folder` (a scanner folder from a pack), compiled into `cache` unless they already are.
    init(folder: URL, cache: URL, units: MLComputeUnits = .all) async throws {
        var loaded: [String: SafeModel<MLModel>] = [:]
        let config = MLModelConfiguration(), processor = MLModelConfiguration()
        processor.computeUnits = .cpuOnly
        #if targetEnvironment(simulator)
        config.computeUnits = .cpuOnly
        #else
        config.computeUnits = units
        #endif
        let needed = try Self.needed(in: folder)
        for (name, copy) in needed {
            do {
                let file = try await Self.compiled(name, copy, folder, cache)
                loaded[name] = SafeModel(try await MLModel.load(contentsOf: file, configuration: config)) { try MLModel(contentsOf: file, configuration: processor) }
            }
            catch let e as ScannerError { throw e }
            catch { throw ScannerError.model("\(name): \(error.localizedDescription)") }
        }
        detector = loaded["detector"]!; matcher = loaded["matcher"]!; picker = loaded["picker"]!; language = loaded["language"]!; finish = loaded["finish"]
        reader = loaded["number-strips"] ?? loaded["number-reader"]!
        layers = loaded["number-strips"] == nil ? nil : try NumberLayers(folder: folder)
        // Copies of models from an older pack.
        let kept = Set(needed.map(\.copy)), fm = FileManager.default
        for f in (try? fm.contentsOfDirectory(at: cache, includingPropertiesForKeys: nil)) ?? [] where f.pathExtension == "mlmodelc" && !kept.contains(f.lastPathComponent) { try? fm.removeItem(at: f) }
    }

    /// Compiled models are named after the hash the pack gives them, so a newer model never meets an old copy.
    private static func compiled(_ name: String, _ copy: String, _ folder: URL, _ cache: URL) async throws -> URL {
        let fm = FileManager.default, kept = cache.appendingPathComponent(copy)
        if fm.fileExists(atPath: kept.path) { return kept }
        let source = folder.appendingPathComponent("\(name).mlpackage")
        guard fm.fileExists(atPath: source.path) else { throw ScannerError.missingFile(source.lastPathComponent) }
        let made = try await MLModel.compileModel(at: source)
        try fm.createDirectory(at: cache, withIntermediateDirectories: true)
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
    func characters(_ x: [Float]) throws -> [Float] {
        guard let layers else { return try run(reader, "strips", array(x, [180, 1, 48, 384]), "logits", count: nil) }
        let size = Self.halfBatch * 48 * 384, half = Self.halfBatch * NumberLayers.input * NumberLayers.frames
        var features: [Float] = []
        features.reserveCapacity(x.count / size * half)
        for from in stride(from: 0, to: x.count, by: size) {
            features += try run(reader, "strips", array(Array(x[from..<from + size]), [Self.halfBatch, 1, 48, 384]), "features", count: half)
        }
        return layers.scores(features)
    }
    func languages(_ x: [Float]) throws -> [Float] { try run(language, "card", array(x, [1, 3, 336, 448]), "logits", count: CardLanguage.codes.count) }
    func finish(_ x: [Float]) throws -> [Float]? {
        try finish.map { try run($0, "card", array(x, [1, 3, CardFinish.height, CardFinish.width]), "logits", count: CardFinish.Kind.allCases.count) }
    }

    private func array(_ x: [Float], _ shape: [Int]) throws -> MLFeatureValue {
        MLFeatureValue(shapedArray: MLShapedArray<Float>(scalars: x, shape: shape))
    }

    private func run(_ model: SafeModel<MLModel>, _ input: String, _ value: MLFeatureValue, _ output: String, count: Int?) throws -> [Float] {
        try model.answer { try Self.ask($0, input, value, output, count: count) }
    }
    private static func ask(_ model: MLModel, _ input: String, _ value: MLFeatureValue, _ output: String, count: Int?) throws -> [Float] {
        let out = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: [input: value]))
        guard let a = out.featureValue(for: output)?.multiArrayValue else { throw ScannerError.model("no \(output)") }
        let numbers = MLShapedArray<Float>(converting: a).scalars   // in order, whatever padding the chip left between rows
        guard count == nil || numbers.count == count else { throw ScannerError.model("\(output) has \(numbers.count) numbers") }
        return numbers
    }
}
