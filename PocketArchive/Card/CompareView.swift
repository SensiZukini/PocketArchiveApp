import SwiftUI
import SwiftData

/// Two real catalog printings side by side, exact verified images only, synced zoom and pan.
struct CompareView: View {
    let left: Card
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @State private var right: Card?
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var baseOffset: CGSize = .zero
    @State private var binderSheet: PocketRef?

    var body: some View {
        let family = (left.paintingID.flatMap { app.catalog?.cards(painting: $0) } ?? []).filter { $0.id != left.id }
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                pane(left)
                if let right { pane(right) } else {
                    EmptyStateView(symbol: "rectangle.split.2x1", title: "Pick a printing", message: "Choose another printing of this artwork below.")
                }
            }
            .gesture(SimultaneousGesture(
                MagnificationGesture().onChanged { scale = max(1, min(baseScale * $0, 6)) }.onEnded { _ in baseScale = scale },
                DragGesture().onChanged { offset = CGSize(width: baseOffset.width + $0.translation.width, height: baseOffset.height + $0.translation.height) }
                    .onEnded { _ in baseOffset = offset }))
            Text("Pinch or drag either side; both move together. Only exact images of these printings are used.").font(.caption2).foregroundStyle(.secondary)
            List(family) { c in
                Button { right = c } label: {
                    HStack { LanguageBadge(language: c.language); Text("\(c.title) · \(app.catalog?.set(c.setID)?.englishName ?? "") \(c.number ?? "")").font(.caption) }
                }
            }
            .overlay { if family.isEmpty { Text("No other printing shares this verified artwork.").font(.caption).foregroundStyle(.secondary) } }
        }
        .padding(12)
        .navigationTitle("Compare printings").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        .sheet(item: Binding(get: { binderSheet.map { IdentifiedRef(ref: $0) } }, set: { binderSheet = $0?.ref })) { AddToBinderSheet(ref: $0.ref) }
    }

    func pane(_ c: Card) -> some View {
        VStack(spacing: 6) {
            CatalogImage(url: c.imageExact ? app.catalog?.imageURL(c.imageID) : nil, absence: app.catalog?.isFixture == true ? .fixture : .notPublished, maxPixel: 1200)
                .scaleEffect(scale).offset(offset).clipped()
            CardTitle(card: c)
            HStack {
                Button { context.insert(WishlistEntry(printing: c.id, variantID: nil, name: c.title)) } label: { Image(systemName: "star") }
                    .hitTarget().accessibilityLabel("Wishlist this exact printing")
                Button { binderSheet = PocketRef(kind: .printing, cardID: c.id, variantID: c.defaultVariant) } label: { Image(systemName: "book.closed") }
                    .hitTarget().accessibilityLabel("Add to binder")
                NavigationLink(value: Route.card(c.id)) { Image(systemName: "plus.circle") }.hitTarget().accessibilityLabel("Open to add to collection")
            }
        }
        .frame(maxWidth: .infinity)
    }
}

struct IdentifiedRef: Identifiable { let ref: PocketRef; var id: String { ref.key } }

// Artists section is gated off until thumbnails and the full directory pass verification.
struct ArtistsTab: View {
    var body: some View { NavigationStack { EmptyStateView(symbol: "lock", title: "Not available", message: "") } }
}
struct ArtistView: View {
    let artistID: String
    var body: some View { EmptyStateView(symbol: "lock", title: "Not available", message: "") }
}
