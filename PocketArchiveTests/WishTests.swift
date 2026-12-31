import XCTest
@testable import PocketArchive

/// Which wishes came true, what a wishlist binder still lacks, and the order of a list.
final class WishTests: XCTestCase {
    private var store: CatalogStore!
    /// Three printings of one drawing, and a card with another one.
    private var same: [Card] = [], other: Card!

    override func setUpWithError() throws {
        store = try CatalogStore(root: XCTUnwrap(Bundle.main.url(forResource: "catalog", withExtension: "sqlite")).deletingLastPathComponent())
        same = store.cards(painting: "abra-bvpl")
        XCTAssertGreaterThanOrEqual(same.count, 2)
        other = try XCTUnwrap(store.search("Charizard", scope: .en).first { $0.paintingID != "abra-bvpl" })
    }

    private func day(_ n: Int) -> Date { Date(timeIntervalSince1970: 1_700_000_000 + Double(n) * 86_400) }
    private func wish(_ c: Card, _ made: Int, variant: String? = nil, copies: Int = 1) -> WishlistEntry {
        let w = WishlistEntry(printing: c.id, variantID: variant, name: c.title); w.createdAt = day(made); w.quantity = copies
        return w
    }
    private func copy(_ c: Card, _ came: Int, variant: String? = "holo", _ condition: CardCondition = .nm, _ n: Int = 1) -> Holding {
        let h = Holding(cardID: c.id, variantID: variant, condition: condition, quantity: n); h.createdAt = day(came)
        return h
    }
    private func true_(_ w: [WishlistEntry], _ h: [Holding]) -> [String] { WishMatcher.cameTrue(w, h, catalog: store).map(\.displayName) }

    func testOnlyCopiesThatCameSinceCount() {
        let w = wish(other, 100)
        XCTAssertEqual(true_([w], []), [])
        XCTAssertEqual(true_([w], [copy(other, 50)]), [], "the wish was made knowing this one")
        XCTAssertEqual(true_([w], [copy(same[0], 150)]), [], "another card")
        XCTAssertEqual(true_([w], [copy(other, 150)]), [w.displayName])
        XCTAssertEqual(w.state, .wanted, "nothing changes by itself")
    }

    func testEverythingAWishAsksForIsNeeded() {
        let reverse = wish(other, 100, variant: "reverse")
        XCTAssertEqual(true_([reverse], [copy(other, 150, variant: "holo")]), [], "a holo is no reverse holo")
        XCTAssertEqual(true_([reverse], [copy(other, 150, variant: nil)]), [], "nor is a copy whose version isn't known")
        XCTAssertEqual(true_([reverse], [copy(other, 150, variant: "reverse")]), [reverse.displayName])

        let fine = wish(other, 100); fine.minCondition = .nm
        XCTAssertEqual(true_([fine], [copy(other, 150, .lp)]), [])
        XCTAssertEqual(true_([fine], [copy(other, 150, .nm)]), [fine.displayName])

        let three = wish(other, 100, copies: 3)
        XCTAssertEqual(true_([three], [copy(other, 50, .nm, 5), copy(other, 150), copy(other, 160)]), [], "two of three")
        XCTAssertEqual(true_([three], [copy(other, 150), copy(other, 160, .nm, 2)]), [three.displayName])
    }

    func testAnyPrintingOfAnArtworkMayCome() throws {
        let any = WishlistEntry(artwork: "abra-bvpl", language: nil, name: "any", sampleCardID: same[0].id); any.createdAt = day(100)
        XCTAssertEqual(true_([any], [copy(other, 150)]), [])
        XCTAssertEqual(true_([any], [copy(same[1], 150)]), ["any"])
        any.quantity = 2
        XCTAssertEqual(true_([any], [copy(same[1], 150)]), [])
        XCTAssertEqual(true_([any], [copy(same[1], 150), copy(same[0], 160)]), ["any"], "copies of different printings add up")
        let elsewhere = same[1].language == .en ? "ja" : "en"
        let limited = WishlistEntry(artwork: "abra-bvpl", language: elsewhere, name: "limited", sampleCardID: nil); limited.createdAt = day(100)
        XCTAssertEqual(true_([limited], [copy(same[1], 150)]), [], "only in the language it names")
    }

    func testKeepLookingStartsOver() {
        let w = wish(other, 100), old = copy(other, 150)
        XCTAssertEqual(true_([w], [old]).count, 1)
        w.setState(.wanted, note: "Still looking")
        XCTAssertEqual(true_([w], [old]), [], "said once is enough")
        let new = copy(other, 0); new.createdAt = Date().addingTimeInterval(60)
        XCTAssertEqual(true_([w], [old, new]).count, 1)
        w.toggle()
        XCTAssertEqual(w.state, .fulfilled); XCTAssertEqual(true_([w], [old, new]), []); XCTAssertEqual(w.history.map(\.state), ["wanted", "fulfilled"])
    }

    func testACopyYouAddOffersItsWish() {
        let two = wish(other, 100, copies: 2), unlike = wish(same[0], 100), first = copy(other, 150), second = copy(other, 151)
        XCTAssertNil(WishMatcher.match(copy(same[1], 150), in: [two], catalog: store) { XCTFail("no wish is near it"); return [] })
        XCTAssertNil(WishMatcher.match(first, in: [two, unlike], catalog: store) { [first] }, "one of two")
        XCTAssertTrue(WishMatcher.match(second, in: [unlike, two], catalog: store) { [first] } === two)
        XCTAssertTrue(WishMatcher.match(second, in: [unlike, two], catalog: store) { [first, second] } === two, "counted once, whether it's stored yet or not")
    }

    func testWhatAWishlistBinderLacks() {
        let a = wish(other, 1), b = wish(same[0], 2), art = WishlistEntry(artwork: "abra-bvpl", language: nil, name: "art", sampleCardID: same[1].id)
        XCTAssertEqual(a.pocket, PocketRef(kind: .printing, cardID: other.id)); XCTAssertEqual(art.pocket, PocketRef(kind: .artwork, cardID: same[1].id, paintingID: "abra-bvpl"))
        var l = BinderEngine.build(refs: [a.pocket!])
        XCTAssertTrue(l.has(a)); XCTAssertFalse(l.has(b)); XCTAssertFalse(l.has(art))
        l.tray = [PocketRef(kind: .artwork, cardID: same[0].id, paintingID: "abra-bvpl")]
        XCTAssertTrue(l.has(b), "it waits in the tray"); XCTAssertTrue(l.has(art), "another printing stands for the artwork")
        XCTAssertNil(WishlistEntry(artwork: "x", language: nil, name: "no card", sampleCardID: nil).pocket)
    }

    func testAListIsSortedByItsKeys() {
        let keys = ["a": "Set 10", "b": "Set 9", "d": "Set 9", "e": "set 1"]
        XCTAssertEqual(UserList.sorted(["x", "a", "d", "y", "b", "e"], by: keys), ["e", "d", "b", "a", "x", "y"], "numbers count as numbers, unknown cards go last, equal ones stay")
        XCTAssertEqual(UserList.sorted(["c", "a", "b"], by: [:]), ["c", "a", "b"])
        XCTAssertEqual("Trades".free(among: []), "Trades"); XCTAssertEqual("Trades".free(among: ["Trades", "Trades 2"]), "Trades 3")
        XCTAssertEqual(" Sunday trades\n".typed(or: "Untitled list"), "Sunday trades"); XCTAssertEqual("  ".typed(or: "Untitled list"), "Untitled list", "blanks alone are no name")
        XCTAssertTrue(UserList(name: "", kind: .masterSet).holdsCards); XCTAssertFalse(UserList(name: "", kind: .species).holdsCards)
    }

    func testAPocketIsWantedWhenSomethingOnTheWishlistFillsIt() {
        let wanted = Wanted([WishlistEntry(artwork: "forest", language: nil, name: "Any printing", sampleCardID: "a1"), WishlistEntry(printing: "b1", variantID: nil, name: "This card")])
        XCTAssertTrue(wanted.contains(PocketRef(kind: .artwork, cardID: "a2", paintingID: "forest")), "another printing stands for the same artwork")
        XCTAssertTrue(wanted.contains(PocketRef(kind: .printing, cardID: "a1", variantID: "holo"))); XCTAssertTrue(wanted.contains(PocketRef(kind: .printing, cardID: "b1", variantID: "holo")))
        XCTAssertFalse(wanted.contains(PocketRef(kind: .printing, cardID: "a2", variantID: "holo", paintingID: "forest")), "a pocket for one printing isn't filled by any other")
        XCTAssertFalse(wanted.contains(PocketRef(kind: .artwork, cardID: "c1", paintingID: "sea"))); XCTAssertFalse(Wanted([]).contains(PocketRef(kind: .artwork, cardID: "a1")))
    }

    func testAmountsUseTheChosenCurrency() {
        let before = UserDefaults.standard.string(forKey: "currency")
        defer { UserDefaults.standard.set(before, forKey: "currency") }
        UserDefaults.standard.set("CAD", forKey: "currency")
        XCTAssertEqual(wish(other, 1).currency, "CAD"); XCTAssertEqual(copy(other, 1).currency, "CAD")
        XCTAssertEqual(WishlistEntry(artwork: "x", language: nil, name: "", sampleCardID: nil).currency, "CAD")
        UserDefaults.standard.removeObject(forKey: "currency")
        XCTAssertEqual(copy(other, 1).currency, "USD")
        XCTAssertEqual(Set(Money.usual).count, Money.usual.count); XCTAssertEqual(Money.choices(with: "EUR"), Money.usual)
        XCTAssertEqual(Money.choices(with: "ZAR").last, "ZAR", "a code typed in an older version stays"); XCTAssertTrue(Money.name("CHF").contains("CHF"))
    }
}
