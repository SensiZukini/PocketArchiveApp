import SwiftUI
import SwiftData
import PhotosUI
import UniformTypeIdentifiers

struct ProfileTab: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $model.profilePath) {
            ProfileHome().routeDestinations()
        }
    }
}

struct ProfileHome: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.modelContext) private var context
    @Query private var profiles: [UserProfile]
    @Query(sort: \Holding.updatedAt, order: .reverse) private var holdings: [Holding]
    @Query private var lists: [UserList]
    @Query(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }, sort: \WishlistEntry.priority) private var wanted: [WishlistEntry]

    var body: some View {
        PageColumn(spacing: 24) {
            TrainerCard(profile: profiles.first, holdings: holdings)
            VStack(spacing: 12) {
                let copies = holdings.reduce(0) { $0 + $1.quantity }
                shelf("Collection", copies == 0 ? "The cards you own" : "\(cardCount(copies)) you own", empty: "square.stack.fill",
                      cards: newest(holdings.map(\.cardID)), route: .collection)
                shelf("Lists", lists.isEmpty && wanted.isEmpty ? "Your wishlist, and lists of your own" : "\(cardCount(wanted.count)) wanted, \(plural(lists.count, "list"))", empty: "star.fill",
                      cards: newest(wanted.compactMap(\.cardID)), route: .lists)
            }
            if app.gates.isOpen(.catalog) || app.catalog != nil {
                panel {
                    if app.gates.isOpen(.catalog) {
                        NavigationLink(value: Route.page(.stats)) { RowLabel(title: "Collection statistics", symbol: "chart.bar.fill", energy: .water) }.buttonStyle(.plain)
                        if app.catalog != nil { RowDivider() }
                    }
                    if app.catalog != nil {
                        NavigationLink(value: Route.imageHealth) { RowLabel(title: "Image health", detail: "Which cards have their own picture", symbol: "photo.fill", energy: .grass) }.buttonStyle(.plain)
                        RowDivider()
                        NavigationLink(value: Screen.imageReview) { RowLabel(title: "Image review", detail: "Pictures you reported", symbol: "exclamationmark.bubble.fill", energy: .fighting) }.buttonStyle(.plain)
                    }
                }
            }
            panel {
                NavigationLink(value: Screen.settings) { RowLabel(title: "Settings", detail: "Starter, appearance, defaults, backup", symbol: "gearshape.fill", energy: .steel) }.buttonStyle(.plain).accessibilityIdentifier("open-settings")
                RowDivider()
                NavigationLink(value: Route.dataStatus) { RowLabel(title: "Data status", detail: app.catalog == nil ? "Install your catalog pack" : "Catalog pack and what it includes", symbol: "externaldrive.fill", energy: .electric) }
                    .buttonStyle(.plain).accessibilityIdentifier("open-data-status")
                RowDivider()
                NavigationLink(value: Route.about) { RowLabel(title: "About and sources", symbol: "info", energy: .normal) }.buttonStyle(.plain)
            }
            Note("Guest mode: everything stays on this iPhone. Accounts and cloud sync need a server, and this build has none configured.")
        }
        .navigationTitle("Profile").navigationBarTitleDisplayMode(.inline)
        .toolbar { if let p = profiles.first { NavigationLink("Edit", value: Screen.editProfile(p)).accessibilityLabel("Edit profile") } }
        .task { if profiles.isEmpty { context.insert(UserProfile()) } }   // an empty profile record, not sample data
    }

    /// The first three different cards, in the order given.
    private func newest(_ ids: [String]) -> [Card] {
        var first: [String] = []
        for id in ids where !first.contains(id) { first.append(id); if first.count == 3 { break } }
        return app.catalog?.cards(ids: first) ?? []
    }

    /// A door to a place of its own: its name, what is in it, and a hand of its cards.
    private func shelf(_ title: String, _ detail: String, empty symbol: String, cards: [Card], route: Route) -> some View {
        NavigationLink(value: route) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Lettering(title, .title).lineLimit(1).minimumScaleFactor(0.7)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !typeSize.isAccessibilitySize {
                    if cards.isEmpty { PocketFan(symbol: symbol, width: 46) } else { CardFan(cards: cards, width: 56) }
                }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .surface(padding: 16).contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine).accessibilityIdentifier("open-\(title.lowercased())")
    }

    private func panel<C: View>(@ViewBuilder _ content: @escaping () -> C) -> some View { RowPanel(content: content) }
}

/// Who you are as a collector, laid out like a card: banner, portrait, name, level, figures.
struct TrainerCard: View {
    let profile: UserProfile?
    let holdings: [Holding]
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    var body: some View {
        let cards = app.catalog?.cards(ids: Array(Set(holdings.map(\.cardID)))) ?? []
        let targets = CollectorLevel.uniqueTargets(holdings)
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let d = profile?.bannerData, let img = UIImage(data: d) { Color.clear.overlay { Image(uiImage: img).resizable().scaledToFill() }.clipped() }
                else {
                    theme.palette.energy.field.overlay(alignment: .trailing) {
                        Image(systemName: theme.palette.energy.symbol).font(.system(size: 170, weight: .bold)).foregroundStyle(.white.opacity(0.14)).offset(x: 30, y: 10)
                    }
                    .clipped()
                }
            }
            .frame(height: 118).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .bottom, spacing: 14) {
                    Avatar(data: profile?.avatarData).frame(width: 84, height: 84)
                        .overlay(Circle().strokeBorder(theme.surface, lineWidth: 4).padding(-4))
                    VStack(alignment: .leading, spacing: 0) {
                        Lettering(profile?.name.isEmpty == false ? profile!.name : "Guest collector", .title).lineLimit(1).minimumScaleFactor(0.6)
                    }
                    .padding(.bottom, 2)
                }
                .padding(.top, -38)
                if let bio = profile?.bio, !bio.isEmpty { Text(bio).font(.callout).foregroundStyle(.secondary) }
                LevelBar(targets: targets)
                HStack(spacing: 0) {
                    figure(holdings.reduce(0) { $0 + $1.quantity }, "copies")
                    figure(Set(cards.compactMap(\.paintingID)).count, "artworks")
                    figure(Set(cards.map(\.setID)).count, "sets")
                    figure(Set(cards.compactMap(\.credit)).count, "artists")
                }
            }
            .padding(18)
        }
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
        .shadow(color: theme.shadow, radius: 12, y: 5)
    }
    private func figure(_ n: Int, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(n.formatted()).font(.number).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

struct Avatar: View {
    let data: Data?
    @Environment(\.theme) private var theme
    var body: some View {
        ZStack {
            theme.palette.energy.field
            if let data, let img = UIImage(data: data) { Color.clear.overlay { Image(uiImage: img).resizable().scaledToFill() } }
            else { Image(systemName: "person.fill").resizable().scaledToFit().foregroundStyle(.white.opacity(0.92)).padding(20) }
        }
        .clipShape(Circle()).accessibilityElement(children: .ignore).accessibilityLabel("Avatar")
    }
}

struct ProfileEditor: View {
    @Bindable var profile: UserProfile
    @Environment(\.theme) private var theme
    @State private var avatarItem: PhotosPickerItem?
    @State private var bannerItem: PhotosPickerItem?
    var body: some View {
        Form {
            Section {
                TextField("Name", text: $profile.name)
                TextField("A line about your collection", text: $profile.bio, axis: .vertical)
                Picker("Preferred language", selection: $profile.preferredLanguage) { ForEach(LanguageScope.allCases) { Text($0.label).tag($0.rawValue) } }
            }
            .listRowBackground(theme.surface)
            Section("Portrait") {
                HStack(spacing: 16) {
                    Avatar(data: profile.avatarData).frame(width: 72, height: 72)
                    PhotosPicker("Choose a photo", selection: $avatarItem, matching: .images)
                }
                if profile.avatarData != nil { Button("Remove portrait", role: .destructive) { profile.avatarData = nil } }
            }
            .listRowBackground(theme.surface)
            Section {
                if let d = profile.bannerData, let img = UIImage(data: d) {
                    Color.clear.frame(height: 100).overlay { Image(uiImage: img).resizable().scaledToFill() }.clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                PhotosPicker("Choose a banner", selection: $bannerItem, matching: .images)
                if profile.bannerData != nil { Button("Remove banner", role: .destructive) { profile.bannerData = nil } }
            } header: { Text("Banner") } footer: { Text("Photos are centre-cropped and re-encoded on this iPhone, which strips location and other metadata.") }
            .listRowBackground(theme.surface)
        }
        .tint(theme.accent)
        .navigationTitle("Edit profile").navigationBarTitleDisplayMode(.inline)
        .onChange(of: avatarItem) { Task { profile.avatarData = await ImageSanitizer.load(avatarItem, aspect: 1, maxSide: 512) } }
        .onChange(of: bannerItem) { Task { profile.bannerData = await ImageSanitizer.load(bannerItem, aspect: 3, maxSide: 1500) } }
    }
}

enum ImageSanitizer {
    /// Decodes, center-crops to `aspect` (w/h), resizes, and re-encodes as JPEG: no EXIF/GPS survives.
    static func load(_ item: PhotosPickerItem?, aspect: CGFloat, maxSide: CGFloat) async -> Data? {
        guard let item, let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) else { return nil }
        let s = img.size
        let crop: CGRect = s.width / s.height > aspect
            ? CGRect(x: (s.width - s.height * aspect) / 2, y: 0, width: s.height * aspect, height: s.height)
            : CGRect(x: 0, y: (s.height - s.width / aspect) / 2, width: s.width, height: s.width / aspect)
        let scale = min(1, maxSide / max(crop.width, crop.height))
        let out = CGSize(width: crop.width * scale, height: crop.height * scale)
        let r = UIGraphicsImageRenderer(size: out)
        return r.jpegData(withCompressionQuality: 0.85) { _ in
            img.draw(in: CGRect(x: -crop.minX * scale, y: -crop.minY * scale, width: s.width * scale, height: s.height * scale))
        }
    }
}

struct SettingsView: View {
    @AppStorage("appearance") private var appearance = AppearanceMode.system.rawValue
    @AppStorage("palette") private var palette = Palette.gallery.rawValue
    @AppStorage("style") private var style = ThemeStyle.colorful.rawValue
    @AppStorage("density") private var density = Density.regular.rawValue
    @AppStorage("ghostMissing") private var ghostMissing = true
    @AppStorage("defaultCondition") private var defaultCondition = CardCondition.nm.rawValue
    @AppStorage("currency") private var currency = "USD"
    @AppStorage("printPaper") private var paper = Paper.a4.rawValue
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme

    var body: some View {
        @Bindable var app = app
        PageColumn(light: PageLight(colors: theme.palette.energy.glow, height: 360)) {
            group("Choose your starter") {
                HStack(spacing: 12) { ForEach(Palette.allCases) { starter($0) } }
            }
            group("Appearance") {
                SegmentBar(selection: $appearance, segments: AppearanceMode.allCases.map { Segment(value: $0.rawValue, title: $0.rawValue.capitalized) })
                RowPanel {
                    toggle("Light from the artwork", "Card pictures colour the top of each page. Off keeps a hint of it.",
                           Binding(get: { style == ThemeStyle.colorful.rawValue }, set: { style = ($0 ? ThemeStyle.colorful : .subtle).rawValue }))
                }
                Note("Text size and Reduce Motion follow your iPhone's Accessibility settings.")
            }
            group("Card size") {
                SegmentBar(selection: $density, segments: Density.allCases.map { Segment(value: $0.rawValue, title: $0.title) })
                RowPanel { toggle("Ghost missing cards", "On pages you've started, cards you don't have fade back.", $ghostMissing) }
            }
            group("Defaults") {
                RowPanel {
                    choice("Card language", $app.scope) { Text("English").tag(LanguageScope.en); Text("Japanese").tag(LanguageScope.ja); Text("Both").tag(LanguageScope.both) }
                    RowDivider(inset: 16)
                    choice("Condition of new copies", $defaultCondition) { ForEach(CardCondition.allCases) { Text($0.title).tag($0.rawValue) } }
                    RowDivider(inset: 16)
                    choice("Currency", $currency) { ForEach(["USD", "EUR", "GBP", "JPY", "CAD", "AUD"], id: \.self) { Text($0) } }
                    RowDivider(inset: 16)
                    choice("Paper for binder inserts", $paper) { ForEach(Paper.allCases) { Text($0.title).tag($0.rawValue) } }
                }
            }
            group("Your data") {
                RowPanel {
                    NavigationLink(value: Screen.backup) { RowLabel(title: "Backup and restore", detail: "Save everything you've recorded to a file", symbol: "arrow.up.doc.fill", energy: .water) }.buttonStyle(.plain)
                }
                if !app.gates.isOpen(.scanner) { Note("The scanner is not part of this build: it hasn't passed validation on iPhone.") }
            }
        }
        .sensoryFeedback(.selection, trigger: palette)
        .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
    }

    private func starter(_ p: Palette) -> some View {
        let on = palette == p.rawValue
        return Button { withAnimation(.snappy) { palette = p.rawValue } } label: {
            VStack(spacing: 9) {
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(p.energy.field).frame(height: 86)
                    .overlay { Image(systemName: p.energy.symbol).font(.system(size: 34, weight: .bold)).foregroundStyle(.white) }
                    .overlay { RoundedRectangle(cornerRadius: 21, style: .continuous).strokeBorder(on ? theme.ink : .clear, lineWidth: 2.5).padding(-5) }
                Text(p.title).font(.subheadline.weight(on ? .bold : .medium)).foregroundStyle(.primary)
            }
            .padding(.top, 5)
        }
        .buttonStyle(.pressable).accessibilityIdentifier("starter-\(p.rawValue)").accessibilityAddTraits(on ? .isSelected : [])
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) { SectionHeader(title: title); content() }
    }
    private func toggle(_ title: String, _ detail: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.body.weight(.medium)); Text(detail).font(.footnote).foregroundStyle(.secondary) }
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
    }
    private func choice<V: Hashable, C: View>(_ title: String, _ value: Binding<V>, @ViewBuilder _ options: () -> C) -> some View {
        HStack {
            Text(title).font(.body)
            Spacer(minLength: 8)
            Picker(title, selection: value, content: options).pickerStyle(.menu).labelsHidden()
        }
        .padding(.leading, 16).padding(.trailing, 4).frame(minHeight: 50)
    }
}

struct DataStatusView: View {
    @Environment(AppModel.self) private var app
    @State private var importing = false
    @State private var progress: PackProgress?
    @State private var message: String?
    @State private var task: Task<Void, Never>?
    @State private var localPacks: [URL] = []
    @Environment(\.theme) private var theme

    /// "2.0.0 (57)": the build number is the CI run that made the IPA, so it matches the release name.
    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    var body: some View {
        PageColumn {
            if let c = app.catalog {
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Installed catalog")
                    VStack(alignment: .leading, spacing: 10) {
                        fact("Source", "\(c.meta["source"] ?? "") \(c.meta["source_version"] ?? "")")
                        fact("Built", c.meta["built_at"].map { longDate(String($0.prefix(10))) } ?? "–")
                        fact("Snapshot", String((c.meta["source_snapshot_sha256"] ?? "").prefix(12)))
                        fact("Prices", app.gates.isOpen(.prices) ? "Live (TCGplayer, Cardmarket)" : "Not connected")
                        fact("App version", Self.appVersion)
                    }
                    .surface()
                    if c.isFixture { Note("Test fixture: not a production catalog.") }
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: app.catalog == nil ? "Install your catalog pack" : "Install a newer pack",
                              subtitle: "Copy the .papack file to this iPhone with Files, OneDrive, iCloud Drive, Finder or Apple Devices, then choose it here.")
                // Packs copied in over USB (Apple Devices / Finder file sharing) land in Documents.
                if !localPacks.isEmpty {
                    RowPanel {
                        ForEach(localPacks, id: \.self) { url in
                            Button { start(url) } label: { RowLabel(title: "Install \(url.lastPathComponent)", detail: "Found on this iPhone", symbol: "shippingbox.fill", energy: .electric, chevron: false) }
                                .buttonStyle(.plain).disabled(task != nil).accessibilityIdentifier("install-local-pack")
                            if url != localPacks.last { RowDivider() }
                        }
                    }
                }
                if let p = progress {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Checking and copying \(p.done.formatted()) of \(p.total.formatted()) files").font(.subheadline.weight(.medium))
                        ProgressTrack(value: Double(p.bytes) / Double(max(p.totalBytes, 1)))
                        Button("Cancel import", role: .destructive) { task?.cancel() }.font(.subheadline.weight(.semibold))
                    }
                    .surface()
                } else {
                    Button("Choose pack file") { importing = true }.buttonStyle(.pill).disabled(task != nil).accessibilityIdentifier("choose-pack")
                }
                if let message { Text(message).font(.callout.weight(.medium)).accessibilityIdentifier("import-message") }
                Note("The import checks free space and every file's checksum. It can resume if interrupted, and only switches catalogs once everything is verified.")
            }
            if let c = app.catalog {
                let gates = c.gates().filter { $0.section != "era_logos" }   // packs built before eras took their logos from the set logos
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "What this catalog includes", subtitle: "Sections open only when their data passed its checks.")
                    RowPanel {
                        ForEach(gates) { g in
                            let open = app.gates.isOpen(Feature(rawValue: g.section) ?? .historyMuseum)
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Image(systemName: open ? "checkmark.circle.fill" : "minus.circle").foregroundStyle(open ? theme.gold : Color.primary.opacity(0.3))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(g.section.replacingOccurrences(of: "_", with: " ").capitalized).font(.body.weight(.medium))
                                    Text(g.reason).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .accessibilityElement(children: .combine).accessibilityValue(open ? "Open" : "Closed")
                            if g != gates.last { RowDivider(inset: 46) }
                        }
                    }
                }
            } else { fact("App version", Self.appVersion).padding(.horizontal, 4) }
        }
        .navigationTitle("Data status").navigationBarTitleDisplayMode(.inline)
        // Any file: providers like OneDrive don't always tag .papack with our type, which greys it out.
        // The importer checks the PAPACK01 header itself and rejects anything else.
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { start(url) }
        }
        .onAppear(perform: findLocalPacks)
        .task(id: app.pendingPack) {
            guard let url = app.pendingPack, task == nil else { return }
            app.pendingPack = nil
            start(url)
        }
        .accessibilityIdentifier("data-status")
    }

    private func fact(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline) { Text(k).foregroundStyle(.secondary); Spacer(minLength: 12); Text(v).fontWeight(.medium).multilineTextAlignment(.trailing).textSelection(.enabled) }
            .font(.subheadline).accessibilityElement(children: .combine)
    }

    func findLocalPacks() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        localPacks = ((try? FileManager.default.contentsOfDirectory(at: docs, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "papack" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func start(_ url: URL) {
        message = nil
        task = Task { @MainActor in
            do {
                let m = try await PackImporter().importPack(from: url) { p in Task { @MainActor in if task != nil { progress = p } } }
                message = "Installed catalog pack \(m.pack_version)."
                app.reloadCatalog()
            } catch is CancellationError {
                message = "Import paused. Choose the same file again to resume."
            } catch {
                message = error.localizedDescription
            }
            progress = nil; task = nil
        }
    }
}

struct ImageHealthView: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        PageColumn {
            if let c = app.catalog {
                let h = c.imageHealth()
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Cards")
                    VStack(alignment: .leading, spacing: 14) {
                        ProgressRow(title: "With a picture of that exact card", have: h.cardsExact, total: h.cards)
                        Note("\(plural(h.cards - h.cardsExact, "card has", "cards have")) no picture published by the source.")
                    }
                    .surface()
                }
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Versions")
                    VStack(alignment: .leading, spacing: 14) {
                        ProgressRow(title: "With their own picture", have: h.variantsExact, total: h.variants)
                        Note("\(h.variantsNoSource.formatted()) have no picture at the source. For \(h.variantsBorrowed.formatted()) the source only reuses another version's picture.")
                    }
                    .surface()
                }
                Note("Borrowed pictures are never shown as a different version. Where no exact picture exists the app says so instead of substituting.")
                if c.isFixture { Note("Fixture: images are intentionally absent.") }
            } else { EmptyStateView(symbol: "photo.fill", title: "No catalog installed", message: "Install a catalog pack to check its pictures.") }
        }
        .navigationTitle("Image health").navigationBarTitleDisplayMode(.inline)
    }
}

struct ImageReviewView: View {
    @Environment(\.modelContext) private var context
    @Environment(AppModel.self) private var app
    @Query(sort: \ImageReport.date, order: .reverse) private var reports: [ImageReport]
    var body: some View {
        PageColumn(spacing: 18) {
            if reports.isEmpty {
                EmptyStateView(symbol: "exclamationmark.bubble.fill", title: "No reports", message: "If a card shows the wrong picture, report it from the menu on its page. Reports are kept here, on this iPhone.")
            } else {
                Note("Your reports of wrong pictures, stored on this iPhone. Replacement pictures are not fetched automatically.")
                RowPanel {
                    ForEach(reports) { r in
                        HStack(spacing: 0) {
                            if let card = app.catalog?.card(r.cardID) {
                                NavigationLink(value: Route.card(card.id)) { CardRow(card: card, detail: "\(r.reason). \(r.date.formatted(date: .abbreviated, time: .omitted))") { EmptyView() } }.buttonStyle(.plain)
                            } else { RowLabel(title: r.cardID, detail: r.reason, chevron: false) }
                            Button { withAnimation { context.delete(r) } } label: { Image(systemName: "trash").foregroundStyle(.secondary).hitTarget() }.accessibilityLabel("Delete report").padding(.trailing, 8)
                        }
                        if r != reports.last { RowDivider(inset: 74) }
                    }
                }
            }
        }
        .navigationTitle("Image review").navigationBarTitleDisplayMode(.inline)
    }
}

struct BackupView: View {
    @Environment(\.modelContext) private var context
    @State private var exportURL: URL?
    @State private var importing = false
    @State private var message: String?
    var body: some View {
        PageColumn {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "Save a backup", subtitle: "One file with your collection, binders, lists, wishlist and profile.")
                if let exportURL {
                    ShareLink(item: exportURL) { Label("Save or share backup", systemImage: "square.and.arrow.up") }.buttonStyle(.pill)
                } else {
                    Button("Create backup file") {
                        do { exportURL = try BackupService.export(context: context); message = nil } catch { message = error.localizedDescription }
                    }
                    .buttonStyle(.pill)
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "Restore", subtitle: "First saves what's on this iPhone now, then adds the backup's items.")
                Button("Choose a backup file") { importing = true }.buttonStyle(.softPill)
            }
            if let message { Text(message).font(.callout.weight(.medium)) }
        }
        .navigationTitle("Backup and restore").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { r in
            guard case .success(let url) = r else { return }
            do { let n = try BackupService.restore(from: url, context: context); message = "Restored \(plural(n, "item")). A pre-restore backup was saved." }
            catch { message = error.localizedDescription }
        }
    }
}
