import Foundation

/// Catalog-dependent sections. Every gate defaults to closed.
enum Feature: String, CaseIterable {
    case catalog, pokedex, setLogos = "set_logos", eraLogos = "era_logos", artists, cameos
    case connectingArt = "connecting_art", scanner, prices, artworkExplorer = "artwork_explorer"
    case paletteSearch = "palette_search", visualSimilarity = "visual_similarity", familyTree = "family_tree"
    case historyMuseum = "history_museum"
}

struct FeatureGates: Equatable {
    private(set) var open: Set<Feature> = []

    static let closed = FeatureGates()

    /// Release gates come only from a production (non-fixture) catalog's own gate table.
    /// A fixture catalog opens a limited preview set only in UI-test mode, never in a normal launch.
    init(catalogGates: [Gate] = [], isFixture: Bool = false, uiTestingFixturePreview: Bool = false) {
        if isFixture {
            open = uiTestingFixturePreview ? [.catalog, .pokedex] : []
            return
        }
        var s = Set<Feature>()
        for g in catalogGates where g.enabled { if let f = Feature(rawValue: g.section) { s.insert(f) } }
        // Dependent sections never open without the core catalog.
        if !s.contains(.catalog) { s = [] }
        open = s
    }

    func isOpen(_ f: Feature) -> Bool { open.contains(f) }
}

/// Every navigation entry point is derived here, so tests can prove closed gates remove them.
enum AppTab: String, CaseIterable, Identifiable {
    case explore, collection, scan, artists, binders, lists, profile
    var id: String { rawValue }
    var title: String {
        switch self {
        case .explore: "Explore"; case .collection: "Collection"; case .scan: "Scan"; case .artists: "Artists"
        case .binders: "Binders"; case .lists: "Lists"; case .profile: "Profile"
        }
    }
    var symbol: String {
        switch self {
        case .explore: "books.vertical"; case .collection: "square.stack.3d.up"; case .scan: "viewfinder"
        case .artists: "paintpalette"; case .binders: "book.closed"; case .lists: "list.bullet.rectangle"; case .profile: "person.crop.circle"
        }
    }

    static func visible(_ g: FeatureGates) -> [AppTab] {
        var tabs: [AppTab] = [.explore, .collection]
        if g.isOpen(.scanner) { tabs.append(.scan) }
        if g.isOpen(.artists) { tabs.append(.artists) } else { tabs.append(.binders) }
        tabs += [.lists, .profile]
        return tabs
    }
}

enum ExploreEntry: String, CaseIterable, Identifiable {
    case search, catalogEN, catalogJA, pokedex, printingExplorer, finishGuide, cardShow, connectingArt, about
    var id: String { rawValue }

    static func visible(_ g: FeatureGates) -> [ExploreEntry] {
        allCases.filter { e in
            switch e {
            case .search, .catalogEN, .catalogJA, .printingExplorer, .cardShow: g.isOpen(.catalog)
            case .pokedex: g.isOpen(.pokedex)
            case .connectingArt: g.isOpen(.connectingArt)
            case .finishGuide, .about: true
            }
        }
    }
}

/// Binder starting points; catalog-dependent ones follow their gate.
enum BinderTemplate: String, CaseIterable, Identifiable {
    case blank, pokemonArtwork, masterSet, artist, cameo, connecting, wishlist
    var id: String { rawValue }
    var title: String {
        switch self {
        case .blank: "Blank"; case .pokemonArtwork: "Pokémon artwork"; case .masterSet: "Master set"
        case .artist: "Artist"; case .cameo: "Cameo"; case .connecting: "Connecting art"; case .wishlist: "Wishlist"
        }
    }
    static func visible(_ g: FeatureGates) -> [BinderTemplate] {
        allCases.filter { t in
            switch t {
            case .blank, .wishlist: true
            case .pokemonArtwork, .masterSet: g.isOpen(.pokedex)
            case .artist: g.isOpen(.artists)
            case .cameo: g.isOpen(.cameos)
            case .connecting: g.isOpen(.connectingArt)
            }
        }
    }
}

/// Deep-link routes from `-openRoute`; closed sections resolve to nil (no dead ends).
enum Route: Hashable {
    case card(String), set(String), species(Int), artist(String), cameos(Int), connecting(String)
    case binders, wishlist, about, imageHealth, dataStatus

    static func parse(_ s: String) -> Route? {
        let parts = s.split(separator: ":", maxSplits: 1).map(String.init)
        switch (parts.first ?? "", parts.count > 1 ? parts[1] : "") {
        case ("binders", _): return .binders
        case ("wishlist", _): return .wishlist
        case ("about", _): return .about
        case ("imageHealth", _): return .imageHealth
        case ("dataStatus", _): return .dataStatus
        case ("species", let v): return Int(v).map { .species($0) }
        case ("cameos", let v): return Int(v).map { .cameos($0) }
        case ("connecting", let v): return .connecting(v)
        case ("artist", let v): return .artist(v)
        default: return nil
        }
    }

    func allowed(_ g: FeatureGates) -> Bool {
        switch self {
        case .card, .set: g.isOpen(.catalog)
        case .species: g.isOpen(.pokedex)
        case .artist: g.isOpen(.artists)
        case .cameos: g.isOpen(.cameos)
        case .connecting: g.isOpen(.connectingArt)
        case .binders, .wishlist, .about, .imageHealth, .dataStatus: true
        }
    }
}
