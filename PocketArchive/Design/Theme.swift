import SwiftUI
import UIKit

// The app keeps its own color out of the way: neutral paper, ink, one accent. Strong color comes from the cards,
// their artwork and the Pokémon types (Energy.swift), and gold means one thing everywhere: collected.

/// Pick a starter: Fire, Water or Grass. The raw values are the names older builds saved in Settings.
enum Palette: String, CaseIterable, Identifiable {
    case gallery, slate, archive
    var id: String { rawValue }
    var title: String { switch self { case .gallery: "Fire"; case .slate: "Water"; case .archive: "Grass" } }
    var energy: Energy { switch self { case .gallery: .fire; case .slate: .water; case .archive: .grass } }

    func accent(_ scheme: ColorScheme) -> Color {
        switch self {
        case .gallery: scheme == .dark ? Color(hex: "FF7363") : Color(hex: "C92C19")
        case .slate: scheme == .dark ? Color(hex: "68A9FF") : Color(hex: "1C61C9")
        case .archive: scheme == .dark ? Color(hex: "55D08E") : Color(hex: "187242")
        }
    }
    /// Chart marks. A step darker than the accent in dark mode, so a line doesn't glare against the panel.
    func chart(_ scheme: ColorScheme) -> Color {
        guard scheme == .dark else { return accent(.light) }
        switch self { case .gallery: return Color(hex: "EF5444"); case .slate: return Color(hex: "4A8FEA"); case .archive: return Color(hex: "2FA66A") }
    }
    func paper(_ scheme: ColorScheme) -> Color {
        switch self {
        case .gallery: scheme == .dark ? Color(hex: "100F18") : Color(hex: "F3F3F8")
        case .slate: scheme == .dark ? Color(hex: "0A111D") : Color(hex: "EFF4FA")
        case .archive: scheme == .dark ? Color(hex: "0A1512") : Color(hex: "EFF5F2")
        }
    }
    func surface(_ scheme: ColorScheme) -> Color {
        guard scheme == .dark else { return .white }
        switch self {
        case .gallery: return Color(hex: "1D1B29")
        case .slate: return Color(hex: "162133")
        case .archive: return Color(hex: "152520")
        }
    }
}

/// How many cards sit side by side. `compact` and `regular` are the raw values older builds saved.
enum Density: String, CaseIterable, Identifiable {
    case large, regular, compact
    var id: String { rawValue }
    var title: String { switch self { case .large: "Large"; case .regular: "Medium"; case .compact: "Small" } }
    var symbol: String { switch self { case .large: "square.grid.2x2"; case .regular: "square.grid.3x2"; case .compact: "square.grid.4x3.fill" } }
    var columns: Int { switch self { case .large: 2; case .regular: 3; case .compact: 4 } }
    var spacing: CGFloat { switch self { case .large: 16; case .regular: 12; case .compact: 8 } }
    /// Four across leaves no room for a readable name; the picture and number carry it.
    var showsNames: Bool { self != .compact }
}

/// Colorful: artwork and types light the top of each page. Subtle: plain paper, which is what the app comes with.
enum ThemeStyle: String, CaseIterable, Identifiable { case colorful, subtle; var id: String { rawValue } }
enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var scheme: ColorScheme? { switch self { case .system: nil; case .light: .light; case .dark: .dark } }
}

struct Theme {
    var palette: Palette
    var density: Density
    var style: ThemeStyle
    var scheme: ColorScheme
    var isDark: Bool { scheme == .dark }
    var accent: Color { palette.accent(scheme) }
    var chart: Color { palette.chart(scheme) }
    var paper: Color { palette.paper(scheme) }
    var surface: Color { palette.surface(scheme) }
    /// Solid buttons and selected segments.
    var ink: Color { isDark ? Color(hex: "F4F3FA") : Color(hex: "1A1830") }
    var onInk: Color { isDark ? Color(hex: "14121F") : .white }
    /// Collected: seals, progress, level.
    var gold: Color { isDark ? Color(hex: "FFC940") : Color(hex: "F2AE00") }
    var goldText: Color { isDark ? Color(hex: "FFD364") : Color(hex: "8A5F00") }
    /// Recessed areas: segmented bars, progress tracks, empty pockets.
    var well: Color { isDark ? Color.white.opacity(0.08) : Color(hex: "1A1830").opacity(0.065) }
    var hairline: Color { Color.primary.opacity(isDark ? 0.12 : 0.09) }
    var shadow: Color { isDark ? .black.opacity(0.5) : Color(hex: "1A1830").opacity(0.14) }
    var glow: Double { style == .colorful ? 1 : 0 }
    /// How a page's light falls on the paper.
    var light: LightTone { LightTone(paper: paper.components.rgb, isDark: isDark, amount: LightTone.amount(dark: isDark) * glow) }
    var radius: CGFloat { 20 }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme(palette: .gallery, density: .regular, style: .subtle, scheme: .light)
}
/// Height the floating tab bar covers; pages leave this much room at the bottom. Zero in sheets.
private struct BarInsetKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
/// Links a card in a grid to its page for the zoom transition (iOS 18 and later).
private struct CardNamespaceKey: EnvironmentKey { static let defaultValue: Namespace.ID? = nil }

extension EnvironmentValues {
    var theme: Theme { get { self[ThemeKey.self] } set { self[ThemeKey.self] = newValue } }
    var barInset: CGFloat { get { self[BarInsetKey.self] } set { self[BarInsetKey.self] = newValue } }
    var cardNamespace: Namespace.ID? { get { self[CardNamespaceKey.self] } set { self[CardNamespaceKey.self] = newValue } }
}

extension Color {
    init(hex: String) {
        let v = UInt32(hex, radix: 16) ?? 0
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
    var components: (rgb: LightTone.RGB, opacity: Double) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return (LightTone.RGB(r, g, b), a)
    }
    /// This color as the light at the top of a page.
    func lit(_ tone: LightTone) -> Color {
        let own = components, c = tone.on(own.rgb, share: own.opacity)
        return Color(red: c.x, green: c.y, blue: c.z)
    }
}

/// Second-rank text: dates, counts, explanations. Apple's gray has a contrast of 3.3 to 1 on this paper, and less on a
/// page's light. This one keeps 4.5 to 1 on both, and gets stronger with "Increase Contrast" in the iPhone's settings.
struct QuietText: ShapeStyle {
    private static let onLight = Color(hex: "1A1830"), onDark = Color(hex: "F4F3FA")
    func resolve(in environment: EnvironmentValues) -> Color {
        let dark = environment.colorScheme == .dark
        return (dark ? Self.onDark : Self.onLight).opacity(LightTone.quiet(dark: dark, more: environment.colorSchemeContrast == .increased))
    }
}
extension ShapeStyle where Self == QuietText { static var quiet: QuietText { QuietText() } }

// MARK: Lettering

/// Headings and card names use Gill Sans, the face the early English cards were set in. It ships with iOS and follows
/// Dynamic Type. Its figure 1 is a bare stroke ("151" reads as "I5I"), so figures come from Avenir Next instead.
enum LetteringStyle {
    case hero, title, section, card, row

    var size: CGFloat { switch self { case .hero: 38; case .title: 29; case .section: 22; case .card: 15.5; case .row: 17.5 } }
    var relativeTo: Font.TextStyle {
        switch self { case .hero: .largeTitle; case .title: .title; case .section: .title3; case .card: .subheadline; case .row: .body }
    }
    /// The names of both fonts. Figures are drawn a tenth smaller, which makes them as high as the letters beside them.
    var faces: (letters: String, figures: String) { self == .card || self == .row ? ("GillSans-SemiBold", "AvenirNext-DemiBold") : ("GillSans-Bold", "AvenirNext-Bold") }
    static let figureScale: CGFloat = 0.9
    var letters: Font { .custom(faces.letters, size: size, relativeTo: relativeTo) }
    var figures: Font { .custom(faces.figures, size: size * Self.figureScale, relativeTo: relativeTo) }
}

struct Lettering: View {
    let text: String
    let style: LetteringStyle
    init(_ text: String, _ style: LetteringStyle) { self.text = text; self.style = style }

    var body: some View { Text(Self.attributed(text, style)) }

    /// At least as high as this many lines, however few the text takes. SwiftUI's own way of reserving lines counts lines of letters:
    /// one with figures in it is higher, didn't fit any more, and "McDonald's Collection 2026" ended after "Coll…".
    func reserving(_ lines: Int, upTo most: Int? = nil, downTo scale: CGFloat = 1) -> some View {
        ZStack(alignment: .top) {
            Lettering(Array(repeating: "A0", count: lines).joined(separator: "\n"), style).hidden()   // a line with letters and figures is the tallest
            fits(most ?? lines, downTo: scale)
        }
    }

    static func attributed(_ text: String, _ style: LetteringStyle) -> AttributedString {
        var out = AttributedString()
        var run = "", runIsDigits = false
        func flush() {
            guard !run.isEmpty else { return }
            var a = AttributedString(run)
            a.font = runIsDigits ? style.figures : style.letters
            out += a; run = ""
        }
        for ch in text {
            let digit = ch.isASCII && ch.isNumber
            if digit != runIsDigits { flush(); runIsDigits = digit }
            run.append(ch)
        }
        flush()
        return out
    }
}

extension View {
    /// At most this many lines, in smaller letters where the name would be cut otherwise. Only its width can make a text smaller
    /// here: by itself, SwiftUI also shrinks one that is a fraction of a point too high for its place, down to the smallest size
    /// allowed, and names of equal tiles came out in different sizes.
    func fits(_ lines: Int = 1, downTo scale: CGFloat) -> some View {
        lineLimit(lines).minimumScaleFactor(scale).fixedSize(horizontal: false, vertical: true)
    }
}

extension Font {
    /// Counts, prices and levels.
    static let bigNumber = Font.system(.largeTitle, design: .rounded).weight(.bold)
    static let number = Font.system(.title2, design: .rounded).weight(.bold)
    static let eyebrow = Font.system(.footnote).weight(.semibold)
}

enum NavigationLook {
    /// Large navigation titles in the same lettering as headings. Only the text attributes: bar backgrounds stay the system's.
    @MainActor static func apply() {
        guard let base = UIFont(name: "GillSans-Bold", size: 38) else { return }
        UINavigationBar.appearance().largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: base, maximumPointSize: 54)]
    }
}
