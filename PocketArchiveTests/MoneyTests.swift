@testable import PocketArchive
import XCTest

final class MoneyTests: XCTestCase {
    private let us = Locale(identifier: "en_US"), german = Locale(identifier: "de_DE"), french = Locale(identifier: "fr_FR"), swiss = Locale(identifier: "de_CH")

    /// People type prices with the signs their own keyboard has, or paste them from a shop.
    func testTypedPrices() {
        for (text, price) in [("12", 12.0), ("12.5", 12.5), ("12.50", 12.5), ("12,50", 12.5), ("1,234.50", 1234.5), ("1.234,50", 1234.5), ("1,234,567", 1_234_567), ("1.234.567,8", 1_234_567.8),
                              ("0", 0), ("0.99", 0.99), (".5", 0.5), ("12.", 12), ("$ 1,234.50", 1234.5), ("12.50 €", 12.5), ("007", 7), ("１２．５", 125)] {
            for l in [us, german] { XCTAssertEqual(Money.typed(text, locale: l) ?? -1, price, accuracy: 1e-9, "\(text) in \(l.identifier)") }
        }
        for nothing in ["", " ", ".", "free", "–"] { XCTAssertNil(Money.typed(nothing), nothing) }
    }

    /// One sign with three figures behind it means thousands where people write them so, and cents elsewhere.
    func testThousandsOrCents() {
        XCTAssertEqual(Money.typed("1,234", locale: us), 1234); XCTAssertEqual(Money.typed("1,234", locale: german), 1.234)
        XCTAssertEqual(Money.typed("1.234", locale: us), 1.234); XCTAssertEqual(Money.typed("1.234", locale: german), 1234)
        XCTAssertEqual(Money.typed("1 234,50", locale: french), 1234.5); XCTAssertEqual(Money.typed("1'234.50", locale: swiss), 1234.5)
    }

    /// Every price reads back as the same one, wherever the phone is from.
    func testWrittenPricesReadBack() {
        XCTAssertEqual(Money.written(12.5, locale: us), "12.50"); XCTAssertEqual(Money.written(12.5, locale: german), "12,50")
        XCTAssertEqual(Money.written(1234, locale: us), "1234"); XCTAssertEqual(Money.written(nil), "")
        for l in [us, german, french, swiss] {
            for p in [0, 0.01, 0.5, 9.99, 12.5, 100, 999.95, 1234, 1234.5, 48_000, 3.333, 2.125] {
                XCTAssertEqual(Money.typed(Money.written(p, locale: l), locale: l) ?? -1, p, accuracy: 1e-9, "\(p) in \(l.identifier)")
            }
        }
    }
}
