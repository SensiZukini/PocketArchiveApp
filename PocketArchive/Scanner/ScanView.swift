import SwiftUI
import PhotosUI
import UIKit

/// The Scan tab (behind `Feature.scanner`). It lists the closest catalog cards with their similarity; the user picks one.
/// Nothing is selected for them, and below the pack's similarity floor it shows no candidates at all.
struct ScanTab: View {
    var body: some View {
        PaperNavigationStack { ScanView().routeDestinations() }
    }
}

/// Loaded once: reading the matcher and the index takes a few seconds and ~260 MB.
actor ScannerHolder {
    static let shared = ScannerHolder()
    private var scanner: CardScanner?
    func get() throws -> CardScanner {
        if let scanner { return scanner }
        let s = try CardScanner(folder: CardScanner.installedFolder)
        scanner = s
        return s
    }
}

struct ScanView: View {
    @Environment(AppModel.self) private var model
    @State private var item: PhotosPickerItem?
    @State private var camera = false
    @State private var working = false
    @State private var outcome: Outcome?

    enum Outcome { case noCard, noMatch(Float), matches([ScanCandidate]), failed(String) }

    var body: some View {
        List {
            Section {
                if !CardScanner.isInstalled {
                    EmptyStateView(symbol: "viewfinder", title: "Scanner not installed",
                                   message: "This catalog pack has no scanner files. Build the pack with --scanner and install it again.")
                } else {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { camera = true } label: { Label("Take a photo", systemImage: "camera").frame(minHeight: 44) }
                            .accessibilityIdentifier("scan-camera")
                    }
                    PhotosPicker(selection: $item, matching: .images) { Label("Choose a photo", systemImage: "photo").frame(minHeight: 44) }
                        .accessibilityIdentifier("scan-library")
                    Text("One card, flat, filling much of the frame, on a plain background.").font(.caption).foregroundStyle(.secondary)
                }
            }
            if working {
                Section { HStack { ProgressView(); Text("Reading the card…") } }
            } else if let outcome {
                results(outcome)
            }
        }
        .navigationTitle("Scan")
        .fullScreenCover(isPresented: $camera) {
            CameraPicker { run($0) }.ignoresSafeArea()
        }
        .onChange(of: item) { _, new in
            guard let new else { return }
            Task {
                if let data = try? await new.loadTransferable(type: Data.self), let img = UIImage(data: data) { run(img) }
                item = nil
            }
        }
    }

    @ViewBuilder private func results(_ o: Outcome) -> some View {
        switch o {
        case .noCard:
            Section { Text("No card found in the photo. Try again with the whole card in view.") }
        case .noMatch(let s):
            Section { Text("No reliable match (best similarity \(percent(s))). The card may not be in the scanner's index, or the photo is unclear.") }
        case .failed(let m):
            Section { Text(m).foregroundStyle(.red) }
        case .matches(let cands):
            Section {
                ForEach(cands) { c in
                    if let card = model.catalog?.card(c.cardID) {
                        NavigationLink(value: Route.card(card.id)) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(card.name).font(.body.weight(.semibold))
                                    Text("\(model.catalog?.set(card.setID)?.name ?? card.setID) · \(card.number ?? "")")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(percent(c.similarity)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                            }
                            .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("scan-candidate-\(card.id)")
                    }
                }
            } header: {
                Text("Closest cards")
            } footer: {
                Text("Pick the card you have. Similarity is how close the photo is to each catalog picture, not a probability. Reprints with the same picture score the same: check the set and number.")
            }
        }
    }

    private func percent(_ s: Float) -> String { "\(Int((max(0, s) * 100).rounded()))%" }

    private func run(_ image: UIImage) {
        working = true; outcome = nil
        let cg = Self.upright(image, maxSide: 1600)
        Task.detached(priority: .userInitiated) {
            let o: Outcome
            do {
                let scanner = try await ScannerHolder.shared.get()
                if let cg, let r = scanner.scan(cg) {
                    o = r.isMatch ? .matches(Array(r.candidates.prefix(5))) : .noMatch(r.candidates.first?.similarity ?? 0)
                } else { o = .noCard }
            } catch { o = .failed(error.localizedDescription) }
            await MainActor.run { outcome = o; working = false }
        }
    }

    /// The photo drawn upright (EXIF orientation applied), long side at most maxSide.
    static func upright(_ image: UIImage, maxSide: CGFloat) -> CGImage? {
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1; fmt.opaque = true
        return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }.cgImage
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage { parent.onImage(img) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
