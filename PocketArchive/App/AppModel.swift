import Foundation
import SwiftUI
import Observation

struct LaunchOptions {
    var uiTesting = false
    var openCard: String?
    var openSet: String?
    var openRoute: String?
    var resetData = false
    #if DEBUG
    var demoCatalog: String?      // folder made by scripts/make_demo_pack.py (screenshots only)
    var demoCollection = false
    #endif

    /// Runs that must leave the real collection alone.
    var inMemory: Bool {
        #if DEBUG
        return uiTesting || demoCatalog != nil
        #else
        return uiTesting
        #endif
    }

    static func parse(_ args: [String] = ProcessInfo.processInfo.arguments) -> LaunchOptions {
        var o = LaunchOptions()
        func value(after flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        o.uiTesting = args.contains("-uiTesting")
        o.resetData = args.contains("-resetData")
        o.openCard = value(after: "-openCard")
        o.openSet = value(after: "-openSet")
        o.openRoute = value(after: "-openRoute")
        #if DEBUG
        o.demoCatalog = value(after: "-demoCatalog")
        o.demoCollection = args.contains("-demoCollection")
        #endif
        return o
    }
}

@Observable @MainActor
final class AppModel {
    var catalog: CatalogStore?
    var gates: FeatureGates = .closed
    var catalogError: String?
    var pendingPacks: [URL] = []   // packs handed over by Files / Share; Data status imports them in turn
    let installer = PackInstaller()
    var selectedTab: AppTab = .explore
    var explorePath = NavigationPath()
    var pokedexPath = NavigationPath()
    var artistsPath = NavigationPath()
    var bindersPath = NavigationPath()
    var profilePath = NavigationPath()
    var scope: LanguageScope {
        didSet { UserDefaults.standard.set(scope.rawValue, forKey: "languageScope") }
    }
    let launch: LaunchOptions

    init(launch: LaunchOptions = .parse()) {
        self.launch = launch
        scope = LanguageScope(rawValue: UserDefaults.standard.string(forKey: "languageScope") ?? "") ?? .both
        installer.onInstalled = { [weak self] in self?.reloadCatalog() }
        reloadCatalog()
    }

    /// Production: the installed pack. UI tests: the bundled synthetic fixture (metadata only, no scans).
    func reloadCatalog() {
        catalog = nil; gates = .closed; catalogError = nil
        do {
            #if DEBUG
            if let demo = launch.demoCatalog {
                let store = try CatalogStore(root: URL(fileURLWithPath: demo, isDirectory: true))
                catalog = store
                gates = FeatureGates(catalogGates: store.gates(), isFixture: store.isFixture)
                return
            }
            #endif
            if launch.uiTesting, let fixture = Bundle.main.url(forResource: "catalog", withExtension: "sqlite") {
                let store = try CatalogStore(root: fixture.deletingLastPathComponent())
                catalog = store
                gates = FeatureGates(catalogGates: store.gates(), isFixture: store.isFixture, uiTestingFixturePreview: true)
            } else if CatalogLocation.hasActive {
                let store = try CatalogStore(root: CatalogLocation.active)
                guard !store.isFixture else { catalogError = "Installed pack is a test fixture; ignored."; return }
                catalog = store
                gates = FeatureGates(catalogGates: store.gates(), isFixture: false)
            }
        } catch {
            catalogError = error.localizedDescription
        }
        if !AppTab.visible(gates).contains(selectedTab) { selectedTab = .explore }
    }

    /// Opens a page on the tab the user is looking at.
    func open(_ route: Route) {
        switch selectedTab {
        case .explore, .scan: explorePath.append(route)
        case .pokedex: pokedexPath.append(route)
        case .artists: artistsPath.append(route)
        case .binders: bindersPath.append(route)
        case .profile: profilePath.append(route)
        }
    }

    func popToRoot(_ tab: AppTab) {
        switch tab {
        case .explore: explorePath = NavigationPath()
        case .pokedex: pokedexPath = NavigationPath()
        case .artists: artistsPath = NavigationPath()
        case .binders: bindersPath = NavigationPath()
        case .profile: profilePath = NavigationPath()
        case .scan: break
        }
    }

    /// Applies -openCard / -openSet / -openRoute after launch. Closed sections are ignored (no dead ends).
    func applyLaunchRoutes() {
        if let c = launch.openCard, gates.isOpen(.catalog) { selectedTab = .explore; explorePath.append(Route.card(c)) }
        if let s = launch.openSet, gates.isOpen(.catalog) { selectedTab = .explore; explorePath.append(Route.set(s)) }
        if let r = launch.openRoute, let route = Route.parse(r), route.allowed(gates) {
            switch route {
            case .binders: selectedTab = .binders
            case .species: selectedTab = .pokedex; pokedexPath.append(route)
            case .page(.artists): selectedTab = .artists
            case .artist: selectedTab = .artists; artistsPath.append(route)
            case .wishlist: selectedTab = .profile; profilePath = NavigationPath([Route.lists, route])
            case .collection, .lists, .about, .imageHealth, .dataStatus: selectedTab = .profile; profilePath.append(route)
            default: selectedTab = .explore; explorePath.append(route)
            }
        }
    }

    var isFixturePreview: Bool { catalog?.isFixture == true }
}
