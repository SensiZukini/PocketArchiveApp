import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.scenePhase) private var scene
    @Environment(\.modelContext) private var context
    @AppStorage("palette") private var palette = Palette.gallery.rawValue
    @AppStorage("density") private var density = Density.regular.rawValue
    @AppStorage("style") private var style = ThemeStyle.subtle.rawValue
    @AppStorage("appearance") private var appearance = AppearanceMode.system.rawValue
    /// Tabs opened so far. They stay alive behind the current one, so each keeps its scroll position and search.
    @State private var opened: Set<AppTab> = []

    var body: some View {
        let mode = AppearanceMode(rawValue: appearance) ?? .system
        let scheme = mode.scheme ?? systemScheme
        let theme = Theme(palette: Palette(rawValue: palette) ?? .gallery, density: Density(rawValue: density) ?? .regular,
                          style: ThemeStyle(rawValue: style) ?? .subtle, scheme: scheme)
        VStack(spacing: 0) {
            if model.isFixturePreview { FixtureBanner() }
            ZStack {
                ForEach(AppTab.visible(model.gates)) { tab in
                    if tab == model.selectedTab || opened.contains(tab) {
                        root(tab)
                            .opacity(tab == model.selectedTab ? 1 : 0)
                            .allowsHitTesting(tab == model.selectedTab)
                            .accessibilityHidden(tab != model.selectedTab)
                            // Each tab has its own UIKit navigation bar; the one in front must be the one that gets the taps.
                            .zIndex(tab == model.selectedTab ? 1 : 0)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.barInset, BottomBar.height + 14)
        .overlay {
            // Pages fade out behind the bar, all the way down, instead of showing in slivers around it.
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                LinearGradient(stops: [.init(color: theme.paper.opacity(0), location: 0), .init(color: theme.paper.opacity(0.9), location: 0.5), .init(color: theme.paper, location: 0.8)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 132)
            }
            .ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
        }
        .overlay {
            // Its own full-height column, so the keyboard slides over the bar instead of pushing it up the screen.
            VStack(spacing: 10) {
                Spacer(minLength: 0).allowsHitTesting(false)
                MadeBar()
                BottomBar()
            }
            .animation(.snappy, value: model.made)
            .sensoryFeedback(.success, trigger: model.made) { _, new in new != nil }
            .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .background(theme.paper.ignoresSafeArea())
        .fullScreenCover(isPresented: Binding(get: { model.isScanning }, set: { model.isScanning = $0 })) {
            if let c = model.catalog { ScanScreen(catalog: c, basket: model.basket, demo: model.isScanDemo) }
        }
        .sheet(isPresented: Binding(get: { model.asksOnline && !model.isScanning }, set: { _ in })) { OnlineQuestion() }
        .environment(\.theme, theme)
        .tint(theme.ink)   // bars and back buttons sit on artwork light of any color, where only ink always reads; pages tint their own links
        .preferredColorScheme(mode.scheme)
        .onAppear { opened.insert(model.selectedTab) }
        .onChange(of: model.selectedTab) { old, new in opened.formUnion([old, new]) }
        .task(id: "\(scene) \(model.gates.isOpen(.prices))") {
            guard scene == .active, let owned = try? context.fetch(FetchDescriptor<Holding>()) else { return }
            model.basket.forget(saved: Set(owned.map(\.id)))
            if !model.launch.inMemory { await WeeklyBackup.runIfDue(context) }
            let wished = ((try? context.fetch(FetchDescriptor<WishlistEntry>())) ?? []).filter { $0.state == .wanted }.compactMap(\.cardID)
            await model.renewPrices(cards: Set(owned.map(\.cardID) + wished))
        }
    }

    @ViewBuilder private func root(_ tab: AppTab) -> some View {
        switch tab {
        case .explore: ExploreTab()
        case .pokedex: PokedexTab()
        case .artists: ArtistsTab()
        case .binders: BindersTab()
        case .profile: ProfileTab()
        }
    }
}

/// Floating tab bar. Tapping the tab you are on goes back to its first page.
struct BottomBar: View {
    static let height: CGFloat = 62
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.visible(model.gates)) { tab in
                let on = model.selectedTab == tab
                Button {
                    if on { model.popToRoot(tab) } else { withAnimation(.snappy(duration: 0.26)) { model.selectedTab = tab } }
                } label: {
                    VStack(spacing: 3) {
                        Group {
                            if tab == .pokedex { BallGlyph(filled: on).frame(width: 21, height: 21) }
                            else { Image(systemName: tab.symbol).font(.system(size: 19, weight: .semibold)).symbolVariant(on ? .fill : .none) }
                        }
                        .frame(height: 23)
                        Text(tab.title).font(.system(size: 10.5, weight: on ? .bold : .medium)).fits(downTo: 0.8)
                    }
                    .foregroundStyle(on ? theme.accent : Color.primary.opacity(0.55))
                    .frame(maxWidth: .infinity, minHeight: Self.height - 12)
                    .background { if on { Capsule().fill(theme.accent.opacity(theme.isDark ? 0.20 : 0.06)).matchedGeometryEffect(id: "tab", in: ns) } }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("tab-\(tab.rawValue)")
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityShowsLargeContentViewer { Label(tab.title, systemImage: tab.symbol) }   // the bar itself stays small, whatever the text size
            }
        }
        .padding(6)
        .background {
            Capsule().fill(.regularMaterial).overlay(Capsule().fill(theme.surface.opacity(0.72)))
                .overlay(Capsule().strokeBorder(theme.hairline, lineWidth: 0.5))
                .shadow(color: theme.shadow, radius: 16, y: 6)
        }
        .padding(.horizontal, 14).padding(.bottom, 4)
        .sensoryFeedback(.selection, trigger: model.selectedTab)
    }
}

/// The Pokédex tab's ball: a ring, a belt and a button, drawn to the weight of the SF Symbols beside it.
struct BallGlyph: View {
    var filled = false
    var body: some View {
        Canvas { ctx, size in
            let line: CGFloat = 1.9
            let c = CGPoint(x: size.width / 2, y: size.height / 2), r = (min(size.width, size.height) - line) / 2, b = r * 0.32
            func circle(_ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
            if filled {
                var top = Path()
                top.addArc(center: c, radius: r, startAngle: .degrees(180), endAngle: .degrees(360), clockwise: false)
                top.closeSubpath()
                ctx.fill(top.subtracting(circle(b + line * 1.1)), with: .foreground)
            }
            var belt = Path()
            belt.move(to: CGPoint(x: c.x - r, y: c.y)); belt.addLine(to: CGPoint(x: c.x - b, y: c.y))
            belt.move(to: CGPoint(x: c.x + b, y: c.y)); belt.addLine(to: CGPoint(x: c.x + r, y: c.y))
            for p in [circle(r), belt, circle(b)] { ctx.stroke(p, with: .foreground, lineWidth: line) }
        }
        .accessibilityHidden(true)
    }
}

/// Shared navigation destinations, so every stack can open cards, sets, species and user screens.
/// Also gives the stack's root and every route the palette's paper background, and lets a card's or an era's page grow out of its tile.
struct RouteDestinations: ViewModifier {
    @Namespace private var cards
    func body(content: Content) -> some View {
        content
            .screenBackground()
            .environment(\.cardNamespace, cards)
            .navigationDestination(for: Route.self) { route in
                Group {
                    switch route {
                    case .card(let id), .era(let id): RouteView(route: route).screenBackground().modifier(CardZoomTarget(id: id, ns: cards))
                    default: RouteView(route: route).screenBackground()
                    }
                }
                .environment(\.cardNamespace, cards)
            }
            .navigationDestination(for: Screen.self) { ScreenView(screen: $0).screenBackground().environment(\.cardNamespace, cards) }
    }
}
extension View { func routeDestinations() -> some View { modifier(RouteDestinations()) } }

struct RouteView: View {
    let route: Route
    @Environment(AppModel.self) private var model
    var body: some View {
        if !route.allowed(model.gates) {
            EmptyStateView(symbol: "lock.fill", title: "Not available", message: "This section is not part of this build.")
        } else {
            switch route {
            case .card(let id): CardDetailView(cardID: id)
            case .set(let id): SetGridView(setID: id)
            case .era(let id): EraView(eraID: id)
            case .search: SearchView()
            case .collection: CollectionHome()
            case .lists: ListsHome()
            case .species(let dex): SpeciesView(dex: dex)
            case .artist(let id): ArtistView(artistID: id)
            case .binders: PortfoliosHome()
            case .wishlist: WishlistView()
            case .about: AboutView()
            case .imageHealth: ImageHealthView()
            case .dataStatus: DataStatusView()
            case .cameos(let dex): CameoCardsView(dex: dex)
            case .connecting(let key): ConnectingPage(key: key)
            case .page(let p): PageView(page: p)
            case .distribution(let id): DistributionView(id: id)
            case .curated(let id): CuratedView(id: id)
            case .familyTree(let id): SameArtworkView(cardID: id)
            case .gallery(let q): GalleryView(query: q)
            case .lookalikes(let id): LookalikesView(start: id)
            case .blind(let q): BlindGallery(query: q)
            case .picks: PicksView()
            }
        }
    }
}
