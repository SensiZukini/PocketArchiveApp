import SwiftUI
import SwiftData

// Choosing by the picture alone. Ten illustrations at a time, cut out of their cards; name, set, rarity and price stay
// hidden until you turn a card over. Every choice is kept at once, so nothing is lost by leaving halfway.

/// Which artworks come up.
enum BlindRound {
    static let size = 10

    /// Everything that can come up: illustrations that can be shown without any of the card's words, and that weren't
    /// decided on before, nor anything that looks nearly the same as one that was.
    static func pool(_ arts: [Art], kind: ArtQuery.Kind, decided: Set<String>) -> [Art] {
        let looks = Set(arts.lazy.filter { $0.look != 0 && decided.contains($0.key) }.map(\.look))
        return arts.filter { a in
            a.crop != nil && !decided.contains(a.key) && (a.look == 0 || !looks.contains(a.look)) && (kind != .all || a.kind != .items)
        }
    }

    /// Ten of them at random, every one as likely as any other, without two of the same Pokémon, artist or look in a round.
    static func draw<G: RandomNumberGenerator>(_ pool: [Art], count: Int = size, using rng: inout G) -> [Art] {
        var out: [Art] = [], left = pool, passed: [Art] = []
        while out.count < count, !left.isEmpty {
            let i = Int.random(in: 0..<left.count, using: &rng)
            left.swapAt(i, left.count - 1)
            let a = left.removeLast()
            let repeats = out.contains { ($0.look != 0 && $0.look == a.look) || ($0.dex != 0 && $0.dex == a.dex) || ($0.card.credit != nil && $0.card.credit == a.card.credit) }
            if repeats { passed.append(a) } else { out.append(a) }
            if passed.count > 400 { break }
        }
        for a in passed where out.count < count && !out.contains(where: { $0.look != 0 && $0.look == a.look }) { out.append(a) }   // a small choice may have to repeat a Pokémon
        return out
    }
}

struct BlindGallery: View {
    @State var query: ArtQuery
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.barInset) private var barInset
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var picks: [ArtPick]
    @State private var round: [Art]?
    @State private var at = 0
    @State private var kept: [String] = []
    @State private var left = 0
    @State private var drag = CGSize.zero
    @State private var leaving: Bool?          // where the picture on top is going: true to the saved ones
    @State private var bump = 0

    var body: some View {
        Group {
            if let round {
                if round.isEmpty { nothing } else if at < round.count { choosing(round) } else { RoundEnd(keys: kept, of: round.count, more: left > round.count, next: start) }
            } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .navigationTitle("Blind gallery").navigationBarTitleDisplayMode(.inline)
        .toolbar { mix }
        .task(id: "\(query) \(model.scope.rawValue)") { await start() }
        .sensoryFeedback(.selection, trigger: bump)
        .accessibilityIdentifier("blind-gallery")
    }

    // MARK: Choosing

    private func choosing(_ round: [Art]) -> some View {
        let art = round[at]
        return VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(round.indices, id: \.self) { i in
                    Capsule().fill(i < at ? (kept.contains(round[i].key) ? Picks.tint : Color.primary.opacity(0.3)) : i == at ? theme.ink : Color.primary.opacity(0.12)).frame(height: 5)
                }
            }
            .accessibilityElement(children: .ignore).accessibilityLabel("Artwork \(at + 1) of \(round.count)")
            ZStack {
                if at + 1 < round.count {   // the next one waits underneath, already loaded
                    ArtFrame(card: round[at + 1].card, crop: round[at + 1].crop, maxPixel: 1100, radius: 22).scaleEffect(0.93).opacity(drag == .zero && leaving == nil ? 0 : 0.6).id(round[at + 1].key)
                }
                ArtFrame(card: art.card, crop: art.crop, maxPixel: 1100, radius: 22)
                    .shadow(color: .black.opacity(0.28), radius: 20, y: 12)
                    .overlay(alignment: .center) { verdict }
                    .offset(x: offset, y: drag.height * 0.12)
                    .rotationEffect(.degrees(reduceMotion ? 0 : Double(offset) / 26))
                    .opacity(leaving != nil && reduceMotion ? 0 : 1)
                    .id(art.key)
                    .gesture(DragGesture(minimumDistance: 8).onChanged { if leaving == nil { drag = $0.translation } }.onEnded { g in
                        let x = abs(g.predictedEndTranslation.width) > abs(g.translation.width) ? g.predictedEndTranslation.width : g.translation.width
                        if abs(g.translation.width) > 40 && abs(x) > 130 { decide(x > 0) } else { withAnimation(.snappy) { drag = .zero } }
                    })
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(spoken(art))
                    .accessibilityAction(named: "Save") { decide(true) }.accessibilityAction(named: "Skip") { decide(false) }
                    .accessibilityIdentifier("blind-artwork")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.vertical, 18)
            HStack(alignment: .top, spacing: 30) {
                control(symbol: "arrow.uturn.backward", title: "Undo", size: 50, id: "blind-undo") { undo() }.disabled(at == 0).opacity(at == 0 ? 0.35 : 1).padding(.top, 9)
                control(symbol: "xmark", title: "Skip", size: 68, id: "blind-skip") { decide(false) }
                control(symbol: "heart.fill", title: "Save", size: 68, tint: Picks.tint, id: "blind-save") { decide(true) }
                NavigationLink(value: Route.picks) { controlLabel("square.stack", "Picks", 50, nil) }.buttonStyle(.pressable).padding(.top, 9).accessibilityLabel("Your art picks").accessibilityIdentifier("open-picks")
            }
            Text(at == 0 && picks.isEmpty ? "Swipe right to save, left to skip. You'll see the cards after ten." : " ").font(.footnote).foregroundStyle(.secondary).padding(.top, 10)
        }
        .padding(.horizontal, Metrics.margin).padding(.top, 10).padding(.bottom, barInset + 2)
        .background { light(art) }
    }

    private var offset: CGFloat { leaving.map { $0 ? 560 : -560 } ?? drag.width }

    /// What letting go would do.
    @ViewBuilder private var verdict: some View {
        let x = leaving.map { $0 ? 1.0 : -1.0 } ?? Double(drag.width / 130)
        if abs(x) > 0.15 {
            Image(systemName: x > 0 ? "heart.fill" : "xmark").font(.system(size: 44, weight: .bold)).foregroundStyle(.white)
                .frame(width: 92, height: 92).background(x > 0 ? Picks.tint : Color.black.opacity(0.7), in: Circle()).opacity(min(abs(x), 1)).accessibilityHidden(true)
        }
    }

    private func light(_ art: Art) -> some View {
        let colors = model.catalog?.colors(of: art.card).prefix(3).map { Color(hex: $0.hex) } ?? []
        return VStack { Backdrop(light: PageLight(colors: colors.count > 1 ? Array(colors) : theme.palette.energy.glow, height: 620)); Spacer(minLength: 0) }.ignoresSafeArea()
    }

    private func control(symbol: String, title: String, size: CGFloat, tint: Color? = nil, id: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) { controlLabel(symbol, title, size, tint) }.buttonStyle(.pressable).accessibilityLabel(title).accessibilityIdentifier(id)
    }
    private func controlLabel(_ symbol: String, _ title: String, _ size: CGFloat, _ tint: Color?) -> some View {
        VStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: size * 0.36, weight: .bold)).foregroundStyle(tint == nil ? Color.primary : .white)
                .frame(width: size, height: size).background(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(theme.surface), in: Circle()).shadow(color: theme.shadow, radius: 8, y: 4)
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
    }

    /// What someone who can't see it may know without the name giving it away.
    private func spoken(_ art: Art) -> String {
        guard let c = model.catalog else { return "Artwork" }
        let scenes = c.artScenes(of: art.card).map { $0.label.lowercased() }, colors = c.mainColors(of: art.card).prefix(3).map { $0.title.lowercased() }
        return "Artwork \(at + 1)" + (scenes.isEmpty ? "" : ", shows \(scenes.formatted())") + (colors.isEmpty ? "" : ", mostly \(colors.formatted())")
    }

    private func decide(_ save: Bool) {
        guard leaving == nil, let round, at < round.count else { return }
        let art = round[at]
        record(art, save)
        bump += 1
        withAnimation(.easeIn(duration: reduceMotion ? 0.12 : 0.2)) { leaving = save }
        Task {
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 120 : 200))
            if save { kept.append(art.key) }
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { at += 1; leaving = nil; drag = .zero }
        }
    }

    private func record(_ art: Art, _ save: Bool) {
        if let p = picks.first(where: { $0.artKey == art.key }) { p.state = save ? .saved : .skipped; p.decidedAt = Date() }
        else { context.insert(ArtPick(artKey: art.key, cardID: art.card.id, state: save ? .saved : .skipped, blind: true)) }
    }

    private func undo() {
        guard let round, at > 0, leaving == nil else { return }
        let key = round[at - 1].key
        picks.filter { $0.artKey == key }.forEach(context.delete)
        kept.removeAll { $0 == key }
        bump += 1
        withAnimation(.snappy) { at -= 1 }
    }

    // MARK: Rounds

    private func start() async {
        guard let catalog = model.catalog else { round = []; return }
        let q = query, scope = model.scope, decided = Set(picks.map(\.artKey))
        let (drawn, count) = await Task.detached(priority: .userInitiated) {
            let pool = BlindRound.pool(catalog.arts(q, scope: scope), kind: q.kind, decided: decided)
            var rng = SystemRandomNumberGenerator()
            return (BlindRound.draw(pool, using: &rng), pool.count)
        }.value
        guard !Task.isCancelled else { return }
        withAnimation(.snappy) { round = drawn; at = 0; kept = []; left = count; drag = .zero; leaving = nil }
    }
    private func start() { Task { await start() } }

    private var nothing: some View {
        PageColumn {
            EmptyStateView(symbol: "eye.slash.fill", title: "You've seen them all", message: "Everything in this mix has been decided. Choose another mix at the top, or bring skipped artwork back from your art picks.",
                           action: query.isEmpty ? nil : "Mix everything") { query = ArtQuery() }
        }
    }

    private var mix: some View {
        Menu {
            Picker("Show", selection: $query.kind) { ForEach(ArtQuery.Kind.allCases.filter { $0 != .energy }) { Text($0.title).tag($0) } }
            Menu("Scene") {
                Button("Any scene") { query.scenes = [] }
                ForEach(SceneIndex.groups, id: \.0) { id, name in
                    let scenes = (model.catalog?.artScenes(model.scope) ?? []).filter { $0.group == id }
                    if !scenes.isEmpty { Menu(name) { ForEach(scenes) { s in Button(s.label) { query.scenes = [s.id] } } } }
                }
            }
            Menu("Colour") {
                Button("Any colour") { query.colors = [] }
                ForEach(NamedColor.allCases) { c in Button(c.title) { query.colors = [c.rawValue] } }
            }
            Picker("Language", selection: Binding(get: { model.scope }, set: { model.scope = $0 })) { Text("English").tag(LanguageScope.en); Text("Japanese").tag(LanguageScope.ja); Text("English and Japanese").tag(LanguageScope.both) }.pickerStyle(.menu)
            if let n = model.catalog?.artCount(model.scope), n.all > n.clean {
                Section { Text("\((n.all - n.clean).formatted()) of \(n.all.formatted()) artworks can't be shown without words on them, so they don't come up here.") }
            }
        } label: { Image(systemName: query.isEmpty ? "slider.horizontal.3" : "slider.horizontal.3").symbolVariant(query.isEmpty ? .none : .fill) }
        .accessibilityLabel("Mix: \(query.title { id in model.catalog?.artScenes(.both).first { $0.id == id }?.label })").accessibilityIdentifier("blind-mix")
    }
}

// MARK: After ten

private struct RoundEnd: View {
    let keys: [String]
    let of: Int
    let more: Bool
    let next: () -> Void
    @Environment(AppModel.self) private var model
    @Query private var picks: [ArtPick]
    @State private var composing: BinderSeed?

    var body: some View {
        let mine = keys.compactMap { k in picks.first { $0.artKey == k && $0.state == .saved } }
        let secret = mine.filter(\.isSecret)
        PageColumn(light: PageLight(colors: [Picks.tint.opacity(0.8), .orange.opacity(0.5)], height: 340), spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Lettering(mine.isEmpty ? "None of these ten" : "You saved \(mine.count) of \(of)", .hero).lineLimit(2).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                Text(mine.isEmpty ? "Skipped artwork stays in your art picks, in case you change your mind." : secret.isEmpty ? "They're in your art picks." : "Turn them over to see what they are, or keep them secret for now.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.top, 8)
            if !mine.isEmpty {
                RevealGrid(picks: mine)
                if !secret.isEmpty {
                    Button { withAnimation(.snappy) { secret.forEach { $0.revealedAt = Date() } } } label: { Label("Reveal \(secret.count == 1 ? "it" : "all \(secret.count)")", systemImage: "eye.fill") }
                        .buttonStyle(.pill).accessibilityIdentifier("reveal-all")
                } else {
                    Button { composing = BinderSeed(title: "Art picks", cards: Picks.arts(mine, model.catalog).map(\.card)) } label: { Label("Design a spread with these", systemImage: "book.pages") }.buttonStyle(.softPill)
                }
            }
            SideBySide(spacing: 10) {
                Button(action: next) { Text(more ? "Next ten" : "Look for more") }.buttonStyle(PillStyle(kind: mine.isEmpty ? .solid : .soft)).accessibilityIdentifier("blind-next")
                NavigationLink(value: Route.picks) { Text("All art picks") }.buttonStyle(.softPill).accessibilityIdentifier("blind-all-picks")
            }
        }
        .spreadComposer($composing)
    }
}

/// Saved artworks two across. A secret one turns over when you tap it; after that it opens its card.
struct RevealGrid: View {
    let picks: [ArtPick]
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let arts = Dictionary(Picks.arts(picks, model.catalog).map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 18) {
            ForEach(picks) { p in if let a = arts[p.artKey] { RevealTile(pick: p, art: a) } }
        }
    }
}

/// A card lying face down, except that its back is its own illustration.
struct RevealTile: View {
    @Bindable var pick: ArtPick
    let art: Art
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var price: String?

    var body: some View {
        let open = !pick.isSecret
        Button {
            if open { model.open(.card(art.card.id)) } else { withAnimation(.spring(duration: 0.6, bounce: 0.18)) { pick.revealedAt = Date() } }
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                ZStack {
                    front.opacity(open ? 0 : 1).rotation3DEffect(.degrees(open && !reduceMotion ? 180 : 0), axis: (0, 1, 0), perspective: 0.5)
                    CardPicture(card: art.card, maxPixel: 620).opacity(open ? 1 : 0).rotation3DEffect(.degrees(open || reduceMotion ? 0 : -180), axis: (0, 1, 0), perspective: 0.5)
                }
                .shadow(color: theme.shadow, radius: 9, y: 5)
                if open {
                    VStack(alignment: .leading, spacing: 1) {
                        Lettering(art.card.title, .card).lineLimit(1)
                        Text([model.catalog?.set(art.card.setID)?.englishName, art.card.number].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        HStack(spacing: 5) {
                            if let r = art.card.rarity { Text(r).lineLimit(1) }
                            Spacer(minLength: 0)
                            if let price { Text(price).fontWeight(.bold).foregroundStyle(.primary) }
                        }
                        .font(.caption).foregroundStyle(.secondary)
                    }
                    .transition(.opacity)
                } else {
                    Label("Tap to reveal", systemImage: "eye.slash").font(.caption.weight(.semibold)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .task(id: open) {
            guard open, model.gates.isOpen(.prices), let v = art.card.defaultVariant else { return }
            if let p = await PriceService.shared.price(card: art.card.id, variant: v), let n = p.price { withAnimation { price = n.formatted(.currency(code: p.currency)) } }
        }
        .accessibilityLabel(open ? art.card.title : "Secret artwork").accessibilityHint(open ? "Opens the card" : "Reveals the card").accessibilityIdentifier(open ? "card-\(art.card.id)" : "secret-artwork")
    }

    private var front: some View {
        CardShape().fill(theme.surface).aspectRatio(63.0 / 88.0, contentMode: .fit)
            .overlay {
                ArtFill(card: art.card, maxPixel: 120).blur(radius: 18, opaque: true).opacity(0.55).clipShape(CardShape())
                ArtFrame(card: art.card, crop: art.crop, maxPixel: 620, radius: 9).padding(9)
            }
            .overlay(CardShape().strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5))
    }
}
