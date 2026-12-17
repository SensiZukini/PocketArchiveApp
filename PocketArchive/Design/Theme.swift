import SwiftUI

/// Restrained editorial palette: paper, ink, one accent. Card art is the visual focus.
enum Palette: String, CaseIterable, Identifiable {
    case gallery, slate, archive
    var id: String { rawValue }
    var title: String { switch self { case .gallery: "Gallery"; case .slate: "Slate"; case .archive: "Archive" } }

    func accent(_ scheme: ColorScheme) -> Color {
        switch self {
        case .gallery: scheme == .dark ? Color(red: 0.89, green: 0.62, blue: 0.38) : Color(red: 0.62, green: 0.30, blue: 0.13)
        case .slate: scheme == .dark ? Color(red: 0.55, green: 0.70, blue: 0.95) : Color(red: 0.16, green: 0.32, blue: 0.62)
        case .archive: scheme == .dark ? Color(red: 0.52, green: 0.80, blue: 0.62) : Color(red: 0.12, green: 0.42, blue: 0.27)
        }
    }
    func paper(_ scheme: ColorScheme) -> Color {
        switch self {
        case .gallery: scheme == .dark ? Color(red: 0.08, green: 0.075, blue: 0.07) : Color(red: 0.975, green: 0.965, blue: 0.945)
        case .slate: scheme == .dark ? Color(red: 0.06, green: 0.07, blue: 0.085) : Color(red: 0.955, green: 0.962, blue: 0.972)
        case .archive: scheme == .dark ? Color(red: 0.06, green: 0.075, blue: 0.065) : Color(red: 0.958, green: 0.966, blue: 0.952)
        }
    }
    func card(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.06) : Color.white
    }
}

enum Density: String, CaseIterable, Identifiable {
    case compact, regular
    var id: String { rawValue }
    var gridMin: CGFloat { self == .compact ? 96 : 128 }
    var spacing: CGFloat { self == .compact ? 8 : 14 }
}

enum ThemeStyle: String, CaseIterable, Identifiable { case subtle, colorful; var id: String { rawValue } }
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
    var accent: Color { palette.accent(scheme) }
    var paper: Color { palette.paper(scheme) }
    var surface: Color { palette.card(scheme) }
    var hairline: Color { Color.primary.opacity(scheme == .dark ? 0.14 : 0.08) }
    var tint: Color { style == .colorful ? accent.opacity(0.14) : Color.primary.opacity(0.05) }
    var shadow: Color { .black.opacity(scheme == .dark ? 0.45 : 0.08) }
    var radius: CGFloat { 16 }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme(palette: .gallery, density: .regular, style: .subtle, scheme: .light)
}
extension EnvironmentValues {
    var theme: Theme { get { self[ThemeKey.self] } set { self[ThemeKey.self] = newValue } }
}

// SF Pro with tight, heavy display weights; serif is kept for nothing so the UI reads as one family.
extension Font {
    static let displayTitle = Font.system(.largeTitle, design: .default).weight(.bold)
    static let sectionTitle = Font.system(.title3, design: .default).weight(.bold)
    static let cardTitle = Font.system(.subheadline, design: .default).weight(.semibold)
    static let eyebrow = Font.system(.caption, design: .default).weight(.semibold)
}
