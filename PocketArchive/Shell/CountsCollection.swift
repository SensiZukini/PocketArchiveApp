import SwiftData
import SwiftUI

/// Keeps what you own and what you want up to date for every page. The collection is read from the store here, once after every
/// change, and without what was taken out (`Kept`): with thousands of copies that takes a third of a second on a slow machine, and pages reading it again for themselves doubled it.
struct CountsCollection: ViewModifier {
    @Environment(AppModel.self) private var app
    @Kept(sort: \Holding.updatedAt, order: .reverse) private var holdings: [Holding]
    @State private var last = LastOwned()
    func body(content: Content) -> some View {
        let all = holdings
        content.environment(\.owned, last.or(Owned(all, catalog: app.catalog))).environment(\.versionBook, VersionBook(counting: app.counting, catalog: app.catalog))
            .environment(\.collection, Records(all: all)).modifier(CountsWishes()).modifier(CountsPortfolios())
            .task(id: app.catalog.map(ObjectIdentifier.init)) {   // so that the first page with sets on it doesn't wait for it
                guard let catalog = app.catalog else { return }
                await Task.detached(priority: .utility) { catalog.countVersions() }.value
            }
    }
}
private struct CountsWishes: ViewModifier {
    @Kept(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }) private var wishes: [WishlistEntry]
    func body(content: Content) -> some View { content.environment(\.wanted, Wanted(wishes)) }
}

/// Every copy you have, the one added or changed last first. Not `Equatable` on purpose: a page has to be drawn again when a copy
/// has changed, though they are all still the same ones in the same order.
struct Records { fileprivate(set) var all: [Holding] = [] }
private struct RecordsKey: EnvironmentKey { static let defaultValue = Records() }

/// Which versions there are and which of them count. With what you own it makes `\.collected`.
struct VersionBook: Equatable {
    var counting = Counting()
    var catalog: CatalogStore?
    static func == (a: VersionBook, b: VersionBook) -> Bool { a.catalog === b.catalog && a.counting == b.counting }
}
private struct VersionBookKey: EnvironmentKey { static let defaultValue = VersionBook() }

private struct OwnedKey: EnvironmentKey { static let defaultValue = Owned() }
private struct WantedKey: EnvironmentKey { static let defaultValue = Wanted([]) }
extension EnvironmentValues {
    var owned: Owned { get { self[OwnedKey.self] } set { self[OwnedKey.self] = newValue } }
    var wanted: Wanted { get { self[WantedKey.self] } set { self[WantedKey.self] = newValue } }
    var collection: Records { get { self[RecordsKey.self] } set { self[RecordsKey.self] = newValue } }
    /// Copies owned, by card id. A card that is not a key is not owned.
    var ownedCopies: [String: Int] { owned.copies }
    var versionBook: VersionBook { get { self[VersionBookKey.self] } set { self[VersionBookKey.self] = newValue } }
    /// What you have of the versions that count. Every mark, filter and figure about it comes from here.
    var collected: Collected { Collected(owned: owned, counting: versionBook.counting, catalog: versionBook.catalog) }
    var pocketStatus: PocketStatusResolver { PocketStatusResolver(owned: owned, wanted: wanted) }
}
