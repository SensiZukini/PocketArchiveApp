import SwiftData
import XCTest
@testable import PocketArchive

/// What the app asks for, of whom, and only after a yes. No test here asks a real server.
final class OnlineTests: XCTestCase {
    private func settings(_ name: String = UUID().uuidString) -> UserDefaults { let d = UserDefaults(suiteName: name)!; d.removePersistentDomain(forName: name); return d }

    func testOnlyTheTwoServersCanBeAsked() {
        XCTAssertEqual(Set(OnlineSource.allCases.map(\.host)), ["prices.cardcorpus.com", "img.cardcorpus.com"])
        for good in ["https://prices.cardcorpus.com/sets.json?sets=english/base-set", "https://img.cardcorpus.com/s1/480/a.avif"] { XCTAssertTrue(OnlineSource.allows(URL(string: good)), good) }
        for bad in ["http://prices.cardcorpus.com/a.json", "https://cardcorpus.com/a", "https://prices.cardcorpus.com.example.org/a", "https://example.org/prices.cardcorpus.com", "file:///etc/hosts", "ftp://img.cardcorpus.com/a"] {
            XCTAssertFalse(OnlineSource.allows(URL(string: bad)), bad)
        }
        XCTAssertFalse(OnlineSource.allows(nil))
    }

    func testARequestIsOnlySentOnWithinItsServer() {
        let prices = URL(string: "https://prices.cardcorpus.com/a.json")
        XCTAssertTrue(SameServer.follows(prices, to: URL(string: "https://prices.cardcorpus.com/b.json")))
        XCTAssertFalse(SameServer.follows(prices, to: URL(string: "https://img.cardcorpus.com/b.json")))
        XCTAssertFalse(SameServer.follows(prices, to: URL(string: "http://prices.cardcorpus.com/a.json")), "and never without encryption")
        XCTAssertFalse(SameServer.follows(prices, to: URL(string: "https://example.org/a.json")))
    }

    func testRequestsLeaveNoTracesAndSayNothingAboutThePhone() {
        let c = OnlineSource.configuration(timeout: 9)
        XCTAssertNil(c.httpCookieStorage); XCTAssertFalse(c.httpShouldSetCookies); XCTAssertNil(c.urlCache); XCTAssertNil(c.urlCredentialStorage)
        XCTAssertEqual(c.httpAdditionalHeaders as? [String: String], ["User-Agent": "PocketArchive", "Accept-Language": "en"])
        XCTAssertEqual(c.timeoutIntervalForRequest, 9)
    }

    @MainActor func testABuildCanLeaveASourceOut() {
        XCTAssertTrue(OnlineSource.prices.isBuiltIn(["OnlinePrices": "YES"]))
        for info in [["OnlinePrices": "NO"], ["OnlinePrices": ""], ["OnlinePrices": "$(ENABLE_PRICES)"], ["OnlinePictures": "YES"], [:]] { XCTAssertFalse(OnlineSource.prices.isBuiltIn(info), "\(info)") }
        XCTAssertFalse(OnlineSource.prices.isBuiltIn(nil), "only a clear yes counts")
        let without = PictureSupply(store: settings(), builtIn: false) { _ in }
        XCTAssertEqual(without.mode, .off, "nothing is loaded, whatever was chosen in another build")
    }

    func testNothingIsAllowedUntilSomeoneSaysSo() {
        let d = settings()
        XCTAssertFalse(OnlineConsent.stored(in: d).isAnswered); XCTAssertFalse(OnlineConsent.stored(in: d).prices)
        let day = Date(timeIntervalSince1970: 1_800_000_000)
        OnlineConsent(version: OnlineConsent.current, answered: day, prices: true).store(in: d)
        XCTAssertEqual(OnlineConsent.stored(in: d), OnlineConsent(version: OnlineConsent.current, answered: day, prices: true))
        OnlineConsent(version: OnlineConsent.current - 1, answered: day, prices: true).store(in: d)
        XCTAssertFalse(OnlineConsent.stored(in: d).isAnswered, "a new explanation is asked about again")
    }

    func testAYesInABuildWithoutPricesIsNoneToPrices() {
        XCTAssertTrue(OnlineConsent.given(prices: true, offered: true).prices)
        let without = OnlineConsent.given(prices: true, offered: false)
        XCTAssertTrue(without.isAnswered); XCTAssertFalse(without.prices, "nobody was asked about prices")
    }

    func testAClosedGateAsksForNoPrices() async {
        let was = OnlineGate.prices.isOpen; OnlineGate.prices.isOpen = false; defer { OnlineGate.prices.isOpen = was }
        let began = Date()
        let none = await PriceService(folder: nil).prices(card: "english/base-set/4")
        XCTAssertTrue(none.isEmpty); XCTAssertLessThan(Date().timeIntervalSince(began), 2, "it doesn't even try")
    }

    @MainActor func testThePagesHaveNoPricesUntilTheAnswer() {
        let app = AppModel(launch: .parse(["-uiTesting", "-demoAsk"]))
        XCTAssertFalse(app.consent.isAnswered); XCTAssertFalse(app.mayPrice); XCTAssertFalse(app.gates.isOpen(.prices)); XCTAssertTrue(app.asksOnline)
        app.answer(prices: false, pictures: false)
        XCTAssertFalse(app.asksOnline, "it is asked once"); XCTAssertFalse(app.mayPrice); XCTAssertEqual(PictureSupply.shared.mode, .off)
        let first = app.consent.answered ?? .distantFuture
        app.allowPrices(true); XCTAssertTrue(app.mayPrice)
        XCTAssertGreaterThan(app.consent.answered ?? .distantPast, first, "the day of the last choice counts")
        app.allowPrices(false); XCTAssertFalse(app.mayPrice); XCTAssertFalse(OnlineGate.prices.isOpen)
        PictureSupply.shared.choose(.always)
    }
}

final class PriceNoteTests: XCTestCase {
    private let now = ISO8601DateFormatter().date(from: "2027-01-15T12:00:00Z")!
    private func price(_ market: String, _ currency: String, _ day: String, _ p: Double? = 10) -> MarketPrice { MarketPrice(market: market, currency: currency, price: p, low: nil, high: nil, day: day) }

    func testANoteSaysWhoseFromWhenAndThatItIsAnEstimate() {
        let t = PriceNote.text([price("tcgplayer", "USD", "2027-01-15"), price("cardmarket", "EUR", "2027-01-14")], now: now)
        for part in ["An estimate for an ungraded copy, not an offer.", "TCGplayer", "US dollars", "Cardmarket", "euros", longDate("2027-01-15"), longDate("2027-01-14"), "condition"] { XCTAssertTrue(t.contains(part), "\(part): \(t)") }
        XCTAssertFalse(t.contains("days old"))
        XCTAssertFalse(PriceNote.text([price("tcgplayer", "USD", "2027-01-15"), price("cardmarket", "EUR", "2027-01-14", nil)], now: now).contains("Cardmarket"), "a source without a price isn't named")
    }
    func testAnOldPriceSaysSo() {
        XCTAssertTrue(PriceNote.text([price("tcgplayer", "USD", "2027-01-05")], now: now).contains("10 days old"))
        XCTAssertFalse(PriceNote.text([price("tcgplayer", "USD", "2027-01-12")], now: now).contains("days old"))
        XCTAssertEqual(PriceNote.days("2027-01-16", now), 0); XCTAssertNil(PriceNote.days("", now)); XCTAssertNil(PriceNote.days("soon", now))
    }
    func testASumSaysFromWhichDays() {
        XCTAssertEqual(PriceNote.days(from: "", to: ""), "")
        XCTAssertEqual(PriceNote.days(from: "2027-01-15", to: "2027-01-15"), "Prices as of \(longDate("2027-01-15"))")
        XCTAssertEqual(PriceNote.days(from: "2027-01-10", to: "2027-01-15"), "Prices from \(longDate("2027-01-10")) to \(longDate("2027-01-15"))")
        var v = CollectionValue(totals: [:], priced: 0, unpriced: 0, day: "")
        for d in ["2027-01-12", "2027-01-10", "2027-01-15"] { v.count(d) }
        XCTAssertEqual(v.since, "2027-01-10"); XCTAssertEqual(v.day, "2027-01-15")
    }
    func testAChartInWords() {
        let utc = TimeZone(identifier: "UTC")!, day: TimeInterval = 86_400, start = Date(timeIntervalSince1970: 1_799_971_200)
        let t = SeriesWords.text([(start + 2 * day, 7), (start, 10), (start + day, 14)], currency: "USD", zone: utc)
        func money(_ v: Double) -> String { v.formatted(.currency(code: "USD")) }
        XCTAssertTrue(t.contains("It began at \(money(10)) and is now \(money(7))"), t); XCTAssertTrue(t.contains("Lowest \(money(7))"), t); XCTAssertTrue(t.contains("highest \(money(14))"), t)
        XCTAssertEqual(SeriesWords.text([], currency: "USD"), "No data")
        XCTAssertTrue(SeriesWords.text([(start, 5)], currency: "USD", zone: utc).hasPrefix(money(5)))
    }
}

/// Erasing, on folders, settings and records made up for it.
final class EraserTests: XCTestCase {
    private let base = FileManager.default.temporaryDirectory.appendingPathComponent("erase-\(UUID().uuidString)", isDirectory: true)
    override func tearDown() { try? FileManager.default.removeItem(at: base) }
    private func put(_ path: String) throws { let u = base.appendingPathComponent(path); try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try Data("x".utf8).write(to: u) }
    private func there(_ path: String) -> Bool { FileManager.default.fileExists(atPath: base.appendingPathComponent(path).path) }
    private var files: PersonalFiles { PersonalFiles(support: base.appendingPathComponent("support"), documents: base.appendingPathComponent("documents"), temporary: base.appendingPathComponent("tmp")) }

    private let personal = ["support/Scans/a.json", "support/Spreads/b.json", "support/Prices/english__base-set.json", "support/Pictures/s1/480/ab.avif", "support/PocketArchive-quarantine-1/PocketArchive.store", "documents/Inbox/mine.csv", "tmp/binder.pdf"]
    private let others = ["support/Catalog/active/catalog.sqlite", "support/PocketArchive.store", "documents/my own notes.csv", "documents/pack.papack"]

    func testErasingTakesWhatIsPersonalAndNothingElse() throws {
        for f in personal + others + ["documents/Backups/weekly.json"] { try put(f) }
        XCTAssertEqual(files.erase(backups: false), [])
        for f in personal { XCTAssertFalse(there(f), f) }
        for f in others { XCTAssertTrue(there(f), "\(f) isn't the app's to take, or is emptied record by record") }
        XCTAssertTrue(there("documents/Backups/weekly.json"), "the backups stay unless one says otherwise")
        XCTAssertEqual(files.erase(backups: true), []); XCTAssertFalse(there("documents/Backups/weekly.json"))
        XCTAssertEqual(files.erase(backups: true), [], "nothing there is no failure")
    }

    func testSettingsGoButTheAnswerAboutPricesStays() {
        let name = UUID().uuidString, d = UserDefaults(suiteName: name)!; defer { d.removePersistentDomain(forName: name) }
        d.set("Mia", forKey: "someone"); d.set(Data([1]), forKey: "weeklyBackupFolder"); d.set("off", forKey: PictureSupply.key)
        OnlineConsent(version: OnlineConsent.current, answered: Date(timeIntervalSince1970: 1), prices: false).store(in: d)
        PersonalFiles.eraseSettings(d, domain: name)
        XCTAssertNil(d.object(forKey: "someone")); XCTAssertNil(d.object(forKey: "weeklyBackupFolder"))
        XCTAssertEqual(d.string(forKey: PictureSupply.key), "off"); XCTAssertTrue(OnlineConsent.stored(in: d).isAnswered)
    }

    @MainActor func testEveryKindOfRecordGoes() throws {
        let schema = Schema(UserSchema.models), url = base.appendingPathComponent("PocketArchive.store")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        func open() throws -> ModelContext { ModelContext(try ModelContainer(for: schema, configurations: [ModelConfiguration("PocketArchive", schema: schema, url: url)])) }
        func count<T: PersistentModel>(_ m: T.Type, _ c: ModelContext) throws -> Int { try c.fetchCount(FetchDescriptor<T>()) }
        let context = try open()
        let app = AppModel(launch: .parse(["-uiTesting"]))
        DemoCollection.fill(context, from: try XCTUnwrap(app.catalog)); context.insert(ImageReport(cardID: "english/base-set/4", variantID: nil, imageID: nil, reason: "wrong")); context.insert(ArtPick(artKey: "x", cardID: "english/base-set/4", state: .saved, blind: false)); try context.save()
        var before = 0; for m in UserSchema.models { before += try count(m, context) }
        XCTAssertGreaterThan(before, 20)
        try UserSchema.erase(context)
        for c in [context, try open()] { for m in UserSchema.models { XCTAssertEqual(try count(m, c), 0, "\(m)") } }   // the second one reads the file again
    }
}

/// What the app says about itself has to be in it.
final class NoticeTests: XCTestCase {
    func testEveryLicenceIsInTheApp() throws {
        let entries = try XCTUnwrap(Notices.load()?.entries)
        XCTAssertEqual(Set(entries.map(\.id)), ["pocket-archive", "cardcorpus-data", "cardcorpus-scanner", "pokeapi", "tcgdex"])
        for e in entries { XCTAssertGreaterThan(Notices.text(e.text)?.count ?? 0, 800, e.id); XCTAssertTrue(e.notice.contains("Copyright"), e.id); XCTAssertNotNil(e.link.flatMap(URL.init), e.id) }
    }
    func testApplesPrivacyManifestIsInTheApp() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "PrivacyInfo", withExtension: "xcprivacy"))
        let said = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        XCTAssertEqual(said["NSPrivacyTracking"] as? Bool, false); XCTAssertEqual((said["NSPrivacyTrackingDomains"] as? [String])?.count, 0)
        XCTAssertEqual((said["NSPrivacyAccessedAPITypes"] as? [[String: Any]])?.count, 3)
    }
    func testTheAppSaysWhatTheCameraIsFor() {
        XCTAssertTrue((Bundle.main.object(forInfoDictionaryKey: "NSCameraUsageDescription") as? String)?.contains("recognize your cards") == true)
        for s in OnlineSource.allCases { XCTAssertTrue(["YES", "NO"].contains(Bundle.main.object(forInfoDictionaryKey: s.key) as? String), "\(s.key) is set for every build") }
    }
}
