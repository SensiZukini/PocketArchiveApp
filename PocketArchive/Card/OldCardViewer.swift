#if DEBUG
import SwiftUI

// TEMPORARY: the viewer of builds up to 47, kept word for word to measure it beside the new one (-oldViewer).
/// The card alone in a dark room: drag to tilt it, pinch or double-tap to come closer, drag to move around when close.
struct OldCardViewer: View {
    let card: Card
    let foil: Foil
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var tilt = CardTilt()
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero

    var body: some View {
        ZStack {
            Color(hex: "0B0A12").ignoresSafeArea()
            if let catalog = model.catalog {
                LinearGradient(colors: catalog.glow(of: card), startPoint: .topLeading, endPoint: .bottomTrailing)
                    .blur(radius: 120, opaque: true).opacity(0.45).ignoresSafeArea()
            }
            OldCatalogImage(url: model.catalog?.imageURL(card.imageID), maxPixel: 1800, energy: model.catalog?.energy(of: card) ?? .normal, number: card.number, explains: true)
                .overlay { FoilSheen(foil: foil, fullArt: card.isFullArt, x: tilt.x, y: tilt.y).clipShape(CardShape()) }
                .compositingGroup()
                .rotation3DEffect(.degrees(tilt.x * 24), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                .rotation3DEffect(.degrees(tilt.y * -20), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                .shadow(color: .black.opacity(0.5), radius: 30, x: -tilt.x * 18, y: 20)
                .padding(.horizontal, 26)
                .scaleEffect(scale).offset(offset)
        }
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 2)
            .onChanged { d in
                if scale > 1.02 { offset = CGSize(width: baseOffset.width + d.translation.width, height: baseOffset.height + d.translation.height) }
                else { withAnimation(.interactiveSpring) { tilt.drag(d.translation, in: 320) } }
            }
            .onEnded { _ in
                if scale > 1.02 { baseOffset = offset } else { withAnimation(.spring(duration: 0.6, bounce: 0.45)) { tilt.settle() } }
            })
        .simultaneousGesture(MagnifyGesture()
            .onChanged { scale = max(1, min(baseScale * $0.magnification, 6)) }
            .onEnded { _ in baseScale = scale; if scale <= 1.02 { reset() } })
        .onTapGesture(count: 2) { if scale > 1.02 { reset() } else { withAnimation(.snappy) { scale = 2.4; baseScale = 2.4 } } }
        .overlay(alignment: .topTrailing) {
            Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).foregroundStyle(.white).frame(width: 44, height: 44).background(.white.opacity(0.16), in: Circle()) }
                .accessibilityLabel("Close").padding(16)
        }
        .overlay(alignment: .bottom) {
            Text(scale > 1.02 ? "Drag to move around. Double-tap to step back." : "Drag to tilt. Pinch or double-tap to come closer.")
                .font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.65)).padding(.bottom, 12)
        }
        .environment(\.colorScheme, .dark)
        .accessibilityAction(.escape) { dismiss() }
    }
    private func reset() { withAnimation(.snappy) { scale = 1; baseScale = 1; offset = .zero; baseOffset = .zero } }
}

private struct OldCatalogImage: View {
    let url: URL?
    var absence: ImageAbsence = .notPublished
    var maxPixel: CGFloat = 480
    var energy: Energy = .normal
    var number: String? = nil
    var explains = false
    @State private var image: UIImage?
    @State private var failed = false
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().transition(.opacity)
            } else if url != nil && !failed {
                CardShape().fill(theme.well)
            } else {
                CardSlip(energy: energy, number: number, reason: failed ? .notInstalled : absence, explains: explains)
            }
        }
        .aspectRatio(63.0 / 88.0, contentMode: .fit)
        .clipShape(CardShape())
        .overlay(CardShape().strokeBorder(theme.isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.10), lineWidth: 0.5))
        .task(id: url) {
            image = nil; failed = false
            guard let url else { return }
            let loaded = await ImageLoader.shared.image(at: url, maxPixel: maxPixel)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.18)) { image = loaded; failed = loaded == nil }
        }
        .accessibilityHidden(image == nil)
    }
}
#endif
