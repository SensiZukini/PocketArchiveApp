import SwiftData
import SwiftUI

/// Keeps what you own and what you want up to date for every page.
struct CountsCollection: ViewModifier {
    @Environment(AppModel.self) private var app
    @Query(sort: \Holding.updatedAt, order: .reverse) private var holdings: [Holding]
    func body(content: Content) -> some View { content.environment(\.owned, Owned(holdings, catalog: app.catalog)).modifier(CountsWishes()).modifier(CountsPortfolios()) }
}
private struct CountsWishes: ViewModifier {
    @Query(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }) private var wishes: [WishlistEntry]
    func body(content: Content) -> some View { content.environment(\.wanted, Wanted(wishes)) }
}

private struct OwnedKey: EnvironmentKey { static let defaultValue = Owned() }
private struct WantedKey: EnvironmentKey { static let defaultValue = Wanted([]) }
extension EnvironmentValues {
    var owned: Owned { get { self[OwnedKey.self] } set { self[OwnedKey.self] = newValue } }
    var wanted: Wanted { get { self[WantedKey.self] } set { self[WantedKey.self] = newValue } }
    /// Copies owned, by card id. A card that is not a key is not owned.
    var ownedCopies: [String: Int] { owned.copies }
    var pocketStatus: PocketStatusResolver { PocketStatusResolver(owned: owned, wanted: wanted) }
}
