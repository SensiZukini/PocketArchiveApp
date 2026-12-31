import SwiftData
import SwiftUI

/// Brings a collection over from the Collectr app: read its file, look at what was found, then add it.
struct CollectrView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var context
    @Environment(\.theme) private var theme
    @Query private var holdings: [Holding]
    @Query private var wishes: [WishlistEntry]
    @Environment(\.portfolios) private var portfolios
    @State private var plan: CollectrPlan?
    @State private var choosing = false
    @State private var reading = false
    @State private var problem: String?
    @State private var saved: CollectrPlan.Saved?
    @State private var editing: Entry?
    @State private var asking = false

    private struct Entry: Identifiable { let id: Int }

    var body: some View {
        PageColumn(about: saved != nil ? "done" : plan != nil ? "found" : "") {
            if let saved { done(saved) }
            else if reading { looking }
            else if let plan { review(plan) }
            else { start }
        }
        .safeAreaInset(edge: .bottom) { if let plan, saved == nil, !reading { addBar(plan) } }
        .navigationTitle("Import from Collectr").navigationBarTitleDisplayMode(.inline)
        .filePicker(isPresented: $choosing) { read($0) } missed: { problem = "No file came over from the Files app." }
        .sheet(item: $editing) { e in CollectrSheet(plan: Binding(get: { plan }, set: { plan = $0 }), id: e.id) }
        .confirmationDialog(stillOpen, isPresented: $asking, titleVisibility: .visible) {
            Button("Look first") { editing = open.first.map { Entry(id: $0.id) } }
            Button("Add the others now") { add() }
        }
        .onAppear(perform: takeWaiting)
        .onChange(of: app.waitingImport) { takeWaiting() }
        .onChange(of: app.catalog == nil) { takeWaiting() }
        .sensoryFeedback(.success, trigger: saved.map { $0.copies + $0.sorted })
    }

    // MARK: Before

    @ViewBuilder private var start: some View {
        VStack(alignment: .leading, spacing: 10) {
            Lettering("Bring your cards over", .title)
            Text("Collectr writes your collection into one file. Put that file into the Pocket Archive folder on your iPhone, and it shows up here.").foregroundStyle(.quiet)
        }
        if app.catalog == nil {
            VStack(alignment: .leading, spacing: 12) {
                Note("Install the catalog pack first. The cards in the file are looked up in it.")
                NavigationLink(value: Route.dataStatus) { Text("Install catalog pack") }.buttonStyle(.pill)
            }
        } else {
            FilesHere(kind: "csv", gap: 28) { read($0) }
            FolderWay(steps: ["In Collectr, export your collection as a CSV file.", "Choose Save to Files, then On My iPhone and Pocket Archive.", "Come back to this page and tap the file."], file: "the file") { choosing = true }
            if let problem { Text(problem).font(.callout.weight(.medium)).accessibilityIdentifier("collectr-problem") }
        }
        Note("You see everything before it is added. What you have here stays as it is, and the file stays on this iPhone.")
    }

    private var looking: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large)
            Text("Looking up your cards…").font(.subheadline).foregroundStyle(.quiet)
        }
        .frame(maxWidth: .infinity).padding(.top, 120)
    }

    // MARK: What was found

    @ViewBuilder private func review(_ plan: CollectrPlan) -> some View {
        let open = plan.items.filter { $0.state == .open }, lost = plan.items.filter { $0.state == .missing }, out = plan.items.filter { $0.state == .leftOut }
        let known = plan.items.filter { $0.state == .known }, new = plan.change(have: have, here: portfolios).new
        VStack(alignment: .leading, spacing: 6) {
            Lettering(known.count == plan.items.count ? "All \(plan.items.count.formatted()) entries recognized" : "\(known.count.formatted()) of \(plan.items.count.formatted()) entries recognized", .title)
            Text("Collectr has one entry for each card and version.").font(.subheadline).foregroundStyle(.quiet)
        }
        .accessibilityElement(children: .combine).accessibilityIdentifier("collectr-found")
        if !open.isEmpty { list("Which card is it?", "The file doesn't say enough about \(open.count == 1 ? "this one" : "these"). Tap to choose.", open, new) }
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Where they go", subtitle: "Your portfolios in Collectr, and where each one goes here.")
            RowPanel {
                ForEach(plan.groups) { p in
                    MenuRow("\(p.name.isEmpty ? "No portfolio" : p.name) (\(p.count.formatted()))", goal(p.name), goals(p))
                        .font(.body).padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 50)
                    RowDivider(inset: 16)
                }
                Toggle(isOn: Binding(get: { self.plan?.onlyMissing ?? true }, set: { self.plan?.onlyMissing = $0 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Only add what's missing here").font(.body.weight(.medium))
                        Text("Copies you have already aren't added twice. If they are in no portfolio yet, they go into theirs.").font(.footnote).foregroundStyle(.quiet)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 11).accessibilityIdentifier("collectr-missing")
            }
        }
        if !lost.isEmpty { list("Not in the catalog", "Tap one to find it yourself. The others are left out.", lost, new) }
        if !out.isEmpty { list("Left out", "Tap one to take it in again.", out, new) }
        let sorted = known.filter { $0.variantID != nil }, unsorted = known.filter { $0.variantID == nil }
        if !unsorted.isEmpty { list("Which version is it?", "Collectr doesn't say. Choose now, or later in your collection.", unsorted, new) }
        if !sorted.isEmpty { list("Recognized", "Tap a card if it's the wrong one.", sorted, new) }
    }

    private func list(_ title: String, _ note: String, _ items: [CollectrPlan.Item], _ new: [Int: Int]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: title, subtitle: note)
            LongPanel(items: items) { i in
                Button { editing = Entry(id: i.id) } label: { row(i, new[i.id]) }.buttonStyle(.plain).accessibilityIdentifier("collectr-\(i.state)")
            }
        }
    }

    private func row(_ i: CollectrPlan.Item, _ new: Int?) -> some View {
        let card = (i.cardID ?? (i.state == .open ? i.options.first : nil)).flatMap { app.catalog?.card($0) }, known = i.state == .known
        let versions = known ? card.flatMap { c in app.catalog?.variants(card: c.id) } ?? [] : []
        return HStack(spacing: 13) {
            Group {
                if let card { CardPicture(card: card, maxPixel: 160) }
                else { CardShape().fill(theme.well).aspectRatio(63.0 / 88.0, contentMode: .fit).overlay { Image(systemName: "questionmark").foregroundStyle(.quiet) } }
            }
            .frame(width: 45)
            VStack(alignment: .leading, spacing: 2) {
                Lettering(known ? card?.title ?? i.row.name : i.row.name, .row).lineLimit(2).multilineTextAlignment(.leading)
                Text((known ? [card.flatMap { app.catalog?.set($0.setID)?.englishName }, card?.number] : [i.row.set, i.row.number]).compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.quiet).multilineTextAlignment(.leading)
                if i.state == .open { mark("Is this the one?") }
                else if i.foreign { Text(i.row.isPokemon ? "The catalog has English and Japanese cards" : "Not a Pokémon card").font(.footnote).foregroundStyle(.quiet) }
                else if known, i.variantID == nil { mark("Choose the version") }
                else if known, versions.count > 1, let v = versions.first(where: { $0.variantID == i.variantID }) { Text(v.name).font(.footnote.weight(.medium)).foregroundStyle(.quiet) }
            }
            Spacer(minLength: 6)
            if known, let plan {
                switch plan.goal(of: i) {
                case .own, .into, .collection:
                    if let new { if new > 1 { Text("\(new)×").font(.subheadline.weight(.semibold)) } } else { Text("Have it").font(.footnote.weight(.medium)).foregroundStyle(.quiet) }
                case .wishlist: Image(systemName: "star.fill").font(.footnote).foregroundStyle(theme.gold).accessibilityLabel("Wish")
                case .nowhere: Text("Left out").font(.footnote.weight(.medium)).foregroundStyle(.quiet)
                }
            }
            ChevronMark()
        }
        .padding(.horizontal, 16).padding(.vertical, 10).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
    private func mark(_ t: String) -> some View { Label(t, systemImage: "questionmark.circle.fill").font(.footnote.weight(.semibold)).foregroundStyle(theme.goldText) }

    private func goal(_ portfolio: String) -> Binding<CollectrPlan.Goal> {
        Binding(get: { plan?.groups.first { $0.name == portfolio }?.goal ?? .collection },
                set: { g in if let i = plan?.groups.firstIndex(where: { $0.name == portfolio }) { plan?.groups[i].goal = g } })
    }
    /// Its own portfolio first, then those you have, then what isn't one.
    private func goals(_ g: CollectrPlan.Group) -> [(name: String, value: CollectrPlan.Goal)] {
        [("Its own portfolio", .own)] + portfolios.filter { $0.name != g.title }.map { ("“\($0.name)”", .into($0.id)) } + [("No portfolio", .collection), ("Wishlist", .wishlist), ("Leave out", .nowhere)]
    }
    private var have: [CollectrPlan.Have] { holdings.map(CollectrPlan.have) }
    private var open: [CollectrPlan.Item] { (plan?.items ?? []).filter { $0.state == .open } }
    private var stillOpen: String { "\(plural(open.count, "entry", "entries")) still \(open.count == 1 ? "needs" : "need") a look" }

    private func addBar(_ plan: CollectrPlan) -> some View {
        let change = plan.change(have: have, here: portfolios), copies = change.newCopies, sorted = change.sortedCopies, wished = plan.newWishes(have: CollectrPlan.wished(wishes)).count
        let parts = [copies > 0 ? cardCount(copies) : nil, wished > 0 ? plural(wished, "wish", "wishes") : nil].compactMap { $0 }
        let words = parts.isEmpty ? sorted > 0 ? "Sort \(cardCount(sorted)) into portfolios" : "Nothing new to add" : "Add \(parts.joined(separator: " and "))" + (sorted > 0 ? ", sort \(sorted.formatted())" : "")
        return ActionBar {
            Button { if open.isEmpty { add() } else { asking = true } } label: { Text(words) }
                .buttonStyle(.pill).disabled(parts.isEmpty && sorted == 0).accessibilityIdentifier("collectr-add")
        }
    }

    // MARK: After

    private func done(_ s: CollectrPlan.Saved) -> some View {
        let left = (plan?.items ?? []).filter { $0.state == .open || $0.state == .missing }.count
        return VStack(spacing: 14) {
            Image(systemName: "checkmark").font(.system(size: 34, weight: .heavy)).foregroundStyle(Color(hex: "14121F"))
                .frame(width: 84, height: 84).background(theme.gold, in: Circle()).accessibilityHidden(true)
            Lettering(s.copies > 0 ? "\(cardCount(s.copies)) added" : s.sorted > 0 ? "\(cardCount(s.sorted)) sorted" : "\(plural(s.wishes, "wish", "wishes")) added", .title).accessibilityIdentifier("collectr-done")
            Text(told(s)).font(.subheadline).foregroundStyle(.quiet).multilineTextAlignment(.center)
            CameTrue()
            VStack(spacing: 10) {
                let owned = s.copies + s.sorted > 0
                Button("See my \(owned ? "collection" : "wishlist")") {
                    if owned { app.openCollection() } else { app.selectedTab = .profile; app.profilePath = NavigationPath([Route.lists, .wishlist]) }
                }
                .buttonStyle(.pill)
                if left > 0 { Button("Go on with \(plural(left, "entry", "entries")) left out") { withAnimation { saved = nil } }.buttonStyle(.softPill) }
                Button("Take it back") { undo(s) }.font(.subheadline.weight(.semibold)).frame(minHeight: 44).accessibilityIdentifier("collectr-undo")
            }
            .padding(.top, 10)
        }
        .frame(maxWidth: .infinity).padding(.top, 60)
    }
    private func told(_ s: CollectrPlan.Saved) -> String {
        [s.copies > 0 && s.sorted > 0 ? "\(cardCount(s.sorted)) you had already went into their portfolios." : nil,
                s.copies + s.sorted > 0 && s.wishes > 0 ? "And \(plural(s.wishes, "wish", "wishes")) on your wishlist." : nil,
                s.portfolios.isEmpty ? nil : "You find them in \(s.portfolios.map { "“\($0.name)”" }.formatted(.list(type: .and))).",
                s.unsorted == 0 ? nil : "\(plural(s.unsorted, "entry has", "entries have")) no version yet: Collectr didn't say which. Your collection shows them on top."]
            .compactMap { $0 }.joined(separator: " ")
    }

    // MARK: Doing it

    /// A file that was shared to the app or opened from Files.
    private func takeWaiting() {
        guard let url = app.waitingImport, app.catalog != nil else { return }
        app.waitingImport = nil; saved = nil
        read(url)
    }

    private func read(_ url: URL) {
        guard let catalog = app.catalog, !reading else { return }
        reading = true; problem = nil; plan = nil
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<CollectrPlan, Error> in
                Result {
                    let scoped = url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    guard (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 < 50_000_000 else { throw CollectrFile.Problem.notCollectr }
                    let data = try Data(contentsOf: url)
                    // What another app shares, or the picker copies, comes in a folder "Inbox" or "…-Inbox". That copy has done its work.
                    if url.deletingLastPathComponent().lastPathComponent.hasSuffix("Inbox") { try? FileManager.default.removeItem(at: url) }
                    return CollectrPlan(try CollectrFile.rows(data), catalog: catalog)
                }
            }.value
            withAnimation {
                reading = false
                switch result { case .success(let p): plan = p; case .failure(let e): problem = e.localizedDescription }
            }
        }
    }

    private func add() {
        guard let plan, let catalog = app.catalog else { return }
        do { let s = try plan.save(in: context, catalog: catalog); withAnimation(.snappy) { saved = s } } catch { problem = error.localizedDescription }
    }

    private func undo(_ s: CollectrPlan.Saved) {
        s.unsort()
        for r in s.records { app.remove(r) }
        try? context.save()
        withAnimation(.snappy) { saved = nil }
    }
}

/// One entry of the file beside the card it was taken for, and the others it may be.
private struct CollectrSheet: View {
    @Binding var plan: CollectrPlan?
    @State var id: Int
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var searching = false
    /// Goes on with the next one nobody knows yet, once this one is settled.
    @State private var going = false

    private var open: [CollectrPlan.Item] { (plan?.items ?? []).filter { $0.state == .open } }
    private func next() { if going, let i = open.first { withAnimation(.snappy) { id = i.id } } else { dismiss() } }

    var body: some View {
        PaperNavigationStack {
            ScrollView {
                if let item = plan?.items.first(where: { $0.id == id }), let catalog = app.catalog {
                    VStack(alignment: .leading, spacing: 26) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("In Collectr").font(.footnote.weight(.semibold)).foregroundStyle(.quiet)
                            Lettering(item.row.name, .title).fits(3, downTo: 0.7)
                            Text([item.row.set, item.row.number].filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.quiet)
                            Text([item.row.detail, item.row.portfolio].filter { !$0.isEmpty }.joined(separator: " · ")).font(.subheadline).foregroundStyle(.quiet)
                        }
                        .accessibilityElement(children: .combine)
                        if let card = item.cardID.flatMap(catalog.card), !item.leftOut { match(card, item, catalog) }
                        let others = catalog.cards(ids: item.options).filter { $0.id != item.cardID }
                        if !others.isEmpty { choices(others, item.cardID == nil ? "Which one is it?" : "Or is it one of these?", catalog) }
                        VStack(spacing: 10) {
                            Button("Find it by name or number") { searching = true }.buttonStyle(.softPill).accessibilityIdentifier("collectr-search")
                            if item.state != .missing {
                                Button(item.leftOut ? "Take it in again" : "Leave it out") { plan?.leaveOut(!item.leftOut, id); if !item.leftOut { next() } }
                                    .font(.subheadline.weight(.semibold)).frame(minHeight: 44).accessibilityIdentifier("collectr-leave")
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(Metrics.margin).pageWide()
                }
            }
            .id(id)   // the next one starts at its top
            .tint(theme.accent)
            .navigationTitle(going && !open.isEmpty ? "\(open.count) to choose" : "Entry").navigationBarTitleDisplayMode(.inline)
            .onAppear { going = going || open.contains { $0.id == id } }
            .safeAreaInset(edge: .bottom) {
                if plan?.items.first(where: { $0.id == id })?.state == .known {
                    ActionBar { Button("That's the one") { next() }.buttonStyle(.pill).accessibilityIdentifier("collectr-confirm") }
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .sheet(isPresented: $searching) {
                CardPickerSheet { ref in if let c = app.catalog { plan?.choose(ref.cardID, version: ref.variantID, for: id, catalog: c) } }
            }
        }
    }

    private func match(_ card: Card, _ item: CollectrPlan.Item, _ catalog: CatalogStore) -> some View {
        let versions = catalog.variants(card: card.id)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                CardPicture(card: card, maxPixel: 500).frame(width: 130).shadow(color: theme.shadow, radius: 8, y: 5)
                VStack(alignment: .leading, spacing: 4) {
                    Text("The match").font(.footnote.weight(.semibold)).foregroundStyle(.quiet)
                    Lettering(card.title, .row).lineLimit(3)
                    if let ja = card.subtitle { Text(ja).font(.footnote).foregroundStyle(.quiet) }
                    Text([catalog.set(card.setID)?.englishName, card.number].compactMap { $0 }.joined(separator: " · ")).font(.footnote).foregroundStyle(.quiet)
                    if versions.count == 1, let only = versions.first { Text(only.name).font(.footnote.weight(.medium)).foregroundStyle(.quiet) }
                }
            }
            if versions.count > 1 || item.variantID == nil {
                RowPanel {
                    MenuRow("Version", Binding(get: { item.variantID }, set: { plan?.setVersion($0, for: id) }), [("Not sure", nil)] + versions.map { ($0.name, Optional($0.variantID)) })
                        .font(.body).padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 50)
                }
                if item.variantID == nil { Note("Collectr doesn't say which version you have. You can choose it now, or later in your collection.") }
            }
        }
    }

    private func choices(_ cards: [Card], _ title: String, _ catalog: CatalogStore) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: title, subtitle: "Check the set and the number at the foot of your card.")
            LongGrid(items: cards, columns: 3, spacing: 12, between: 18, about: 190) { c in
                Button { withAnimation(.snappy) { plan?.choose(c.id, for: id, catalog: catalog) } } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        CardPicture(card: c, maxPixel: 320)
                        Text(catalog.set(c.setID)?.englishName ?? "").font(.caption.weight(.semibold)).lineLimit(3).multilineTextAlignment(.leading)
                        Text(c.number ?? "").font(.caption).foregroundStyle(.quiet)
                    }
                }
                .buttonStyle(.pressable).accessibilityLabel([c.title, catalog.set(c.setID)?.englishName, c.number].compactMap { $0 }.joined(separator: ", "))
                .accessibilityIdentifier("collectr-option")
            }
        }
    }
}
