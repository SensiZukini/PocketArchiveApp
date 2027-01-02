import Foundation

/// Catalog-dependent sections. Every gate defaults to closed.
enum Feature: String, CaseIterable {
    case catalog, pokedex, artists, cameos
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
            // UI tests preview every built section on the fixture; the scanner has no fixture model.
            open = uiTestingFixturePreview ? Set(Feature.allCases).subtracting([.scanner]) : []
            return
        }
        var s = Set<Feature>()
        for g in catalogGates where g.enabled { if let f = Feature(rawValue: g.section) { s.insert(f) } }
        // Dependent sections never open without the core catalog.
        if !s.contains(.catalog) { s = [] }
        open = s
    }

    func isOpen(_ f: Feature) -> Bool { open.contains(f) }
    /// Without one of them, because it was switched off.
    func closing(_ f: Feature) -> FeatureGates { var g = self; g.open.remove(f); return g }

    #if DEBUG
    /// Screenshots of the scanner run on drawn cards with a stand-in for the models.
    func opening(_ f: Feature) -> FeatureGates { var g = self; g.open.insert(f); return g }
    #endif
}

/// Every navigation entry point is derived here, so tests can prove closed gates remove them.
enum AppTab: String, CaseIterable, Identifiable {
    case explore, pokedex, artists, binders, profile
    var id: String { rawValue }
    var title: String {
        switch self {
        case .explore: "Home"; case .pokedex: "Pokédex"; case .artists: "Artists"
        case .binders: "Portfolios"; case .profile: "Profile"
        }
    }
    /// The Pokédex shows `MasterBall` in the bar. What stands here for it is what the system enlarges on a long press.
    var symbol: String {
        switch self {
        case .explore: "house"; case .pokedex: "circle.circle"; case .artists: "paintbrush.pointed"
        case .binders: "square.stack"; case .profile: "person.crop.circle"
        }
    }

    static func visible(_ g: FeatureGates) -> [AppTab] {
        allCases.filter { t in
            switch t {
            case .explore, .binders, .profile: true   // the collection lives with the binders, the lists in Profile
            case .pokedex: g.isOpen(.pokedex)
            case .artists: g.isOpen(.artists)
            }
        }
    }
}

enum ExploreEntry: String, CaseIterable, Identifiable {
    case search, eras, blind, cameos, connectingArt, museum, palette, artwork, discover
    case printingExplorer, finishGuide, cardShow, about
    var id: String { rawValue }

    static func visible(_ g: FeatureGates) -> [ExploreEntry] {
        allCases.filter { e in
            switch e {
            case .search, .eras, .blind, .printingExplorer, .cardShow: g.isOpen(.catalog)
            case .cameos: g.isOpen(.cameos)
            case .connectingArt: g.isOpen(.connectingArt)
            case .museum: g.isOpen(.historyMuseum)
            case .palette: g.isOpen(.paletteSearch)
            case .artwork: g.isOpen(.artworkExplorer)
            case .discover: g.isOpen(.visualSimilarity)
            case .finishGuide, .about: true
            }
        }
    }
}

/// Index pages of catalog sections, reachable from Home and by `-openRoute page:<name>`.
enum Page: String, CaseIterable, Hashable {
    case artists, cameos, connecting, museum, palette, artwork, discover, stats, eras, masterSets
    var feature: Feature? {
        switch self {
        case .artists: .artists; case .cameos: .cameos; case .connecting: .connectingArt; case .museum: .historyMuseum
        case .palette: .paletteSearch; case .artwork: .artworkExplorer; case .discover: .visualSimilarity; case .stats: nil; case .eras: .catalog; case .masterSets: .pokedex
        }
    }
}

/// Binder starting points; catalog-dependent ones follow their gate.
enum BinderTemplate: String, CaseIterable, Identifiable {
    case blank, portfolio, pokemonArtwork, masterSet, artist, cameo, connecting, wishlist
    var id: String { rawValue }
    var title: String {
        switch self {
        case .blank: "Blank"; case .portfolio: "Cards I own"; case .pokemonArtwork: "Pokémon artwork"; case .masterSet: "Master set"
        case .artist: "Illustrator"; case .cameo: "Cameo"; case .connecting: "Connecting cards"; case .wishlist: "Wishlist"
        }
    }
    static func visible(_ g: FeatureGates) -> [BinderTemplate] {
        allCases.filter { t in
            switch t {
            case .blank, .portfolio, .wishlist: true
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
    /// A card, or one version of it: the card and what the catalog calls the version.
    case card(String), version(String, String), set(String), species(Int), artist(String), cameos(Int), connecting(String)
    case era(String), search, collection, lists
    case binders, wishlist, about, imageHealth, dataStatus, page(Page), distribution(String), curated(String), familyTree(String)
    case gallery(ArtQuery), lookalikes(String), blind(ArtQuery), picks

    static func parse(_ s: String) -> Route? {
        let parts = s.split(separator: ":", maxSplits: 1).map(String.init)
        switch (parts.first ?? "", parts.count > 1 ? parts[1] : "") {
        case ("binders", _): return .binders
        case ("wishlist", _): return .wishlist
        case ("collection", _): return .collection
        case ("lists", _): return .lists
        case ("search", _): return .search
        case ("era", let v) where !v.isEmpty: return .era(v)
        case ("about", _): return .about
        case ("imageHealth", _): return .imageHealth
        case ("dataStatus", _): return .dataStatus
        case ("species", let v): return Int(v).map { .species($0) }
        case ("cameos", let v): return Int(v).map { .cameos($0) }
        case ("connecting", let v): return .connecting(v)
        case ("artist", let v): return .artist(v)
        case ("page", let v): return Page(rawValue: v).map { .page($0) }
        case ("card", let v): return .card(v)
        case ("version", let v): return v.lastIndex(of: "#").map { .version(String(v[..<$0]), String(v[v.index(after: $0)...])) }
        case ("set", let v): return .set(v)
        case ("distribution", let v): return .distribution(v)
        case ("familyTree", let v): return .familyTree(v)
        case ("gallery", let v): return .gallery(ArtQuery(names: v.split(separator: ",").map(String.init)))
        case ("lookalikes", let v): return .lookalikes(v)
        case ("blind", let v): return .blind(ArtQuery(names: v.split(separator: ",").map(String.init)))
        case ("picks", _): return .picks
        default: return nil
        }
    }

    func allowed(_ g: FeatureGates) -> Bool {
        switch self {
        case .card, .version, .set, .era, .search: g.isOpen(.catalog)
        case .species: g.isOpen(.pokedex)
        case .artist: g.isOpen(.artists)
        case .cameos: g.isOpen(.cameos)
        case .connecting: g.isOpen(.connectingArt)
        case .collection, .lists, .binders, .wishlist, .about, .imageHealth, .dataStatus: true
        case .page(let p): p.feature.map(g.isOpen) ?? true
        case .distribution, .curated: g.isOpen(.historyMuseum)
        case .familyTree: g.isOpen(.familyTree)
        case .gallery: g.isOpen(.artworkExplorer) || g.isOpen(.paletteSearch)
        case .lookalikes: g.isOpen(.visualSimilarity)
        case .blind: g.isOpen(.catalog)
        case .picks: true
        }
    }
}
