import XCTest
@testable import PocketArchive

/// Renewing prices, with a stand-in for the server.
final class PriceRenewalTests: XCTestCase {
    private final class Server: @unchecked Sendable {
        private let lock = NSLock()
        private var _asked: [String] = [], _now = Date(timeIntervalSince1970: 1_800_000_000), _price = 10.0, _online = true
        private func with<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }
        var asked: [String] { with { _asked } }
        var now: Date { get { with { _now } } set { with { _now = newValue } } }
        var price: Double { get { with { _price } } set { with { _price = newValue } } }
        var online: Bool { get { with { _online } } set { with { _online = newValue } } }

        func answer(_ url: URL) -> (data: Data?, status: Int?) {
            with { _asked.append(url.absoluteString) }
            guard online else { return (nil, nil) }
            let q = #""tcgplayer":{"price":\#(price)"#
            if let list = URLComponents(url: url, resolvingAgainstBaseURL: true)?.queryItems?.first(where: { $0.name == "sets" })?.value {
                let sets = list.split(separator: ",").map { #""\#($0)":{"4":{"holo":{\#(q)},"change30d":{"tcgplayer":0.1}}}}"# }.joined(separator: ",")
                return (Data(#"{"tcgplayer":{"day":"2027-01-15","currency":"USD"},"cardmarket":null,"sets":{\#(sets)}}"#.utf8), 200)
            }
            return (Data(#"{"day":"2027-01-15","tcgplayer":{"day":"2027-01-15","currency":"USD"},"cards":{"4":{"holo":{\#(q),"low":1}}}}}"#.utf8), 200)
        }
    }
    private func service(_ s: Server, _ folder: URL?) -> PriceService { PriceService(folder: folder, now: { s.now }, get: { s.answer($0) }) }
    private func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("prices-\(UUID().uuidString)") }

    func testPricesRenewOnceADayManySetsToARequest() async {
        let s = Server(), p = service(s, nil), sets = Set((0..<70).map { "english/set-\($0)" })
        let first = await p.refresh(sets: sets)
        XCTAssertTrue(first)
        XCTAssertEqual(s.asked.count, 2, "70 sets, 64 to a request")
        let again = await p.refresh(sets: sets)
        XCTAssertFalse(again, "opened again the same day")
        XCTAssertEqual(s.asked.count, 2)

        s.now += 21 * 3600; s.price = 12.5
        let next = await p.refresh(sets: sets)
        XCTAssertTrue(next)
        XCTAssertEqual(s.asked.count, 4)
        let q = await p.price(card: "english/set-3/4", variant: "holo")
        XCTAssertEqual(q?.price, 12.5)
        XCTAssertEqual(q?.currency, "USD")
        XCTAssertEqual(q?.day, "2027-01-15")
        let none = await p.price(card: "english/set-3/4", variant: "normal")
        XCTAssertNil(none, "no price is made up")
        XCTAssertEqual(s.asked.count, 4, "both came from what was kept")
    }

    func testPricesOutliveTheAppAndAnOfflineDay() async {
        let s = Server(), f = folder()
        defer { try? FileManager.default.removeItem(at: f) }
        _ = await service(s, f).refresh(sets: ["english/base-set"])
        s.now += 48 * 3600; s.online = false
        let later = service(s, f)
        let changed = await later.refresh(sets: ["english/base-set"])
        XCTAssertFalse(changed)
        let old = await later.price(card: "english/base-set/4", variant: "holo")
        XCTAssertEqual(old?.price, 10, "the last known price stays, with its day")
        s.online = true; s.price = 11; s.now += 120
        let back = await later.refresh(sets: ["english/base-set"])
        XCTAssertTrue(back)
        let new = await later.price(card: "english/base-set/4", variant: "holo")
        XCTAssertEqual(new?.price, 11)
    }

    func testSearchesKeepTheirAmpersand() {
        XCTAssertEqual(PriceService.queryValue("Pikachu 58 Black & White"), "Pikachu%2058%20Black%20%26%20White")
        XCTAssertEqual(PriceService.url(sets: ["english/a+b", "japanese/c"])?.absoluteString, "https://prices.cardcorpus.com/sets.json?sets=english/a%2Bb,japanese/c")
    }

    /// The card page also shows what copies are listed for, which the request for many sets leaves out.
    func testCardPageAsksForTheWholeSet() async {
        let s = Server(), p = service(s, nil)
        _ = await p.refresh(sets: ["english/base-set"])
        let full = await p.prices(card: "english/base-set/4")
        XCTAssertEqual(full["holo"]?.first?.low, 1)
        XCTAssertEqual(s.asked, ["https://prices.cardcorpus.com/sets.json?sets=english/base-set", "https://prices.cardcorpus.com/english/base-set.json"])
        _ = await p.prices(card: "english/base-set/5")
        XCTAssertEqual(s.asked.count, 2)
    }
}
