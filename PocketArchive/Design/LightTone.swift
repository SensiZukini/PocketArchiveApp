import Foundation

/// The colors of the light at the top of a page. Text sits right on that light, so it is worked out on the paper it
/// falls on, and never gets too bright behind white text or too dark behind ink. Hues stay; only brightness gives way.
struct LightTone: Hashable, Sendable {
    typealias RGB = SIMD3<Double>   // sRGB, 0 to 1. For arithmetic only, see below.

    // The light is worked out in the background, and Swift can't carry a vector of 32 bytes across an `await`: unoptimised code
    // stops there with "freed pointer was not the last allocation". So the paper is kept as three plain numbers.
    private let red: Double, green: Double, blue: Double
    var paper: RGB { RGB(red, green, blue) }
    let isDark: Bool
    /// How much of the paper the light covers, 0 to 1.
    let amount: Double

    init(paper: RGB, isDark: Bool, amount: Double) { red = paper.x; green = paper.y; blue = paper.z; self.isDark = isDark; self.amount = amount }

    /// The relative luminance the light stays under in dark mode and over in light mode. The quiet text color (Theme.swift)
    /// then keeps a contrast of 4.5 to 1, whatever the card; links and other colored words keep 3 to 1.
    static let brightest = 0.075, darkest = 0.6
    static func amount(dark: Bool) -> Double { dark ? 0.7 : 0.58 }
    /// How strong quiet text is, as a share of full ink; `more` is for people who asked for more contrast.
    static func quiet(dark: Bool, more: Bool = false) -> Double { dark ? (more ? 0.88 : 0.73) : (more ? 0.84 : 0.68) }

    /// `color` as it looks on the page.
    func on(_ color: RGB, share: Double = 1) -> RGB {
        let covered = min(max(amount * share, 0), 1), inside = color.clamped(lowerBound: .zero, upperBound: .one)
        let mixed = paper + (inside - paper) * covered
        let light = RGB(Self.linear(mixed.x), Self.linear(mixed.y), Self.linear(mixed.z)), bright = Self.luminance(light)
        let kept: RGB
        if isDark {
            kept = light * (Self.eased(bright, below: Self.brightest) / max(bright, 1e-6))
        } else {   // the same from the other end: what is missing to white is held back
            let dark = 1 - bright
            kept = RGB.one - (RGB.one - light) * (Self.eased(dark, below: 1 - Self.darkest) / max(dark, 1e-6))
        }
        return RGB(Self.encoded(kept.x), Self.encoded(kept.y), Self.encoded(kept.z))
    }

    /// A small picture (red, green, blue and an unused byte per pixel) far out of focus, as the light it throws on the page.
    func spread(_ pixels: [UInt8], width: Int, height: Int, blur: Double) -> [UInt8] {
        let count = width * height
        guard count > 0, pixels.count >= count * 4 else { return pixels }
        var from = (0..<count).map { i in SIMD3<Float>(Float(pixels[i * 4]), Float(pixels[i * 4 + 1]), Float(pixels[i * 4 + 2])) / 255 }
        let reach = max(1, Int((blur * 3).rounded(.up)))
        var weights = (-reach...reach).map { Float(exp(-Double($0 * $0) / (2 * blur * blur))) }
        let sum = weights.reduce(0, +)
        weights = weights.map { $0 / sum }
        // Across, then down. Beyond the edges the outermost color goes on.
        for (length, step, lines, next) in [(width, 1, height, width), (height, width, width, 1)] {
            var to = from
            for line in 0..<lines {
                for at in 0..<length {
                    var c = SIMD3<Float>.zero
                    for (k, w) in weights.enumerated() { c += from[line * next + min(max(at + k - reach, 0), length - 1) * step] * w }
                    to[line * next + at * step] = c
                }
            }
            from = to
        }
        var out = [UInt8](repeating: 255, count: count * 4)
        for i in 0..<count {
            let c = RGB(Double(from[i].x), Double(from[i].y), Double(from[i].z)), gray = RGB(repeating: Self.luminance(c))
            let light = on(gray + (c - gray) * 1.5) * 255   // out of focus, colors gray each other; this gives them back
            out[i * 4] = UInt8(light.x.rounded()); out[i * 4 + 1] = UInt8(light.y.rounded()); out[i * 4 + 2] = UInt8(light.z.rounded())
        }
        return out
    }

    // MARK: Arithmetic

    /// Up to about half the limit nothing changes, then it bends and never gets past the limit.
    private static func eased(_ value: Double, below limit: Double) -> Double { value / pow(1 + pow(value / limit, 4), 0.25) }
    static func luminance(_ c: RGB) -> Double { 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z }
    static func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
    private static func encoded(_ v: Double) -> Double { min(max(v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055, 0), 1) }
}
