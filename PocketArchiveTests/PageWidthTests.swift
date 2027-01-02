@testable import PocketArchive
import SwiftUI
import UIKit
import XCTest

/// A page is as wide as the screen, whatever is on it. When it followed what is on it, a line of text that took a third of a point
/// more than it was offered made the page grow without end, and the app stood still.
@MainActor
final class PageWidthTests: XCTestCase {
    private let screen = CGSize(width: 402, height: 874)
    private let sets = ["2009 World Championships Deck: Crowned Tiger", "2009 World Championships Deck: Stallgon", "2012 World Championships Deck: Terraki-Mewtwo", "2016 World Championships Deck: Magical Symphony",
                        "2023 World Championships Deck: Colorless Lugia", "Scarlet & Violet Black Star Promos", "McDonald's Collection 2014 (France)", "Base Set", "Trading Card Game Classic: Charizard & Ho-Oh ex Deck"]

    /// The name of a set as it stands beside the picture of a card.
    private func label(_ name: String) -> some View {
        (Text(name) + Text("\u{00A0}") + Text(Image(systemName: "chevron.right")).font(.caption2.weight(.bold))).font(.footnote.weight(.semibold)).fits(3, downTo: 0.85).multilineTextAlignment(.leading)
    }
    /// Laid out on a screen, as often as it takes to come to rest. Gives back the page.
    private func page(_ v: some View, resting: TimeInterval = 0.05) throws -> UIScrollView {
        let window = UIWindow(frame: CGRect(origin: .zero, size: screen)), host = UIHostingController(rootView: v)
        window.rootViewController = host; window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded(); RunLoop.main.run(until: Date() + resting); window.layoutIfNeeded()
        func first(_ v: UIView) -> UIScrollView? { (v as? UIScrollView) ?? v.subviews.lazy.compactMap(first).first }
        return try XCTUnwrap(first(host.view))
    }

    func testAPageIsAsWideAsTheScreen() throws {
        for name in sets {
            let offered = screen.width - 40 - 18 - screen.width * 0.535
            print("TOP \(name) takes \(UIHostingController(rootView: label(name)).sizeThatFits(in: CGSize(width: offered, height: 400)).width) of the \(offered) points beside a card")
            let plate = HStack(alignment: .top, spacing: 18) {
                Color.red.frame(height: 300).containerRelativeFrame(.horizontal) { w, _ in min(260, w * 0.535) }
                label(name).frame(maxWidth: .infinity, alignment: .topLeading)
            }
            for p in [try page(PageColumn { plate }), try page(TabbedPage(tab: .constant(1), segments: [Segment(value: 1, title: "One"), Segment(value: 2, title: "Two")]) { plate } content: { _ in Text("Below") })] {
                XCTAssertEqual(p.frame.width, screen.width, name); XCTAssertEqual(p.contentSize.width, screen.width, name)
            }
        }
    }

    func testSomethingMuchTooWideChangesNothing() throws {
        let p = try page(PageColumn { Color.red.frame(width: 700, height: 2000); Text("Below") })
        XCTAssertEqual(p.frame.width, screen.width); XCTAssertEqual(p.contentSize.width, screen.width)
        XCTAssertGreaterThan(p.contentSize.height, 2000, "and all of it can be scrolled to")
    }

    /// Many rows and few, in one page: every one has its height, and the page comes to rest.
    func testListsOnAPageComeToRest() throws {
        struct Row: Identifiable { let id: Int }
        for count in [1, 3, 12, 13, 400] {
            let p = try page(PageColumn {
                LongPanel(items: (0..<count).map(Row.init)) { r in Text("Row \(r.id)").frame(maxWidth: .infinity, minHeight: r.id % 3 == 0 ? 80 : 50) }
                LongGrid(items: (0..<count).map(Row.init), columns: 2, spacing: 10) { r in Text("Tile \(r.id)").frame(maxWidth: .infinity, minHeight: 60) }
            })
            XCTAssertEqual(p.frame.width, screen.width)
            if count <= 12 {
                let rows = (0..<count).reduce(0.0) { $0 + ($1 % 3 == 0 ? 80 : 50) }, lines = Double((count + 1) / 2)
                XCTAssertEqual(p.contentSize.height, 8 + rows + 28 + lines * 60 + (lines - 1) * 10 + 28, accuracy: Double(count) + 1, "\(count) rows, and the lines between them")
            } else { XCTAssertGreaterThan(p.contentSize.height, 50 * Double(count) + 30 * Double(count)) }
        }
    }

    /// Records can come with one id for all of them. Each still has a place of its own, and the page has no blank stretch.
    func testEntriesWithOneIdDoNotLieOnEachOther() throws {
        struct Row: Identifiable { let n: Int; var id: Int { n == 0 ? 0 : 7 } }
        struct Mark: UIViewRepresentable {
            let n: Int
            func makeUIView(context: Context) -> UIView { UIView() }
            func updateUIView(_ v: UIView, context: Context) { v.tag = 1_000 + n }
        }
        for count in [5, 40] {
            let p = try page(PageColumn { LongGrid(items: (0..<count).map(Row.init), about: 60) { r in Mark(n: r.n).frame(height: 60) } }, resting: 1)
            func marks(_ v: UIView) -> [UIView] { (v.tag >= 1_000 ? [v] : []) + v.subviews.flatMap(marks) }
            let all = marks(p).sorted { $0.tag < $1.tag }, top = all.first.map { $0.convert($0.bounds, to: p).minY } ?? 0
            XCTAssertEqual(all.map(\.tag), (1_000..<1_000 + all.count).map { $0 }, "each of them once")
            XCTAssertTrue(count > 12 ? all.count > 12 : all.count == count, "\(all.count) of \(count) are there")
            for v in all { XCTAssertEqual(v.convert(v.bounds, to: p).minY - top, 60 * CGFloat(v.tag - 1_000), accuracy: 1, "\(v.tag - 1_000) of \(count)") }
        }
    }
}
