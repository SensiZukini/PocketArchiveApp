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
                case .scan: EmptyView()   // gated off until the scanner passes validation
                case .artists: ArtistsTab()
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
                    VStack(spacing: 3) {
                        Image(systemName: tab.symbol).font(.system(size: 19, weight: model.selectedTab == tab ? .semibold : .regular))
                        Text(tab.title).font(.caption2)
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(model.selectedTab == tab ? theme.accent : Color.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tab-\(tab.rawValue)")
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(model.selectedTab == tab ? .isSelected : [])
            }
        }
        .padding(.top, 6)
        .background(theme.paper.shadow(color: .black.opacity(0.08), radius: 0, y: -0.5).ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(theme.hairline).frame(height: 0.5) }
    }
}

/// Shared navigation destinations, so every stack can open cards, sets, species and user screens.
struct RouteDestinations: ViewModifier {
    func body(content: Content) -> some View {
        content
            .navigationDestination(for: Route.self) { route in
                RouteView(route: route)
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
            case .cameos, .connecting: EmptyStateView(symbol: "lock", title: "Not available", message: "This section is not part of this build.")
            }
        }
    }
}
