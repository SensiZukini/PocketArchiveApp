import SwiftUI

// Looking through your own cards: one large card after another, and below them all of them on shelves.

/// The order of your cards, as a menu.
struct OrderMenu: View {
    @Binding var order: String
    @Environment(AppModel.self) private var model
    var body: some View {
        let now = CollectionHome.Sorting(rawValue: order) ?? .recent
        Menu {
            Picker("Order", selection: $order) {
                ForEach(CollectionHome.Sorting.allCases.filter { $0 != .value || model.gates.isOpen(.prices) }) { Text($0.title).tag($0.rawValue) }
            }
        } label: { MenuPill(title: now.short) }
        .accessibilityLabel("Order: \(now.title)")
    }
}

struct CollectionBrowser: View {
    let owned: [OwnedCard]
    let portfolio: UUID?
    @Binding var order: String
    /// The card in front, once it has come to rest. The page takes its light from it.
    @Binding var front: String?
    @Environment(AppModel.self) private var model
    @Environment(\.versionBook) private var book
    @AppStorage("collectionShelves") private var kindRaw = ShelfKind.set.rawValue
    @State private var shelves: [CardShelf] = []
    @State private var loaded = false

    private var kind: ShelfKind { ShelfKind(rawValue: kindRaw) ?? .set }

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            if !owned.isEmpty { CardStage(owned: owned, order: $order, front: $front) }
            VStack(alignment: .leading, spacing: 16) {
                SectionHeader(title: "On the shelf")
                Carousel(spacing: 8) {
                    ForEach(ShelfKind.allCases) { k in
                        Button { withAnimation(.snappy) { kindRaw = k.rawValue } } label: { Chip(title: k.title, selected: k == kind) }
                            .buttonStyle(.pressable).accessibilityAddTraits(k == kind ? .isSelected : []).accessibilityIdentifier("shelves-\(k.rawValue)")
                    }
                }
                .sensoryFeedback(.selection, trigger: kindRaw)
                LongGrid(items: shelves, spacing: 26, about: 210) { s in ShelfRow(shelf: s, portfolio: portfolio) }
                    .id(kindRaw)
                if !loaded { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
            }
        }
        .task(id: Asked(kind: kindRaw, copies: Owned(owned.flatMap(\.holdings), catalog: nil), book: book)) {
            guard let c = model.catalog else { return }
            let cards = owned.map(\.card), kind = self.kind
            let mine = Collected(owned: Owned(owned.flatMap(\.holdings), catalog: c), counting: book.counting, catalog: c)   // of what the page shows
            let all = await Task.detached(priority: .userInitiated) { c.shelves(cards, by: kind, mine) }.value
            if !Task.isCancelled { shelves = all; loaded = true }
        }
    }
    private struct Asked: Equatable { let kind: String, copies: Owned, book: VersionBook }
}

/// Your cards one by one, large, with a glare that runs over them as they turn. Below it all of them as a strip, to jump ahead.
struct CardStage: View {
    let owned: [OwnedCard]
    @Binding var order: String
    @Binding var front: String?
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var current: String?
    @State private var width: CGFloat = 0

    var body: some View {
        let now = owned.first { $0.id == current } ?? owned[0]
        let wide = min(264, max(width * 0.53, 160)), side = max((width - wide) / 2, 0)
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                OrderMenu(order: $order)
                Spacer(minLength: 0)
                if owned.count > 2 {
                    Button {
                        guard let any = owned.filter({ $0.id != now.id }).randomElement() else { return }
                        withAnimation(.snappy(duration: 0.6)) { current = any.id }
                    } label: { Label("Surprise me", systemImage: "shuffle").font(.subheadline.weight(.semibold)).foregroundStyle(Color.primary).padding(.horizontal, 14).frame(minHeight: 44).background(theme.well, in: ButtonShape()) }
                    .buttonStyle(.pressable).accessibilityHint("Goes to any of your cards").accessibilityIdentifier("stage-surprise")
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 2) { ForEach(owned) { o in slide(o, wide) } }.scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $current)
            .safeAreaPadding(.horizontal, side)
            .scrollClipDisabled()
            .frame(height: wide * 88 / 63)
            .padding(.horizontal, -Metrics.margin).padding(.vertical, 6)
            caption(now)
            if owned.count > 3 { strip(now.id) }
        }
        .background(alignment: .top) { Color.clear.frame(height: 0).onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }.padding(.horizontal, -Metrics.margin) }
        .sensoryFeedback(.selection, trigger: now.id)
        .task(id: now.id) {
            try? await Task.sleep(for: .milliseconds(250))   // not for every card that flies past
            if !Task.isCancelled { front = now.id }
        }
    }

    private func slide(_ o: OwnedCard, _ wide: CGFloat) -> some View {
        NavigationLink(value: Route.card(o.id)) {
            CardPicture(card: o.card, maxPixel: 900)
                .overlay {
                    if !reduceMotion {
                        LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .white.opacity(0.55), location: 0.5), .init(color: .clear, location: 0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
                            .scrollTransition(.interactive, axis: .horizontal) { v, phase in v.offset(x: CGFloat(phase.value) * -wide).opacity(min(1, abs(phase.value) * 2.5)) }
                            .clipShape(CardShape()).allowsHitTesting(false)
                    }
                }
                .shadow(color: .black.opacity(0.3), radius: 16, y: 11)
                .modifier(CardZoomSource(id: o.id))
        }
        .buttonStyle(.pressable)
        .frame(width: wide)
        .accessibilityLabel(o.card.title).accessibilityIdentifier("stage-card")
        .scrollTransition(.interactive, axis: .horizontal) { [reduceMotion] v, phase in
            v.scaleEffect(1 - abs(phase.value) * 0.2)
                .rotation3DEffect(.degrees(reduceMotion ? 0 : phase.value * -34), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                .offset(x: CGFloat(phase.value) * -wide * 0.16)
                .opacity(1 - abs(phase.value) * 0.3)
        }
    }

    private func caption(_ o: OwnedCard) -> some View {
        let price = model.appraisal?.best(o.holdings)
        return VStack(spacing: 5) {
            Lettering(o.card.title, .title).fits(downTo: 0.6)
            Text([model.catalog?.set(o.card.setID)?.englishName, o.card.number].compactMap { $0 }.joined(separator: "  ·  "))
                .font(.subheadline).foregroundStyle(.quiet).fits(typeSize.isAccessibilitySize ? 3 : 1, downTo: 0.8).multilineTextAlignment(.center)
            HStack(spacing: 8) {
                if let price { Text(price.text).font(.system(.title3, design: .rounded).weight(.bold)).foregroundStyle(theme.goldText) }
                if o.copies > 1 { Text("×\(o.copies)").font(.system(.subheadline, design: .rounded).weight(.bold)).padding(.horizontal, 9).padding(.vertical, 3).background(theme.well, in: Capsule()).accessibilityLabel(plural(o.copies, "copy", "copies")) }
            }
            .frame(minHeight: price == nil && o.copies < 2 ? 0 : 28)
        }
        .frame(maxWidth: .infinity)
        .animation(.snappy(duration: 0.25), value: o.id)
        .accessibilityElement(children: .combine).accessibilityIdentifier("stage-caption")
    }

    private func strip(_ on: String) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 5) {
                    ForEach(owned) { o in
                        Button { withAnimation(.snappy(duration: 0.5)) { current = o.id } } label: {
                            CardPicture(card: o.card, maxPixel: 120).frame(width: 34).opacity(o.id == on ? 1 : 0.6).scaleEffect(o.id == on ? 1.22 : 1).padding(.horizontal, o.id == on ? 5 : 0)
                        }
                        .buttonStyle(.plain).id(o.id)
                    }
                }
                .frame(height: 62)
            }
            .contentMargins(.horizontal, Metrics.margin, for: .scrollContent)
            .padding(.horizontal, -Metrics.margin)
            .animation(.snappy(duration: 0.25), value: on)
            .onChange(of: on) { withAnimation(.snappy) { proxy.scrollTo(on, anchor: .center) } }
        }
        .accessibilityHidden(true)   // the same cards again
    }
}

/// One shelf: what it is, and its cards overlapping like in a hand. They spread as they are moved, and turn away at the edges.
private struct ShelfRow: View {
    let shelf: CardShelf
    let portfolio: UUID?
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let wide: CGFloat = 104

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            NavigationLink(value: Screen.shelf(ShelfPlace(kind: shelf.kind, key: shelf.key, title: shelf.title, portfolio: portfolio))) { header }
                .buttonStyle(.pressable).accessibilityIdentifier("open-shelf")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: shelf.cards.count > 3 ? -wide * 0.36 : 8) {
                    ForEach(shelf.cards) { c in
                        NavigationLink(value: Route.card(c.id)) {
                            CardPicture(card: c, maxPixel: 320).frame(width: wide).shadow(color: .black.opacity(0.24), radius: 5, x: -3, y: 3).modifier(CardZoomSource(id: c.id))
                        }
                        .buttonStyle(.pressable).accessibilityLabel(c.title)
                        .scrollTransition(.interactive, axis: .horizontal) { [reduceMotion, wide] v, phase in
                            v.rotationEffect(.degrees(reduceMotion ? 0 : phase.value * 9), anchor: .bottom).offset(x: reduceMotion ? 0 : CGFloat(phase.value) * -wide * 0.2, y: reduceMotion ? 0 : CGFloat(abs(phase.value)) * 9)
                        }
                    }
                }
                .frame(height: wide * 88 / 63 + 12)
            }
            .contentMargins(.horizontal, Metrics.margin, for: .scrollContent)
            .scrollClipDisabled()
            .padding(.horizontal, -Metrics.margin)
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            switch shelf.kind {
            case .pokemon: if let s = Int(shelf.key).flatMap({ model.catalog?.species($0) }) { SpeciesThumb(species: s, size: 40) }
            case .type: if let e = Energy(rawValue: shelf.key) { EnergyOrb(energy: e, size: 34) }
            default: EmptyView()
            }
            VStack(alignment: .leading, spacing: 5) {
                Lettering(shelf.title, .row).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: 10) {
                    if let t = shelf.tally, t.total > 0 { ProgressTrack(value: t.fraction, height: 6).frame(maxWidth: 130) }
                    Text(shelf.detail).font(.footnote.monospacedDigit()).foregroundStyle(.quiet).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if shelf.kind == .set, let set = model.catalog?.set(shelf.key) { SetMark(set: set, height: 34).frame(width: 70) }
            ChevronMark()
        }
        .contentShape(Rectangle()).accessibilityElement(children: .combine)
    }
}

/// All the cards of one shelf.
struct ShelfPage: View {
    let place: ShelfPlace
    @Environment(AppModel.self) private var model
    @Environment(\.collection) private var records
    @Environment(\.versionBook) private var book
    @State private var shelf: CardShelf?
    @State private var loaded = false

    var body: some View {
        let mine = Owned(records.all.filter { place.portfolio == nil || $0.portfolioID == place.portfolio }, catalog: model.catalog)
        PageColumn(light: shelf?.cards.first.flatMap { c in model.catalog.map { PageLight.card(c, $0, height: 400) } }) {
            if let shelf {
                VStack(alignment: .leading, spacing: 14) {
                    CardFan(cards: shelf.cards, width: 92).frame(maxWidth: .infinity).padding(.top, 6)
                    Lettering(shelf.title, .title).fits(3, downTo: 0.7).accessibilityAddTraits(.isHeader).pageHeading()
                    if let t = shelf.tally { ProgressRow(title: place.portfolio == nil ? "In your collection" : "In this portfolio", have: t.have, total: t.total) } else { Text(shelf.detail).foregroundStyle(.quiet) }
                    if let (route, label) = whole { NavigationLink(value: route) { RowLabel(title: label).surface(padding: 0) }.buttonStyle(.pressable).accessibilityIdentifier("shelf-whole") }
                }
                CardGrid(cards: shelf.cards, copies: mine.copies)
            } else if loaded { EmptyStateView(symbol: "square.stack.fill", title: "Nothing here now", message: "None of your cards belong here any more.") }
        }
        .pageTitle(place.title)
        .task(id: Collected(owned: mine, counting: book.counting, catalog: book.catalog)) {
            guard let c = model.catalog else { return }
            let place = self.place, mine = Collected(owned: mine, counting: book.counting, catalog: c)
            shelf = await Task.detached(priority: .userInitiated) { c.shelves(c.cards(ids: mine.owned.cards), by: place.kind, mine).first { $0.key == place.key } }.value
            loaded = true
        }
    }

    /// The page with all the cards there are of it.
    private var whole: (Route, String)? {
        switch place.kind {
        case .set: (.set(place.key), "See the whole set")
        case .pokemon: Int(place.key).map { (.species($0), "See every \(place.title) card") }
        case .artist: shelf?.cards.first.flatMap { model.catalog?.artists(ofCard: $0.id) }?.first { $0.name == place.key }.map { (.artist($0.id), "See everything by \($0.name)") }
        case .type, .year: nil
        }
    }
}
