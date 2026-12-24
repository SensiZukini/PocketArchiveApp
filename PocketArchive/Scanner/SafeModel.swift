import Foundation

/// A model on the fast chip Core ML picks for it, with the phone's main processor behind it. Where the fast one answers
/// with something that is no number, the processor is asked the same; once that does better, it stays with it.
final class SafeModel<Model> {
    private let fast: Model, safe: () throws -> Model
    private var spare: Model?
    private(set) var moved = false

    init(_ fast: Model, safe: @escaping () throws -> Model) { self.fast = fast; self.safe = safe }

    func answer(_ ask: (Model) throws -> [Float]) throws -> [Float] {
        if moved, let spare { return try ask(spare) }
        let first = try ask(fast)
        if first.allSatisfy(\.isFinite) { return first }
        let model = try spare ?? safe()
        spare = model
        let second = try ask(model)
        moved = second.allSatisfy(\.isFinite)
        return second
    }
}
