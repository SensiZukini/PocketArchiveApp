import SwiftUI
import CoreMotion

/// What a documented finish does to a card: which part shines, and the pattern in the foil. Read from the catalog's finish id.
struct Foil: Equatable {
    enum Region { case none, picture, frame, whole }
    enum Pattern { case plain, dots, shards, flecks, lines, grid, balls, stars, signs }
    let region: Region
    let pattern: Pattern

    static let none = Foil(region: .none, pattern: .plain)

    init(region: Region, pattern: Pattern) { self.region = region; self.pattern = pattern }

    init(finish: String?) {
        let f = finish ?? ""
        func has(_ parts: String...) -> Bool { parts.contains { f.contains($0) } }
        if f.isEmpty || f == "non_holo" || f == "glossy" || f == "unspecified" { self = .none; return }
        let pattern: Pattern
        if has("cosmos", "disco") { pattern = .dots }
        else if has("cracked") { pattern = .shards }
        else if has("confetti", "sequin", "glitter", "speckle") { pattern = .flecks }
        else if has("tinsel", "vertical_line", "sheen", "mirage", "lenticular") { pattern = .lines }
        else if has("crosshatch", "water_web", "rotary") { pattern = .grid }
        else if has("ball") { pattern = .balls }
        else if has("star") { pattern = .stars }
        else if has("energy", "logo") { pattern = .signs }
        else { pattern = .plain }
        let region: Region
        if has("reverse", "ball", "energy_symbol", "crosshatch", "rotary") { region = .frame }
        else if has("magic", "speckle", "lenticular") { region = .whole }
        else { region = .picture }
        self.init(region: region, pattern: pattern)
    }

    /// Where the picture sits on a standard card, as fractions of the card.
    static func window(in r: CGRect) -> CGRect {
        CGRect(x: r.minX + r.width * 0.085, y: r.minY + r.height * 0.115, width: r.width * 0.83, height: r.height * 0.40)
    }

    /// The part of `r` that shines.
    func path(in r: CGRect) -> Path {
        switch region {
        case .none: return Path()
        case .whole: return Path(r)
        case .picture: return Path(Self.window(in: r))
        case .frame:
            var p = Path(r); p.addRect(Self.window(in: r)); return p   // even-odd: everything but the picture
        }
    }

    static let spectrum: [Color] = [Color(hex: "8EE7F2"), Color(hex: "B9A7FF"), Color(hex: "FF9FD0"), Color(hex: "FFE08A"), Color(hex: "9BF0B8"), Color(hex: "8EE7F2")]
}

/// A small diagram of a finish: a blank card whose shining part carries the foil. It explains the variant; it is not a picture of it.
struct FoilSwatch: View {
    let foil: Foil
    var width: CGFloat = 32
    /// 0...1, slides the shine across.
    var phase: Double = 0.35
    @Environment(\.theme) private var theme

    var body: some View {
        Canvas { ctx, size in
            let r = CGRect(origin: .zero, size: size)
            let card = CardShape().path(in: r)
            ctx.fill(card, with: .color(theme.isDark ? Color(hex: "4A4860") : Color(hex: "D5D4E0")))
            ctx.fill(Path(Foil.window(in: r)), with: .color(theme.isDark ? Color(hex: "34324A") : Color(hex: "B4B2C6")))
            if foil.region != .none {
                ctx.drawLayer { l in
                    l.clip(to: card)
                    l.clip(to: foil.path(in: r), style: FillStyle(eoFill: true))
                    let shift = (phase - 0.35) * size.width * 1.6
                    l.fill(Path(r), with: .linearGradient(Gradient(colors: Foil.spectrum + Foil.spectrum),
                                                         startPoint: CGPoint(x: -size.width + shift, y: 0), endPoint: CGPoint(x: size.width * 1.7 + shift, y: size.height)))
                    Self.draw(foil.pattern, in: r, on: &l)
                }
            }
            ctx.stroke(card, with: .color(.primary.opacity(0.18)), lineWidth: 0.75)
        }
        .frame(width: width, height: width * 88 / 63)
        .accessibilityHidden(true)
    }

    static func draw(_ p: Foil.Pattern, in r: CGRect, on ctx: inout GraphicsContext) {
        let u = r.width / 12   // pattern unit
        let white = GraphicsContext.Shading.color(.white.opacity(0.75))
        var rng = SeededRandom(seed: 7)
        func spot() -> CGPoint { CGPoint(x: r.minX + rng.next() * r.width, y: r.minY + rng.next() * r.height) }
        switch p {
        case .plain: break
        case .dots:
            for _ in 0..<46 { let c = spot(), d = u * (0.35 + rng.next() * 1.3); ctx.fill(Path(ellipseIn: CGRect(x: c.x, y: c.y, width: d, height: d)), with: white) }
        case .flecks:
            for _ in 0..<90 { let c = spot(), d = u * (0.25 + rng.next() * 0.5); ctx.fill(Path(CGRect(x: c.x, y: c.y, width: d, height: d)), with: white) }
        case .shards:
            for _ in 0..<16 {
                let c = spot(); var s = Path(); s.move(to: c)
                for _ in 0..<2 { s.addLine(to: CGPoint(x: c.x + (rng.next() - 0.5) * u * 7, y: c.y + (rng.next() - 0.5) * u * 7)) }
                s.closeSubpath(); ctx.stroke(s, with: white, lineWidth: max(0.5, u * 0.16))
            }
        case .lines:
            for i in stride(from: r.minX, to: r.maxX, by: u * 0.9) { ctx.fill(Path(CGRect(x: i, y: r.minY, width: u * 0.22, height: r.height)), with: white) }
        case .grid:
            var g = Path()
            for i in stride(from: -r.height, to: r.width, by: u * 1.5) {
                g.move(to: CGPoint(x: i, y: 0)); g.addLine(to: CGPoint(x: i + r.height, y: r.height))
                g.move(to: CGPoint(x: i, y: r.height)); g.addLine(to: CGPoint(x: i + r.height, y: 0))
            }
            ctx.stroke(g, with: white, lineWidth: max(0.5, u * 0.14))
        case .balls, .signs, .stars:
            let step = u * 3.1
            var row = 0
            for y in stride(from: r.minY + u, to: r.maxY, by: step) {
                for x in stride(from: r.minX + (row % 2 == 0 ? u * 0.6 : u * 2.1), to: r.maxX, by: step) {
                    let b = CGRect(x: x, y: y, width: u * 1.7, height: u * 1.7)
                    if p == .balls {
                        ctx.stroke(Path(ellipseIn: b), with: white, lineWidth: max(0.5, u * 0.2))
                        ctx.fill(Path(CGRect(x: b.minX, y: b.midY - u * 0.1, width: b.width, height: u * 0.2)), with: white)
                    } else {
                        ctx.draw(ctx.resolve(Text(Image(systemName: p == .stars ? "star.fill" : "bolt.fill")).font(.system(size: u * 1.7)).foregroundStyle(.white.opacity(0.8))), in: b)
                    }
                }
                row += 1
            }
        }
    }
}

/// Same sequence every time, so a pattern doesn't jump between redraws.
struct SeededRandom {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 33) / Double(UInt32.max >> 1)
    }
}

/// How far the phone (or a finger) tilts the card, each axis -1...1. Reads gravity only; it settles back as you hold still.
@MainActor @Observable
final class CardTilt {
    private(set) var x = 0.0
    private(set) var y = 0.0
    @ObservationIgnored private let motion = CMMotionManager()
    @ObservationIgnored private var restX: Double?
    @ObservationIgnored private var restY = 0.0

    func start() {
        guard motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 30
        motion.startDeviceMotionUpdates(to: .main) { [weak self] m, _ in
            guard let g = m?.gravity else { return }
            MainActor.assumeIsolated { self?.feed(g.x, g.y) }
        }
    }
    func stop() { motion.stopDeviceMotionUpdates(); restX = nil; x = 0; y = 0 }

    private func feed(_ gx: Double, _ gy: Double) {
        guard let rx = restX else { restX = gx; restY = gy; return }
        restX = rx + (gx - rx) * 0.015            // the resting angle follows slowly, so any way of holding it becomes level
        restY += (gy - restY) * 0.015
        let tx = max(-1, min(1, (gx - rx) * 2.6)), ty = max(-1, min(1, (gy - restY) * 2.6))
        let nx = x + (tx - x) * 0.18, ny = y + (ty - y) * 0.18
        if abs(nx - x) > 0.001 || abs(ny - y) > 0.001 { x = nx; y = ny }
    }

    func drag(_ t: CGSize, in size: CGFloat) {
        x = max(-1, min(1, t.width / size * 2)); y = max(-1, min(1, t.height / size * 2))
    }
    func settle() { x = 0; y = 0 }
}

/// Light on a card: a soft gloss everywhere, and the spectrum where the finish has foil. Drawn over the picture, moved by the tilt.
struct FoilSheen: View {
    let foil: Foil
    /// Cards whose illustration covers the whole front shine across all of it.
    var fullArt = false
    var x: Double
    var y: Double
    var body: some View {
        GeometryReader { g in
            let r = CGRect(origin: .zero, size: g.size)
            ZStack {
                if foil.region != .none {
                    LinearGradient(colors: Foil.spectrum + Foil.spectrum, startPoint: UnitPoint(x: -0.6 + x * 0.7, y: -0.2 + y * 0.4),
                                   endPoint: UnitPoint(x: 1.5 + x * 0.7, y: 1.2 + y * 0.4))
                        .mask {
                            (fullArt ? Foil(region: .whole, pattern: .plain) : foil).path(in: r).fill(style: FillStyle(eoFill: true)).blur(radius: g.size.width * 0.012)
                        }
                        .opacity(0.16 + 0.26 * min(1, abs(x) + abs(y)))
                        .blendMode(.colorDodge)
                }
                RadialGradient(colors: [.white.opacity(0.34), .clear], center: UnitPoint(x: 0.5 + x * 0.6, y: 0.18 + y * 0.6), startRadius: 0, endRadius: g.size.width * 0.85)
                    .blendMode(.softLight)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension Card {
    /// The illustration covers the whole front (art rares, ultra rares and up), by the catalog's rarity.
    var isFullArt: Bool {
        guard let r = rarity?.lowercased() else { return false }
        return ["illustration", "art rare", "ultra", "hyper", "super rare", "secret", "legend"].contains { r.contains($0) }
    }
}
