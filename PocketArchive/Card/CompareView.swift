import SwiftUI
import SwiftData

/// Two printings of one artwork, close up. Zoom and pan move both together, so a small difference stays side by side.
/// Only exact images of these printings are used.
struct CompareView: View {
    let left: Card
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Query(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }) private var wanted: [WishlistEntry]
    @State private var right: Card?
    @State private var link = ZoomLink()
    @State private var close = false
    @State private var binderSheet: PocketRef?

    var body: some View {
        let family = (left.paintingID.flatMap { app.catalog?.cards(painting: $0) } ?? []).filter { $0.id != left.id }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(spacing: 10) {
                    HStack(alignment: .top, spacing: 12) {
                        ZoomPane(card: left, link: link, close: $close)
                        if let right { ZoomPane(card: right, link: link, close: $close) } else { vacant(family.isEmpty) }
                    }
                    both(caption)
                    both(actions)
                }
                HStack {
                    Note("Pinch and drag either card. Both move together.")
                    Spacer()
                    if close { Button("Reset") { link.reset() }.font(.footnote.weight(.semibold)) }
                }
                if family.isEmpty {
                    Note("No other printing shares this verified artwork.")
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        SectionHeader(title: "Compare with")
                        RowPanel {
                            ForEach(family) { c in
                                Button { withAnimation(.snappy) { right = c } } label: {
                                    CardRow(card: c) { Image(systemName: right?.id == c.id ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(right?.id == c.id ? theme.accent : Color.primary.opacity(0.25)) }
                                }
                                .buttonStyle(.plain).accessibilityAddTraits(right?.id == c.id ? .isSelected : [])
                                if c != family.last { RowDivider(inset: 74) }
                            }
                        }
                    }
                }
            }
            .padding(Metrics.margin)
        }
        .tint(theme.accent)
        .navigationTitle("Compare printings").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        .task { right = right ?? family.first }
        .sheet(item: Binding(get: { binderSheet.map { IdentifiedRef(ref: $0) } }, set: { binderSheet = $0?.ref })) { AddToBinderSheet(ref: $0.ref) }
    }

    private func vacant(_ none: Bool) -> some View {
        CardShape().strokeBorder(Color.primary.opacity(0.2), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            .aspectRatio(63.0 / 88.0, contentMode: .fit)
            .overlay { Text(none ? "No other printing" : "Pick a printing below").font(.footnote.weight(.medium)).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(12) }
            .frame(maxWidth: .infinity)
    }

    /// The same part of each card side by side, so that it starts at one height however long the part above it is.
    private func both<Part: View>(_ part: (Card) -> Part) -> some View {
        HStack(alignment: .top, spacing: 12) {
            part(left).frame(maxWidth: .infinity, alignment: .topLeading)
            Group { if let right { part(right) } else { Color.clear.frame(height: 0) } }.frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
    private func place(_ c: Card) -> String { [app.catalog?.set(c.setID)?.englishName, c.number].compactMap { $0 }.joined(separator: " · ") }

    private func caption(_ c: Card) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            CardTitle(card: c)
            Text(place(c)).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
        }
        .accessibilityElement(children: .combine)
    }

    private func actions(_ c: Card) -> some View {
        let wish = wanted.first { $0.kind == .printing && $0.cardID == c.id }
        return HStack(spacing: 2) {
                Button { if let wish { context.delete(wish) } else { context.insert(WishlistEntry(printing: c.id, variantID: nil, name: c.title)) } } label: {
                    Image(systemName: wish == nil ? "star" : "star.fill").foregroundStyle(wish == nil ? Color.primary : theme.goldText)
                }
                .hitTarget().accessibilityLabel("\(wish == nil ? "Wishlist this exact printing" : "Remove from wishlist"), \(place(c))")
                Button { binderSheet = PocketRef(kind: .printing, cardID: c.id, variantID: c.defaultVariant) } label: { Image(systemName: "book.closed") }
                    .hitTarget().accessibilityLabel("Add to binder, \(place(c))")
                NavigationLink(value: Route.card(c.id)) { Image(systemName: "plus.circle") }.hitTarget().accessibilityLabel("Open to add to collection, \(place(c))")
                Spacer(minLength: 0)
            }
            .font(.system(size: 18, weight: .semibold)).foregroundStyle(.primary).padding(.leading, -12)
    }
}

/// A card's picture that zooms together with its neighbor.
private struct ZoomPane: View {
    let card: Card
    let link: ZoomLink
    @Binding var close: Bool
    @Environment(AppModel.self) private var app
    @State private var image: UIImage?
    var body: some View {
        GeometryReader { g in
            if let image { ZoomPicture(image: image, rest: g.size, label: [card.title, card.number].compactMap { $0 }.joined(separator: ", "), link: link, onClose: { close = $0 }) }
            else { CardPicture(card: card, maxPixel: 700) }
        }
        .aspectRatio(63.0 / 88.0, contentMode: .fit).frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .task(id: card.id) {
            image = nil
            guard card.imageExact, let url = app.catalog?.imageURL(card.imageID) else { return }
            let loaded = await ImageLoader.shared.image(at: url, maxPixel: 2400, card: true)
            if !Task.isCancelled { image = loaded }
        }
    }
}

struct IdentifiedRef: Identifiable { let ref: PocketRef; var id: String { ref.key } }
