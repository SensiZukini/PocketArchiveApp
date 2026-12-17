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
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.primary.opacity(0.35), lineWidth: 1))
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
        VStack(alignment: .leading, spacing: 6) {
            CatalogImage(url: card.imageExact ? catalog.imageURL(card.imageID) : nil,
                         absence: catalog.isFixture ? .fixture : .notPublished, maxPixel: 360)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(card.number ?? "").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                if owned { Image(systemName: "checkmark.circle.fill").font(.caption2).accessibilityLabel("In collection") }
                LanguageBadge(language: card.language)
            }
            CardTitle(card: card)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("card-\(card.id)")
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
            Image(systemName: symbol).font(.system(size: 36)).foregroundStyle(.secondary)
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
