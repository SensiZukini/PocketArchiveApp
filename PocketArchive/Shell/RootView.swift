import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var systemScheme
    @AppStorage("palette") private var palette = Palette.gallery.rawValue
    @AppStorage("density") private var density = Density.regular.rawValue
    @AppStorage("style") private var style = ThemeStyle.subtle.rawValue
    @AppStorage("appearance") private var appearance = AppearanceMode.system.rawValue

    var body: some View {
        let mode = AppearanceMode(rawValue: appearance) ?? .system
        let scheme = mode.scheme ?? systemScheme
        let theme = Theme(palette: Palette(rawValue: palette) ?? .gallery, density: Density(rawValue: density) ?? .regular,
                          style: ThemeStyle(rawValue: style) ?? .subtle, scheme: scheme)
        // Content and bar share one vertical stack: scrolling content always ends above the bar.
        VStack(spacing: 0) {
            if model.isFixturePreview { FixtureBanner() }
            ZStack {
                switch model.selectedTab {
                case .explore: ExploreTab()
                case .collection: CollectionTab()
                case .scan: ScanTab()
                case .binders: BindersTab()
                case .lists: ListsTab()
                case .profile: ProfileTab()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            BottomBar()
        }
        .background(theme.paper.ignoresSafeArea())
        .environment(\.theme, theme)
        .tint(theme.accent)
        .preferredColorScheme(mode.scheme)
    }
}

struct BottomBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.visible(model.gates)) { tab in
                Button {
                    model.selectedTab = tab
                } label: {
                    let on = model.selectedTab == tab
                    VStack(spacing: 3) {
                        Image(systemName: tab.symbol).font(.system(size: 18, weight: on ? .bold : .regular))
                            .symbolVariant(on ? .fill : .none)
                            .frame(width: 52, height: 28)
                            .background(on ? theme.accent.opacity(0.15) : .clear, in: Capsule())
                        Text(tab.title).font(.caption2.weight(on ? .semibold : .regular))
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(on ? theme.accent : Color.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tab-\(tab.rawValue)")
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(model.selectedTab == tab ? .isSelected : [])
            }
        }
        .padding(.top, 6)
        .background(.bar)
        .overlay(alignment: .top) { Rectangle().fill(theme.hairline).frame(height: 0.5) }
        .animation(.snappy(duration: 0.2), value: model.selectedTab)
    }
}

/// Shared navigation destinations, so every stack can open cards, sets, species and user screens.
/// Also gives the stack's root and every route the palette's paper background.
struct RouteDestinations: ViewModifier {
    func body(content: Content) -> some View {
        content
            .screenBackground()
            .navigationDestination(for: Route.self) { route in
                RouteView(route: route).screenBackground()
            }
    }
}
extension View { func routeDestinations() -> some View { modifier(RouteDestinations()) } }

struct RouteView: View {
    let route: Route
    @Environment(AppModel.self) private var model
    var body: some View {
        if !route.allowed(model.gates) {
            EmptyStateView(symbol: "lock", title: "Not available", message: "This section is not part of this build.")
        } else {
            switch route {
            case .card(let id): CardDetailView(cardID: id)
            case .set(let id): SetGridView(setID: id)
            case .species(let dex): SpeciesView(dex: dex)
            case .artist(let id): ArtistView(artistID: id)
            case .binders: BinderListView()
            case .wishlist: WishlistView()
            case .about: AboutView()
            case .imageHealth: ImageHealthView()
            case .dataStatus: DataStatusView()
            case .cameos(let dex): CameoCardsView(dex: dex)
            case .connecting(let key): ConnectingGroupView(groupKey: key)
            case .page(let p): PageView(page: p)
            case .distribution(let id): DistributionView(id: id)
            case .curated(let id): CuratedView(id: id)
            case .familyTree(let id): FamilyTreeView(cardID: id)
            }
        }
    }
}
