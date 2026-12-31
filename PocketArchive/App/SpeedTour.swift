#if DEBUG
import SwiftData
import SwiftUI
import UIKit

/// The app going through its pages by itself, with a catalog and a collection as large as they get (scripts/speed_tour.sh). It writes
/// down how long the main thread was busy at a stretch: for so long nothing on the screen moves or answers. No UI test does this, because
/// XCTest keeps the main thread busy itself whenever it looks for something on a page.
@MainActor final class SpeedTour {
    private let model: AppModel, context: ModelContext, file: FileHandle, watch = StallWatch()

    private static var begun = false

    static func start(_ model: AppModel, _ context: ModelContext) {
        guard !begun, let path = model.launch.speedTour, FileManager.default.createFile(atPath: path, contents: nil), let file = FileHandle(forWritingAtPath: path) else { return }
        begun = true   // the first page appears again whenever one that covered all of it goes away
        let tour = SpeedTour(model, context, file)
        Task { if !model.launch.demoCollection { await tour.run() }; tour.note("done") }   // the first of two launches only fills the store
    }
    private init(_ model: AppModel, _ context: ModelContext, _ file: FileHandle) { self.model = model; self.context = context; self.file = file }

    private func run() async {
        note("The first page is there \(Int(Date().timeIntervalSince(model.launch.began) * 1000)) ms after the app's own code began")
        watch.start()
        await step("Home, first time", rest: 6) {}
        guard let c = model.catalog else { return note("no catalog") }
        let count = c.numbers("SELECT COUNT(*) FROM cards").first ?? 0, copies = (try? context.fetchCount(FetchDescriptor<Holding>())) ?? 0
        note("\(count) cards in the catalog, \(copies) records in the collection")
        await scroll("Home")

        // The fullest page of every kind.
        let set = c.words("SELECT set_id FROM cards GROUP BY set_id ORDER BY COUNT(*) DESC LIMIT 1"), card = c.words("SELECT id FROM cards WHERE painting_id=(SELECT painting_id FROM cards WHERE painting_id IS NOT NULL GROUP BY 1 ORDER BY COUNT(*) DESC LIMIT 1) LIMIT 1")
        await page("All sets", .explore) { self.model.explorePath.append(ExploreDest.catalog(.ja)) }
        await scroll("All sets")
        await page("Largest set", .explore) { self.model.open(.set(set)) }
        await scroll("Largest set")
        await page("Card with the most printings", .explore) { self.model.open(.card(card)) }
        // Whatever stands beside the picture takes the room it has: the longest names of sets, and the longest tables of versions.
        let named = c.words("SELECT group_concat(id, '|') FROM (SELECT MIN(cards.id) AS id FROM cards JOIN sets ON sets.id=cards.set_id GROUP BY set_id ORDER BY LENGTH(sets.english_name) DESC LIMIT 14)")
        let versions = c.words("SELECT group_concat(card_id, '|') FROM (SELECT card_id FROM variants GROUP BY card_id ORDER BY COUNT(*) DESC LIMIT 4)")
        for id in [named, versions].joined(separator: "|").split(separator: "|").map(String.init) {
            model.popToRoot(.explore)
            try? await Task.sleep(for: .seconds(0.6))
            await step("Card \(id)", rest: 1) { self.model.open(.card(id)) }
        }
        await page("Scenes and colors", .explore) { self.model.open(.page(.artwork)) }
        await page("Gallery, blue", .explore) { self.model.open(.gallery(ArtQuery(names: ["blue"]))) }
        await scroll("Gallery, blue")
        await page("Blind gallery", .explore) { self.model.open(.blind(ArtQuery(names: []))) }
        await page("Connecting cards", .explore) { self.model.open(.page(.connecting)) }
        await scroll("Connecting cards")
        await page("Mosaic", .explore) { self.model.open(.connecting("C022")) }
        await page("Museum", .explore) { self.model.open(.page(.museum)) }
        await page("Finish guide", .explore) { self.model.explorePath.append(ExploreDest.finishGuide) }
        if let finish = c.vocabulary("finish").first(where: { $0.id == "non_holo" }) {
            await page("Most common finish", .explore) { self.model.open(Screen.finish(finish)) }
            await scroll("Most common finish")
        }

        await step("Species") { self.model.selectedTab = .pokedex }
        await scroll("Species")
        await page("Pokémon with the most cards", .pokedex) { self.model.open(.species(c.numbers("SELECT dex FROM card_species GROUP BY dex ORDER BY COUNT(*) DESC LIMIT 1").first ?? 25)) }
        await scroll("Pokémon with the most cards")
        await step("Artists") { self.model.selectedTab = .artists }
        await scroll("Artists")
        await page("Illustrator with the most cards", .artists) { self.model.open(.artist(c.words("SELECT id FROM artist_info ORDER BY card_count DESC LIMIT 1"))) }
        await scroll("Illustrator with the most cards")

        await step("Profile") { self.model.selectedTab = .profile }
        await page("Collection", .binders) { self.model.openCollection() }
        await scroll("Collection")
        await page("Statistics", .profile) { self.model.open(.page(.stats)) }
        await page("What you paid", .profile) { self.model.open(Screen.recordedValue) }
        await page("Worth upgrading", .profile) { self.model.open(Screen.upgrades) }
        await page("Quality Center", .profile) { self.model.open(Screen.quality) }
        await page("Activity", .profile) { self.model.open(Screen.activity) }
        await page("Lists", .profile) { self.model.open(.lists) }
        if let list = (try? context.fetch(FetchDescriptor<UserList>()))?.max(by: { $0.cardIDs.count < $1.cardIDs.count }) {
            await page("Longest list", .profile) { self.model.open(Screen.list(list)) }
            await scroll("Longest list")
        }
        await page("Wishlist", .profile) { self.model.open(.wishlist) }
        await scroll("Wishlist")
        await page("Card-show mode", .profile) { self.model.open(Screen.cardShow) }
        await page("Collection, again", .binders) { self.model.openCollection() }

        await page("Portfolios", .binders) {}
        await scroll("Portfolios")
        if let binder = (try? context.fetch(FetchDescriptor<Binder>()))?.max(by: { $0.layout.pages.count < $1.layout.pages.count }) {
            let last = binder.layout.pages.count - 1
            await step("Binder of \(last + 1) pages") { self.model.open(binder) }
            await step("Its last page") { self.model.open(binder, page: last) }
            await scroll("Its last page")
            let layout = binder.layout, two = Spread(left: 1, right: 2)
            await sheet("Print inserts, every page of it") { PrintSetupView(binder: binder, layout: layout) }
            if layout.pages.count > 2 {
                let state = SpreadState(layout: BinderLayout(pages: two.pages.map { BinderPage(name: layout.pages[$0].name, columns: layout.pages[$0].columns, rows: layout.pages[$0].rows) }))
                func composer(_ source: SpreadSource) -> SpreadComposer {
                    SpreadComposer(SpreadComposerModel(SpreadDraft(binder: binder.id, name: binder.name, isNew: false, mode: binder.mode, firstLeft: false, whole: layout, left: 1, right: 2, state: state, source: source)), save: { _ in }, close: {})
                }
                await sheet("Two pages from the collection") { composer(.collection) }
                await sheet("Two pages from the largest color") { composer(.art(ArtQuery(names: ["blue"]))) }
            }
            costs(layout, c)
        }

        // Every tab has a page open by now, and all of them follow what changes.
        await step("Another copy, every tab open") { self.context.insert(Holding(cardID: card, variantID: nil)); try? self.context.save() }
        for tab in AppTab.allCases { await step("Back to \(tab.title)", rest: 1.2) { self.model.selectedTab = tab } }
        await portfolios()
        let language = model.scope
        await step("English only") { self.model.scope = .en }
        await step("Both languages") { self.model.scope = .both }
        model.scope = language
        let began = Date()
        if let backup = try? BackupService.export(context: context) {
            note("Backup of everything | \(Int(Date().timeIntervalSince(began) * 1000)) ms, \(((try? Data(contentsOf: backup).count) ?? 0) / 1000) KB")
            try? FileManager.default.removeItem(at: backup)
        }
        // Once more what takes longest, with a record of what the app is doing meanwhile. That slows it down, so these are not measured.
        await page("Collection, to be watched", .binders) { self.model.openCollection() }
        await watched("one-more-copy")
        await step("One more copy, watched") { self.context.insert(Holding(cardID: card, variantID: nil)); try? self.context.save() }
        let some = Array(((try? context.fetch(FetchDescriptor<Holding>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []).filter { $0.portfolioID == nil }.prefix(500))
        await watched("many-moved")
        await step("\(some.count) copies moved, watched") { self.model.move(some, to: PortfolioName(id: UUID(), name: "Many cards")) }
        watch.cancel()
    }

    /// Asks the script to write down what the app does from now on (macOS's `sample`), and waits until it has begun.
    private func watched(_ name: String) async {
        guard let path = model.launch.speedTour else { return }
        note("watch \(name)")
        let end = Date(timeIntervalSinceNow: 60)
        while !FileManager.default.fileExists(atPath: "\(path).\(name)"), Date() < end { try? await Task.sleep(for: .seconds(0.1)) }
    }

    /// What one does with many cards at once, on the collection's page while every tab has a page open.
    private func portfolios() async {
        let some = Array(((try? context.fetch(FetchDescriptor<Holding>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []).filter { $0.portfolioID == nil }.prefix(500))
        await page("Collection, every tab open", .binders) { self.model.openCollection() }
        let made = model.makePortfolio("Many cards", among: [], in: context)
        await step("\(some.count) copies moved into a portfolio") { self.model.move(some, to: made) }
        await step("Only that portfolio") { self.model.portfolio = made.id }
        await step("The portfolio deleted, its cards kept") { self.model.dissolve(made, in: self.context); self.model.portfolio = nil }
        note("\(some.filter { $0.portfolioID != nil }.count) copies are still in it")
        await step("The portfolio back") { self.model.made?.undo?() }
        note("\(some.filter { $0.portfolioID == made.id }.count) copies are in it again")
    }

    /// Work behind the pages, timed by itself.
    private func costs(_ layout: BinderLayout, _ c: CatalogStore) {
        var copies: [Holding] = [], owned = Owned(), inserts: [SlotAddress: PrintJob.Insert] = [:]
        let store = ModelContext(context.container), all = Array(layout.pages.indices), planner = PrintPlanner(paper: .a4)
        cost("Every copy read from the store") { copies = (try? store.fetch(FetchDescriptor<Holding>(sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]))) ?? []; _ = copies.reduce(0) { $0 + $1.quantity } }
        cost("What you own, worked out from \(copies.count) records") { owned = Owned(copies, catalog: c) }
        cost("\(layout.placedRefs.count) pockets asked whether you own their card") { let s = PocketStatusResolver(owned: owned); _ = layout.placedRefs.filter(s.isOwned).count }
        cost("Printing \(all.count) pages, every card looked up") { inserts = PrintJob.inserts(layout, chosen: all, catalog: c, status: PocketStatusResolver(owned: owned)) }
        cost("Printing \(all.count) pages, the sheets planned") {
            _ = PrintSetup(layout: layout, chosen: all, planner: planner, job: PrintJob(title: "", pageNames: all.map(layout.title), inserts: inserts, planner: planner), selection: .all, choice: .split, packed: false, calibration: true)
        }
    }
    private func cost(_ name: String, _ work: () -> Void) {
        let began = Date()
        work()
        note("\(name) | \(String(format: "%.1f", Date().timeIntervalSince(began) * 1000)) ms")
    }

    // MARK: Steps

    /// Opens a page that comes up over the others, and closes it again.
    private func sheet(_ name: String, @ViewBuilder _ page: () -> some View) async {
        let host = UIHostingController(rootView: page().modifier(CountsCollection()).environment(model).modelContainer(context.container))
        host.modalPresentationStyle = .fullScreen
        await step(name) { window?.rootViewController?.present(host, animated: true) }
        host.dismiss(animated: true)
        try? await Task.sleep(for: .seconds(0.9))
    }
    /// Opens a page from the first page of its tab.
    private func page(_ name: String, _ tab: AppTab, _ open: @escaping () -> Void) async {
        model.selectedTab = tab; model.popToRoot(tab)
        try? await Task.sleep(for: .seconds(0.9))
        await step(name, open)
    }
    private func step(_ name: String, rest: Double = 2.5, _ act: () -> Void) async {
        _ = watch.take()
        act()
        try? await Task.sleep(for: .seconds(rest))
        report(name)
        try? await Task.sleep(for: .seconds(0.9))   // for its picture
    }
    /// As after a quick flick: three thousand points a second. Thirty steps in one, because a Mac without a graphics chip draws every
    /// step however late it is: with a hundred and fifty, the screen was minutes behind the app, and then the app had to wait for it.
    private func scroll(_ name: String) async {
        guard let page = front() else { return note("\(name), moving | nothing to move") }
        let from = page.contentOffset.y, began = Date()
        var t = 0.0
        _ = watch.take()
        while t < 2.5 {
            page.contentOffset.y = min(from + 3000 * t, max(from, page.contentSize.height - page.bounds.height + page.adjustedContentInset.bottom))
            try? await Task.sleep(for: .milliseconds(33))
            t = Date().timeIntervalSince(began)
        }
        report("\(name), moving")
        try? await Task.sleep(for: .seconds(0.9))
    }
    /// The page in the middle of the screen, if it is longer than the screen.
    private func front() -> UIScrollView? {
        guard let window else { return nil }
        let middle = CGPoint(x: window.bounds.midX, y: window.bounds.midY)
        var at = window.hitTest(middle, with: nil)
        while let v = at {
            if let s = v as? UIScrollView, s.contentSize.height > s.bounds.height + 40 { return s }
            at = v.superview
        }
        // Whatever lies in the middle need not be part of the page (a picture that takes no touches): then the last long page drawn there.
        func last(in v: UIView) -> UIScrollView? {
            for child in v.subviews.reversed() where !child.isHidden && child.alpha > 0.01 {
                if let found = last(in: child) { return found }
                if let s = child as? UIScrollView, s.contentSize.height > s.bounds.height + 40, s.bounds.contains(s.convert(middle, from: window)) { return s }
            }
            return nil
        }
        return last(in: window)
    }

    private var window: UIWindow? { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first }

    private func report(_ name: String) {
        let busy = watch.take().map { $0 * 1000 }
        // A page wider than the screen would grow further each time it is laid out.
        let wide = front().map(\.frame.width) ?? 0, screen = window?.bounds.width ?? 0
        note("\(name) | longest \(Int(busy.max() ?? 0)) ms | over 100 ms: \(busy.filter { $0 > 100 }.count) | over 33 ms: \(busy.filter { $0 > 33 }.count) | in all \(Int(busy.reduce(0, +))) ms"
             + (wide > screen + 0.01 ? " | TOO WIDE: \(wide) of \(screen) points" : ""))
    }
    private func note(_ line: String) { file.write(Data((line + "\n").utf8)) }
}

/// Asks the main thread for a sign of life again and again, and keeps how long it took to answer.
private final class StallWatch: Thread, @unchecked Sendable {
    private let lock = NSLock()
    private var waits: [Double] = []
    override func main() {
        while !isCancelled {
            let asked = Date(), answered = DispatchSemaphore(value: 0)
            DispatchQueue.main.async { answered.signal() }
            answered.wait()
            let took = Date().timeIntervalSince(asked)
            if took > 0.012 { lock.lock(); waits.append(took); lock.unlock() }
            Thread.sleep(forTimeInterval: 0.004)
        }
    }
    func take() -> [Double] {
        lock.lock(); defer { lock.unlock() }
        let all = waits
        waits = []
        return all
    }
}

private extension CatalogStore {
    func words(_ sql: String) -> String { ((try? db.query(sql) { $0.text(0) }) ?? []).first ?? "" }
    func numbers(_ sql: String) -> [Int] { (try? db.query(sql) { $0.int(0) ?? 0 }) ?? [] }
}
#endif
