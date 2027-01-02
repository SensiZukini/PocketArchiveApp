import SwiftUI
import SwiftData

enum Metrics { static let margin: CGFloat = 20 }

// MARK: Pages and their light

/// Light falling on the top of a page: the picture itself, far out of focus, or colors when there is no picture.
/// LightTone keeps the text on it readable.
struct PageLight: Equatable {
    var colors: [Color]
    var url: URL? = nil
    var height: CGFloat = 440

    @MainActor static func card(_ card: Card, _ catalog: CatalogStore, height: CGFloat = 520) -> PageLight {
        PageLight(colors: catalog.glow(of: card), url: card.imageExact ? catalog.imageURL(card.imageID) : nil, height: height)
    }
}

struct Backdrop: View {
    let light: PageLight
    @Environment(\.theme) private var theme
    @State private var shown: Shown?
    private let overscroll: CGFloat = 500   // pulled down past the top, the page keeps its color
    private struct Wanted: Hashable { let url: URL?; let tone: LightTone; let height: CGFloat }
    private struct Attempt: Hashable { let wanted: Wanted; let round: Int }
    private struct Shown { let of: Wanted; let image: UIImage }

    var body: some View {
        let total = light.height + overscroll, tone = theme.light, wanted = Wanted(url: light.url, tone: tone, height: total)
        ZStack {
            LinearGradient(colors: light.colors.map { $0.lit(tone) }, startPoint: .topLeading, endPoint: .bottomTrailing)
            if let shown { Image(uiImage: shown.image).resizable().id(shown.of).transition(.opacity) }   // already out of focus and in the right tone
        }
        .frame(height: total)
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: (overscroll + light.height * 0.28) / total),
                                     .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
        .padding(.top, -overscroll)
        .allowsHitTesting(false).accessibilityHidden(true)
        .task(id: Attempt(wanted: wanted, round: PictureSupply.shared.round)) {
            if let shown, shown.of == wanted { return }
            guard let url = light.url else { withAnimation { shown = nil }; return }
            let image = await ImageLoader.shared.light(at: url, tone: tone, height: total)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.45)) { shown = image.map { Shown(of: wanted, image: $0) } }
        }
        .animation(.easeInOut(duration: 0.45), value: light.colors)
    }
}

/// The scrolling page every screen is built on: one column, one margin, an optional light at the top.
struct PageColumn<Content: View>: View {
    var light: PageLight? = nil
    var spacing: CGFloat = 28
    /// What the page is about at the moment, such as the words in its search field. When that changes it starts at its top again,
    /// where the best answer is.
    var about = ""
    /// Whether one sees it go there.
    var glides = false
    @ViewBuilder let content: () -> Content
    @Environment(\.theme) private var theme
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: spacing) { content() }
                    .tint(theme.accent)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Metrics.margin).padding(.top, 8).padding(.bottom, 28)
                    .background(alignment: .top) { if let light, theme.glow > 0 { Backdrop(light: light) } }
                    .id(pageStart).pageWide()
            }
            .scrollDismissesKeyboard(.immediately)
            .startsOver(about, proxy, glides: glides)
        }
    }
}

/// The beginning of a page, for `ScrollViewProxy.scrollTo`.
let pageStart = "page-start"

extension View {
    /// Goes to the top of a page (`pageStart`), or of a list (its first row), when it is about something else.
    func startsOver(_ about: String, _ proxy: ScrollViewProxy, first: AnyHashable? = pageStart, glides: Bool = false) -> some View {
        onChange(of: about) {
            guard !about.isEmpty, let first else { return }
            withAnimation(glides ? .snappy : nil) { proxy.scrollTo(first, anchor: .top) }
        }
    }
}

/// The palette's paper behind a whole screen, and room for the floating tab bar under its content. Lists and forms drop
/// their gray so their rows sit on the paper too. Every tab root, pushed screen and sheet uses it.
struct ScreenBackground: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.barInset) private var barInset
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .safeAreaInset(edge: .bottom, spacing: 0) { if barInset > 0 { Color.clear.frame(height: barInset) } }
            .background(theme.paper.ignoresSafeArea())
            .background { BarKeeper.Finder().accessibilityHidden(true) }
    }
}
extension View { func screenBackground() -> some View { modifier(ScreenBackground()) } }

/// A NavigationStack whose root sits on the palette's paper (a stack draws its own opaque background, so the color
/// has to be set inside it). Used for sheets, which have no tab bar; the tab stacks get it from routeDestinations().
struct PaperNavigationStack<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.theme) private var theme
    var body: some View { NavigationStack { content().screenBackground() }.environment(\.barInset, 0).tint(theme.ink) }   // bar buttons look alike wherever the sheet was opened from
}

// MARK: Buttons

/// Everything that can be tapped and is not a labeled button gives a little under the finger.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.96
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? scale : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
    }
}
extension ButtonStyle where Self == PressableStyle { static var pressable: PressableStyle { PressableStyle() } }

struct PillStyle: ButtonStyle {
    enum Kind { case solid, soft }
    var kind: Kind = .solid
    var fills = true
    /// Less at the sides where several share a row.
    var inset: CGFloat = 18
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, inset)
            .frame(maxWidth: fills ? .infinity : nil, minHeight: 48)
            .foregroundStyle(kind == .solid ? theme.onInk : Color.primary)
            .background(kind == .solid ? AnyShapeStyle(theme.ink) : AnyShapeStyle(theme.well), in: ButtonShape())
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.snappy(duration: 0.18), value: configuration.isPressed)
            .contentShape(ButtonShape())
    }
}
/// What buttons and choices are cut from.
struct ButtonShape: Shape {
    func path(in rect: CGRect) -> Path { Path(roundedRect: rect, cornerRadius: 10, style: .continuous) }
}
extension ButtonStyle where Self == PillStyle {
    static var pill: PillStyle { PillStyle() }
    static var softPill: PillStyle { PillStyle(kind: .soft) }
}

/// A pill that opens a menu.
struct PillLabel: View {
    let title: String
    var soft = false
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        HStack(spacing: 5) { Text(title); Image(systemName: "chevron.up").imageScale(.small).accessibilityHidden(true) }
            .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
            .padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 48)
            .foregroundStyle(soft ? Color.primary : theme.onInk).background(soft ? theme.well : theme.ink, in: ButtonShape())
            .opacity(enabled ? 1 : 0.4).contentShape(ButtonShape())
    }
}

/// Round icon over a short label: the secondary actions under a card or a Pokémon.
struct QuickActionLabel: View {
    let title: String
    let symbol: String
    var on = false
    /// The main one of its row.
    var solid = false
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(spacing: 7) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).symbolVariant(on ? .fill : .none).accessibilityHidden(true)
                .foregroundStyle(solid ? theme.onInk : on ? theme.goldText : Color.primary)
                .frame(width: 50, height: 50).background(solid ? theme.ink : theme.surface, in: Circle())
                .overlay(Circle().strokeBorder(theme.hairline, lineWidth: 0.5))
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.primary).fits(downTo: 0.75)
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)   // up to four share a row; past this the names would shrink unevenly
        .frame(maxWidth: .infinity).contentShape(Rectangle())
    }
}

/// Minimum 44pt hit area for icon-only controls.
struct HitTarget: ViewModifier {
    func body(content: Content) -> some View { content.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle()) }
}
extension View { func hitTarget() -> some View { modifier(HitTarget()) } }

/// A page's one main action, always in reach at the bottom of the screen. What scrolls beneath it has faded out before it gets there.
struct ActionBar<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.theme) private var theme
    var body: some View {
        content
            .padding(.horizontal, Metrics.margin).padding(.vertical, 8).frame(maxWidth: .infinity)
            .background(theme.paper.ignoresSafeArea())
            .overlay(alignment: .top) {
                LinearGradient(colors: [theme.paper.opacity(0), theme.paper], startPoint: .top, endPoint: .bottom).frame(height: 16).offset(y: -16).allowsHitTesting(false)
            }
    }
}

// MARK: Naming a card

/// English first and largest; the Japanese printed name beneath. Used everywhere a card is named.
struct CardTitle: View {
    let card: Card
    var large = false
    var body: some View {
        VStack(alignment: .leading, spacing: large ? 3 : 1) {
            Lettering(card.title, large ? .hero : .card).fits(large ? 3 : 1, downTo: large ? 0.7 : 1)
            if let ja = card.subtitle {
                Text(ja).font(large ? .title3.weight(.medium) : .caption2).foregroundStyle(.quiet).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Marks Japanese cards. English is the unmarked case, so a mixed grid stays quiet.
struct LanguageBadge: View {
    let language: CatalogLanguage
    var body: some View {
        Text(language.short)
            .font(.system(size: 10, weight: .heavy))
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(Color.primary.opacity(0.09), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .accessibilityLabel(language.label)
    }
}

/// Gold seal on a card you have; a count when there is more than one copy.
struct OwnedSeal: View {
    let count: Int
    var size: CGFloat = 22
    @Environment(\.theme) private var theme
    var body: some View {
        Group {
            if count > 1 { Text("×\(count)").font(.system(size: size * 0.55, weight: .heavy, design: .rounded)).padding(.horizontal, size * 0.32) }
            else { Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .black)) }
        }
        .foregroundStyle(Color(hex: "2A1C00"))
        .frame(minWidth: size, minHeight: size)
        .background(theme.gold, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.paper, lineWidth: 2).padding(-2))
        .fixedSize()
        .accessibilityLabel(count > 1 ? "\(count) in collection" : "In collection")
    }
}

/// Owned / Need / Wanted / Empty / Locked: always icon + text, never color alone.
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

// MARK: Card tiles and grids

/// The mark of a version you don't have: an open circle that shows on light and on dark pictures. It is solid, because it lies half on
/// the picture and half on the page.
struct MissingSeal: View {
    var size: CGFloat = 22
    var unclear = false
    @Environment(\.theme) private var theme
    var body: some View {
        Circle().fill(Color(hex: "3B3A42"))
            .overlay(Circle().strokeBorder(.white.opacity(0.88), lineWidth: max(1, size * 0.075)))
            .overlay { if unclear { Text("?").font(.system(size: size * 0.62, weight: .heavy, design: .rounded)).foregroundStyle(.white) } }
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(theme.paper, lineWidth: max(1, size * 0.09)).padding(-max(1, size * 0.09)))
            .accessibilityLabel(unclear ? "Version not chosen" : "Not in collection")
    }
}

/// One mark for every version of a card that counts, in the order of its version picker. They stand at the lower right of its picture,
/// and however many there are, none is left out.
struct VersionSeals: View {
    let marks: [VersionMark]
    @Environment(\.theme) private var theme
    var body: some View {
        GeometryReader { g in
            let plan = BubblePlan(count: marks.count, width: g.size.width)
            VStack(alignment: .trailing, spacing: plan.gap) {
                ForEach(0..<plan.rows, id: \.self) { r in
                    HStack(spacing: plan.gap) { ForEach(plan.row(r, of: marks.count), id: \.self) { seal(marks[$0], plan) } }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        }
        .accessibilityHidden(true)   // the tile says it in words
    }
    @ViewBuilder private func seal(_ m: VersionMark, _ plan: BubblePlan) -> some View {
        if m == .owned {
            Image(systemName: "checkmark").font(.system(size: plan.size * 0.5, weight: .black)).foregroundStyle(Color(hex: "2A1C00"))
                .frame(width: plan.size, height: plan.size).background(theme.gold, in: Circle())
                .overlay(Circle().strokeBorder(theme.paper, lineWidth: plan.rim).padding(-plan.rim))
        } else { MissingSeal(size: plan.size, unclear: m == .unclear) }
    }
}

/// The card, then its name and number. It looks the same whether you own it or not; its marks say which versions you have.
struct CardTile: View {
    let entry: CardEntry
    /// What you have of it. Without it, the tile says nothing about your collection.
    var standing: CardStanding? = nil
    /// How many copies of the card there are in what the page shows.
    var copies = 0
    var showsName = true
    var maxPixel: CGFloat = 420
    var lines = CaptionLines()
    @Environment(\.theme) private var theme

    /// What stands under the picture. A name that is too long for one line takes another, and so does a version's.
    static func caption(_ entry: CardEntry, named: Bool, _ lines: CaptionLines) -> WallPlan.Caption {
        let card = entry.card, foot = 1 + lines.number + (entry.pictured == nil ? 0 : 1 + lines.second)
        var all = named ? lines.caption(7 + lines.name + (card.subtitle == nil ? 0 : 1 + lines.second) + foot, name: card.title) : .init(height: 4 + foot)
        if let label = entry.label { lines.add(label, to: &all) }
        return all
    }

    var body: some View {
        let card = entry.card
        VStack(alignment: .leading, spacing: showsName ? 7 : 5) {
            CardPicture(card: card, imageID: entry.version?.imageID, maxPixel: maxPixel)
                .shadow(color: theme.shadow, radius: 5, y: 3)
                .overlay { seals.offset(x: 5, y: 5) }
            VStack(alignment: .leading, spacing: 1) {
                if showsName {
                    Lettering(card.title, .card).fits(CaptionLines.most, downTo: 0.8).frame(minHeight: lines.name, alignment: .top)
                    if let second = card.subtitle { Text(second).font(.caption2).foregroundStyle(.quiet).lineLimit(1).frame(height: lines.second) }
                }
                if let label = entry.label {
                    Text(label).font(.system(size: lines.secondSize, weight: .semibold)).foregroundStyle(entry.version == nil ? AnyShapeStyle(.quiet) : AnyShapeStyle(.primary))
                        .fits(CaptionLines.most, downTo: 0.85).frame(minHeight: lines.second, alignment: .top)
                }
                HStack(spacing: 4) {
                    if let r = card.rarity { RarityMark(rarity: r) }
                    Text(card.number ?? "").font(.caption2.monospacedDigit()).foregroundStyle(.quiet).lineLimit(1)
                    Spacer(minLength: 0)
                    if let more { Text("×\(more)").font(.caption2.weight(.bold).monospacedDigit()).lineLimit(1).fixedSize() }
                    if card.language == .ja && showsName { LanguageBadge(language: .ja) }
                }
                .frame(height: lines.number)
                if let p = entry.pictured { Text("Picture: \(p)").font(.caption2).foregroundStyle(.quiet).fits(downTo: 0.8).frame(height: lines.second) }
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(words)
        .accessibilityIdentifier("card-\(entry.id)")
    }

    /// How many copies there are, if the marks don't say so already: one of each of two versions are no doubles.
    private var more: Int? { entry.version == nil && copies > max(1, standing?.have ?? 1) ? copies : nil }

    /// Copies of the version this tile stands for.
    private var own: Int { entry.version.flatMap { v in standing.flatMap { s in s.versions.firstIndex { $0.id == v.id }.map { s.copies[$0] } } } ?? 0 }

    @ViewBuilder private var seals: some View {
        if let standing {
            if entry.version == nil { if !standing.marks.isEmpty { VersionSeals(marks: standing.marks) } }
            else if own > 1 { OwnedSeal(count: own).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing) }
            else { VersionSeals(marks: [own > 0 ? .owned : .missing]) }
        }
    }

    private var words: String {
        let c = entry.card
        var all = [c.title, c.subtitle, c.number, c.rarity, c.language.label]
        if let v = entry.version {
            all += [v.name, standing == nil ? nil : own > 1 ? "In collection, \(own) copies" : own == 1 ? "In collection" : "Not in collection", entry.pictured.map { "Picture: \($0)" }]
        } else {
            all += [standing?.words, more.map { plural($0, "copy", "copies") }]
        }
        return all.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// A tile that opens the card, or the version it stands for; on iOS 18 and later the page grows out of it.
struct CardButton: View {
    let entry: CardEntry
    var standing: CardStanding? = nil
    var copies = 0
    var showsName = true
    var maxPixel: CGFloat = 420
    var body: some View {
        NavigationLink(value: entry.version.map { Route.version($0.cardID, $0.variantID) } ?? .card(entry.card.id)) {
            CardTile(entry: entry, standing: standing, copies: copies, showsName: showsName, maxPixel: maxPixel).modifier(CardZoomSource(id: entry.id))
        }
        .buttonStyle(.pressable)
    }
}

struct CardZoomSource: ViewModifier {
    let id: String
    @Environment(\.cardNamespace) private var ns
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *), let ns { content.matchedTransitionSource(id: id, in: ns) } else { content }
    }
}
struct CardZoomTarget: ViewModifier {
    let id: String
    let ns: Namespace.ID
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) { content.navigationTransition(.zoom(sourceID: id, in: ns)) } else { content }
    }
}

/// Whether something is among the chosen ones, where several can be.
struct PickMark: View {
    let on: Bool
    @Environment(\.theme) private var theme
    var body: some View {
        Image(systemName: on ? "checkmark" : "circle").font(.system(size: 13, weight: .heavy)).foregroundStyle(on ? theme.onInk : .clear)
            .frame(width: 26, height: 26).background(on ? AnyShapeStyle(theme.ink) : AnyShapeStyle(.black.opacity(0.28)), in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 1.5)).accessibilityHidden(true)
    }
}

/// Every grid of catalog cards. Knows what you own.
struct CardGrid: View {
    let entries: [CardEntry]
    /// While cards are chosen instead of opened: whether one is, and what a tap on it does.
    var picks: (on: (Card) -> Bool, tap: (Card) -> Void)?
    /// Copies by card in what the page shows, if that isn't the whole collection. Which versions you have is always said of all of it.
    var copies: [String: Int]?
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.collected) private var collected
    private var lines = CaptionLines()
    @State private var plan = LastAnswer<Question, WallPlan>()

    private struct Question: Equatable { let entries: [CardEntry], columns: Int, density: Density, sizes: [CGFloat] }

    init(entries: [CardEntry]) { self.entries = entries }
    init(cards: [Card], picks: (on: (Card) -> Bool, tap: (Card) -> Void)? = nil, copies: [String: Int]? = nil) {
        entries = cards.map { CardEntry(card: $0) }; self.picks = picks; self.copies = copies
    }

    var body: some View {
        let density = theme.density, columns = typeSize.isAccessibilitySize ? max(1, density.columns - 1) : density.columns
        let mine = collected, count = copies ?? mine.owned.copies, pixels: CGFloat = density == .large ? 620 : 420
        let asked = Question(entries: entries, columns: columns, density: density, sizes: lines.sizes)
        Wall(items: entries, plan: plan.to(asked) {
            mine.catalog?.learnVersions(of: entries.map(\.card.id))   // all at once, before each tile asks for its own
            return .grid(entries.map { CardTile.caption($0, named: density.showsNames, lines) }, columns: columns, shape: 63.0 / 88, gap: density.spacing, between: density.spacing + 6)
        }) { e in
            let standing = mine.standing(e.card.id), n = count[e.card.id] ?? 0
            if let picks {
                let on = picks.on(e.card)
                Button { picks.tap(e.card) } label: {
                    CardTile(entry: e, standing: standing, copies: n, showsName: density.showsNames, maxPixel: pixels)
                        .opacity(on ? 1 : 0.62).overlay(alignment: .topLeading) { PickMark(on: on).padding(6) }
                }
                .buttonStyle(.pressable).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("card-\(e.id)")
            } else {
                CardButton(entry: e, standing: standing, copies: n, showsName: density.showsNames, maxPixel: pixels)
            }
        }
        .animation(.snappy, value: density)
    }
}

/// Full-width row that scrolls sideways, running off both edges of the page.
struct Carousel<Content: View>: View {
    var spacing: CGFloat = 14
    /// For a few tiles that differ in height: the shelf is as high as the tallest from the start. Otherwise it only knows the tiles on
    /// the screen, and would push the page about while it is being moved.
    var uneven = false
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            if uneven { HStack(alignment: .top, spacing: spacing) { content() }.scrollTargetLayout() }
            else { LazyHStack(alignment: .top, spacing: spacing) { content() }.scrollTargetLayout() }
        }
        .contentMargins(.horizontal, Metrics.margin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollClipDisabled()
        .padding(.horizontal, -Metrics.margin)
    }
}

/// A hand of up to three cards. Illustrates a group: a set, a list, the wishlist.
struct CardFan: View {
    let cards: [Card]
    var width: CGFloat = 78
    /// The cards are the ones to show, the most important one first: that one lies in the middle, on top.
    var ranked = false
    @Environment(\.theme) private var theme
    private var ordered: [Card] { cards.count > 2 ? [cards[1], cards[0], cards[2]] : cards }
    var body: some View {
        let hand = ranked ? ordered : cards.faces(), size: (wide: CGFloat, high: CGFloat, low: CGFloat) = hand.count > 2 ? (2.36, 1.57, 0.063) : hand.count == 2 ? (1.69, 1.49, 0.028) : (1, 1.4, 0)
        ZStack {
            ForEach(Array(hand.enumerated()), id: \.element.id) { i, c in
                let k = Double(i) - Double(hand.count - 1) / 2
                CardPicture(card: c, maxPixel: 260).frame(width: width)
                    .shadow(color: theme.shadow, radius: 5, y: 3)
                    .rotationEffect(.degrees(k * 11), anchor: .bottom)
                    .offset(x: k * width * 0.42, y: abs(k) * width * 0.05)
                    .zIndex(-abs(k))
            }
        }
        .offset(y: -width * size.low)
        .frame(width: width * size.wide, height: width * size.high)   // as large as the turned cards really are, so that nothing sticks out
        .accessibilityHidden(true)
    }
}

/// Three empty pockets: the picture for every "nothing here yet".
struct PocketFan: View {
    var symbol: String
    var width: CGFloat = 74
    @Environment(\.theme) private var theme
    var body: some View {
        ZStack {
            ForEach([-1.0, 1.0, 0.0], id: \.self) { k in
                CardShape().fill(theme.surface)
                    .overlay(CardShape(inset: 1).strokeBorder(theme.accent.opacity(k == 0 ? 0.9 : 0.35), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                    .frame(width: width, height: width * 88 / 63)
                    .rotationEffect(.degrees(k * 11), anchor: .bottom)
                    .offset(x: k * width * 0.42, y: abs(k) * 4)
            }
            Image(systemName: symbol).font(.system(size: 24, weight: .semibold)).foregroundStyle(theme.accent)
        }
        .frame(width: width * 2.36, height: width * 1.57)
        .accessibilityHidden(true)
    }
}

// MARK: Panels and rows

/// The one container: a plain sheet laid on the paper.
struct Surface: ViewModifier {
    @Environment(\.theme) private var theme
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content.padding(padding)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
    }
}
extension View { func surface(padding: CGFloat = 16) -> some View { modifier(Surface(padding: padding)) } }

/// Rows in one panel, separated by hairlines.
struct RowPanel<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(spacing: 0) { content() }
            .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
    }
}

/// Icon, title, optional detail and value. The body of a navigation row inside a RowPanel.
struct RowLabel: View {
    let title: String
    var detail: String? = nil
    var symbol: String? = nil
    var value: String? = nil
    var chevron = true
    /// Of several to choose from, the one that counts.
    var chosen = false
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 13) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 18)).foregroundStyle(.quiet).frame(width: 34, height: 34).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium)).foregroundStyle(.primary)
                if let detail { Text(detail).font(.footnote).foregroundStyle(.quiet).multilineTextAlignment(.leading) }
            }
            Spacer(minLength: 8)
            if let value { Text(value).font(.subheadline.monospacedDigit()).foregroundStyle(.quiet) }
            if chosen { Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(theme.accent) }
            else if chevron { Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary) }
        }
        .padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}
struct RowDivider: View {
    var inset: CGFloat = 63
    @Environment(\.theme) private var theme
    var body: some View { Rectangle().fill(theme.hairline).frame(height: 0.5).padding(.leading, inset) }
}

/// A symbol and a name: a place to go to, or one of a few choices.
struct SymbolTile: View {
    let title: String
    let symbol: String
    /// The one that is chosen.
    var chosen = false
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 17)).foregroundStyle(chosen ? AnyShapeStyle(theme.accent) : AnyShapeStyle(.quiet)).frame(width: 26).accessibilityHidden(true)
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).fits(2, downTo: 0.8).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity).surface(padding: 11)
        .overlay { if chosen { RoundedRectangle(cornerRadius: theme.radius, style: .continuous).strokeBorder(theme.accent, lineWidth: 2.5) } }
        .contentShape(Rectangle())
    }
}

/// Tiles two by two, those of a row equally tall. An odd one at the end takes the whole width, and with very large text each one does.
struct TilePairs<Item: Identifiable, Tile: View>: View {
    let items: [Item]
    @ViewBuilder let tile: (Item) -> Tile
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let across = typeSize.isAccessibilitySize ? 1 : 2
        VStack(spacing: 10) {
            ForEach(Array(stride(from: 0, to: items.count, by: across)), id: \.self) { i in
                HStack(spacing: 10) { ForEach(items[i..<min(i + across, items.count)]) { tile($0).frame(maxHeight: .infinity) } }
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Where something gets its name.
struct NameField: View {
    let prompt: String
    @Binding var text: String
    /// On a panel, where its usual color would not stand out.
    var onPanel = false
    @Environment(\.theme) private var theme
    var body: some View {
        TextField(prompt, text: $text).font(.body.weight(.medium)).submitLabel(.done)
            .padding(.horizontal, 14).frame(minHeight: 46).background(onPanel ? theme.well : theme.surface, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

/// A price that is taken over with every digit. The number pad has no return key, and a price that only counted once the field is left
/// could get lost on the way.
struct PriceField: View {
    let prompt: String
    @Binding var price: Double?
    /// Whether the keyboard is writing here. The page says so, because it is also the page that puts the keyboard away.
    let typing: Bool
    @State private var text: String

    init(prompt: String, price: Binding<Double?>, typing: Bool) {
        self.prompt = prompt; _price = price; self.typing = typing
        _text = State(initialValue: Money.written(price.wrappedValue))
    }
    var body: some View {
        TextField(prompt, text: $text).keyboardType(.decimalPad)
            .onChange(of: text) { if typing { price = Money.typed(text) } }
            .onChange(of: price) { if !typing { text = Money.written(price) } }
            .onChange(of: typing) {
                if !typing { text = Money.written(price) }   // what was understood
                else if text != Money.written(price) { price = Money.typed(text) }   // a digit that came before the page knew
            }
    }
}

/// Two or three figures side by side.
struct StatRow: View {
    struct Item: Identifiable { let value: String; let label: String; var id: String { label } }
    let items: [Item]
    init(_ items: [(String, String)]) { self.items = items.map { Item(value: $0.0, label: $0.1) } }
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(items) { i in
                VStack(alignment: .leading, spacing: 1) {
                    Text(i.value).font(.number).monospacedDigit().fits(downTo: 0.55)
                    Text(i.label).font(.footnote).foregroundStyle(.quiet).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct SectionHeader<Trailing: View>: View {
    let title: String
    var subtitle: String?
    let trailing: Trailing
    @Environment(\.dynamicTypeSize) private var typeSize
    init(title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> Trailing) { self.title = title; self.subtitle = subtitle; self.trailing = trailing() }
    var body: some View {
        if typeSize.isAccessibilitySize {   // a long title next to a button would stand in a column of single words
            ViewThatFits(in: .horizontal) { beside; VStack(alignment: .leading, spacing: 4) { heading; trailing } }
        } else { beside }
    }
    private var beside: some View { HStack(alignment: .firstTextBaseline) { heading; trailing } }
    private var heading: some View {
        VStack(alignment: .leading, spacing: 2) {
            Lettering(title, .section)
            if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
}
extension SectionHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) { self.init(title: title, subtitle: subtitle) { EmptyView() } }
}

/// Small print: sources, caveats, how something is counted.
struct Note: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.footnote).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true) }
}

/// Which card it is, on one line: its set's code, or name, and its number. The number is never cut off.
struct SetAndNumber: View {
    let card: Card
    /// Its name isn't told yet, and this must not tell it either.
    var secret = false
    @Environment(AppModel.self) private var model
    var body: some View {
        let mark = secret ? model.catalog?.secretMark(card) : model.catalog?.setMark(card.setID)
        HStack(spacing: 0) {
            if let mark { Text(mark).lineLimit(1) }
            if let n = card.number { Text(mark == nil ? n : " · \(n)").monospacedDigit().lineLimit(1).fixedSize() }
        }
    }
}

/// What the app is and whom it doesn't belong to. The owner's exact words: at the foot of the five main pages, in Settings and in About.
struct FanNotice: View {
    static let text = "Pocket Archive is an unofficial, fan-made collection tracker and is not produced, endorsed, supported, or affiliated with Nintendo, Game Freak, Creatures Inc., or The Pokémon Company International. All card names, characters, and imagery are trademarks and copyrights of their respective owners."
    var body: some View {
        Text(Self.text).font(.caption).foregroundStyle(.quiet).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity).padding(.horizontal, 8).padding(.top, 4).accessibilityIdentifier("fan-notice")
    }
}

/// Long text shows its first lines and opens on tap.
struct ExpandableText: View {
    let text: String
    var lines = 3
    @State private var open = false
    var body: some View {
        Button { withAnimation(.snappy) { open.toggle() } } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(text).font(.callout).foregroundStyle(.quiet).multilineTextAlignment(.leading).lineLimit(open ? nil : lines)
                Text(open ? "Show less" : "Read more").font(.footnote.weight(.semibold)).foregroundStyle(.tint)
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: Progress

/// Gold fill in a recessed track.
struct ProgressTrack: View {
    let value: Double
    var height: CGFloat = 8
    @Environment(\.theme) private var theme
    var body: some View {
        GeometryReader { g in
            Capsule().fill(theme.well)
                .overlay(alignment: .leading) {
                    if value > 0 {
                        // While something is missing, there is a gap to be seen, however small it is.
                        Capsule().fill(theme.gold).frame(width: max(height, value < 1 ? min(g.size.width * value, g.size.width - max(3, height * 0.6)) : g.size.width))
                    }
                }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

/// Horizontal progress with count; used by set, master set and statistics screens.
struct ProgressRow: View {
    let title: String
    let have: Int
    let total: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.subheadline.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                Spacer()
                Text("\(have)").font(.subheadline.weight(.bold).monospacedDigit()) + Text(" of \(total)").font(.footnote.monospacedDigit()).foregroundStyle(.quiet)
            }
            ProgressTrack(value: Double(have) / Double(max(total, 1)))
        }
        .accessibilityElement(children: .combine)
    }
}

struct ProgressRing: View {
    let value: Double
    var size: CGFloat = 40
    var line: CGFloat = 5
    @Environment(\.theme) private var theme
    var body: some View {
        ZStack {
            Circle().stroke(theme.well, lineWidth: line)
            Circle().trim(from: 0, to: Self.arc(value, size: size, line: line)).stroke(theme.gold, style: StrokeStyle(lineWidth: line, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        .padding(line / 2).frame(width: size, height: size)
        .accessibilityHidden(true)
    }
    /// How much of the ring is gold. Its round ends would close the last bit of it: as long as something is missing, a gap stays open.
    static func arc(_ value: Double, size: CGFloat, line: CGFloat) -> Double {
        value >= 1 ? 1 : value <= 0 ? 0 : min(max(0.02, value), 1 - line * 1.8 / (.pi * (size - line)))
    }
}

// MARK: Choosing and filtering

struct Segment<T: Hashable>: Identifiable {
    let value: T
    let title: String
    var id: T { value }
}

/// Every either/or choice on a page: a recessed bar with one solid segment that slides. Its names stay on one line and only grow as far
/// as they fit; at the largest text sizes, holding a finger on one shows it large, as in Apple's own bars.
struct SegmentBar<T: Hashable>: View {
    @Binding var selection: T
    let segments: [Segment<T>]
    @Environment(\.theme) private var theme
    @Namespace private var ns
    var body: some View {
        HStack(spacing: 2) {
            ForEach(segments) { s in
                let on = s.value == selection
                Button { withAnimation(.snappy(duration: 0.24)) { selection = s.value } } label: {
                    Text(s.title).font(.subheadline.weight(on ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.7)
                        .foregroundStyle(on ? theme.onInk : Color.primary.opacity(0.8))
                        .padding(.horizontal, segments.count > 3 ? 3 : 6).frame(maxWidth: .infinity, minHeight: 38)
                        .background { if on { Capsule().fill(theme.ink).matchedGeometryEffect(id: "on", in: ns) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityShowsLargeContentViewer { Text(s.title) }
            }
        }
        .padding(3).background(theme.well, in: Capsule())
        .dynamicTypeSize(...(segments.count > 3 ? DynamicTypeSize.xxLarge : .accessibility1))   // past this the longest names would shrink, and no two would be alike
        .sensoryFeedback(.selection, trigger: selection)
    }
}

struct Chip: View {
    let title: String
    var symbol: String? = nil
    var energy: Energy? = nil
    var selected = false
    /// On a panel, where its usual color would not stand out.
    var onPanel = false
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 6) {
            if let energy { EnergyOrb(energy: energy, size: 20).padding(.leading, -5) }
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            Text(title).lineLimit(1)
        }
        .font(.subheadline.weight(selected ? .semibold : .medium))
        .padding(.horizontal, 12).frame(minHeight: 38)
        .background(selected ? theme.ink : onPanel ? theme.well : theme.surface, in: ButtonShape())
        .foregroundStyle(selected ? theme.onInk : Color.primary)
        .contentShape(ButtonShape())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// A search field inside a page, for what is on that page.
struct SearchField: View {
    @Binding var text: String
    let prompt: String
    /// For a page that opens or closes the keyboard itself.
    var focus: FocusState<Bool>.Binding? = nil
    @FocusState private var own: Bool
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.subheadline.weight(.semibold)).foregroundStyle(.quiet).accessibilityHidden(true)
            TextField(prompt, text: $text, prompt: Text(prompt).foregroundStyle(Color.primary.opacity(0.7))).focused(focus ?? $own).submitLabel(.search).autocorrectionDisabled().frame(minHeight: 44)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.quiet).hitTarget() }.buttonStyle(.plain).accessibilityLabel("Clear")
            }
        }
        .padding(.leading, 16).padding(.trailing, text.isEmpty ? 16 : 2)
        .background(theme.surface, in: Capsule()).contentShape(Capsule())
        .onTapGesture { (focus ?? $own).wrappedValue = true }
    }
}

/// The closed state of a menu: what is chosen now.
struct MenuPill: View {
    let title: String
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 5) {
            Text(title).lineLimit(1)
            Image(systemName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(.quiet)
        }
        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary)   // in a Menu, `.primary` would be the accent, which is hard to read on a page's light
        .padding(.horizontal, 14).frame(minHeight: 44)
        .background(theme.well, in: ButtonShape()).contentShape(ButtonShape())
    }
}

/// A row that opens a menu to choose from. In a form, Apple's own row stays as wide as its first choice was and cuts a longer one
/// ("Modera…y played"), also when it is made anew. So the words are drawn here, and the menu lies over the row without any words of its own.
struct MenuRow<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(name: String, value: Value)]
    init(_ title: String, _ selection: Binding<Value>, _ options: [(name: String, value: Value)]) { self.title = title; _selection = selection; self.options = options }
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        let chosen = options.first { $0.value == selection }?.name ?? "Choose"
        let large = type.isAccessibilitySize
        let row = large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        row {
            Text(title)
            HStack(spacing: 5) {
                Text(chosen).multilineTextAlignment(large ? .leading : .trailing)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .foregroundStyle(theme.accent)
            .frame(maxWidth: .infinity, alignment: large ? .leading : .trailing)
        }
        .accessibilityHidden(true)
        .overlay {
            Menu {
                Picker(title, selection: $selection) { ForEach(options, id: \.value) { Text($0.name).tag($0.value) } }
            } label: { Rectangle().fill(.clear).contentShape(Rectangle()) }
            .accessibilityLabel(title).accessibilityValue(chosen)
            .padding(.vertical, -12).padding(.horizontal, -8)   // as tall as a finger, into the row's own margins
        }
    }
}

/// English, Japanese or both, for the whole app. A pill, so it can share a line with a page's own filter.
struct ScopePicker: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        Menu {
            Picker("Language", selection: $model.scope) {
                Text("English").tag(LanguageScope.en)
                Text("Japanese").tag(LanguageScope.ja)
                Text("English and Japanese").tag(LanguageScope.both)
            }
        } label: { MenuPill(title: model.scope.label) }
        .accessibilityLabel("Language: \(model.scope.label)")
        .accessibilityIdentifier("scope-picker")
    }
}

/// How large cards are, everywhere in the app.
struct CardSizeChoice: View {
    @AppStorage("density") private var density = Density.regular.rawValue
    var body: some View { Picker("Card size", selection: $density) { ForEach(Density.allCases) { Label($0.title, systemImage: $0.symbol).tag($0.rawValue) } } }
}

/// Card size, in the navigation bar of every page with a card grid.
struct GridMenu: View {
    @AppStorage("density") private var density = Density.regular.rawValue
    var body: some View {
        Menu {
            CardSizeChoice()
        } label: { Image(systemName: (Density(rawValue: density) ?? .regular).symbol) }
        .accessibilityLabel("Card size").accessibilityIdentifier("grid-menu")
    }
}

/// The body of a page that is a set of cards: filter, language, grid, and a way out when the filter leaves nothing.
struct FilteredCards: View {
    let cards: [Card]
    var scoped = true
    @State private var filter = OwnershipFilter.all
    @State private var last = LastAnswer<Question, (entries: [CardEntry], tally: Tally)>()
    @Environment(\.collected) private var collected
    @Environment(\.dynamicTypeSize) private var typeSize
    private struct Question: Equatable { let cards: [Card], collected: Collected, filter: OwnershipFilter }

    var body: some View {
        let (shown, tally) = last.to(Question(cards: cards, collected: collected, filter: filter)) { collected.look(at: cards, for: filter) }
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    SegmentBar(selection: $filter, segments: OwnershipFilter.allCases.map { Segment(value: $0, title: $0.title) })
                    if scoped { ScopePicker() }
                }
                if !cards.isEmpty { line(shown, tally) }
            }
            if tally.loose > 0 {
                NavigationLink(value: Screen.quality) {
                    RowLabel(title: "\(plural(tally.loose, "copy", "copies")) here without a version", detail: "They count once you choose which version you own.", symbol: "questionmark").surface(padding: 0)
                }
                .buttonStyle(.pressable).accessibilityIdentifier("loose-copies")
            }
            if cards.isEmpty {
                EmptyStateView(symbol: "rectangle.portrait.fill", title: "No cards here", message: "The catalog has none in the chosen language.")
            } else if tally.total == 0 {
                EmptyStateView(symbol: "line.3.horizontal.decrease", title: "Nothing here counts", message: "You left out every kind of version these cards come in. “What counts” brings them back.")
            } else if shown.isEmpty {
                switch filter {
                case .need: EmptyStateView(symbol: "checkmark", title: "You have them all", message: "Every version of every card on this page is in your collection.", action: "Show all cards") { filter = .all }
                case .dupes: EmptyStateView(symbol: "square.on.square.fill", title: "No doubles", message: "Versions you own more than one copy of show up here.", action: "Show all cards") { filter = .all }
                default: EmptyStateView(symbol: "square.stack.fill", title: "None of these yet", message: "Open a card and add the version you own. It shows up here.", action: "Show all cards") { filter = .all }
                }
            } else {
                CardGrid(entries: shown)
            }
        }
    }

    /// What is shown, what isn't counted, and the way to change that.
    private func line(_ shown: [CardEntry], _ tally: Tally) -> some View {
        // Large letters need the whole width.
        let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return row {
            Text([Collected.summary(filter, shown, tally), tally.leftOut > 0 ? "\(plural(tally.leftOut, "version")) left out" : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.footnote.monospacedDigit()).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("cards-summary")
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            NavigationLink(value: Screen.counting) {
                Label("What counts", systemImage: "line.3.horizontal.decrease").font(.footnote.weight(.semibold)).foregroundStyle(Color.primary).lineLimit(1).fixedSize()
                    .frame(minHeight: 36).contentShape(Rectangle())
            }
            .buttonStyle(.pressable).accessibilityIdentifier("what-counts")
        }
        .padding(.horizontal, 2)
    }
}

/// Keeps the last answer, so that a page drawn again for another reason, such as typing in its search field, doesn't work it
/// out anew.
final class LastAnswer<Question: Equatable, Answer> {
    private var last: (question: Question, answer: Answer)?
    func to(_ question: Question, _ work: () -> Answer) -> Answer {
        if let last, last.question == question { return last.answer }
        let answer = work()
        last = (question, answer)
        return answer
    }
}

// MARK: Empty states and notices

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String
    var action: String? = nil
    var perform: (() -> Void)? = nil
    var body: some View {
        VStack(spacing: 0) {
            PocketFan(symbol: symbol).padding(.bottom, 20)
            VStack(spacing: 6) {
                Lettering(title, .section).multilineTextAlignment(.center)
                if !message.isEmpty { Text(message).font(.callout).foregroundStyle(.quiet).multilineTextAlignment(.center) }
            }
            .accessibilityElement(children: .combine)
            if let action, let perform { Button(action, action: perform).buttonStyle(PillStyle(fills: false)).padding(.top, 20) }
        }
        .padding(.horizontal, 24).padding(.vertical, 36).frame(maxWidth: .infinity)
    }
}

/// Something that was just done with cards: what it is, and the way to it or back.
struct Made: Equatable {
    let id = UUID()
    let text: String
    var binder: Binder? = nil
    var list: UserList? = nil
    /// Takes it back.
    var undo: (() -> Void)? = nil
    /// Whether a tap does more than put it away.
    var leads: Bool { undo != nil || binder != nil || list != nil }
    static func == (a: Made, b: Made) -> Bool { a.id == b.id }
}

/// Tells what was made, above the bottom bar, so it is seen wherever on the page you are. It leaves by itself after a while, but
/// not while VoiceOver is on.
struct MadeBar: View {
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    var body: some View {
        if let made = app.made {
            Button { open(made) } label: {
                HStack(spacing: 11) {
                    Image(systemName: "checkmark.circle.fill").font(.title3).accessibilityHidden(true)
                    Text(made.text).font(.subheadline.weight(.semibold)).lineLimit(3).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    if made.leads {
                        Text(made.undo == nil ? "Open" : "Undo").font(.subheadline.weight(.bold)).padding(.horizontal, 15).frame(minHeight: 36).background(theme.onInk.opacity(0.2), in: Capsule())
                    }
                }
                .foregroundStyle(theme.onInk)
                .padding(.leading, 16).padding(.trailing, 9).padding(.vertical, 9).frame(minHeight: 54)
                .background(theme.ink, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: .black.opacity(0.22), radius: 12, y: 5)
            }
            .buttonStyle(.pressable)
            .highPriorityGesture(DragGesture(minimumDistance: 14).onEnded { if $0.translation.height > 0 { app.made = nil } })
            .accessibilityAction(named: "Dismiss") { app.made = nil }
            .accessibilityIdentifier(made.undo != nil ? "undo-made" : made.binder != nil ? "open-made-binder" : made.list != nil ? "open-made-list" : "made")
            .padding(.horizontal, Metrics.margin)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: made.id) {
                AccessibilityNotification.Announcement(made.text).post()
                try? await Task.sleep(for: stay(made))
                if !Task.isCancelled && !UIAccessibility.isVoiceOverRunning && app.made?.id == made.id { app.made = nil }
            }
        }
    }
    private func stay(_ m: Made) -> Duration {
        #if DEBUG
        if m.leads && app.launch.patient { return .seconds(60) }
        #endif
        return .seconds(8)
    }
    private func open(_ m: Made) {
        app.made = nil
        if let undo = m.undo { withAnimation(.snappy) { undo() } } else if let b = m.binder { app.open(b) } else if let l = m.list { app.open(l) }
    }
}

struct FixtureBanner: View {
    var body: some View {
        Label("FIXTURE DATA: synthetic test catalog, not the production catalog", systemImage: "testtube.2")
            .font(.system(size: 10, weight: .semibold)).fits(downTo: 0.7)
            .padding(.vertical, 3).padding(.horizontal, 12).frame(maxWidth: .infinity)
            .background(Color.yellow.opacity(0.85)).foregroundStyle(.black)
            .accessibilityIdentifier("fixture-banner")
    }
}

// MARK: Words and counts

/// "1 card", "2 cards".
func cardCount(_ n: Int) -> String { plural(n, "card") }

/// "1 set", "3 sets", "1 copy", "2 copies" (pass the plural when it isn't word + "s").
func plural(_ n: Int, _ one: String, _ many: String? = nil) -> String {
    "\(n.formatted()) \(n == 1 ? one : (many ?? one + "s"))"
}

/// "1999-01-09" as "9 January 1999" in the phone's own format; anything else unchanged.
func longDate(_ iso: String) -> String {
    let p = iso.split(separator: "-").compactMap { Int($0) }
    guard p.count == 3, let d = Calendar(identifier: .gregorian).date(from: DateComponents(year: p[0], month: p[1], day: p[2])) else { return iso }
    return d.formatted(date: .long, time: .omitted)
}

