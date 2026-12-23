import SwiftUI

/// The colour and mark of a Pokémon type, plus Trainer and Energy cards. This is where the app's strong colour comes from.
enum Energy: String, CaseIterable, Identifiable {
    case normal, fire, water, grass, electric, ice, fighting, poison, ground, flying, psychic, bug, rock, ghost, dragon, dark, steel, fairy
    case trainer, energy
    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    /// The 18 Pokémon types, without the two card kinds.
    static let types = allCases.filter { $0 != .trainer && $0 != .energy }

    var symbol: String {
        switch self {
        case .normal: "star.fill"; case .fire: "flame.fill"; case .water: "drop.fill"; case .grass: "leaf.fill"
        case .electric: "bolt.fill"; case .ice: "snowflake"; case .fighting: "figure.martial.arts"; case .poison: "bubbles.and.sparkles.fill"
        case .ground: "mountain.2.fill"; case .flying: "bird.fill"; case .psychic: "eye.fill"; case .bug: "ladybug.fill"
        case .rock: "fossil.shell.fill"; case .ghost: "cloud.fog.fill"; case .dragon: "tornado"; case .dark: "moon.fill"
        case .steel: "shield.fill"; case .fairy: "sparkles"; case .trainer: "person.fill"; case .energy: "circle.hexagongrid.fill"
        }
    }

    private var hexes: (light: String, base: String, deep: String) {
        switch self {
        case .normal: ("B9B9C2", "83838E", "51515C")
        case .fire: ("FF9A5A", "E4512B", "9E2510")
        case .water: ("6FB7FF", "2A78DC", "134390")
        case .grass: ("7FD67C", "2C9655", "0F5A33")
        case .electric: ("FFE06B", "F0B000", "A86A00")
        case .ice: ("9BE6EE", "2FA3BA", "146578")
        case .fighting: ("E3A06B", "B4602B", "713612")
        case .poison: ("C895F2", "8A49C4", "512382")
        case .ground: ("E4C07A", "B0802F", "704D12")
        case .flying: ("A9BEFA", "6482DC", "344FA0")
        case .psychic: ("FF9CC2", "D43F85", "871B50")
        case .bug: ("C2D85C", "76951A", "475D07")
        case .rock: ("C9B78F", "877453", "524530")
        case .ghost: ("A897DC", "6550A6", "372868")
        case .dragon: ("8F86FF", "5142D2", "291E8C")
        case .dark: ("8C8396", "4C4456", "241F2B")
        case .steel: ("A8C0CC", "637E8F", "384E5C")
        case .fairy: ("FFB0DA", "D964A8", "8F2F67")
        case .trainer: ("8FAED8", "466897", "253C60")
        case .energy: ("A5B0C0", "5A6878", "323D4B")
        }
    }
    var light: Color { Color(hex: hexes.light) }
    var base: Color { Color(hex: hexes.base) }
    var deep: Color { Color(hex: hexes.deep) }

    /// Fill for tiles and headers that carry white text.
    var field: LinearGradient { LinearGradient(colors: [base, deep], startPoint: .topLeading, endPoint: .bottomTrailing) }
    /// The three lights a page takes from this type when there is no artwork to take them from.
    var glow: [Color] { [light, base, deep] }
}

/// A type mark drawn like the energy symbols on a card: a lit, coloured disc with a white sign.
struct EnergyOrb: View {
    let energy: Energy
    var symbol: String? = nil
    var size: CGFloat = 28
    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [energy.light, energy.base, energy.deep], center: UnitPoint(x: 0.34, y: 0.26), startRadius: 0, endRadius: size * 0.92))
            .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: max(0.5, size * 0.025)))
            .overlay {
                Image(systemName: symbol ?? energy.symbol).font(.system(size: size * 0.46, weight: .bold)).foregroundStyle(.white)
                    .shadow(color: energy.deep.opacity(0.7), radius: size * 0.03, y: size * 0.02)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// Named type, for species pages and filters: orb and word together, so colour is never the only cue.
struct EnergyLabel: View {
    let energy: Energy
    var body: some View {
        HStack(spacing: 6) {
            EnergyOrb(energy: energy, size: 22)
            Text(energy.title).font(.subheadline.weight(.semibold))
        }
    }
}

/// The rarity mark printed in a card's corner. English cards print a sign (circle, diamond, star, doubled or gilded
/// stars), Japanese cards print a letter code, which the catalog keeps in brackets: "Art Rare (AR)". A rarity without
/// either gets no mark here. The full name is always the accessibility label.
struct RarityMark: View {
    let rarity: String
    @Environment(\.theme) private var theme

    enum Sign: Equatable { case circle, diamond, star(Int, gold: Bool), code(String, gold: Bool) }
    static func sign(_ rarity: String) -> Sign? {
        let r = rarity.lowercased()
        let gold = ["illustration", "art rare", "hyper", "secret", "gold", "shiny"].contains { r.contains($0) }
        if rarity.hasSuffix(")"), let open = rarity.lastIndex(of: "(") {
            return .code(String(rarity[rarity.index(after: open)...].dropLast()), gold: gold)
        }
        if r.contains("uncommon") { return .diamond }
        if r.contains("common") { return .circle }
        if r.contains("special illustration") { return .star(2, gold: true) }
        if r.contains("hyper") { return .star(3, gold: true) }
        if r.contains("double") || r.contains("ultra") { return .star(2, gold: gold) }
        if r.contains("rare") || r.contains("promo") { return .star(1, gold: gold) }
        return nil
    }

    var body: some View {
        if let sign = Self.sign(rarity) {
            Group {
                switch sign {
                case .circle: Image(systemName: "circle.fill").imageScale(.small)
                case .diamond: Image(systemName: "diamond.fill").imageScale(.small)
                case .star(let n, let gold):
                    HStack(spacing: 0) { ForEach(0..<n, id: \.self) { _ in Image(systemName: "star.fill").imageScale(.small) } }
                        .foregroundStyle(gold ? theme.goldText : Color.primary)
                case .code(let c, let gold):
                    Text(c).font(.caption2.weight(.heavy)).foregroundStyle(gold ? theme.goldText : Color.primary)
                }
            }
            .font(.caption2)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(rarity)
        }
    }
}

extension CatalogStore {
    /// The type that colours a card: Trainer and Energy cards by kind, Pokémon by the species' first type.
    func energy(of card: Card) -> Energy {
        switch card.cardType {
        case "trainer": return .trainer
        case "energy": return .energy
        default: break
        }
        let key = card.id as NSString
        if let hit = energyCache.object(forKey: key) { return Energy(rawValue: hit as String) ?? .normal }
        let types = (try? db.query("SELECT s.types FROM card_species cs JOIN species s ON s.dex=cs.dex WHERE cs.card_id=? LIMIT 1", [.text(card.id)]) { $0.text(0) })?.first
        let e = types?.split(separator: ",").first.flatMap { Energy(rawValue: String($0)) } ?? .normal
        energyCache.setObject(e.rawValue as NSString, forKey: key)
        return e
    }

    /// Colours that light a card's page: the artwork's measured palette when the pack has one, else the card's type.
    func glow(of card: Card) -> [Color] {
        let measured = palette(card: card.id).prefix(4).map { Color(hex: $0.hex) }
        return measured.count >= 2 ? Array(measured) : energy(of: card).glow
    }
}

extension Species {
    var energies: [Energy] { types.compactMap(Energy.init(rawValue:)) }
    var energy: Energy { energies.first ?? .normal }
}
