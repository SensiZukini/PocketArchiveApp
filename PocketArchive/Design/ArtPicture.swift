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
    @State private var shown = LoadedPicture()

    var body: some View {
        theme.well
            .overlay { if let image = shown.image { Image(uiImage: image).resizable().scaledToFill().transition(.opacity) } }
            .clipped()
            .loads(model.catalog?.imageURL(card.imageID).map { PictureRequest(url: $0, maxPixel: maxPixel, form: .artwork(crop)) }, into: $shown)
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
    var lines = CaptionLines()
    @Environment(\.theme) private var theme
    /// How much of a named tile stands under its picture.
    static func caption(_ lines: CaptionLines) -> CGFloat { 5 + lines.label }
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
                    if art.printings > 1 { Label("\(art.printings)", systemImage: "square.on.square").labelStyle(TightLabel()).font(.caption2.monospacedDigit()).foregroundStyle(.quiet).fixedSize() }
                }
                .padding(.horizontal, 2).frame(height: lines.label)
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
    /// The tiles have a name under them.
    var named = true
    @ViewBuilder let tile: (Art) -> Tile
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    private var lines = CaptionLines()
    @State private var plan = LastAnswer<Question, WallPlan>()

    private struct Question: Equatable { let arts: [Art], goal: Double, wholeCards: Bool, caption: Double }

    init(arts: [Art], wholeCards: Bool = false, named: Bool = true, @ViewBuilder tile: @escaping (Art) -> Tile) {
        self.arts = arts; self.wholeCards = wholeCards; self.named = named; self.tile = tile
    }

    var body: some View {
        // How wide a row is for its height: two wide pictures, or three upright ones, at the medium card size.
        let goal = typeSize.isAccessibilitySize ? 1.2 : theme.density == .large ? 1.55 : theme.density == .regular ? 2.35 : 3.1
        let asked = Question(arts: arts, goal: goal, wholeCards: wholeCards, caption: named ? ArtTile.caption(lines) : 0)
        Wall(items: arts, plan: plan.to(asked) { Self.plan(asked) }, tile: tile)
    }

    private static func plan(_ q: Question) -> WallPlan {
        let card = 63.0 / 88
        if q.wholeCards { return .grid(Array(repeating: q.caption, count: q.arts.count), columns: Int((q.goal / card).rounded()), shape: card, gap: 8, between: 14) }
        return .album(q.arts.map { $0.crop?.aspect ?? card }, goal: q.goal, caption: q.caption, gap: 8, between: 14)
    }
}
