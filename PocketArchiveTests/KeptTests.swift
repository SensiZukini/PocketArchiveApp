import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import PocketArchive

/// What pages get to see of the user's records: nothing that was deleted, and no copy of no card. All records here are made up.
@MainActor
final class KeptTests: XCTestCase {
    private var container: ModelContainer!, app: AppModel!, backups = Set<String>()
    private var context: ModelContext { container.mainContext }
    private func files() -> Set<String> { Set((try? FileManager.default.contentsOfDirectory(atPath: BackupService.backupDir.path)) ?? []) }

    override func setUp() async throws {
        let schema = Schema(UserSchema.models)
        container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        app = AppModel(launch: .parse(["-uiTesting"]))
        backups = files()
    }
    override func tearDown() async throws {
        for f in files().subtracting(backups) { try? FileManager.default.removeItem(at: BackupService.backupDir.appendingPathComponent(f)) }
        app = nil; container = nil
    }
    private func add(_ cards: String...) throws -> [Holding] {
        let all = cards.map { Holding(cardID: $0, variantID: nil) }
        for h in all { context.insert(h) }
        try context.save()
        return all
    }

    func testADeletedRecordIsNotShown() throws {
        let all = try add("a/1", "a/2", "a/3")
        XCTAssertEqual(app.kept(all).map(\.cardID), ["a/1", "a/2", "a/3"])
        app.remove(all[0])
        XCTAssertEqual(app.kept(all).map(\.cardID), ["a/2", "a/3"], "from the moment it is taken out")
        try context.save()
        XCTAssertEqual(app.kept(all).map(\.cardID), ["a/2", "a/3"], "and after that is saved")
        context.delete(all[1])
        XCTAssertEqual(app.kept(all).map(\.cardID), ["a/3"], "though nobody told the app")
        try context.save()
        XCTAssertEqual(app.kept(all).map(\.cardID), ["a/3"])
        app.gone.insert(all[2].persistentModelID)
        XCTAssertTrue(app.kept(all).isEmpty, "and while its page still closes")
    }

    func testACopyOfNoCardCountsForNothing() throws {
        let all = try add("a/1", "", "", "a/1", "")
        XCTAssertEqual(Owned(app.kept(all), catalog: nil).count, 2)
        XCTAssertEqual(Owned(app.kept(all), catalog: nil).unsorted, 2, "the two that are cards, and still without a version")
        let b = Binder(name: "Empty", mode: .custom)
        context.insert(b)
        XCTAssertEqual(app.kept([b]).count, 1, "an empty binder is one all the same")
    }

    func testEmptyEntriesGoWhenAskedToAndComeBack() async throws {
        func cards() throws -> [String] { try context.fetch(FetchDescriptor<Holding>()).map(\.cardID).sorted() }
        func told() async throws { for _ in 0..<100 where app.made == nil { try await Task.sleep(for: .milliseconds(100)) } }
        _ = try add("a/1", "", "", "a/2")
        app.removeEmptyEntries(in: context)
        try await told()
        XCTAssertEqual(app.made?.text, "Removed 2 empty entries")
        XCTAssertEqual(try cards(), ["a/1", "a/2"])
        XCTAssertEqual(files().subtracting(backups).count, 1, "a backup was saved first")
        try XCTUnwrap(app.made?.undo)()
        XCTAssertEqual(try cards(), ["", "", "a/1", "a/2"])
    }

    /// A page with a live list on it, while records go.
    func testAListOnAPageHasOnlyWhatIsThere() async throws {
        struct Name: UIViewRepresentable {
            let text: String
            func makeUIView(context: Context) -> UILabel { UILabel() }
            func updateUIView(_ v: UILabel, context: Context) { v.text = text }
        }
        final class Given { var names: [String] = [] }   // what the page was handed last, whether or not it was drawn
        struct Page: View {
            let given: Given
            @Kept(sort: \Binder.name) private var binders: [Binder]
            var body: some View {
                let _ = { given.names = binders.map(\.name) }()
                ScrollView { LongGrid(items: binders, columns: 2, about: 50) { b in Name(text: b.name).frame(height: 50) } }
            }
        }
        let all = (1...6).map { Binder(name: "B\($0)", mode: .custom) }
        for b in all { context.insert(b) }
        try context.save()
        // On the screen, as a page of the app is: in a window that belongs to none, nothing moves, and what was taken out never leaves.
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first), given = Given()
        let window = UIWindow(windowScene: scene), host = UIHostingController(rootView: Page(given: given).environment(app).modelContainer(container))
        window.rootViewController = host; window.isHidden = false
        defer { window.isHidden = true }
        func names(_ v: UIView) -> [String] { ((v as? UILabel)?.text.map { [$0] } ?? []) + v.subviews.flatMap(names) }
        func height(_ v: UIView) -> CGFloat { (v as? UIScrollView)?.contentSize.height ?? v.subviews.map(height).max() ?? 0 }
        func shows(_ wanted: [String], rows: CGFloat, _ why: String) async throws {
            for _ in 0..<200 {
                window.layoutIfNeeded()
                if names(host.view).sorted() == wanted && height(host.view) == rows * 50 { return }
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTFail("\(why): shows \(names(host.view).sorted()), \(height(host.view)) points tall; the page was given \(given.names)")
        }
        try await shows(["B1", "B2", "B3", "B4", "B5", "B6"], rows: 3, "all of them")
        app.remove(all[0]); app.remove(all[3])
        try await shows(["B2", "B3", "B5", "B6"], rows: 2, "without the two that were taken out")
        for b in [all[1], all[2], all[4]] { context.delete(b) }
        try context.save()
        try await shows(["B6"], rows: 1, "without those that were deleted elsewhere")
    }
}
