import SwiftData
import SwiftUI

extension ScanBasket {
    /// Before cards are taken over that the scanner wasn't certain about.
    static func stillToCheck(_ n: Int) -> String { "\(cardCount(n)) still \(n == 1 ? "needs" : "need") a look" }
}

/// Scans whose card isn't in the catalog, as after a change of the pack. They wait until the user says which card it is.
struct ScansUnknown: View {
    let items: [ScanItem]
    let basket: ScanBasket
    let onOpen: (ScanItem) -> Void
    @Environment(\.theme) private var theme
    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "Not in this catalog", subtitle: "The catalog on this iPhone doesn't have \(items.count == 1 ? "this card" : "these cards"), so \(items.count == 1 ? "it stays" : "they stay") here until you find \(items.count == 1 ? "it" : "them") or remove the scan.")
                LongPanel(items: items, inset: 16) { item in
                    HStack(spacing: 14) {
                        ScanPhoto(image: basket.photo(item.id)).frame(width: 52)
                        VStack(alignment: .leading, spacing: 4) {
                            Lettering("Which card is it?", .row).lineLimit(2)
                            Button("Find it") { onOpen(item) }.font(.subheadline.weight(.semibold)).foregroundStyle(theme.accent).frame(minHeight: 44).accessibilityIdentifier("scan-find")
                        }
                        Spacer(minLength: 0)
                        Button { withAnimation(.snappy) { basket.remove(item.id) } } label: { Image(systemName: "trash").font(.footnote.weight(.bold)).frame(width: 44, height: 44).background(theme.well, in: Circle()) }
                            .buttonStyle(.pressable).accessibilityLabel("Remove this scan")
                    }
                    .padding(.horizontal, 16).padding(.vertical, 14).accessibilityElement(children: .contain)
                }
            }
            .accessibilityElement(children: .contain).accessibilityIdentifier("scans-unknown")
        }
    }
}

extension View {
    /// Says what couldn't be saved, and that nothing has changed.
    func notSaved(_ title: String, _ problem: Binding<String?>) -> some View {
        alert(title, isPresented: Binding(get: { problem.wrappedValue != nil }, set: { if !$0 { problem.wrappedValue = nil } }), presenting: problem.wrappedValue) { _ in
            Button("OK", role: .cancel) {}
        } message: { Text($0) }
    }
}

/// The scanned cards before they join the collection: the doubtful ones first, each with its version, condition and count.
struct ScanReview: View {
    let session: ScanSession
    /// Closes the scanner.
    let onClose: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.modelContext) private var context
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var editing: ScanItem?
    @State private var asking = false
    @State private var clearing = false
    @State private var added: Int?
    @State private var problem: String?
    @State private var value: CollectionValue?
    @AppStorage(PortfolioChoice.key) private var addTo = ""
    @Environment(\.portfolios) private var portfolios

    var body: some View {
        let basket = session.basket, (items, unknown) = basket.sorted(model.catalog)
        let doubtful = items.filter { $0.check || $0.askVersion == true }, count = items.reduce(0) { $0 + $1.quantity }
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if let added {
                    done(added, waiting: unknown.count)
                } else if items.isEmpty && unknown.isEmpty {
                    EmptyStateView(symbol: "viewfinder", title: "Nothing scanned", message: "Go back and hold a card in front of the camera.", action: "Scan cards") { dismiss() }
                } else {
                    if model.gates.isOpen(.prices) && !items.isEmpty {   // its place is kept while the prices are on their way
                        VStack(alignment: .leading, spacing: 2) {
                            Text(value.map { $0.text ?? "No prices" } ?? "…").font(.system(size: 40, weight: .bold, design: .rounded)).fits(downTo: 0.5)
                            Text(covered).font(.subheadline).foregroundStyle(.quiet)
                        }
                        .accessibilityElement(children: .combine).accessibilityIdentifier("scan-worth")
                    }
                    if !items.isEmpty { PortfolioChoice() }
                    if !doubtful.isEmpty {
                        list("Have a look", "The scanner wasn't certain about \(doubtful.count == 1 ? "this one" : "these").", doubtful)
                    }
                    let sure = items.filter { i in !doubtful.contains { $0.id == i.id } }
                    if !sure.isEmpty { list(doubtful.isEmpty ? "Your scans" : "The rest", "Stamps are easy to miss in a picture, so check the versions.", sure) }
                    ScansUnknown(items: unknown, basket: basket) { editing = $0 }
                }
            }
            .padding(.horizontal, Metrics.margin).padding(.top, 8).padding(.bottom, 28).pageWide()
        }
        .tint(theme.accent)
        .background(theme.paper.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            if !items.isEmpty && added == nil {
                ActionBar {
                    Button { if doubtful.isEmpty { add() } else { asking = true } } label: { Text("Add \(cardCount(count))") }
                        .buttonStyle(.pill).accessibilityIdentifier("scan-add")
                }
            }
        }
        .navigationTitle(added == nil ? "Review" : "").navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if !basket.current.isEmpty && added == nil {
                Menu {
                    Menu("Condition of all") { ForEach(CardCondition.allCases) { c in Button(c.title) { basket.setCondition(c) } } }
                    Button("Remove all scans", systemImage: "trash", role: .destructive) { clearing = true }
                } label: { Image(systemName: "ellipsis.circle").hitTarget() }
                .accessibilityLabel("More")
            }
        }
        .confirmationDialog(ScanBasket.stillToCheck(doubtful.count), isPresented: $asking, titleVisibility: .visible) {
            Button(doubtful.count == 1 ? "Look at it first" : "Look at them first") { editing = doubtful.first }
            Button("Add all anyway") { add() }
        }
        .confirmationDialog("Remove all scans?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Remove \(cardCount(basket.currentCount))", role: .destructive) { basket.takeCurrent() }
        }
        .sheet(item: $editing) { ScanItemSheet(session: session, id: $0.id) }
        .notSaved("Nothing was added", $problem)
        .task(id: items) {
            guard model.gates.isOpen(.prices), !items.isEmpty else { return }
            value = await CollectionValue.compute(items.map { ($0.cardID, $0.variantID, $0.quantity) })
        }
        .sensoryFeedback(.success, trigger: added)
    }

    /// Which cards the sum is of: always the ones it was worked out from.
    private var covered: String {
        guard let value else { return "market value" }
        let cards = cardCount(value.copies)
        if value.totals.isEmpty { return "found for \(cards)" }
        return "market value of \(cards)" + (value.unpriced > 0 ? ", \(value.unpriced) without a price" : "")
    }

    private func list(_ title: String, _ note: String, _ items: [ScanItem]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: title, subtitle: note)
            LongPanel(items: items, inset: 16) { item in
                if let card = model.catalog?.card(item.cardID) { ScanRow(item: item, card: card, basket: session.basket) { editing = item } }
            }
        }
    }

    private func done(_ n: Int, waiting: Int) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark").font(.system(size: 34, weight: .heavy)).foregroundStyle(Color(hex: "14121F"))
                .frame(width: 84, height: 84).background(theme.gold, in: Circle())
            Lettering("\(cardCount(n)) added", .title)
            Text("\(n == 1 ? "It's" : "They're") in \(portfolios.chosen(addTo).map { "“\($0.name)”" } ?? "your collection") now.").font(.subheadline).foregroundStyle(.quiet)
            CameTrue()
            VStack(spacing: 10) {
                Button("See my collection") {
                    onClose()
                    model.openCollection(portfolios.chosen(addTo)?.id)
                }
                .buttonStyle(.pill).accessibilityIdentifier("scan-see-collection")
                Button("Scan more") { dismiss() }.buttonStyle(.softPill)
                if waiting > 0 {
                    Button(waiting == 1 ? "One scan still waits for its card" : "\(waiting) scans still wait for their cards") { withAnimation(.snappy) { added = nil } }
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44).accessibilityIdentifier("scan-waiting")
                }
            }
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity).padding(.top, 90)
    }

    private func add() {
        guard let catalog = model.catalog else { return }
        do {
            // In one step, or the page says "Nothing scanned" in between.
            try withAnimation(.snappy) { added = try session.basket.addCurrent(to: context, portfolio: portfolios.chosen(addTo)?.id, catalog: catalog) }
        } catch { problem = "\(error.localizedDescription) Your scans are still here." }
    }
}

/// A scanned card: your photo beside the card it was matched with, and what will be recorded.
private struct ScanRow: View {
    let item: ScanItem
    let card: Card
    let basket: ScanBasket
    let onOpen: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let variants = model.catalog?.variants(card: card.id) ?? []
        HStack(alignment: .top, spacing: 14) {
            Button(action: onOpen) {
                ZStack(alignment: .topLeading) {
                    ScanPhoto(image: basket.photo(item.id)).frame(width: 52).rotationEffect(.degrees(-5)).opacity(0.9)
                    CardPicture(card: card, maxPixel: 200).frame(width: 58).shadow(color: theme.shadow, radius: 5, y: 3).padding(.leading, 20).padding(.top, 8)
                }
            }
            .buttonStyle(.pressable).accessibilityLabel("Compare your photo with \(card.title)")
            VStack(alignment: .leading, spacing: 6) {
                Button(action: onOpen) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline) {
                            Lettering(card.title, .row).lineLimit(2).multilineTextAlignment(.leading)
                            Spacer(minLength: 4)
                            ScanPrice(cardID: item.cardID, variantID: item.variantID)
                        }
                        Text([model.catalog?.set(card.setID)?.englishName, card.number].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(.quiet).lineLimit(2).multilineTextAlignment(.leading)
                        if item.check || item.askVersion == true {
                            Label(item.check ? "Is this the one?" : "Which version is it?", systemImage: "questionmark.circle.fill").font(.footnote.weight(.semibold)).foregroundStyle(theme.goldText)
                        }
                        else if let l = item.otherLanguage, let name = CardLanguage.names[l] { Text("Printed in \(name)").font(.footnote).foregroundStyle(.quiet) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 0) {
                        if variants.count > 1 {
                            Menu {
                                Picker("Version", selection: Binding(get: { item.variantID }, set: { basket.chooseVersion($0, for: item.id) })) { ForEach(variants) { Text($0.name).tag(Optional($0.variantID)) } }
                            } label: { choice(variants.first { $0.variantID == item.variantID }?.name ?? "Choose version") }
                            .accessibilityIdentifier("scan-version")
                        } else if let only = variants.first { Text(only.name).font(.footnote.weight(.medium)).foregroundStyle(.quiet).frame(minHeight: 30) }
                        Menu {
                            Picker("Condition", selection: bind(\.condition)) { ForEach(CardCondition.allCases) { Text($0.title).tag($0) } }
                        } label: { choice(item.condition.title) }
                    }
                    Spacer(minLength: 0)
                    ScanCount(item: item, basket: basket)
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .accessibilityElement(children: .contain)
    }

    private func choice(_ t: String) -> some View {
        HStack(spacing: 4) { Text(t).lineLimit(2).multilineTextAlignment(.leading); Image(systemName: "chevron.up.chevron.down").imageScale(.small) }
            .font(.footnote.weight(.semibold)).foregroundStyle(theme.accent).frame(minHeight: 30).contentShape(Rectangle())
    }
    private func bind<T>(_ key: WritableKeyPath<ScanItem, T>) -> Binding<T> {
        Binding(get: { item[keyPath: key] }, set: { var i = item; i[keyPath: key] = $0; basket.update(i) })
    }
}

/// The finishes a scanned card comes in, one tap apart, with the one it was taken for filled in.
struct ScanVersions: View {
    let item: ScanItem
    let basket: ScanBasket
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    /// One version per finish, of the edition the scan is recorded as.
    static func choices(_ item: ScanItem, _ catalog: CatalogStore) -> [ScanVersion.Choice] {
        let all = catalog.variants(card: item.cardID), own = all.first { $0.variantID == item.variantID }
        return ScanVersion.choices(all.filter { $0.edition == own?.edition }, usual: item.variantID)
    }

    var body: some View {
        let choices = model.catalog.map { Self.choices(item, $0) } ?? []
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(choices) { c in
                    let own = c.variant.variantID == item.variantID, on = own && item.askVersion != true
                    Button { basket.chooseVersion(c.variant.variantID, for: item.id) } label: {
                        Text(Self.name(c.kind, c.variant)).font(.footnote.weight(.semibold)).foregroundStyle(on ? theme.onInk : Color.primary)
                            .padding(.horizontal, 14).frame(minHeight: 34).background(on ? theme.ink : theme.well, in: Capsule())
                            .overlay { if own && !on { Capsule().strokeBorder(theme.gold, lineWidth: 2) } }
                            .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("scan-finish-\(c.kind)")
                }
            }
        }
        .scrollClipDisabled()
        .sensoryFeedback(.selection, trigger: item.variantID)
    }

    private static func name(_ k: CardFinish.Kind, _ v: CardVariant) -> String {
        switch k {
        case .plain: "Normal"
        case .artwork: "Holo"
        case .reverse: "Reverse holo"
        case .pokeBall: "Poké Ball"
        case .masterBall: "Master Ball"
        case .symbols: v.name.replacingOccurrences(of: " pattern", with: "")
        }
    }
}

/// The photo of a scanned card, cut out and flattened.
struct ScanPhoto: View {
    let image: UIImage?
    @Environment(\.theme) private var theme
    var body: some View {
        ZStack {
            if let image { Image(uiImage: image).resizable().scaledToFill() } else { theme.well.overlay { Image(systemName: "photo").foregroundStyle(.quiet) } }
        }
        .aspectRatio(63.0 / 88.0, contentMode: .fit).clipShape(CardShape())
        .overlay(CardShape().strokeBorder(theme.hairline, lineWidth: 0.5))
    }
}

/// Your photo and the match side by side, and the other cards it could be.
struct ScanItemSheet: View {
    let session: ScanSession
    let id: UUID
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Query private var binders: [Binder]
    @State private var searching = false
    @State private var pocketing: ScanPlan.Copy?

    var body: some View {
        PaperNavigationStack {
            ScrollView {
                if let item, let catalog = model.catalog, card == nil {
                    VStack(alignment: .leading, spacing: 26) {
                        HStack(alignment: .top, spacing: 16) {
                            side("Your photo") { ScanPhoto(image: session.basket.photo(id)) }
                            Text("The catalog on this iPhone doesn't have the card this was taken for. Find it by its name or number.").font(.subheadline).foregroundStyle(.quiet)
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 26)
                        }
                        others(choices(item, nil, catalog), catalog)
                        byHand
                    }
                    .padding(Metrics.margin).pageWide()
                } else if let item, let catalog = model.catalog, let card {
                    VStack(alignment: .leading, spacing: 26) {
                        HStack(alignment: .top, spacing: 16) {
                            side("Your photo") { ScanPhoto(image: session.basket.photo(id)) }
                            side("The match") { CardPicture(card: card, maxPixel: 700) }
                        }
                        VStack(alignment: .leading, spacing: 3) {
                            Lettering(card.title, .title).fits(2, downTo: 0.7)
                            Text([card.subtitle, catalog.set(card.setID)?.englishName, card.number].compactMap { $0 }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.quiet)
                            if let l = item.otherLanguage, let name = CardLanguage.names[l] {
                                Text("Your card looks \(name). It is recorded as its \(card.language.label) print, with a note.").font(.subheadline).foregroundStyle(.quiet).padding(.top, 6)
                            }
                        }
                        if ScanVersions.choices(item, catalog).count > 1 {
                            VStack(alignment: .leading, spacing: 12) {
                                SectionHeader(title: "Which version is it?", subtitle: "A holo shines in the picture, a reverse holo everywhere else.")
                                ScanVersions(item: item, basket: session.basket)
                            }
                        }
                        if let p = ScanPlacing(session.basket, binders, catalog: catalog) {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionHeader(title: "Where it goes", subtitle: "In \(p.binder.name). Tap to choose another pocket.")
                                ForEach(p.plan.steps.filter { $0.copy.item == id }, id: \.copy) { s in
                                    Button { pocketing = s.copy } label: { PocketTag(words: p.words(s, catalog), step: s) }.buttonStyle(.pressable)
                                }
                            }
                        }
                        others(choices(item, card, catalog), catalog)
                        byHand
                    }
                    .padding(Metrics.margin).pageWide()
                }
            }
            .tint(theme.accent)
            .navigationTitle("Compare").navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                if let item, card != nil {
                    ActionBar {
                        Button("That's the one") {
                            if let c = model.catalog { session.basket.choose(item.cardID, for: id, catalog: c) }
                            dismiss()
                        }
                        .buttonStyle(.pill).accessibilityIdentifier("scan-confirm")
                    }
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .sheet(item: $pocketing) { PocketSheet(session: session, copy: $0) }
            .sheet(isPresented: $searching) {
                CardPickerSheet { ref in
                    if let c = model.catalog { session.basket.choose(ref.cardID, version: ref.variantID, for: id, catalog: c) }
                }
            }
        }
    }

    private var item: ScanItem? { session.basket.items.first { $0.id == id } }
    private var card: Card? { item.flatMap { model.catalog?.card($0.cardID) } }

    @ViewBuilder private func others(_ cards: [Card], _ catalog: CatalogStore) -> some View {
        if !cards.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: cards.count == 1 ? "Is it this one?" : "Is it one of these?", subtitle: "Check the set and the number at the foot of your card.")
                LongGrid(items: cards, columns: 3, spacing: 12, between: 18, about: 190) { c in
                    Button { withAnimation(.snappy) { session.basket.choose(c.id, for: id, catalog: catalog) } } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            CardPicture(card: c, maxPixel: 320)
                            Text(catalog.set(c.setID)?.englishName ?? "").font(.caption.weight(.semibold)).lineLimit(2).multilineTextAlignment(.leading)
                            Text(c.number ?? "").font(.caption).foregroundStyle(.quiet)
                        }
                    }
                    .buttonStyle(.pressable).accessibilityLabel([c.title, catalog.set(c.setID)?.englishName, c.number].compactMap { $0 }.joined(separator: ", "))
                    .accessibilityIdentifier("scan-choice")
                }
            }
        }
    }
    private var byHand: some View {
        VStack(spacing: 10) {
            Button("Find it by name or number") { searching = true }.buttonStyle(.softPill).accessibilityIdentifier("scan-search")
            Button("Remove this scan", role: .destructive) { dismiss(); session.basket.remove(id) }.font(.subheadline.weight(.semibold)).frame(minHeight: 44)
        }
        .frame(maxWidth: .infinity)
    }

    private func side(_ title: String, @ViewBuilder _ picture: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.quiet)
            picture().shadow(color: theme.shadow, radius: 8, y: 5)
        }
    }

    /// What the scanner also thought of, then every other print of the same artwork: some reprints carry the original's
    /// picture and number, and only the owner knows which box theirs came from.
    private func choices(_ item: ScanItem, _ card: Card?, _ catalog: CatalogStore) -> [Card] {
        let prints: [Card] = card?.paintingID.map { catalog.cards(painting: $0) } ?? []
        var all: [Card] = item.alternatives.prefix(5).compactMap { catalog.card($0) }
        all += prints.filter { $0.language == card?.language }
        all += prints
        var seen: Set<String> = [item.cardID], out: [Card] = []
        for c in all where out.count < 12 && seen.insert(c.id).inserted { out.append(c) }
        return out
    }
}
