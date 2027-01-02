import SwiftUI
import UIKit
import XCTest
@testable import PocketArchive

/// The question that comes right after a change, while the page behind it is still being drawn again.
@MainActor
final class QuestionTests: XCTestCase {
    @Observable final class Draws { var number = 0 }

    private struct Page: View {
        let draws: Draws, own: Bool
        @State private var question: Question?
        @State private var plain = false
        var body: some View {
            let page = Text("Drawn \(draws.number) times").onAppear {
                if own { question = Question(title: "Mark as found?", message: "Drawn \(draws.number) times", yes: "Yes", no: "Not now") {} } else { plain = true }
            }
            if own { page.asks($question) } else {
                page.alert(isPresented: $plain) { Alert(title: Text("Mark as found?"), primaryButton: .default(Text("Yes")), secondaryButton: .cancel(Text("Not now"))) }
            }
        }
    }

    /// How often the button on screen was replaced while the page behind was drawn again and again. Nil: it wasn't asked, or not to the end.
    private func replaced(own: Bool) async throws -> Int? {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first), draws = Draws()
        let window = UIWindow(windowScene: scene), host = UIHostingController(rootView: Page(draws: draws, own: own))
        window.rootViewController = host; window.isHidden = false
        defer { window.isHidden = true }
        func asked(_ c: UIViewController) -> UIAlertController? { c.presentedViewController as? UIAlertController ?? c.children.lazy.compactMap(asked).first }
        func named(_ v: UIView) -> UIView? { (v as? UILabel)?.text == "Not now" || v.accessibilityLabel == "Not now" ? v : v.subviews.lazy.compactMap(named).first }
        func button() -> UIView? { asked(host).flatMap { named($0.view) } }
        for _ in 0..<100 where button()?.window == nil { try await Task.sleep(for: .milliseconds(100)) }
        try await Task.sleep(for: .seconds(1))
        guard let question = asked(host), var last = button() else { return nil }
        var times = 0
        for _ in 0..<5 {
            draws.number += 1
            try await Task.sleep(for: .milliseconds(200))
            guard asked(host) === question, let now = button() else { return nil }
            if now !== last || last.window == nil { times += 1 }
            last = now
        }
        question.presentingViewController?.dismiss(animated: false)
        for _ in 0..<50 where asked(host) != nil { try await Task.sleep(for: .milliseconds(100)) }
        return times
    }

    func testItsButtonsStayWhileThePageIsDrawnAgain() async throws {
        let own = try await replaced(own: true), plain = try await replaced(own: false)
        print("QUESTION: in 5 drawings of the page, our button was replaced \(own.map(String.init) ?? "?") times, the one of SwiftUI's own alert \(plain.map(String.init) ?? "?") times")
        XCTAssertEqual(own, 0, "asked, once, with the same buttons all along")
    }
}
