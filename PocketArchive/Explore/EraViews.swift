import SwiftUI
import SwiftData

// Language → era → set → cards. Eras and sets are shown by their official logos, from the installed pack.

// MARK: Logos

/// A picture from the pack that arrives when it is ready, or the name when there is no picture.
struct LogoPicture<Fallback: View>: View {
    let url: URL?
    var maxPixel: CGFloat = 480
    @ViewBuilder let fallback: () -> Fallback
    @State private var shown = LoadedPicture()
    @Environment(\.theme) private var theme
    var body: some View {
        ZStack {
            // Many official logos are solid black: on a dark surface a thin light edge keeps them readable.
            if let image = shown.image {
                Image(uiImage: image).resizable().scaledToFit()
                    .shadow(color: .white.opacity(theme.isDark ? 0.9 : 0), radius: 0.9)
                    .shadow(color: .white.opacity(theme.isDark ? 0.6 : 0), radius: 0.9)
                    .transition(.opacity)
            }
            else if shown.failed || url == nil { fallback() }
            else { Color.clear }
        }
        .loads(url.map { PictureRequest(url: $0, maxPixel: maxPixel) }, into: $shown, keeps: true)
        .accessibilityHidden(true)
    }
}

extension AppModel {
    func hasLogo(_ set: CardSet) -> Bool { gates.isOpen(.setLogos) && catalog?.setsWithLogo().contains(set.id) == true }
    func hasLogo(_ era: Era) -> Bool { gates.isOpen(.setLogos) && catalog?.eraLogoURLs(era.id).isEmpty == false }
}

/// A set's logo at a given height. A set that never had one shows its official symbol, if there is one, over its name.
struct SetLogo: View {
    let set: CardSet
    var height: CGFloat = 84
    var maxPixel: CGFloat = 480
    var name: LetteringStyle = .row
    var alignment: Alignment = .center
    @Environment(AppModel.self) private var model
    var body: some View {
        let logos = model.gates.isOpen(.setLogos)
        LogoPicture(url: logos ? model.catalog?.setLogoURL(set.id) : nil, maxPixel: maxPixel) {
            VStack(spacing: 8) {
                if logos, let symbol = model.catalog?.setSymbolURL(set.id) {
                    LogoPicture(url: symbol, maxPixel: 120) { EmptyView() }.frame(height: height * 0.36)
                }
                Lettering(set.englishName, name).multilineTextAlignment(.center).lineLimit(5).minimumScaleFactor(0.7)
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment).frame(height: height, alignment: alignment)
    }
}

struct EraLogo: View {
    let era: Era
    var height: CGFloat
    var maxPixel: CGFloat = 480
    @Environment(AppModel.self) private var model
    var body: some View {
        let urls = model.gates.isOpen(.setLogos) ? model.catalog?.eraLogoURLs(era.id) ?? [] : []
        VStack(spacing: height * 0.09) {
            if urls.count > 1 { ForEach(urls, id: \.self) { LogoPicture(url: $0, maxPixel: maxPixel) { EmptyView() } } }
            else {
                LogoPicture(url: urls.first, maxPixel: maxPixel) {
                    Lettering(era.title, .title).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6)
                }
            }
        }
        .frame(maxWidth: .infinity).frame(height: height)
    }
}

// MARK: All eras

/// Every era of a language on one page, newest first.
struct ErasView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("browseLanguage") private var browse = ""
    @Environment(\.ownedCopies) private var copies
    private var language: CatalogLanguage { CatalogLanguage(rawValue: browse) ?? (model.scope == .ja ? .ja : .en) }

    var body: some View {
        let eras = Array((model.catalog?.eras(language) ?? []).reversed())   // newest first
        let started = model.catalog?.progress(owned: Set(copies.keys)) ?? []
        let have = Dictionary(grouping: started, by: { $0.set.eraID ?? Era.otherID($0.set.language) }).mapValues { $0.reduce(0) { $0 + $1.have } }
        PageColumn(spacing: 16) {
            SegmentBar(selection: Binding(get: { language }, set: { browse = $0.rawValue }), segments: CatalogLanguage.allCases.map { Segment(value: $0, title: $0.label) })
            Text("\(plural(eras.count, "era")), \(plural(eras.reduce(0) { $0 + $1.setCount }, "set"))").font(.subheadline).foregroundStyle(.quiet)
            VStack(spacing: 12) {
                ForEach(Self.rows(eras, single: typeSize.isAccessibilitySize), id: \.first?.id) { row in
                    HStack(spacing: 12) { ForEach(row) { e in EraTile(era: e, wide: row.count == 1, have: have[e.id] ?? 0) } }.fixedSize(horizontal: false, vertical: true)
                }
            }
            .id(language).transition(.opacity)
        }
        .navigationTitle("Eras").navigationBarTitleDisplayMode(.inline)
        .toolbar { NavigationLink("All sets", value: ExploreDest.catalog(language)) }
        .accessibilityIdentifier("eras")
    }

    /// The newest era across the page, the rest in pairs. An odd one out at the end gets the full width too.
    static func rows(_ eras: [Era], single: Bool) -> [[Era]] {
        guard !single, let newest = eras.first else { return eras.map { [$0] } }
        let rest = Array(eras.dropFirst())
        return [[newest]] + stride(from: 0, to: rest.count, by: 2).map { Array(rest[$0..<min($0 + 2, rest.count)]) }
    }
}

struct EraTile: View {
    let era: Era
    var wide = false
    /// Cards of this era in the collection.
    var have = 0
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        NavigationLink(value: Route.era(era.id)) {
            VStack(spacing: wide ? 16 : 12) {
                EraLogo(era: era, height: wide ? 96 : 66, maxPixel: wide ? 760 : 480).padding(.horizontal, wide ? 24 : 0)
                VStack(spacing: 2) {
                    if model.hasLogo(era) { Lettering(era.title, .card).fits(downTo: 0.75) }   // without a logo the name already stands in its place
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 6) { figures }
                        VStack(spacing: 3) { figures.fits(downTo: 0.65) }
                    }
                    .font(.caption)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 12).padding(.top, wide ? 22 : 18).padding(.bottom, 14)
            .background { EraLight(era: era) }
            .clipShape(RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
            .contentShape(Rectangle())
            .modifier(CardZoomSource(id: era.id))
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([era.title, era.years, plural(era.setCount, "set"), have > 0 ? "\(cardCount(have)) in your collection" : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("era-\(era.id)")
    }
    /// How large the era is, and how much of it is collected: beside each other where there is room, or below.
    @ViewBuilder private var figures: some View {
        Text([era.years, plural(era.setCount, "set")].compactMap { $0 }.joined(separator: " · ")).foregroundStyle(.quiet)
        if have > 0 { Label(have.formatted(), systemImage: "checkmark.seal.fill").labelStyle(.titleAndIcon).foregroundStyle(theme.goldText).fontWeight(.semibold) }
    }
}

/// A tile's surface with a little of the era's own color, taken from one of its cards.
private struct EraLight: View {
    let era: Era
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var body: some View {
        let colors = model.catalog.flatMap { c in c.eraCard(era.id).map { c.glow(of: $0) } } ?? []
        theme.surface.overlay {
            if !colors.isEmpty {
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                    .opacity(theme.glow * (theme.isDark ? 0.26 : 0.16))
            }
        }
    }
}

// MARK: One era

/// Every set of an era, by its logo: expansions first, then promos, decks, boxes and the rest.
struct EraView: View {
    let eraID: String
    @Environment(AppModel.self) private var model
    @AppStorage("setsNewestFirst") private var newestFirst = true
    @Environment(\.ownedCopies) private var copies

    var body: some View {
        if let catalog = model.catalog, let era = catalog.era(eraID) {
            let sets = catalog.sets(era: eraID)
            let progress = Dictionary(catalog.progress(owned: Set(copies.keys)).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let groups = Dictionary(grouping: newestFirst ? sets.reversed() : sets) { SetGroup(type: $0.type) }
            let logos = model.gates.isOpen(.setLogos) ? catalog.setsWithLogo() : []
            let without = sets.filter { !logos.contains($0.id) }.count
            PageColumn(light: catalog.eraCard(eraID).map { PageLight.card($0, catalog, height: 420) }, spacing: 30) {
                VStack(spacing: 14) {
                    if model.hasLogo(era) { EraLogo(era: era, height: 128, maxPixel: 1000).padding(.horizontal, 12).padding(.top, 10) }
                    VStack(spacing: 3) {
                        Lettering(era.title, .title).fits(2, downTo: 0.7).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader).pageHeading()
                        if let native = era.subtitle { Text(native).font(.title3.weight(.medium)).foregroundStyle(.quiet) }
                        Text([era.language.label, era.years, plural(sets.count, "set")].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.quiet)
                    }
                    ProgressRow(title: "Collected", have: sets.reduce(0) { $0 + (progress[$1.id]?.have ?? 0) }, total: era.cardCount).surface().padding(.top, 6)
                }
                .frame(maxWidth: .infinity)
                ForEach(SetGroup.allCases) { g in
                    if let list = groups[g] {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: g.rawValue, subtitle: plural(list.count, "set"))
                            SetGrid(sets: list, progress: progress)
                        }
                    }
                }
                if without > 0 && without < sets.count {
                    Note("The catalog has no official logo for \(plural(without, "set")) here, so \(without == 1 ? "it shows its name" : "they show their names").")
                }
            }
            .pageTitle(era.title)
            .toolbar { SetOrderMenu(newestFirst: $newestFirst) }
            .accessibilityIdentifier("era-page")
        } else {
            EmptyStateView(symbol: "questionmark", title: "Era not found", message: "The installed catalog has no era by that name.")
        }
    }
}

struct SetOrderMenu: View {
    @Binding var newestFirst: Bool
    var body: some View {
        Menu {
            Picker("Order", selection: $newestFirst) { Text("Newest first").tag(true); Text("Oldest first").tag(false) }
        } label: { Image(systemName: "arrow.up.arrow.down") }
        .accessibilityLabel("Order")
    }
}

// MARK: Sets on a shelf

struct SetGrid: View {
    let sets: [CardSet]
    var progress: [String: SetProgress] = [:]
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        LongGrid(items: sets, columns: typeSize.isAccessibilitySize ? 1 : 2, spacing: 12, about: 170) { s in
            SetTile(set: s, have: progress[s.id]?.have ?? 0, total: progress[s.id]?.total ?? 0)
        }
    }
}

/// A set as a tile: its official logo, then its name and size. Without a logo the name takes the logo's place. One set in four has a
/// name of three lines or more, like "2004 World Championships Deck: Blaziken Tech"; its tile gets higher, and the one beside it too.
struct SetTile: View {
    let set: CardSet
    var have = 0
    var total = 0
    var logoHeight: CGFloat = 78
    /// In a shelf, whose tiles are equally tall: room for this many lines of a name, and no more.
    var nameLines: Int? = nil
    var lines = CaptionLines()
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let hasLogo = model.hasLogo(set)
        NavigationLink(value: Route.set(set.id)) {
            VStack(spacing: 12) {
                VStack(spacing: 12) {
                    if hasLogo { SetLogo(set: set, height: logoHeight) } else { Color.clear.frame(height: logoHeight) }
                    Lettering(hasLogo ? set.englishName : "", .card).reserving(nameLines ?? 2, upTo: nameLines ?? 4, downTo: nameLines == nil ? 0.85 : 0.7).multilineTextAlignment(.center)
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .overlay { if !hasLogo { SetLogo(set: set, height: logoHeight + 34) } }   // the same height either way, so rows line up
                // How many cards it has or, once you have some of them, how far along you are: one line, so that the tiles are one height.
                HStack(spacing: 6) {
                    let year = String(set.released.prefix(4))
                    if have > 0 {
                        if !year.isEmpty { Text(year).font(.caption).foregroundStyle(.quiet).fixedSize() }
                        ProgressTrack(value: Double(have) / Double(max(total, 1)), height: 6)
                        Text("\(have)/\(total)").font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.quiet).fixedSize()
                    } else {
                        Text([year, set.cardCount.map(cardCount) ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")).font(.caption).foregroundStyle(.quiet).fits(downTo: 0.65)
                    }
                    if set.language == .ja { LanguageBadge(language: .ja) }
                }
                .frame(height: lines.number)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 12).padding(.top, 16).padding(.bottom, 13)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([set.englishName, set.language == .ja ? "Japanese" : nil, String(set.released.prefix(4)), set.cardCount.map(cardCount),
                             have > 0 ? "\(have) of \(total) collected" : nil].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("set-\(set.id)")
    }
}

/// A set you have started: its logo and how far along you are.
struct SetProgressTile: View {
    let progress: SetProgress
    /// As in `SetTile`: room for this many lines of a name, so that all tiles of a shelf are equally tall.
    var nameLines = 1
    @Environment(AppModel.self) private var model
    var body: some View {
        NavigationLink(value: Route.set(progress.id)) {
            HStack(spacing: 14) {
                if model.hasLogo(progress.set) { SetLogo(set: progress.set, height: 52).frame(width: 88) }
                else if model.gates.isOpen(.setLogos), let symbol = model.catalog?.setSymbolURL(progress.id) {
                    LogoPicture(url: symbol, maxPixel: 160) { EmptyView() }.frame(width: 36, height: 36)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Lettering(progress.set.englishName, .card).reserving(nameLines, downTo: 0.75)
                    ProgressTrack(value: progress.fraction, height: 6)
                    Text("\(progress.have) of \(progress.total)").font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.quiet).fits(downTo: 0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .surface(padding: 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
    }
}
