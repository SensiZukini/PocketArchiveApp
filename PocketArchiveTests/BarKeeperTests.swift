import UIKit
import XCTest
@testable import PocketArchive

/// iOS now and then leaves a page's top bar under the clock. It never did so in a test, so here the bar is pushed up on purpose.
@MainActor final class BarKeeperTests: XCTestCase {
    private var window: UIWindow?
    override func tearDown() async throws { window?.isHidden = true; window = nil }

    private func stack() async throws -> (UINavigationController, CGFloat) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let w = UIWindow(windowScene: scene), s = UINavigationController(rootViewController: UIViewController())
        w.rootViewController = s; w.isHidden = false; window = w
        w.layoutIfNeeded(); await rest(0.3)
        let place = top(s)
        XCTAssertGreaterThan(place, 15, "the bar begins below the clock")
        return (s, place)
    }
    private func top(_ s: UINavigationController) -> CGFloat { s.navigationBar.convert(s.navigationBar.bounds, to: nil).minY }
    private func rest(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
    private func until(_ done: () -> Bool) async -> Bool {
        for _ in 0..<60 { if done() { return true }; await rest(0.05) }
        return done()
    }

    func testABarUnderTheClockComesBackDown() async throws {
        let (s, place) = try await stack()
        s.navigationBar.frame.origin.y = 0; await rest(0.5)
        print("SAY left alone, the bar stands at \(top(s)); it belongs at \(place)")
        s.navigationBar.frame.origin.y = place; BarKeeper.keep(s); await rest(1)
        for up in [0, 6] as [CGFloat] {
            s.navigationBar.frame.origin.y = up
            XCTAssertLessThan(top(s), 10)
            let back = await until { abs(self.top(s) - place) < 1 }
            XCTAssertTrue(back, "pushed up to \(up), the bar stands at \(top(s)) and belongs at \(place)")
        }
    }

    /// One that was wrong already when its page came.
    func testANewPageIsLookedAt() async throws {
        let (s, place) = try await stack()
        s.navigationBar.frame.origin.y = 0
        BarKeeper.keep(s)
        let back = await until { abs(self.top(s) - place) < 1 }
        XCTAssertTrue(back, "the bar stands at \(top(s)) and belongs at \(place)")
    }

    /// Hidden on purpose, it stays hidden.
    func testAHiddenBarIsLeftAlone() async throws {
        let (s, _) = try await stack()
        BarKeeper.keep(s); s.setNavigationBarHidden(true, animated: false); await rest(1)
        XCTAssertTrue(s.isNavigationBarHidden)
    }
}
