import Foundation
import SwiftData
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
    var demoLostScan = false      // a scan waits whose card the catalog doesn't have
    var demoScan = false          // the scanner on drawn cards, with a stand-in for the camera and the models
    var keepData = false          // a demo run that writes to the simulator's real store, to see that it's all there next time
    var demoPile = false          // as much as someone may have after many years, on top of the demo collection
    var demoImport: String?       // a file with a made-up Collectr export, taken in like one shared to the app
    var demoFile: String?         // a file that is put into the app's own folder, as someone does in the Files app
    var speedTour: String?        // the file `SpeedTour` writes to
    var demoAsk = false           // nobody has said yet whether prices and pictures may be asked for
    var demoPictures: String?     // "online" or "offline": the demo catalog's card pictures are missing, and come from its folder as if from a server
    var patient = false           // a message that leads somewhere waits a minute for its tap: a busy test Mac needs longer than a finger
    let began = Date()            // about when the app's own code began
    #endif

    /// Runs that must leave the real collection alone.
    var inMemory: Bool {
        #if DEBUG
        return uiTesting || (demoCatalog != nil && !keepData)
        #else
        return uiTesting
        #endif
    }

    /// A test or a demo. It stands for someone who has said yes to prices and pictures, and what it says isn't kept.
    var isRehearsal: Bool {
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
        o.demoScan = args.contains("-demoScan")
        o.demoLostScan = args.contains("-demoLostScan")
        o.keepData = args.contains("-keepData")
        o.demoPile = args.contains("-demoPile")
        o.demoImport = value(after: "-demoImport")
        o.demoFile = value(after: "-demoFile")
        o.speedTour = value(after: "-speedTour")
        o.demoAsk = args.contains("-demoAsk")
        o.demoPictures = value(after: "-demoPictures")
        o.patient = args.contains("-patient")
        #endif
        return o
    }
}

@Observable @MainActor
final class AppModel {
    var catalog: CatalogStore?
    /// What there is to see: all that the catalog has. Prices only once someone has allowed them to be asked for.
    var gates: FeatureGates { mayPrice ? offered : offered.closing(.prices) }
    private var offered: FeatureGates = .closed { didSet { OnlineGate.prices.isOpen = gates.isOpen(.prices) } }
    /// What was said about prices and pictures from CardCorpus.
    private(set) var consent: OnlineConsent { didSet { OnlineGate.prices.isOpen = gates.isOpen(.prices) } }
    var mayPrice: Bool { consent.isAnswered && consent.prices && OnlineSource.prices.isBuiltIn() }
    var catalogError: String?
    var pendingPacks: [URL] = []   // packs handed over by Files / Share; Data status imports them in turn
    var waitingImport: URL?        // a collection from Collectr handed over the same way; its page reads it
    let installer = PackInstaller()
    var selectedTab: AppTab = .explore
    var isScanning = false         // the scanner covers the whole screen, whatever tab it was opened from
    let basket: ScanBasket
    var pricesRenewed = 0          // goes up when newer prices came in, so totals on screen follow
    var explorePath = NavigationPath()
    var pokedexPath = NavigationPath()
    var artistsPath = NavigationPath()
    var bindersPath = NavigationPath()
    var pageTurn: PageTurn?        // a binder that is to show a certain page
    var made: Made?                // told above the bottom bar for a while
    var gone: Set<PersistentIdentifier> = []   // records taken out: pages that still show one close (`RecordPage`)
    var profilePath = NavigationPath()
    var portfolio: UUID?           // the one the collection shows; nil is all of it
    var appraisal: Appraisal?      // what the cards you own sell for, once looked up
    var isErasing = false          // everything recorded is being taken out: no page is there meanwhile
    @ObservationIgnored var hasBegun = false
    var scope: LanguageScope {
        didSet { UserDefaults.standard.set(scope.rawValue, forKey: "languageScope") }
    }
    /// Which versions count toward a collection. What you leave out changes what is asked for, never what you have recorded.
    var counting = Counting() {
        didSet { if !launch.isRehearsal { UserDefaults.standard.set(counting.leftOut.rawValue, forKey: Counting.key) } }
    }
    let launch: LaunchOptions

    init(launch: LaunchOptions = .parse()) {
        self.launch = launch
        consent = launch.isRehearsal ? OnlineConsent(version: OnlineConsent.current, prices: true) : .stored()
        #if DEBUG
        if launch.demoAsk { consent = OnlineConsent() }
        #endif
        scope = LanguageScope(rawValue: UserDefaults.standard.string(forKey: "languageScope") ?? "") ?? .both
        if !launch.isRehearsal { counting = Counting(leftOut: VersionKinds(rawValue: UserDefaults.standard.integer(forKey: Counting.key))) }
        #if DEBUG
        if launch.keepData && launch.resetData { DemoCollection.wipe() }   // before anything is read
        #endif
        if launch.inMemory { SpreadDrafts.standard = SpreadDrafts(folder: FileManager.default.temporaryDirectory.appendingPathComponent("drafts-\(UUID().uuidString)")) }
        #if DEBUG
        basket = launch.demoLostScan ? DemoScanFeed.basketWithALostScan() : ScanBasket(folder: launch.inMemory ? nil : ScanBasket.defaultFolder)
        #else
        basket = ScanBasket(folder: launch.inMemory ? nil : ScanBasket.defaultFolder)
        #endif
        installer.onInstalled = { [weak self] in self?.reloadCatalog() }
        reloadCatalog()
    }

    /// Production: the installed pack. UI tests: the bundled synthetic fixture (metadata only, no scans).
    func reloadCatalog() {
        catalog = nil; offered = .closed; catalogError = nil
        do {
            #if DEBUG
            if let demo = launch.demoCatalog {
                let folder = URL(fileURLWithPath: demo, isDirectory: true)
                let store = try CatalogStore(root: launch.demoPictures.map { DemoPictures.start(folder, online: $0 == "online") } ?? folder)
                catalog = store
                offered = FeatureGates(catalogGates: store.gates(), isFixture: store.isFixture)
                if launch.demoScan { offered = offered.opening(.scanner) }
                return
            }
            #endif
            if launch.uiTesting, let fixture = Bundle.main.url(forResource: "catalog", withExtension: "sqlite") {
                let store = try CatalogStore(root: fixture.deletingLastPathComponent())
                catalog = store
                offered = FeatureGates(catalogGates: store.gates(), isFixture: store.isFixture, uiTestingFixturePreview: true)
            } else if CatalogLocation.hasActive {
                let store = try CatalogStore(root: CatalogLocation.active)
                guard !store.isFixture else { catalogError = "Installed pack is a test fixture; ignored."; return }
                catalog = store
                Task { await OnlinePictures.shared.serve { store.pictureChecksum($0) }; servePictures() }
                offered = FeatureGates(catalogGates: store.gates(), isFixture: false)
            }
        } catch {
            catalogError = error.localizedDescription
        }
        #if DEBUG
        if launch.demoScan { offered = offered.opening(.scanner) }
        #endif
        if !AppTab.visible(gates).contains(selectedTab) { selectedTab = .explore }
        Task { await ScannerHolder.shared.drop() }   // it belongs to the catalog that was in use
    }

    // MARK: What may be asked for

    /// The catalog has prices, and they were switched off.
    var pricesAreOff: Bool { offered.isOpen(.prices) && !mayPrice && OnlineSource.prices.isBuiltIn() }

    /// There is something to ask for, and nobody has said yet whether it may be. `OnlineQuestion` asks once.
    var asksOnline: Bool { offered.isOpen(.catalog) && !consent.isAnswered && OnlineSource.allCases.contains { $0.isBuiltIn() } }

    func answer(prices: Bool, pictures: Bool) {
        consent = .given(prices: prices)
        if !launch.isRehearsal { consent.store() }
        let supply = PictureSupply.shared
        supply.choose(!pictures ? .off : supply.mode == .off ? .always : supply.mode)
        servePictures()
    }
    func allowPrices(_ yes: Bool) {
        consent = OnlineConsent(version: consent.version, answered: Date(), prices: yes)
        if !launch.isRehearsal { consent.store() }
        if !yes { appraisal = nil; Task { await PriceService.shared.forget() } }   // off means off: the kept ones go too
    }
    private func servePictures() {
        guard consent.isAnswered, catalog != nil, !launch.isRehearsal, OnlineSource.pictures.isBuiltIn() else { return }
        PictureSupply.shared.start()
    }

    /// Once a day the prices of everything in the collection are renewed, when the app is opened or come back to.
    func renewPrices(cards: Set<String>) async {
        guard gates.isOpen(.prices), !launch.inMemory else { return }
        if await PriceService.shared.refresh(sets: Set(cards.compactMap { PriceService.split($0)?.set })) { pricesRenewed += 1 }
    }

    /// Opens the scanner where cards are still waiting, or for the collection.
    func scan() { basket.resume(); isScanning = true }
    func scanForCollection() { basket.target = nil; isScanning = true }
    /// Opens the scanner for one binder, beginning on a page of it.
    func scan(into binder: Binder, page: Int? = nil) {
        var t = basket.target?.binder == binder.id ? basket.target! : ScanTarget(binder: binder.id)
        t.page = page.flatMap { binder.layout.pages[safe: $0]?.id }
        basket.target = t; isScanning = true
    }

    /// Opens a binder where binders are, on the page that matters. One that is open already only turns to that page, so its
    /// steps can still be undone.
    func open(_ binder: Binder, page: Int = 0) {
        try? binder.modelContext?.save()   // a new one gets its lasting identity before the path refers to it
        pageTurn = PageTurn(binder: binder.id, page: page)
        selectedTab = .binders
        bindersPath = NavigationPath([Screen.binder(binder)])
    }
    struct PageTurn: Equatable { let binder: UUID, page: Int }

    /// A collection exported from Collectr that was opened with the app or shared to it.
    func takeCollection(_ file: URL) {
        waitingImport = file; isScanning = false
        selectedTab = .binders
        bindersPath = NavigationPath([Screen.collectr])
    }

    /// Opens a page on the tab the user is looking at.
    func open(_ route: Route) { push(route) }
    func open(_ screen: Screen) { push(screen) }
    /// Opens your cards where portfolios are: one portfolio, or all of them.
    func openCollection(_ portfolio: UUID? = nil) {
        self.portfolio = portfolio; selectedTab = .binders
        bindersPath = NavigationPath([Route.collection])
    }
    /// Opens a list where lists are, as a binder opens where binders are.
    func open(_ list: UserList) {
        try? list.modelContext?.save()
        selectedTab = .profile
        profilePath = NavigationPath()
        profilePath.append(Route.lists); profilePath.append(Screen.list(list))
    }
    private func push<Page: Hashable>(_ page: Page) {
        switch selectedTab {
        case .explore: explorePath.append(page)
        case .pokedex: pokedexPath.append(page)
        case .artists: artistsPath.append(page)
        case .binders: bindersPath.append(page)
        case .profile: profilePath.append(page)
        }
    }

    func popToRoot(_ tab: AppTab) {
        switch tab {
        case .explore: explorePath = NavigationPath()
        case .pokedex: pokedexPath = NavigationPath()
        case .artists: artistsPath = NavigationPath()
        case .binders: bindersPath = NavigationPath()
        case .profile: profilePath = NavigationPath()
        }
    }

    /// Applies -openCard / -openSet / -openRoute after launch. Closed sections are ignored (no dead ends).
    func applyLaunchRoutes() {
        #if DEBUG
        let settings: [String: Screen] = ["settings:pictures": .pictures, "settings:privacy": .privacy, "settings:licenses": .licenses, "settings:backup": .backup]
        if let page = launch.openRoute.flatMap({ settings[$0] }) { selectedTab = .profile; profilePath.append(Screen.settings); profilePath.append(page) }
        #endif
        if let c = launch.openCard, gates.isOpen(.catalog) { selectedTab = .explore; explorePath.append(Route.card(c)) }
        if let s = launch.openSet, gates.isOpen(.catalog) { selectedTab = .explore; explorePath.append(Route.set(s)) }
        if let r = launch.openRoute, let route = Route.parse(r), route.allowed(gates) {
            switch route {
            case .binders: selectedTab = .binders
            case .collection: openCollection()
            case .species: selectedTab = .pokedex; pokedexPath.append(route)
            case .page(.artists): selectedTab = .artists
            case .artist: selectedTab = .artists; artistsPath.append(route)
            case .wishlist: selectedTab = .profile; profilePath = NavigationPath([Route.lists, route])
            case .lists, .about, .imageHealth, .dataStatus: selectedTab = .profile; profilePath.append(route)
            default: selectedTab = .explore; explorePath.append(route)
            }
        }
    }

    var isScanDemo: Bool {
        #if DEBUG
        return launch.demoScan
        #else
        return false
        #endif
    }
    var isFixturePreview: Bool { catalog?.isFixture == true }
}
