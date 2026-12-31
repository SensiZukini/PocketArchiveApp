import PhotosUI
import SwiftData
import SwiftUI

/// The scanner: a live camera that recognizes every card held in front of it and stacks them in the tray below, until
/// the user reviews them and adds them to the collection or places them in a binder.
struct ScanScreen: View {
    @State private var session: ScanSession
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @State private var reviewing = false
    @State private var editing: ScanItem?
    @State private var aiming = false                 // choosing where scans go
    @State private var pocketing: ScanPlan.Copy?      // choosing a pocket
    @Query private var binders: [Binder]
    @State private var picks: [PhotosPickerItem] = []
    @State private var tray: CGFloat = 170
    @AppStorage("scanLanguages") private var languages = LanguageScope.both.rawValue

    init(catalog: CatalogStore, basket: ScanBasket, demo: Bool = false) {
        let kept = LanguageScope(rawValue: UserDefaults.standard.string(forKey: "scanLanguages") ?? "") ?? .both
        _session = State(initialValue: ScanSession(catalog: catalog, basket: basket, languages: kept, demo: demo))
    }

    var body: some View {
        let placing = placing
        NavigationStack {
            ZStack {
                GeometryReader { g in
                    live
                        .overlay { ScanOverlay(session: session, tray: tray).environment(\.theme, overCamera) }
                        .onAppear { tell(g.size) }
                        .onChange(of: g.size) { tell(g.size) }
                        .onChange(of: tray) { tell(g.size) }
                        .onChange(of: session.frameSize) { tell(g.size) }
                }
                .background(.black).ignoresSafeArea()
                VStack(spacing: 14) {
                    VStack(spacing: 10) {
                        top
                        ScanDestinationPill(placing: placing) { aiming = true }
                    }
                    .environment(\.theme, overCamera).environment(\.colorScheme, .dark)
                    Spacer(minLength: 0)
                    trouble
                    ScanHint(session: session)
                    ScanTray(session: session, placing: placing, picks: $picks, onReview: { reviewing = true }, onOpen: { editing = $0 }, onPocket: { pocketing = $0 })
                        .background { GeometryReader { g in Color.clear.onAppear { tray = g.size.height }.onChange(of: g.size.height) { _, h in tray = h } } }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $reviewing) {
                if session.basket.target == nil { ScanReview(session: session) { dismiss() } } else { ScanBinderReview(session: session) { dismiss() } }
            }
        }
        .tint(theme.ink)
        .environment(\.barInset, 0)
        .sheet(item: $editing) { ScanItemSheet(session: session, id: $0.id) }
        .sheet(item: $pocketing) { PocketSheet(session: session, copy: $0) }
        .sheet(isPresented: $aiming) { ScanDestinationSheet(session: session) }
        .onAppear { session.basket.keep(binders: Set(binders.map(\.id))) }
        .task { await session.start() }
        .onDisappear { session.stop() }
        .onChange(of: reviewing || editing != nil || aiming || pocketing != nil || scene != .active) { _, away in session.rest(away) }
        .onChange(of: languages) { _, l in session.languages = LanguageScope(rawValue: l) ?? .both }
        .onChange(of: picks) { _, new in
            guard !new.isEmpty else { return }
            picks = []
            Task {
                var photos: [Data] = []
                for p in new { if let d = try? await p.loadTransferable(type: Data.self) { photos.append(d) } }
                await session.read(photos: photos)
            }
        }
        .sensoryFeedback(trigger: session.news) { _, n -> SensoryFeedback? in
            guard let n else { return nil }
            return n.isAgain ? .impact(weight: .light) : .success
        }
        .onChange(of: session.news) { _, n in
            guard let n, let item = session.basket.items.first(where: { $0.id == n.item }), let card = model.catalog?.card(item.cardID) else { return }
            let place = self.placing.flatMap { p in p.plan.steps.last { $0.copy.item == n.item }.map { ", " + p.words($0, model.catalog) } } ?? ""
            AccessibilityNotification.Announcement(n.isAgain ? "\(card.title), already scanned" : card.title + place).post()
        }
    }

    /// The pockets the scans get; nil when they go to the collection.
    private var placing: ScanPlacing? { ScanPlacing(session.basket, binders, catalog: model.catalog) }

    /// Controls over the picture are always light on dark.
    private var overCamera: Theme { var t = theme; t.scheme = .dark; return t }

    @ViewBuilder private var live: some View {
        #if DEBUG
        if let demo = session.demo { DemoScanView(feed: demo) } else { CameraPreview(session: session.camera.session) }
        #else
        CameraPreview(session: session.camera.session)
        #endif
    }

    /// Tells the reader which part of the picture the user can see.
    private func tell(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        let f = ScanFit(frame: session.frameSize, view: size)
        let a = f.toFrame(CGPoint(x: 0, y: 60)), b = f.toFrame(CGPoint(x: size.width, y: size.height - tray))
        session.worker.show(CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y))
    }

    private var top: some View {
        HStack(spacing: 10) {
            ScanButton(symbol: "xmark", label: "Close") { dismiss() }.accessibilityIdentifier("scan-close")
            Spacer(minLength: 0)
            SegmentBar(selection: Binding(get: { session.page }, set: { session.page = $0 }), segments: [Segment(value: false, title: "Card"), Segment(value: true, title: "Page")])
                .frame(width: 148).background(.black.opacity(0.5), in: Capsule())
            Spacer(minLength: 0)
            Menu {
                Picker("Cards in", selection: $languages) {
                    Text("English and Japanese").tag(LanguageScope.both.rawValue)
                    Text("English only").tag(LanguageScope.en.rawValue)
                    Text("Japanese only").tag(LanguageScope.ja.rawValue)
                }
            } label: { ScanGlass(symbol: "character.bubble", on: languages != LanguageScope.both.rawValue) }
            .accessibilityLabel("Card language")
            ScanButton(symbol: session.torch ? "flashlight.on.fill" : "flashlight.off.fill", label: "Light", on: session.torch) { session.torch.toggle() }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, Metrics.margin).padding(.top, 6)
    }

    @ViewBuilder private var trouble: some View {
        switch session.phase {
        case .notAllowed:
            message("Camera access is off", "Allow the camera in Settings, or choose photos of your cards below.") {
                Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }.buttonStyle(.pill)
            }
        case .noCamera: message("No camera here", "Choose photos of your cards with the button below.") { EmptyView() }
        case .failed(let why): message("The scanner didn't start", why) { Button("Try again") { Task { await session.start() } }.buttonStyle(.pill) }
        case .loading, .running: EmptyView()
        }
    }
    private func message(_ title: String, _ text: String, @ViewBuilder action: () -> some View) -> some View {
        VStack(spacing: 12) {
            Text(title).font(.headline)
            Text(text).font(.subheadline).foregroundStyle(.quiet).multilineTextAlignment(.center)
            action()
        }
        .surface(padding: 20).padding(.horizontal, 36)
    }
}

/// Where a point of the frame is on the screen: the picture fills the view and is cut off evenly at two sides.
struct ScanFit {
    let frame: CGSize, view: CGSize
    private var scale: CGFloat { max(view.width / max(frame.width, 1), view.height / max(frame.height, 1)) }
    func toView(_ p: CGPoint) -> CGPoint {   // from 0...1
        CGPoint(x: (p.x - 0.5) * frame.width * scale + view.width / 2, y: (p.y - 0.5) * frame.height * scale + view.height / 2)
    }
    func toFrame(_ p: CGPoint) -> CGPoint {  // to 0...1
        CGPoint(x: (p.x - view.width / 2) / (frame.width * scale) + 0.5, y: (p.y - view.height / 2) / (frame.height * scale) + 0.5)
    }
}

struct ScanGlass: View {
    let symbol: String
    var on = false
    var body: some View {
        Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
            .foregroundStyle(on ? Color.black : .white)
            .frame(width: 44, height: 44).background(on ? AnyShapeStyle(.white) : AnyShapeStyle(.black.opacity(0.5)), in: Circle()).contentShape(Circle())
    }
}
struct ScanButton: View {
    let symbol: String, label: String
    var on = false
    let action: () -> Void
    var body: some View {
        Button(action: action) { ScanGlass(symbol: symbol, on: on) }.buttonStyle(.pressable).accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// What to do next, in a few words. A view of its own: it changes with every picture from the camera, the rest doesn't.
private struct ScanHint: View {
    let session: ScanSession
    var body: some View {
        if !session.hint.isEmpty {
            HStack(spacing: 8) {
                if session.phase == .loading || session.readingPhotos { ProgressView().controlSize(.small).tint(.white) }
                Text(session.photoNote ?? session.hint).contentTransition(.opacity)
            }
            .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 16).frame(minHeight: 38).background(.black.opacity(0.75), in: Capsule())
            .geometryGroup()   // the words and their pill move as one when the panel below grows
            .animation(.snappy(duration: 0.2), value: session.hint)
            .accessibilityElement(children: .combine).accessibilityIdentifier("scan-hint")
        }
    }
}

// MARK: Over the picture

/// Outlines on the cards in view, or where to hold one while there is none.
private struct ScanOverlay: View {
    let session: ScanSession
    let tray: CGFloat
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let fit = ScanFit(frame: session.frameSize, view: g.size)
            ZStack {
                if session.marks.isEmpty && (session.phase == .running || session.phase == .loading) {
                    ScanGuide(page: session.page).position(x: g.size.width / 2, y: (g.size.height - tray) / 2 + 10).transition(.opacity)
                }
                ForEach(session.marks) { m in mark(m, m.corners.map(fit.toView), few: session.marks.count <= 2) }
            }
            .frame(width: g.size.width, height: g.size.height)
            .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: session.marks)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    @ViewBuilder private func mark(_ m: ScanSession.Mark, _ c: [CGPoint], few: Bool) -> some View {
        let done: Bool = { if case .found = m.state { true } else { false } }()
        let tint = color(m.state)
        QuadShape(corners: c).fill(tint.opacity(done ? 0.16 : 0.06))
        QuadShape(corners: c).stroke(tint, style: StrokeStyle(lineWidth: done ? 4 : 2.5, lineCap: .round, lineJoin: .round, dash: done ? [] : [14, 9]))
        if case .found(let id, let check) = m.state {
            let center = CGPoint(x: c.reduce(0) { $0 + $1.x } / 4, y: c.reduce(0) { $0 + $1.y } / 4)
            VStack(spacing: 8) {
                Image(systemName: check ? "questionmark" : "checkmark").font(.system(size: few ? 24 : 16, weight: .heavy)).foregroundStyle(.black)
                    .frame(width: few ? 54 : 36, height: few ? 54 : 36).background(tint, in: Circle())
                if few, let card = model.catalog?.card(id) {
                    Text(card.title).font(.subheadline.weight(.bold)).foregroundStyle(.white).lineLimit(1)
                        .padding(.horizontal, 12).frame(minHeight: 30).background(.black.opacity(0.75), in: Capsule())
                }
            }
            .position(center).transition(.scale(scale: 0.5).combined(with: .opacity))
        }
    }

    private func color(_ s: ScanTracker.State) -> Color {
        switch s {
        case .found(_, let check): check ? Color(hex: "FFC940") : Color(hex: "3DDC84")
        case .looking, .back, .unknown: .white
        }
    }
}

private struct QuadShape: Shape {
    var corners: [CGPoint]
    typealias Pair = AnimatablePair<CGPoint.AnimatableData, CGPoint.AnimatableData>
    var animatableData: AnimatablePair<Pair, Pair> {
        get { AnimatablePair(Pair(corners[0].animatableData, corners[1].animatableData), Pair(corners[2].animatableData, corners[3].animatableData)) }
        set {
            corners[0].animatableData = newValue.first.first; corners[1].animatableData = newValue.first.second
            corners[2].animatableData = newValue.second.first; corners[3].animatableData = newValue.second.second
        }
    }
    func path(in rect: CGRect) -> Path {
        Path { p in p.addLines(corners); p.closeSubpath() }
    }
}

/// A card's outline, or a page of nine, to line up with.
private struct ScanGuide: View {
    let page: Bool
    var body: some View {
        let line = StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [18, 12])
        Group {
            if page {
                VStack(spacing: 8) { ForEach(0..<3, id: \.self) { _ in HStack(spacing: 8) { ForEach(0..<3, id: \.self) { _ in
                    CardShape().strokeBorder(.white.opacity(0.55), lineWidth: 2).aspectRatio(63.0 / 88.0, contentMode: .fit)
                } } } }
                .frame(width: 270)
            } else {
                CardShape().strokeBorder(.white.opacity(0.8), style: line).frame(width: 224, height: 224 * 88 / 63)
            }
        }
        .shadow(color: .black.opacity(0.4), radius: 3)
    }
}

// MARK: The tray

private struct ScanTray: View {
    let session: ScanSession
    let placing: ScanPlacing?
    @Binding var picks: [PhotosPickerItem]
    let onReview: () -> Void
    let onOpen: (ScanItem) -> Void
    let onPocket: (ScanPlan.Copy) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var value: CollectionValue?

    var body: some View {
        let items = session.basket.current
        VStack(alignment: .leading, spacing: 14) {
            if let latest = items.first(where: { $0.id == session.news?.item }) ?? items.first(where: { model.catalog?.card($0.cardID) != nil }), let card = model.catalog?.card(latest.cardID) {
                row(latest, card)
                // On a page the cards need the room: only when the user has to say.
                if let c = model.catalog, !session.page || latest.askVersion == true, ScanVersions.choices(latest, c).count > 1 {
                    ScanVersions(item: latest, basket: session.basket).padding(.vertical, -6)
                }
                if items.count > 1 { strip(items) }
            } else {
                HStack(spacing: 14) {
                    Image(systemName: "rectangle.stack").font(.title2).foregroundStyle(.quiet)
                    Text(placing == nil ? "Cards you scan gather here. Nothing joins your collection until you've looked them over." : "Every card you scan gets a pocket. Nothing changes until you've looked them over.").font(.subheadline).foregroundStyle(.quiet)
                }
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            }
            HStack(spacing: 10) {
                PhotosPicker(selection: $picks, maxSelectionCount: 30, matching: .images) {
                    Image(systemName: "photo.on.rectangle").font(.system(size: 18, weight: .semibold)).frame(width: 48, height: 48).background(theme.well, in: Circle()).foregroundStyle(.primary)
                }
                .accessibilityLabel("Scan photos").accessibilityIdentifier("scan-photos").disabled(session.readingPhotos)
                Button(action: onReview) {
                    HStack(spacing: 8) {
                        Text(items.isEmpty ? "Review" : "Review \(cardCount(session.basket.currentCount))")
                        if let value, value.copies == session.basket.currentCount, let total = value.text { Text(total).opacity(0.7) }
                    }
                }
                .buttonStyle(.pill).disabled(items.isEmpty).accessibilityIdentifier("scan-review")
            }
        }
        .padding(16)
        .background { UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous).fill(theme.surface).ignoresSafeArea(edges: .bottom).shadow(color: .black.opacity(0.3), radius: 18, y: -2) }
        .animation(.snappy(duration: 0.28), value: items)
        .task(id: items) {
            guard model.gates.isOpen(.prices), !items.isEmpty else { value = nil; return }
            value = await CollectionValue.compute(items.map { ($0.cardID, $0.variantID, $0.quantity) })
        }
    }

    private func row(_ item: ScanItem, _ card: Card) -> some View {
        let again = session.news?.item == item.id && session.news?.isAgain == true, step = placing?.plan.steps.last { $0.copy.item == item.id }
        return HStack(spacing: 13) {
            Button { onOpen(item) } label: { CardPicture(card: card, maxPixel: 200).frame(width: 52) }.buttonStyle(.pressable).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Button { onOpen(item) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Lettering(card.title, .row).lineLimit(2).multilineTextAlignment(.leading)
                        Text([model.catalog?.set(card.setID)?.englishName, card.number].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(.quiet).lineLimit(2).multilineTextAlignment(.leading)
                        if again { Text("Already scanned").font(.footnote.weight(.semibold)).foregroundStyle(theme.goldText) }
                        else if item.askVersion == true && !item.check { Text("Which version is it?").font(.footnote.weight(.semibold)).foregroundStyle(theme.goldText) }
                        else if item.check { Text("Not sure. Have a look").font(.footnote.weight(.semibold)).foregroundStyle(theme.goldText) }
                        else if placing == nil { ScanPrice(cardID: item.cardID, variantID: item.variantID) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                if let placing, let step {
                    Button { onPocket(step.copy) } label: { PocketTag(words: placing.words(step, model.catalog), step: step) }
                        .buttonStyle(.pressable).accessibilityHint("Choose another pocket").accessibilityIdentifier("scan-pocket")
                }
            }
            if again {
                Button { session.addCopy(of: item.id) } label: { Text("Add another").font(.subheadline.weight(.semibold)).padding(.horizontal, 14).frame(minHeight: 44).background(theme.well, in: Capsule()) }
                    .buttonStyle(.pressable)
            } else if placing == nil {
                ScanCount(item: item, basket: session.basket)
            } else if let step {
                Button { withAnimation(.snappy) { session.basket.remove(step.copy) } } label: { Image(systemName: "trash").font(.footnote.weight(.bold)).frame(width: 44, height: 44).background(theme.well, in: Circle()) }
                    .buttonStyle(.pressable).accessibilityLabel("Remove \(card.title)")
            }
        }
        .id(item.id).transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
        .accessibilityElement(children: .contain).accessibilityIdentifier("scan-latest")
    }

    private func strip(_ items: [ScanItem]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(items) { item in
                    if let card = model.catalog?.card(item.cardID) {
                        Button { onOpen(item) } label: {
                            CardPicture(card: card, maxPixel: 130).frame(width: 40)
                                .overlay(alignment: .bottomTrailing) {
                                    if item.check || item.askVersion == true { ScanBadge(text: "?", color: theme.gold) } else if item.quantity > 1 { ScanBadge(text: "\(item.quantity)", color: theme.ink, on: theme.onInk) }
                                }
                        }
                        .buttonStyle(.pressable).accessibilityLabel(card.title)
                    }
                }
            }
            .padding(.trailing, 8).padding(.bottom, 5)
        }
        .frame(height: 63)
        .scrollClipDisabled()
    }
}

struct ScanBadge: View {
    let text: String, color: Color
    var on = Color(hex: "14121F")
    var body: some View {
        Text(text).font(.system(size: 11, weight: .heavy, design: .rounded)).foregroundStyle(on)
            .frame(minWidth: 18, minHeight: 18).background(color, in: Circle()).offset(x: 5, y: 5)
    }
}

/// How many of a scanned card; taking away the last one removes it.
struct ScanCount: View {
    let item: ScanItem
    let basket: ScanBasket
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 0) {
            Button { change(-1) } label: { Image(systemName: item.quantity == 1 ? "trash" : "minus").font(.footnote.weight(.bold)).frame(width: 40, height: 44).contentShape(Rectangle()) }
                .accessibilityLabel(item.quantity == 1 ? "Remove" : "One fewer")
            Text("\(item.quantity)").font(.system(.body, design: .rounded).weight(.bold)).monospacedDigit().frame(minWidth: 18).contentTransition(.numericText(value: Double(item.quantity)))
            Button { change(1) } label: { Image(systemName: "plus").font(.footnote.weight(.bold)).frame(width: 40, height: 44).contentShape(Rectangle()) }
                .accessibilityLabel("One more")
        }
        .foregroundStyle(.primary).background(theme.well, in: Capsule())
        .animation(.snappy(duration: 0.2), value: item.quantity)
        .sensoryFeedback(.selection, trigger: item.quantity)
    }
    private func change(_ n: Int) {
        guard item.quantity + n > 0 else { basket.remove(item.id); return }
        var i = item; i.quantity += n; basket.update(i)
    }
}

/// Today's market price of a scanned card's version, when there is one.
struct ScanPrice: View {
    let cardID: String
    let variantID: String?
    @Environment(AppModel.self) private var model
    @State private var price: MarketPrice?
    @State private var of = ""
    var body: some View {
        let version = cardID + (variantID ?? "")
        Text(price.map { $0.formatted($0.price) } ?? " ").font(.system(.footnote, design: .rounded).weight(.bold)).monospacedDigit()
            .task(id: version) {
                if of != version { price = nil; of = version }
                guard model.gates.isOpen(.prices), let variantID else { return }
                price = await PriceService.shared.price(card: cardID, variant: variantID)
            }
    }
}
