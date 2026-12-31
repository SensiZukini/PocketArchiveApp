import SwiftData
import SwiftUI

/// Where card pictures come from: the pack, or CardCorpus while browsing. And what they take up.
struct PicturesView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @State private var stock: PictureStock?
    @State private var loading: (done: Int, all: Int)?
    @State private var work: Task<Void, Never>?
    @State private var lacking = 0
    @State private var asking: Asked?
    @State private var removing = false
    @State private var problem: String?
    private enum Asked: Identifiable { case loaded, pack; var id: Self { self } }
    private var supply: PictureSupply { .shared }

    var body: some View {
        PageColumn {
            if OnlineSource.pictures.isBuiltIn() { VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "Load while you browse", subtitle: "Card pictures your pack doesn't have, and set logos, come from CardCorpus when a page shows them. Each one is loaded once and stays on this iPhone.")
                SegmentBar(selection: Binding(get: { supply.mode }, set: { supply.choose($0) }), segments: PictureSupply.Mode.allCases.map { Segment(value: $0, title: $0.title) })
                    .accessibilityIdentifier("picture-mode")
                Note("CardCorpus sees which pictures are asked for and your internet address, so it could tell which cards you look at or have. The app sends no name and no ID.")
            } }
            if let s = stock {
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "On this iPhone")
                    VStack(alignment: .leading, spacing: 12) {
                        ProgressRow(title: "All card pictures", have: s.here, total: s.all)
                        fact("From the pack", s.pack, s.packBytes)
                        fact("Loaded while browsing", s.loaded, s.loadedBytes)
                    }
                    .surface().accessibilityIdentifier("picture-stock")
                }
                if s.mine > 0 { yours(s) }
                if s.packBytes > 0 || s.loadedBytes > 0 { space(s) }
            } else { ProgressView().frame(maxWidth: .infinity).padding(.top, 40) }
            if let problem { Text(problem).font(.callout.weight(.medium)) }
        }
        .navigationTitle("Card pictures").navigationBarTitleDisplayMode(.inline)
        .task { await app.installer.look(); await count() }
        .onDisappear { work?.cancel() }
        .confirmationDialog(asking == .pack ? "Remove the pack's pictures?" : "Remove the loaded pictures?", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { a in
            Button("Remove", role: .destructive) { remove(a) }
        } message: { a in
            Text(a == .loaded ? "They load again when a page shows them."
                : "Pictures of your cards stay. The others load again when a page shows them, so you need a connection for that. To get them all back, add the pack's files again.")
        }
    }

    // MARK: Your cards

    @ViewBuilder private func yours(_ s: PictureStock) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Your cards", subtitle: "Your collection, wishlist, binders and lists, with every version of each card.")
            VStack(alignment: .leading, spacing: 12) {
                ProgressRow(title: "Pictures on this iPhone", have: s.mine - s.missing.count, total: s.mine)
                if let loading {
                    HStack(spacing: 12) {
                        Text("Loading \(min(loading.done + 1, loading.all).formatted()) of \(loading.all.formatted())").font(.subheadline.weight(.medium)).monospacedDigit()
                        Spacer(minLength: 0)
                        Button("Stop") { work?.cancel() }.font(.subheadline.weight(.semibold)).hitTarget().accessibilityIdentifier("stop-loading")
                    }
                } else if !s.missing.isEmpty {
                    Button("Load \(plural(s.missing.count, "picture"))\(s.missingBytes > 0 ? " · " + size(s.missingBytes) : "")") { load(s.missing) }.buttonStyle(.softPill).disabled(!supply.isOpen).accessibilityIdentifier("load-mine")
                    Note(supply.isOpen ? "Then they're also there without a connection." : supply.absence == .switchedOff ? "Loading is switched off above." : supply.absence == .waitsForWiFi ? "You're not on Wi‑Fi." : "You're offline.")
                }
                if lacking > 0, loading == nil { Note("\(plural(lacking, "picture")) couldn't be loaded. Try again later.") }
            }
            .surface()
        }
    }

    private func load(_ urls: [URL]) {
        lacking = 0; loading = (0, urls.count)
        work = Task {
            let left = await OnlinePictures.shared.collect(urls) { n in Task { @MainActor in if let l = loading, n > l.done { loading = (n, l.all) } } }
            await count()   // before it says that it's done, or the button for the pictures that just came is back for a moment
            loading = nil
            if !Task.isCancelled { lacking = left }
        }
    }

    // MARK: Room

    private func space(_ s: PictureStock) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Free up space")
            RowPanel {
                if s.loadedBytes > 0 {
                    row("Remove loaded pictures", "Frees \(size(s.loadedBytes))", .loaded).accessibilityIdentifier("remove-loaded")
                    if s.packBytes > 0 { RowDivider() }
                }
                if s.packBytes > 0 {
                    let why = supply.mode == .off ? "Only while loading is on, or they'd be gone" : app.installer.unfinished != nil ? "Not while an unfinished pack waits" : nil
                    row("Remove the pack's pictures", why ?? "Frees about \(size(max(s.packBytes - s.minePackBytes, 0)))", .pack).disabled(why != nil || app.installer.busy).accessibilityIdentifier("remove-pack-pictures")
                }
            }
            if removing { HStack(spacing: 10) { ProgressView(); Text("Removing pictures").font(.subheadline.weight(.medium)) } }
        }
        .disabled(removing || loading != nil)
    }
    private func row(_ title: String, _ detail: String, _ a: Asked) -> some View {
        Button { asking = a } label: { RowLabel(title: title, detail: detail, symbol: "trash.fill", chevron: false) }.buttonStyle(.plain)
    }

    private func remove(_ a: Asked) {
        let mine = PictureStock.pictures(of: cards, app.catalog)
        removing = true; problem = nil
        Task {
            if a == .pack { problem = await app.installer.removePictures(except: mine) } else { await OnlinePictures.shared.forget() }
            await count()
            removing = false
        }
    }

    // MARK: Counting

    private var cards: Set<String> { PictureStock.cards(in: context) }
    private func count() async {
        guard let catalog = app.catalog else { return }
        let cards = cards
        stock = await Task.detached(priority: .userInitiated) { PictureStock(catalog, cards: cards) }.value
    }
    private func fact(_ k: String, _ n: Int, _ bytes: Int) -> some View {
        HStack(alignment: .firstTextBaseline) { Text(k).foregroundStyle(.quiet); Spacer(minLength: 12); Text(n == 0 ? "None" : "\(n.formatted()) · \(size(bytes))").fontWeight(.medium).multilineTextAlignment(.trailing) }
            .font(.subheadline).accessibilityElement(children: .combine)
    }
    private func size(_ bytes: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file) }
}

/// What there is of the catalog's pictures, and where.
struct PictureStock: Sendable {
    var all = 0, here = 0
    var pack = 0, packBytes = 0
    var loaded = 0, loadedBytes = 0
    /// Of the cards someone has to do with.
    var mine = 0, minePackBytes = 0, missing: [URL] = [], missingBytes = 0

    init(_ catalog: CatalogStore, cards: Set<String>, online: OnlinePictures = .shared) {
        let sizes = catalog.pictureSizes(), kept = online.loaded(), packed = online.packed(), mine = catalog.pictures(ofCards: cards)
        all = sizes.count
        for id in packed { if let b = sizes[id] { pack += 1; packBytes += b; if mine.contains(id) { minePackBytes += b } } }
        loaded = kept.count; loadedBytes = kept.values.reduce(0, +)
        here = pack + kept.keys.lazy.filter { sizes[$0] != nil && !packed.contains($0) }.count
        for id in mine.sorted() where sizes[id] != nil {
            self.mine += 1
            if !packed.contains(id), kept[id] == nil, let url = catalog.imageURL(id) { missing.append(url); missingBytes += sizes[id] ?? 0 }
        }
    }

    /// The cards in the collection, on the wishlist, in binders and in lists.
    @MainActor static func cards(in context: ModelContext) -> Set<String> {
        var out = Set(((try? context.fetch(FetchDescriptor<Holding>())) ?? []).map(\.cardID))
        out.formUnion(((try? context.fetch(FetchDescriptor<WishlistEntry>())) ?? []).compactMap(\.cardID))
        for b in (try? context.fetch(FetchDescriptor<Binder>())) ?? [] { let l = b.layout; out.formUnion((l.placedRefs + l.tray).map(\.cardID)) }
        for l in (try? context.fetch(FetchDescriptor<UserList>())) ?? [] where l.holdsCards { out.formUnion(l.cardIDs) }
        return out
    }
    static func pictures(of cards: Set<String>, _ catalog: CatalogStore?) -> Set<String> { catalog?.pictures(ofCards: cards) ?? [] }
}
