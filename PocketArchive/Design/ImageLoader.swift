import SwiftUI
import ImageIO

/// Lazy, downsampled, bounded-cache image loading. AVIF decodes natively via ImageIO (iOS 16+).
actor ImageLoader {
    static let shared = ImageLoader()
    private let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>(); c.totalCostLimit = 96 * 1024 * 1024; return c
    }()

    func image(at url: URL, maxPixel: CGFloat) async -> UIImage? {
        let key = "\(url.path)@\(Int(maxPixel))" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        if Task.isCancelled { return nil }
        let opts: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let src = CGImageSourceCreateWithURL(url as CFURL, opts as CFDictionary) else { return nil }
        let thumbOpts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary) else { return nil }
        let img = UIImage(cgImage: cg)
        cache.setObject(img, forKey: key, cost: cg.bytesPerRow * cg.height)
        return img
    }
}

/// Why a card image is not shown; "missing from collection" is a different, separate state.
enum ImageAbsence: String {
    case notPublished = "No image published by source"
    case fixture = "Images not included in test data"
    case notInstalled = "Image not in installed pack"
}

struct CatalogImage: View {
    let url: URL?
    var absence: ImageAbsence = .notPublished
    var maxPixel: CGFloat = 480
    var cornerRadius: CGFloat = 6
    @State private var image: UIImage?
    @State private var failed = false
    @Environment(\.theme) private var theme

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                RoundedRectangle(cornerRadius: cornerRadius).fill(theme.tint)
                    .overlay {
                        VStack(spacing: 6) {
                            Image(systemName: "photo.badge.exclamationmark").font(.title3)
                            Text(failed ? ImageAbsence.notInstalled.rawValue : (url == nil ? absence.rawValue : "Loading"))
                                .font(.caption2).multilineTextAlignment(.center)
                        }
                        .foregroundStyle(.secondary).padding(6)
                    }
            }
        }
        .aspectRatio(63.0 / 88.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .task(id: url) {
            image = nil; failed = false
            guard let url else { return }
            image = await ImageLoader.shared.image(at: url, maxPixel: maxPixel)
            failed = image == nil
        }
        .accessibilityHidden(image == nil)
    }
}
