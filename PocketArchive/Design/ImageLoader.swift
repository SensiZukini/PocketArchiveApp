import SwiftUI
import ImageIO
import Accelerate

/// Lazy, downsampled, bounded-cache image loading. AVIF decodes natively via ImageIO (iOS 16+).
actor ImageLoader {
    static let shared = ImageLoader()
    private nonisolated(unsafe) let cache: NSCache<NSString, UIImage> = {   // may be asked from any thread
        let c = NSCache<NSString, UIImage>(); c.totalCostLimit = 96 * 1024 * 1024; return c
    }()

    func picture(_ p: PictureRequest) async -> UIImage? {
        switch p.form {
        case .whole: await image(at: p.url, maxPixel: p.maxPixel)
        case .card: await image(at: p.url, maxPixel: p.maxPixel, card: true)
        case .piece: await image(at: p.url, maxPixel: p.maxPixel, card: true, turned: true)
        case .artwork(let crop): await artwork(at: p.url, crop: crop, maxPixel: p.maxPixel)
        }
    }
    /// A picture that is in memory, without waiting.
    nonisolated func ready(_ p: PictureRequest) -> UIImage? { cache.object(forKey: p.key) }

    /// `card` gives the picture a card's round corners. They are part of the bitmap, so nothing has to mask it on screen.
    /// `turned` stands a picture upright that shows its card lying on its side.
    func image(at url: URL, maxPixel: CGFloat, card: Bool = false, turned: Bool = false) async -> UIImage? {
        let key = PictureRequest(url: url, maxPixel: maxPixel, form: turned ? .piece : card ? .card : .whole).key
        if let hit = cache.object(forKey: key) { return hit }
        if Task.isCancelled { return nil }
        guard let (src, isSharp) = await source(url, maxPixel) else { return nil }
        if let hit = cache.object(forKey: key) { return hit }   // another view may have waited for the same one
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let raw = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) else { return nil }
        let stood = turned ? Self.upright(raw) ?? raw : raw
        let cg = card ? Self.cut(stood) ?? stood : stood
        let img = UIImage(cgImage: cg)
        if isSharp { cache.setObject(img, forKey: key, cost: cg.bytesPerRow * cg.height) }
        return img
    }

    /// The picture's file: the pack's, or one that is loaded for this. Not sharp is a smaller one, standing in until the right one can be had.
    private func source(_ url: URL, _ height: CGFloat) async -> (CGImageSource, isSharp: Bool)? {
        guard let found = await OnlinePictures.shared.file(for: url, height: height), !Task.isCancelled,
              let src = CGImageSourceCreateWithURL(found.file as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return (src, found.size >= .of(height: height))
    }

    /// Only the illustration of a card's picture, as its own small bitmap.
    func artwork(at url: URL, crop: Crop, maxPixel: CGFloat) async -> UIImage? {
        let key = PictureRequest(url: url, maxPixel: maxPixel, form: .artwork(crop)).key
        if let hit = cache.object(forKey: key) { return hit }
        if Task.isCancelled { return nil }
        let share = max(crop.w * 63 / 88, crop.h)   // the illustration's longer side as a part of the card's height
        let height = maxPixel / max(share, 0.1)
        guard let (src, isSharp) = await source(url, height) else { return nil }
        if let hit = cache.object(forKey: key) { return hit }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: height,
                                     kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceShouldCacheImmediately: true]
        guard let whole = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let w = CGFloat(whole.width), h = CGFloat(whole.height)
        let r = CGRect(x: crop.x * w, y: crop.y * h, width: crop.w * w, height: crop.h * h).integral.intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard let part = whole.cropping(to: r), let c = CGContext(data: nil, width: part.width, height: part.height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: Self.bitmap) else { return nil }
        c.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))   // copied, so the rest of the card isn't kept in memory
        guard let cg = c.makeImage() else { return nil }
        let img = UIImage(cgImage: cg)
        if isSharp { cache.setObject(img, forKey: key, cost: cg.bytesPerRow * cg.height) }
        return img
    }

    /// A card's picture as the light at the top of a page that is `height` points tall: a tiny bitmap, stretched when shown.
    func light(at url: URL, tone: LightTone, height: CGFloat) async -> UIImage? {
        let key = "\(url.path)@\(Int(height))\(tone)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let across = 400.0, w = 56, h = Int((Double(w) * height / across).rounded())   // points, then pixels
        guard let cg = await image(at: url, maxPixel: 64)?.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let scale = max(CGFloat(w) / CGFloat(cg.width), CGFloat(h) / CGFloat(cg.height)), size = CGSize(width: CGFloat(cg.width) * scale, height: CGFloat(cg.height) * scale)
        c.interpolationQuality = .high
        c.draw(cg, in: CGRect(x: (CGFloat(w) - size.width) / 2, y: (CGFloat(h) - size.height) / 2, width: size.width, height: size.height))
        guard let data = c.data else { return nil }
        let sharp = Array(UnsafeRawBufferPointer(start: data, count: w * h * 4))
        let pixels = await Task.detached(priority: .userInitiated) { tone.spread(sharp, width: w, height: h, blur: 46 * Double(w) / across) }.value
        pixels.withUnsafeBytes { data.copyMemory(from: $0.baseAddress!, byteCount: w * h * 4) }
        guard let lit = c.makeImage() else { return nil }
        let img = UIImage(cgImage: lit)
        cache.setObject(img, forKey: key, cost: w * h * 4)
        return img
    }

    private static let bitmap = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

    /// A few pictures of LEGEND cards show the card lying on its side. They are turned a quarter to the left, as the others stand, so that
    /// both halves are as large as those of any other LEGEND, and meet.
    static func upright(_ cg: CGImage) -> CGImage? {
        guard Double(cg.width) > Double(cg.height) * 1.1 else { return cg }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: cg.height, height: cg.width, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: bitmap) else { return nil }
        c.translateBy(x: CGFloat(cg.height), y: 0); c.rotate(by: .pi / 2)
        c.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        return c.makeImage()
    }

    private static func cut(_ cg: CGImage) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: cg.width, height: cg.height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: bitmap) else { return nil }
        let r = CGRect(x: 0, y: 0, width: cg.width, height: cg.height)
        c.addPath(CardShape().path(in: r).cgPath); c.clip()
        c.draw(cg, in: r)
        return c.makeImage()
    }

    /// The same picture with twice the pixels, worked out with a Lanczos filter.
    func enlarged(_ image: UIImage) -> UIImage? {
        guard let cg = image.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let format = vImage_CGImageFormat(bitsPerComponent: 8, bitsPerPixel: 32, colorSpace: space, bitmapInfo: CGBitmapInfo(rawValue: Self.bitmap)),
              var from = try? vImage_Buffer(cgImage: cg, format: format) else { return nil }
        defer { from.free() }
        guard var to = try? vImage_Buffer(width: cg.width * 2, height: cg.height * 2, bitsPerPixel: 32) else { return nil }
        defer { to.free() }
        guard vImageScale_ARGB8888(&from, &to, nil, vImage_Flags(kvImageHighQualityResampling)) == kvImageNoError, let big = try? to.createCGImage(format: format) else { return nil }
        return UIImage(cgImage: big)
    }
}

/// A picture as a view needs it.
struct PictureRequest: Hashable {
    enum Form: Hashable { case whole, card, piece, artwork(Crop) }   // as it is, with a card's round corners, that and upright, or a card's illustration alone
    let url: URL
    let maxPixel: CGFloat
    var form = Form.whole
    /// What it is kept under in memory.
    var key: NSString {
        let mark = switch form { case .whole: ""; case .card: "c"; case .piece: "p"; case .artwork: "a" }
        let name = "\(url.path)@\(Int(maxPixel))\(mark)"
        return name as NSString
    }
    /// The same picture, in another size perhaps.
    func shows(_ p: PictureRequest) -> Bool { url == p.url && form == p.form }
}

/// What a view shows, and which picture that is.
struct LoadedPicture {
    var image: UIImage?
    var of: PictureRequest?
    var failed = false
    /// A smaller one than asked for, because the right one couldn't be loaded.
    var isRough = false
}

/// Loads a view's picture. One that is in memory is there from the first frame on. A page that comes back into view keeps the
/// pictures it had: SwiftUI starts a view's tasks again then, and everything used to go blank and fade in once more.
private struct Loads: ViewModifier {
    let wanted: PictureRequest?
    @Binding var shown: LoadedPicture
    /// Keeps the picture before it until the next one is there: for two versions of the same card, never for two cards.
    let keeps: Bool
    private struct Attempt: Hashable { let wanted: PictureRequest?; let round: Int }

    func body(content: Content) -> some View {
        content
            .onAppear { if shown.of != wanted { atOnce() } }
            .task(id: Attempt(wanted: wanted, round: PictureSupply.shared.round)) {
                if shown.of == wanted && (shown.image != nil && !shown.isRough || wanted == nil) || atOnce() { return }
                guard let wanted else { shown = LoadedPicture(); return }
                if !keeps && shown.of?.shows(wanted) != true { shown = LoadedPicture() }
                let loaded = await ImageLoader.shared.picture(wanted)
                guard !Task.isCancelled else { return }
                let rough = loaded != nil && ImageLoader.shared.ready(wanted) == nil   // only what it should be is kept in memory
                withAnimation(.easeOut(duration: 0.18)) { shown = LoadedPicture(image: loaded, of: wanted, failed: loaded == nil, isRough: rough) }
            }
    }
    @discardableResult private func atOnce() -> Bool {
        guard let wanted, let there = ImageLoader.shared.ready(wanted) else { return false }
        shown = LoadedPicture(image: there, of: wanted)
        return true
    }
}
extension View {
    func loads(_ wanted: PictureRequest?, into shown: Binding<LoadedPicture>, keeps: Bool = false) -> some View { modifier(Loads(wanted: wanted, shown: shown, keeps: keeps)) }
}

/// Why a card image is not shown; "missing from collection" is a different, separate state.
enum ImageAbsence: String {
    case notPublished = "No image published by source"
    case fixture = "Images not included in test data"
    case notInstalled = "Image not in installed pack"
    // It exists, and isn't on this iPhone (`PictureSupply`).
    case notLoaded = "This picture didn't load. The app tries again by itself."
    case offline = "Not on this iPhone yet. It loads once you're online."
    case waitsForWiFi = "Not on this iPhone yet. It loads on Wi‑Fi."
    case switchedOff = "Not on this iPhone. Loading pictures is off in Settings."
}

/// A real card's outline: its corner radius is 3 mm on a 63 mm wide card.
struct CardShape: InsettableShape {
    var inset: CGFloat = 0
    func path(in rect: CGRect) -> Path {
        let r = rect.insetBy(dx: inset, dy: inset)
        return Path(roundedRect: r, cornerRadius: max(0, rect.width * 0.048 - inset), style: .continuous)
    }
    func inset(by amount: CGFloat) -> CardShape { CardShape(inset: inset + amount) }
}

/// A catalog card's picture. When the source publishes none, a colored slip with the card's number stands in and says so:
/// it can't be mistaken for the card, and no other printing's picture is ever substituted.
struct CardPicture: View {
    let card: Card
    /// One of its versions' own picture, in place of the card's.
    var imageID: String? = nil
    var maxPixel: CGFloat = 360
    /// Spells out why there is no picture; for sizes where a sentence fits.
    var explains = false
    /// Fills its frame to the edge, whatever the proportions of the picture: for cards laid against each other.
    var fills = false
    @Environment(AppModel.self) private var model

    var body: some View {
        let c = model.catalog
        CatalogImage(url: imageID.flatMap { c?.imageURL($0) } ?? (card.imageExact ? c?.imageURL(card.imageID) : nil), absence: c?.isFixture == true ? .fixture : .notPublished,
                     maxPixel: maxPixel, card: card, explains: explains, fills: fills)
    }
}

struct CatalogImage: View {
    let url: URL?
    var absence: ImageAbsence = .notPublished
    var maxPixel: CGFloat = 480
    /// The one in the picture: what is known of it stands in for a picture that isn't there.
    let card: Card
    var explains = false
    var fills = false
    /// Keeps the picture before it until the next one is there: for two versions of the same card, never for two cards.
    var keeps = false
    @State private var shown = LoadedPicture()
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            if let image = shown.image {
                if fills { Color.clear.overlay { Image(uiImage: image).resizable().scaledToFill() }.clipped().transition(.opacity) }
                else { Image(uiImage: image).resizable().scaledToFit().transition(.opacity) }
            } else if url != nil && !shown.failed {
                CardShape().fill(theme.surface).overlay(CardShape().fill(theme.well))   // solid: in a fan, the cards behind it must not show through
            } else {
                CardSlip(card: card, reason: shown.failed ? PictureSupply.shared.absence : absence, explains: explains).clipShape(CardShape())
            }
        }
        .aspectRatio(63.0 / 88.0, contentMode: .fit)
        .overlay(CardShape().strokeBorder(theme.isDark ? Color.white.opacity(0.14) : Color.black.opacity(0.10), lineWidth: 0.5))
        .loads(url.map { PictureRequest(url: $0, maxPixel: maxPixel, form: fills ? .piece : .card) }, into: $shown, keeps: keeps)
        .accessibilityHidden(shown.image == nil)
    }
}

/// Stand-in for a card without a picture, laid out as a card is: its name and hit points at the top, its set and number at the
/// foot, on its type's color. A small one says what can still be read at its size.
struct CardSlip: View {
    let card: Card
    let reason: ImageAbsence
    var explains = false
    @Environment(AppModel.self) private var model

    var body: some View {
        let energy = model.catalog?.energy(of: card) ?? .normal, mark = model.catalog?.setMark(card.setID)
        GeometryReader { g in
            let w = g.size.width, small = max(8, w * 0.078)
            ZStack(alignment: .topLeading) {
                energy.field
                Image(systemName: energy.symbol).font(.system(size: w * 0.78, weight: .bold)).foregroundStyle(.white.opacity(0.13))
                    .frame(width: w, height: g.size.height).offset(x: w * 0.2, y: g.size.height * 0.10)
                CardShape(inset: w * 0.045).strokeBorder(.white.opacity(0.22), lineWidth: max(0.5, w * 0.007))
                VStack(alignment: .leading, spacing: w * 0.02) {
                    if w > 70 {
                        Text(card.title).font(.system(size: max(9.5, w * 0.1), weight: .bold)).lineLimit(3).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
                        if let hp = model.catalog?.hp(card) { Text("HP \(hp)").font(.system(size: small, weight: .bold)).monospacedDigit() }
                        Spacer(minLength: 0)
                        if w > 150 || explains { Text(explains ? reason.rawValue : "No picture").font(.system(size: explains ? 13 : small, weight: .medium)).lineLimit(3).minimumScaleFactor(0.8).padding(.bottom, w * 0.02) }
                        if let mark { Text(mark).font(.system(size: small, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading) }
                    }
                    Text(w > 70 ? card.number ?? "–" : card.number?.split(separator: "/").first.map(String.init) ?? "–")
                        .font(.system(size: w * (w > 70 ? 0.13 : 0.23), weight: .heavy, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                    if w <= 70 {
                        Spacer(minLength: 0)
                        if let mark, w > 44 { Text(mark).font(.system(size: 8, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8) }
                    }
                }
                .foregroundStyle(.white).padding(w * 0.105)
            }
        }
        .background(energy.base)
    }
}

/// Artwork without a card frame (Pokémon art, set logos), or nothing until it is there.
struct FreeImage: View {
    let url: URL?
    var maxPixel: CGFloat = 400
    @State private var shown = LoadedPicture()
    var body: some View {
        ZStack {
            Color.clear
            if let image = shown.image { Image(uiImage: image).resizable().scaledToFit().transition(.opacity) }
        }
        .loads(url.map { PictureRequest(url: $0, maxPixel: maxPixel) }, into: $shown, keeps: true)
        .accessibilityHidden(true)
    }
}
