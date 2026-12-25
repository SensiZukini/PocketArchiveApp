import XCTest
@testable import PocketArchive

/// Text on the colored light at the top of a page has to stay readable, whatever card the light comes from.
final class LightToneTests: XCTestCase {
    private let papers: [(LightTone.RGB, Bool)] = [(rgb(0xF3F3F8), false), (rgb(0xEFF4FA), false), (rgb(0xEFF5F2), false), (rgb(0x100F18), true), (rgb(0x0A111D), true), (rgb(0x0A1512), true)]
    private var colors: [LightTone.RGB] {
        let steps = stride(from: 0.0, through: 1, by: 0.125)
        return steps.flatMap { r in steps.flatMap { g in steps.map { b in LightTone.RGB(r, g, b) } } }
    }

    private static func rgb(_ v: Int) -> LightTone.RGB { LightTone.RGB(Double(v >> 16 & 255), Double(v >> 8 & 255), Double(v & 255)) / 255 }
    private func rgb(_ v: Int) -> LightTone.RGB { Self.rgb(v) }
    private func bright(_ c: LightTone.RGB) -> Double { LightTone.luminance(LightTone.RGB(LightTone.linear(c.x), LightTone.linear(c.y), LightTone.linear(c.z))) }
    private func contrast(_ a: LightTone.RGB, _ b: LightTone.RGB) -> Double { (max(bright(a), bright(b)) + 0.05) / (min(bright(a), bright(b)) + 0.05) }

    /// Quiet text 4.5 to 1, links in every palette's accent 3 to 1, on every color a card can throw, in both color styles.
    func testTextIsReadableOnEveryLight() {
        for (paper, dark) in papers {
            for amount in [LightTone.amount(dark: dark), LightTone.amount(dark: dark) * 0.35] {
                let tone = LightTone(paper: paper, isDark: dark, amount: amount)
                let ink = dark ? rgb(0xF4F3FA) : rgb(0x1A1830), strength = LightTone.quiet(dark: dark)
                let accents = (dark ? [0xFF7363, 0x68A9FF, 0x55D08E] : [0xD2331F, 0x1C61C9, 0x1A7A48]).map(rgb)
                for c in colors {
                    let light = tone.on(c)
                    XCTAssertGreaterThanOrEqual(contrast(light + (ink - light) * strength, light), 4.5, "\(c) at \(amount), dark \(dark)")
                    for a in accents { XCTAssertGreaterThanOrEqual(contrast(a, light), 3, "accent on \(c) at \(amount), dark \(dark)") }
                }
            }
        }
    }

    /// The light fades out into the paper, so it has to be the paper where there is none, and a card's color where there is.
    func testTheLightKeepsTheHueAndEndsInThePaper() {
        for (paper, dark) in papers {
            let none = LightTone(paper: paper, isDark: dark, amount: 0).on(LightTone.RGB(1, 0, 0))
            for i in 0..<3 { XCTAssertEqual(none[i], paper[i], accuracy: 0.004) }
            let red = LightTone(paper: paper, isDark: dark, amount: 0.7).on(LightTone.RGB(1, 0.1, 0.1))
            XCTAssertGreaterThan(red.x, red.y + 0.1); XCTAssertEqual(red.y, red.z, accuracy: 0.05)
        }
    }

    /// Two halves of a picture run into each other, and beyond the edges its outermost color goes on.
    func testAPictureIsSpreadSmoothly() {
        let w = 20, h = 30, tone = LightTone(paper: rgb(0x100F18), isDark: true, amount: 0.7)
        var picture = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h { for x in 0..<w { let i = (y * w + x) * 4; picture[i] = y < h / 2 ? 220 : 20; picture[i + 1] = 20; picture[i + 2] = y < h / 2 ? 20 : 220 } }
        let out = tone.spread(picture, width: w, height: h, blur: 3)
        XCTAssertEqual(out.count, picture.count)
        let reds = (0..<h).map { Int(out[$0 * w * 4]) }
        XCTAssertGreaterThan(reds[0], reds[h - 1] + 60)
        for y in 1..<h { XCTAssertLessThanOrEqual(reds[y], reds[y - 1]); XCTAssertLessThan(reds[y - 1] - reds[y], 40, "no edge at \(y)") }
        for y in 0..<h { for x in 1..<w { XCTAssertEqual(out[(y * w + x) * 4], out[y * w * 4]) } }   // every column was the same
        XCTAssertEqual(tone.spread([], width: 0, height: 0, blur: 3), [])
    }
}
