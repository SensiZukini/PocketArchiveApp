import SwiftUI

/// English first and largest; the Japanese printed name beneath. Used everywhere a card is named.
struct CardTitle: View {
    let card: Card
    var large = false
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(card.title).font(large ? .displayTitle : .cardTitle).lineLimit(large ? 3 : 2)
            if let ja = card.subtitle {
                Text(ja).font(large ? .title3 : .caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct LanguageBadge: View {
    let language: CatalogLanguage
    var body: some View {
        Text(language.short)
            .font(.caption2.weight(.bold)).monospaced()
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .accessibilityLabel(language.label)
    }
}

/// Owned / Need / Wanted / Empty / Locked: always icon + text, never color alone.
enum PocketStatus: String, CaseIterable {
    case owned = "Owned", need = "Need", wanted = "Wanted", empty = "Empty", locked = "Locked"
    var symbol: String {
        switch self {
        case .owned: "checkmark.circle.fill"; case .need: "circle.dashed"; case .wanted: "star.fill"
        case .empty: "square.dashed"; case .locked: "lock.fill"
        }
    }
}

struct StatusLabel: View {
    let status: PocketStatus
    var compact = false
    var body: some View {
        Label(status.rawValue, systemImage: status.symbol)
            .labelStyle(.titleAndIcon)
            .font(compact ? .caption2 : .caption)
            .accessibilityLabel(status.rawValue)
    }
}

struct CardTile: View {
    let card: Card
    let catalog: CatalogStore
    var owned: Bool = false
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            CatalogImage(url: card.imageExact ? catalog.imageURL(card.imageID) : nil,
                         absence: catalog.isFixture ? .fixture : .notPublished, maxPixel: 360, cornerRadius: 9)
                .shadow(color: theme.shadow, radius: 6, y: 3)
                .overlay(alignment: .topTrailing) {
                    if owned {
                        Image(systemName: "checkmark.circle.fill").font(.footnote.weight(.bold))
                            .foregroundStyle(.white, theme.accent).padding(5).accessibilityLabel("In collection")
                    }
                }
            CardTitle(card: card)
            HStack(spacing: 4) {
                Text(card.number ?? "").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                LanguageBadge(language: card.language)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("card-\(card.id)")
    }
}

/// Rounded, softly shadowed panel: the one container style used across the app.
struct Surface: ViewModifier {
    @Environment(\.theme) private var theme
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content.padding(padding)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).stroke(theme.hairline, lineWidth: 0.5))
            .shadow(color: theme.shadow.opacity(0.6), radius: 10, y: 4)
    }
}
extension View { func surface(padding: CGFloat = 16) -> some View { modifier(Surface(padding: padding)) } }

/// Title, optional "See all" link and a horizontally scrolling row.
struct CarouselSection<Content: View, Link: Hashable>: View {
    let title: String
    var subtitle: String? = nil
    var seeAll: Link? = nil
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                SectionHeader(title: title, subtitle: subtitle)
                if let seeAll { NavigationLink("See all", value: seeAll).font(.subheadline.weight(.semibold)) }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) { content() }.padding(.vertical, 6).padding(.horizontal, 2)
            }
        }
    }
}

struct StatTile: View {
    let value: String
    let label: String
    var symbol: String? = nil
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(theme.accent) }
            Text(value).font(.title2.weight(.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

struct Chip: View {
    let title: String
    var symbol: String? = nil
    var selected = false
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 5) {
            if let symbol { Image(systemName: symbol) }
            Text(title)
        }
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 12).frame(minHeight: 34)
        .background(selected ? theme.accent : theme.surface, in: Capsule())
        .overlay(Capsule().stroke(theme.hairline, lineWidth: selected ? 0 : 0.5))
        .foregroundStyle(selected ? Color.white : Color.primary)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Feature launcher tile used on the Explore home grid.
struct FeatureTile: View {
    let title: String
    let detail: String
    let symbol: String
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(theme.accent)
                .frame(width: 36, height: 36).background(theme.accent.opacity(0.13), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(padding: 14)
        .contentShape(Rectangle())
    }
}

/// Horizontal progress with count; used by set, master set and statistics screens.
struct ProgressRow: View {
    let title: String
    let have: Int
    let total: Int
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.subheadline.weight(.medium)).lineLimit(1)
                Spacer()
                Text("\(have)/\(total)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            ProgressView(value: Double(have), total: Double(max(total, 1))).tint(theme.accent)
        }
        .accessibilityElement(children: .combine)
    }
}

struct SectionHeader: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.sectionTitle)
            if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(.secondary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityAddTraits(.isHeader)
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 30, weight: .medium)).foregroundStyle(.secondary)
                .frame(width: 64, height: 64).background(Color.primary.opacity(0.05), in: Circle())
            Text(title).font(.sectionTitle)
            Text(message).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(32).frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

struct FixtureBanner: View {
    var body: some View {
        Label("FIXTURE DATA: synthetic test catalog, not the production catalog", systemImage: "testtube.2")
            .font(.caption2.weight(.semibold))
            .padding(.vertical, 4).frame(maxWidth: .infinity)
            .background(Color.yellow.opacity(0.85)).foregroundStyle(.black)
            .accessibilityIdentifier("fixture-banner")
    }
}

/// "1 card", "2 cards".
func cardCount(_ n: Int) -> String { plural(n, "card") }

/// "1 set", "3 sets", "1 copy", "2 copies" (pass the plural when it isn't word + "s").
func plural(_ n: Int, _ one: String, _ many: String? = nil) -> String {
    "\(n.formatted()) \(n == 1 ? one : (many ?? one + "s"))"
}

/// The palette's paper behind a whole screen. Lists and forms drop their grey so their rows sit on it too.
/// Every tab root, pushed screen and sheet uses it, so the chosen palette shows everywhere, not only in accents.
struct ScreenBackground: ViewModifier {
    @Environment(\.theme) private var theme
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(theme.paper.ignoresSafeArea())
    }
}
extension View { func screenBackground() -> some View { modifier(ScreenBackground()) } }

/// A NavigationStack whose root sits on the palette's paper (a stack draws its own opaque background, so the colour
/// has to be set inside it). Used for sheets; the tab stacks get it from routeDestinations().
struct PaperNavigationStack<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View { NavigationStack { content().screenBackground() } }
}

extension GridItem {
    /// Adaptive card column, top-aligned so tiles with a second (Japanese) name line don't push their row neighbours down.
    static func cards(_ theme: Theme) -> GridItem {
        GridItem(.adaptive(minimum: theme.density.gridMin), spacing: theme.density.spacing, alignment: .top)
    }
}

/// Minimum 44pt hit area for icon-only controls.
struct HitTarget: ViewModifier {
    func body(content: Content) -> some View { content.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
}
extension View { func hitTarget() -> some View { modifier(HitTarget()) } }

struct ScopePicker: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        Picker("Language", selection: $model.scope) {
            ForEach(LanguageScope.allCases) { Text($0.label).tag($0) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("scope-picker")
    }
}

extension Collection where Element == Holding {
    func owns(card: String) -> Bool { contains { $0.cardID == card } }
    func quantity(card: String, variant: String?) -> Int {
        filter { $0.cardID == card && $0.variantID == variant }.reduce(0) { $0 + $1.quantity }
    }
}
