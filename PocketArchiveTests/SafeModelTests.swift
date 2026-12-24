import XCTest
@testable import PocketArchive

final class SafeModelTests: XCTestCase {
    private func asked(_ m: SafeModel<String>, _ answers: [String: [Float]], _ log: inout [String]) throws -> [Float] {
        var said: [String] = []
        defer { log += said }
        return try m.answer { said.append($0); return answers[$0]! }
    }

    func testAGoodAnswerNeedsNoProcessor() throws {
        var log: [String] = []
        let m = SafeModel("chip") { XCTFail("loaded for nothing"); return "processor" }
        XCTAssertEqual(try asked(m, ["chip": [1, -2]], &log), [1, -2])
        XCTAssertEqual(log, ["chip"])
        XCTAssertFalse(m.moved)
    }

    func testNoNumberMovesTheModelForGood() throws {
        for bad in [Float.nan, .infinity] {
            var log: [String] = [], loaded = 0
            let m = SafeModel("chip") { loaded += 1; return "processor" }
            for _ in 0..<3 { XCTAssertEqual(try asked(m, ["chip": [1, bad], "processor": [1, 2]], &log), [1, 2]) }
            XCTAssertEqual(log, ["chip", "processor", "processor", "processor"])
            XCTAssertEqual(loaded, 1)
            XCTAssertTrue(m.moved)
        }
    }

    /// A picture that neither can answer says nothing about the chip.
    func testStaysOnTheChipWhereTheProcessorDoesNoBetter() throws {
        var log: [String] = [], loaded = 0
        let m = SafeModel("chip") { loaded += 1; return "processor" }
        for _ in 0..<2 { XCTAssertTrue(try asked(m, ["chip": [.nan], "processor": [.nan]], &log)[0].isNaN) }
        XCTAssertEqual(try asked(m, ["chip": [3], "processor": [4]], &log), [3])
        XCTAssertEqual(loaded, 1)
        XCTAssertFalse(m.moved)
    }
}
