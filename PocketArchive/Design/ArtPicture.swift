import SwiftUI

// The illustration without its card. It is always a part of the card's own picture, cut out where the frame ends: nothing
// is drawn, filled in or made up. A card whose illustration can't be cut out cleanly is shown whole instead.

/// A card's illustration alone.
struct ArtPicture: View {
    let card: Card
    let crop: Crop
    var maxPixel: CGFloat = 640
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var image: UIImage?

    var body: some View {
        theme.well
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) } }
            .clipped()
            .task(id: card.imageID) {
                image = nil
                guard let url = model.catalog?.imageURL(card.imageID) else { return }
                let loaded = await ImageLoader.shared.artwork(at: url, crop: crop, maxPixel: maxPixel)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.18)) { image = loaded }
            }
            .accessibilityHidden(true)
    }
}

/// An artwork at its own proportions: the illustration alone, or the whole card when it can't be cut out.
struct ArtFrame: View {
    let card: Card
    /// Where it was already looked up; otherwise the catalog is asked.
    var crop: Crop? = nil
    var maxPixel: CGFloat = 640
    var radius: CGFloat = 14
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        if let crop = crop ?? model.catalog?.crop(card) {
            ArtPicture(card: card, crop: crop, maxPixel: maxPixel).aspectRatio(crop.aspect, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(theme.isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.07), lineWidth: 0.5))
        } else {
            CardPicture(card: card, maxPixel: maxPixel)
        }
    }
}

/// An artwork filling whatever space it is given, for tiles and doors. Falls back to a color field.
struct ArtFill: View {
    let card: Card?
    var energy: Energy = .normal
    var maxPixel: CGFloat = 480
    @Environment(AppModel.self) private var model
    var body: some View {
        if let card, let crop = model.catalog?.crop(card) { ArtPicture(card: card, crop: crop, maxPixel: maxPixel) }
        else { energy.field }
    }
}

/// White words on a picture: a shade under them keeps them readable on any artwork.
struct PictureShade: View {
    var strength = 0.74
    var body: some View {
        LinearGradient(stops: [.init(color: .black.opacity(0), location: 0), .init(color: .black.opacity(strength * 0.25), location: 0.2), .init(color: .black.opacity(strength * 0.65), location: 0.45), .init(color: .black.opacity(strength), location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }
}

/// A door to a place of the app: its name over a picture that belongs there.
struct PictureTile: View {
    let title: String
    var detail: String? = nil
    var symbol: String? = nil
    var card: Card? = nil
    var energy: Energy = .normal
    var height: CGFloat = 104
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            ArtFill(card: card, energy: energy)
            PictureShade()
            VStack(alignment: .leading, spacing: 1) {
                // Above the name, not beside it: the name needs the whole width.
                if let symbol { Image(systemName: symbol).font(.footnote.weight(.bold)).padding(.bottom, 2) }
                Text(title).font(.subheadline.weight(.bold)).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
                if let detail { Text(detail).font(.caption2.weight(.medium)).opacity(0.9).lineLimit(1).minimumScaleFactor(0.8) }
            }
            .foregroundStyle(.white).shadow(color: .black.opacity(0.55), radius: 3.5, y: 1)
            .padding(10)
        }
        .frame(maxWidth: .infinity).frame(height: typeSize.isAccessibilitySize ? height * 1.35 : height)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

// MARK: A wall of artworks

/// One artwork in a gallery. Its name is small: the picture is what you are choosing by.
struct ArtTile: View {
    let art: Art
    var owned = 0
    var picked = false
    var wholeCards = false
    var named = true
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Group { if wholeCards || art.crop == nil { CardPicture(card: art.card, maxPixel: 560) } else { ArtFrame(card: art.card, crop: art.crop, maxPixel: 600, radius: 12) } }
                .overlay(alignment: .bottomTrailing) { if owned > 0 { OwnedSeal(count: owned, size: 20).padding(6) } }
                .overlay(alignment: .topTrailing) {
                    if picked { Image(systemName: "heart.fill").font(.caption2.weight(.bold)).foregroundStyle(.white).padding(5).background(Picks.tint, in: Circle()).padding(6) }
                }
            if named {
                HStack(spacing: 5) {
                    Text(art.card.title).font(.caption.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if art.printings > 1 { Label("\(art.printings)", systemImage: "square.on.square").labelStyle(TightLabel()).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).fixedSize() }
                }
                .padding(.horizontal, 2)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([art.card.title, art.card.credit.map { "by \($0)" }, plural(art.printings, "printing"), owned > 0 ? "in your collection" : nil, picked ? "saved" : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("card-\(art.card.id)")
    }
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 2) { configuration.icon.imageScale(.small); configuration.title } }
}

/// Artworks in rows that fill the width, each at its own proportions, like photos in an album.
struct ArtWall<Tile: View>: View {
    let arts: [Art]
    var wholeCards = false
    @ViewBuilder let tile: (Art) -> Tile
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // How wide a row is for its height: two wide pictures, or three upright ones, at the medium card size.
        let goal = typeSize.isAccessibilitySize ? 1.2 : theme.density == .large ? 1.55 : theme.density == .regular ? 2.35 : 3.1
        let rows = Self.rows(arts, goal: goal) { wholeCards ? 63.0 / 88 : $0.crop?.aspect ?? 63.0 / 88 }
        let full = wholeCards ? rows.first?.aspects ?? [] : []        // cards are all one size, also in a short last row
        LazyVStack(alignment: .leading, spacing: 14) {
            ForEach(rows) { row in
                JustifiedRow(aspects: row.aspects, like: full.count > row.aspects.count ? full : row.aspects, goal: goal) { ForEach(row.arts) { tile($0) } }
            }
        }
        .holdsPage(when: [Double(arts.count), Double(arts.first?.id ?? 0), wholeCards ? -goal : goal])
    }

    struct Line: Identifiable { let arts: [Art]; let aspects: [Double]; var id: Int { arts[0].id } }

    /// Breaks the pictures into rows as close to `goal` as they come, in reading order.
    static func rows(_ arts: [Art], goal: Double, aspect: (Art) -> Double) -> [Line] {
        var out: [Line] = [], row: [Art] = [], widths: [Double] = [], sum = 0.0
        func close() { if !row.isEmpty { out.append(Line(arts: row, aspects: widths)) }; row = []; widths = []; sum = 0 }
        for a in arts {
            let w = aspect(a)
            if sum > 0 && sum + w > goal && goal - sum < sum + w - goal { close() }
            row.append(a); widths.append(w); sum += w
            if sum >= goal { close() }
        }
        close()
        return out
    }
}

/// Pictures side by side at one height, together exactly as wide as the page. A row that isn't full keeps to its size.
struct JustifiedRow: Layout {
    let aspects: [Double]
    /// The row it is as tall as: itself, or a full one.
    let like: [Double]
    var goal: Double
    var spacing: CGFloat = 8

    private func height(_ width: CGFloat) -> CGFloat {
        (width - spacing * CGFloat(max(like.count - 1, 0))) / max(like.reduce(0, +), goal * 0.72)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 360, h = height(width)
        let tallest = zip(subviews, aspects).map { v, a in v.sizeThatFits(ProposedViewSize(width: h * a, height: nil)).height }.max() ?? 0
        return CGSize(width: width, height: tallest)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let h = height(bounds.width)
        var x = bounds.minX
        for (v, a) in zip(subviews, aspects) {
            v.place(at: CGPoint(x: x, y: bounds.minY), proposal: ProposedViewSize(width: h * a, height: nil))
            x += h * a + spacing
        }
    }
}
