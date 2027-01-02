import SwiftUI
import SwiftData

// Language → era → set → cards. A set is shown by its name and code; its official logo stands above them once CardCorpus has sent it.

// MARK: Logos

/// Where a set's or an era's logo is.
enum LogoState {
    case shown([UIImage])
    case coming          // on this iPhone, and there in a moment: its place is kept free
    case none            // not loaded, not allowed or never published: words stand in its place
    var isNone: Bool { if case .none = self { true } else { false } }
}

/// Lays something out with its logos, all of them or none. They are loaded from CardCorpus like a card's picture, with the same
/// permission, and are neither part of the app nor read from a pack.
struct WithLogos<Content: View>: View {
    let urls: [URL]
    var maxPixel: CGFloat = 480
    @ViewBuilder let content: (LogoState) -> Content
    @State private var logos: [UIImage] = []
    @State private var of: [URL] = []
    private struct Attempt: Hashable { let urls: [URL]; let round: Int }

    private var state: LogoState {
        if of == urls { return logos.isEmpty ? .none : .shown(logos) }
        return !urls.isEmpty && urls.allSatisfy { OnlinePictures.shared.here($0) != nil } ? .coming : .none
    }
    var body: some View {
        ZStack { content(state) }   // there even when it is empty, or nothing would ever be loaded
            .onAppear { atOnce() }
            .task(id: Attempt(urls: urls, round: PictureSupply.shared.round)) {
                if of == urls && !logos.isEmpty || atOnce() { return }
                var all: [UIImage] = []
                for u in urls { if let i = await ImageLoader.shared.picture(request(u)) { all.append(i) } else { break } }
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.25)) { logos = all.count == urls.count ? all : []; of = urls }
            }
    }
    private func request(_ u: URL) -> PictureRequest { PictureRequest(url: u, maxPixel: maxPixel) }
    @discardableResult private func atOnce() -> Bool {
        let there = urls.compactMap { ImageLoader.shared.ready(request($0)) }
        guard !urls.isEmpty, there.count == urls.count else { return false }
        if of != urls || logos.isEmpty { logos = there; of = urls }
        return true
    }
}

extension AppModel {
    func logos(_ set: CardSet) -> [URL] { catalog?.setLogoURL(set.id).map { [$0] } ?? [] }
    func logos(_ era: Era) -> [URL] { catalog?.eraLogoURLs(era.id) ?? [] }
}

/// One logo, or the two of twin sets one above the other.
struct LogoImages: View {
    let logos: [UIImage]
    var height: CGFloat
    var alignment: Alignment = .center
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(spacing: height * 0.09) {
            ForEach(logos.indices, id: \.self) { i in
                // Many official logos are solid black: on a dark surface a thin light edge keeps them readable.
                Image(uiImage: logos[i]).resizable().scaledToFit()
                    .shadow(color: .white.opacity(theme.isDark ? 0.9 : 0), radius: 0.9)
                    .shadow(color: .white.opacity(theme.isDark ? 0.6 : 0), radius: 0.9)
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment).frame(height: height).transition(.opacity).accessibilityHidden(true)
    }
}

/// A set's code on a small plate, where its logo would be.
struct CodeBadge: View {
    let code: String
    var size: CGFloat = 24
    @Environment(\.theme) private var theme
    var body: some View {
        Text(code).font(.system(size: size, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
            .padding(.horizontal, size * 0.55).padding(.vertical, size * 0.24)
            .background(theme.well, in: RoundedRectangle(cornerRadius: size * 0.4, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.4, style: .continuous).strokeBorder(theme.hairline, lineWidth: 1))
            .transition(.opacity).accessibilityHidden(true)
    }
}

extension CardSet {
    /// Its code, where the catalog has one.
    var plate: String? { code.flatMap { $0.isEmpty ? nil : $0 } }
}

/// A set's logo in a row or beside a card, or its code. Nothing where it has neither: its name stands next to it.
struct SetMark: View {
    let set: CardSet
    let height: CGFloat
    var alignment: Alignment = .center
    @Environment(AppModel.self) private var model
    var body: some View {
        WithLogos(urls: model.logos(set)) { state in
            switch state {
            case .shown(let l): LogoImages(logos: l, height: height, alignment: alignment)
            case .coming: Color.clear.frame(height: height)
            case .none: if let code = set.plate { CodeBadge(code: code, size: min(15, height * 0.42)).frame(maxWidth: .infinity, alignment: alignment) }
            }
        }
    }
}

// MARK: All eras

/// Every era of a language on one page, newest first.
struct ErasView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("browseLanguage") private var browse = ""
    @Environment(\.owned) private var owned
    private var language: CatalogLanguage { CatalogLanguage(rawValue: browse) ?? (model.scope == .ja ? .ja : .en) }

    var body: some View {
        let eras = Array((model.catalog?.eras(language) ?? []).reversed())   // newest first
        let started = model.catalog?.progress(owned, model.counting) ?? []
        let have = Dictionary(grouping: started, by: { $0.set.eraID ?? Era.otherID($0.set.language) }).mapValues { $0.reduce(0) { $0 + $1.cards } }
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
                let height: CGFloat = wide ? 96 : 66
                WithLogos(urls: model.logos(era), maxPixel: wide ? 760 : 480) { state in
                    // Without a logo the name takes its place and its own, so that a tile is as high either way.
                    VStack(spacing: wide ? 16 : 12) {
                        Group { if case .shown(let l) = state { LogoImages(logos: l, height: height) } else { Color.clear.frame(height: height) } }.padding(.horizontal, wide ? 24 : 0)
                        Lettering(era.title, .card).fits(downTo: 0.75).opacity(state.isNone ? 0 : 1)
                    }
                    .overlay { if state.isNone { Lettering(era.title, wide ? .title : .section).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.6).transition(.opacity) } }
                }
                .padding(.bottom, wide ? -14 : -10)   // the figures belong close to the name
                VStack(spacing: 2) {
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

/// Every set of an era: expansions first, then promos, decks, boxes and the rest.
struct EraView: View {
    let eraID: String
    @Environment(AppModel.self) private var model
    @AppStorage("setsNewestFirst") private var newestFirst = true
    @Environment(\.owned) private var owned

    var body: some View {
        if let catalog = model.catalog, let era = catalog.era(eraID) {
            let sets = catalog.sets(era: eraID)
            let progress = Dictionary(catalog.progress(owned, model.counting).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let groups = Dictionary(grouping: newestFirst ? sets.reversed() : sets) { SetGroup(type: $0.type) }
            PageColumn(light: catalog.eraCard(eraID).map { PageLight.card($0, catalog, height: 420) }, spacing: 30) {
                VStack(spacing: 14) {
                    WithLogos(urls: model.logos(era), maxPixel: 1000) { state in
                        switch state {
                        case .shown(let l): LogoImages(logos: l, height: 128).padding(.horizontal, 12).padding(.top, 10)
                        case .coming: Color.clear.frame(height: 128).padding(.top, 10)
                        case .none: EmptyView()
                        }
                    }
                    VStack(spacing: 3) {
                        Lettering(era.title, .title).fits(2, downTo: 0.7).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader).pageHeading()
                        if let native = era.subtitle { Text(native).font(.title3.weight(.medium)).foregroundStyle(.quiet) }
                        Text([era.language.label, era.years, plural(sets.count, "set")].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.quiet)
                    }
                    ProgressRow(title: "Versions collected", have: sets.reduce(0) { $0 + (progress[$1.id]?.have ?? 0) }, total: catalog.versionTotals(sets: sets.map(\.id), model.counting).values.reduce(0, +)).surface().padding(.top, 6)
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

/// A set as a tile: its logo or its code, then its name and size. With neither, the name takes their place. One set in four has a
/// name of three lines or more, like "2004 World Championships Deck: Blaziken Tech"; its tile gets higher, and the one beside it too.
struct SetTile: View {
    let set: CardSet
    /// Versions that count, once you have a card of it.
    var have = 0
    var total = 0
    var logoHeight: CGFloat = 78
    /// In a shelf, whose tiles are equally tall: room for this many lines of a name, and no more.
    var nameLines: Int? = nil
    var lines = CaptionLines()
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        NavigationLink(value: Route.set(set.id)) {
            VStack(spacing: 12) {
                WithLogos(urls: model.logos(set)) { state in
                    let alone = state.isNone && set.plate == nil
                    VStack(spacing: 12) {
                        mark(state).frame(height: logoHeight)
                        Lettering(alone ? "" : set.englishName, .card).reserving(nameLines ?? 2, upTo: nameLines ?? 4, downTo: nameLines == nil ? 0.85 : 0.7).multilineTextAlignment(.center)
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                    .overlay {   // the same height either way, so rows line up
                        if alone { Lettering(set.englishName, .row).multilineTextAlignment(.center).lineLimit(5).minimumScaleFactor(0.7).transition(.opacity) }
                    }
                }
                // How many cards it has or, once you have some of them, how far along you are: one line, so that the tiles are one height.
                HStack(spacing: 6) {
                    let year = String(set.released.prefix(4))
                    if total > 0 {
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
                             total > 0 ? "\(have) of \(plural(total, "version")) collected" : nil].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("set-\(set.id)")
    }

    @ViewBuilder private func mark(_ state: LogoState) -> some View {
        switch state {
        case .shown(let l): LogoImages(logos: l, height: logoHeight)
        case .coming: Color.clear
        case .none: if let code = set.plate { CodeBadge(code: code, size: logoHeight * 0.36) } else { Color.clear }
        }
    }
}
