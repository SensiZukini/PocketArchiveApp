import Accelerate
import CoreGraphics
import UIKit

/// Between the scanner's plain pictures and iOS's.
extension RGBImage {
    /// A photo, the right way up, its long side at most `longSide`.
    init?(_ photo: UIImage, longSide: CGFloat) {
        let k = min(1, longSide / max(photo.size.width * photo.scale, photo.size.height * photo.scale))
        let w = Int((photo.size.width * photo.scale * k).rounded()), h = Int((photo.size.height * photo.scale * k).rounded())
        guard w > 0, h > 0, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.translateBy(x: 0, y: CGFloat(h)); ctx.scaleBy(x: 1, y: -1)
        UIGraphicsPushContext(ctx)
        photo.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
        UIGraphicsPopContext()
        guard let data = ctx.data else { return nil }
        var src = vImage_Buffer(data: data, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 4)
        let pixels = [UInt8](unsafeUninitializedCapacity: w * h * 3) { b, n in
            var dst = vImage_Buffer(data: b.baseAddress, height: vImagePixelCount(h), width: vImagePixelCount(w), rowBytes: w * 3)
            withExtendedLifetime(ctx) { _ = vImageConvert_RGBA8888toRGB888(&src, &dst, 0) }
            n = w * h * 3
        }
        self.init(width: w, height: h, pixels: pixels)
    }

    var uiImage: UIImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let data = CGDataProvider(data: Data(pixels) as CFData),
              let cg = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 24, bytesPerRow: width * 3, space: space,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue), provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
