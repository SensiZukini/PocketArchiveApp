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

/// You, and the two places that are yours. Everything about the app itself is behind the gear.
struct ProfileHome: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.modelContext) private var context
    @Query private var profiles: [UserProfile]
    @Environment(\.owned) private var owned
    @Query private var lists: [UserList]
    @Query(filter: #Predicate<WishlistEntry> { $0.stateRaw == "wanted" }, sort: WishlistEntry.order) private var wanted: [WishlistEntry]
    @Query(filter: #Predicate<ArtPick> { $0.stateRaw == "saved" }, sort: \ArtPick.decidedAt, order: .reverse) private var picks: [ArtPick]

    var body: some View {
        PageColumn(spacing: 16) {
            TrainerCard(profile: profiles.first, printings: owned.printings)
            if let notice { notice }
            SideBySide(spacing: 12) {
                door("Collection", owned.count == 0 ? "The cards you own" : "\(cardCount(owned.count)) you own", empty: "square.stack.fill", cards: newest(owned.cards), route: .collection)
                door("Lists", lists.isEmpty && wanted.isEmpty ? "Your wishlist and your own lists" : "\(wanted.count) wanted, \(plural(lists.count, "list"))", empty: "star.fill",
                     cards: newest(wanted.compactMap(\.cardID) + lists.flatMap { $0.cardIDs.prefix(1) }), route: .lists)
            }
            if app.gates.isOpen(.catalog) {
                RowPanel {
                    NavigationLink(value: Route.picks) { picksRow }.buttonStyle(.plain).accessibilityIdentifier("open-picks")
                    RowDivider()
                    NavigationLink(value: Route.page(.stats)) { RowLabel(title: "Statistics", detail: figures, symbol: "chart.bar.fill", energy: .water) }.buttonStyle(.plain).accessibilityIdentifier("open-statistics")
                }
            }
        }
        .navigationTitle("Profile").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let p = profiles.first { NavigationLink("Edit", value: Screen.editProfile(p)).accessibilityLabel("Edit profile") }
                NavigationLink(value: Screen.settings) { Image(systemName: "gearshape") }.accessibilityLabel("Settings").accessibilityIdentifier("open-settings")
            }
        }
        .task { if profiles.isEmpty { context.insert(UserProfile()) } }   // an empty profile record, not sample data
    }

    /// Only while the catalog needs something from you.
    private var notice: AnyView? {
        let u = app.installer.unfinished
        guard app.catalog == nil || u != nil else { return nil }
        return AnyView(NavigationLink(value: Route.dataStatus) {
            RowLabel(title: u != nil ? "A catalog pack isn't complete yet" : "No catalog installed", detail: u?.needed.map { "Still needed: \($0.count == 1 ? "part" : "parts") \(partList($0))" } ?? "Install your catalog pack",
                     symbol: "externaldrive.fill", energy: .electric).surface(padding: 0)
        }
        .buttonStyle(.pressable).accessibilityIdentifier("catalog-notice"))
    }

    private var figures: String {
        let cards = app.catalog?.cards(ids: owned.cards) ?? []
        return cards.isEmpty ? "What your collection is made of"
            : "\(plural(Set(cards.compactMap(\.paintingID)).count, "artwork")), \(plural(Set(cards.map(\.setID)).count, "set")), \(plural(Set(cards.compactMap(\.credit)).count, "illustrator"))"
    }

    private var picksRow: some View {
        let secret = picks.filter(\.isSecret).count
        let shown = picks.lazy.filter { !$0.isSecret }.prefix(3).compactMap { app.catalog?.card($0.cardID) }
        return HStack(spacing: 13) {
            EnergyOrb(energy: .psychic, symbol: "heart.fill", size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("Art picks").font(.body.weight(.medium))
                Text(picks.isEmpty ? "Artwork you save, or choose blind" : "\(picks.count) saved" + (secret > 0 ? ", \(secret) still secret" : "")).font(.footnote).foregroundStyle(.quiet)
            }
            Spacer(minLength: 4)
            if !typeSize.isAccessibilitySize {
                HStack(spacing: -10) {
                    ForEach(Array(shown)) { c in ArtFill(card: c, maxPixel: 160).frame(width: 34, height: 34).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous)).overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(.background, lineWidth: 1.5)) }
                }
            }
            ChevronMark()
        }
        .padding(.horizontal, 14).padding(.vertical, 10).frame(minHeight: 58).contentShape(Rectangle()).accessibilityElement(children: .combine)
    }

    /// The first cards in the order given, enough for a hand of different ones.
    private func newest(_ ids: [String]) -> [Card] {
        var first: [String] = []
        for id in ids where !first.contains(id) { first.append(id); if first.count == 24 { break } }
        return app.catalog?.cards(ids: first) ?? []
    }

    /// A door to a place of its own: a hand of its cards, its name, and what is in it.
    private func door(_ title: String, _ detail: String, empty symbol: String, cards: [Card], route: Route) -> some View {
        NavigationLink(value: route) {
            VStack(alignment: .leading, spacing: 12) {
                if !typeSize.isAccessibilitySize {
                    Group { if cards.isEmpty { PocketFan(symbol: symbol, width: 48) } else { CardFan(cards: cards, width: 60) } }.frame(maxWidth: .infinity).frame(height: 96)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Lettering(title, .section).fits(downTo: 0.7)
                    Text(detail).font(.footnote).foregroundStyle(.quiet).lineLimit(2, reservesSpace: !typeSize.isAccessibilitySize).multilineTextAlignment(.leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).surface(padding: 14).contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine).accessibilityIdentifier("open-\(title.lowercased())")
    }
}

/// Who you are as a collector: your banner, portrait, name and line, with your level along the bottom.
struct TrainerCard: View {
    let profile: UserProfile?
    /// Different printings owned (`Owned.printings`).
    let printings: Int
    @Environment(\.theme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let d = profile?.bannerData, let img = UIImage(data: d) { Color.clear.overlay { Image(uiImage: img).resizable().scaledToFill() }.clipped() }
                else {
                    theme.palette.energy.field.overlay(alignment: .trailing) {
                        Image(systemName: theme.palette.energy.symbol).font(.system(size: 130, weight: .bold)).foregroundStyle(.white.opacity(0.14)).offset(x: 24, y: 8)
                    }
                    .clipped()
                }
            }
            .frame(height: 84).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 13) {
                    Avatar(data: profile?.avatarData).frame(width: 72, height: 72)
                        .overlay(Circle().strokeBorder(theme.surface, lineWidth: 4).padding(-4)).padding(.top, -28)
                    VStack(alignment: .leading, spacing: 2) {
                        Lettering((profile?.name ?? "").typed(or: "Guest collector"), .title).fits(downTo: 0.6)
                        if let bio = profile?.bio, !bio.isEmpty { Text(bio).font(.footnote).foregroundStyle(.quiet).lineLimit(typeSize.isAccessibilitySize ? nil : 4) }
                    }
                    .padding(.top, 8)
                }
                LevelBar(targets: printings)
            }
            .padding(.horizontal, 16).padding(.bottom, 14)
        }
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
        .shadow(color: theme.shadow, radius: 10, y: 4)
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
    @Environment(AppModel.self) private var app
    @Environment(\.theme) private var theme
    @State private var avatarItem: PhotosPickerItem?
    @State private var bannerItem: PhotosPickerItem?
    @State private var unreadable = false
    static let languages: [(name: String, value: LanguageScope)] = [("English", .en), ("Japanese", .ja), ("Both", .both)]
    var body: some View {
        Form {
            Section {
                TextField("Name", text: $profile.name).accessibilityIdentifier("profile-name")
                TextField("A line about your collection", text: $profile.bio, axis: .vertical)
                MenuRow("Card language", Binding(get: { app.scope }, set: { app.scope = $0; profile.preferredLanguage = $0.rawValue }), Self.languages)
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
            } header: { Text("Banner") } footer: { Text("Photos are center-cropped and re-encoded on this iPhone, which strips location and other metadata.") }
            .listRowBackground(theme.surface)
        }
        .tint(theme.accent)
        .navigationTitle("Edit profile").navigationBarTitleDisplayMode(.inline)
        .onChange(of: avatarItem) { Task { take(await ImageSanitizer.load(avatarItem, aspect: 1, maxSide: 512), \.avatarData) } }
        .onChange(of: bannerItem) { Task { take(await ImageSanitizer.load(bannerItem, aspect: 3, maxSide: 1500), \.bannerData) } }
        .alert("That photo couldn't be read", isPresented: $unreadable) { Button("OK", role: .cancel) {} } message: { Text("It may not be on this iPhone yet. Your profile stays as it is.") }
    }
    /// A photo that can't be read never takes the place of the one before.
    private func take(_ photo: Data?, _ place: ReferenceWritableKeyPath<UserProfile, Data?>) {
        if let photo { profile[keyPath: place] = photo } else { unreadable = true }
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
    @Environment(\.owned) private var owned
    @Environment(\.modelContext) private var context
    @State private var emptying = false

    var body: some View {
        @Bindable var app = app
        PageColumn(light: PageLight(colors: theme.palette.energy.glow, height: 300)) {
            group("Catalog and data") {
                RowPanel {
                    NavigationLink(value: Route.dataStatus) { RowLabel(title: "Catalog pack", detail: app.catalog == nil ? "Install your catalog pack" : "What's installed, and newer packs", symbol: "externaldrive.fill", energy: .electric) }
                        .buttonStyle(.plain).accessibilityIdentifier("open-data-status")
                    RowDivider()
                    NavigationLink(value: Screen.backup) { RowLabel(title: "Backup and restore", detail: "Save everything you've recorded to a file", symbol: "arrow.up.doc.fill", energy: .water) }
                        .buttonStyle(.plain).accessibilityIdentifier("open-backup")
                    RowDivider()
                    NavigationLink(value: Screen.collectr) { RowLabel(title: "Import from Collectr", detail: "Bring your collection and wishlist over", symbol: "square.and.arrow.down.fill", energy: .psychic) }
                        .buttonStyle(.plain).accessibilityIdentifier("open-collectr")
                    if app.catalog != nil {
                        RowDivider()
                        NavigationLink(value: Route.imageHealth) { RowLabel(title: "Image health", detail: "Which cards have their own picture", symbol: "photo.fill", energy: .grass) }.buttonStyle(.plain)
                        RowDivider()
                        NavigationLink(value: Screen.imageReview) { RowLabel(title: "Image review", detail: "Pictures you reported", symbol: "exclamationmark.bubble.fill", energy: .fighting) }
                            .buttonStyle(.plain).accessibilityIdentifier("open-image-review")
                    }
                }
                if !app.gates.isOpen(.scanner) { Note("The card scanner comes with the catalog pack of 24 December 2026 or later.") }
            }
            group("Your starter") {
                HStack(spacing: 12) { ForEach(Palette.allCases) { starter($0) } }
            }
            group("Appearance") {
                SegmentBar(selection: $appearance, segments: AppearanceMode.allCases.map { Segment(value: $0.rawValue, title: $0.rawValue.capitalized) })
                RowPanel {
                    toggle("Light from the artwork", "Card pictures color the top of each page. Off keeps a hint of it.",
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
                    choice("Card language", $app.scope, ProfileEditor.languages)
                    RowDivider(inset: 16)
                    choice("Condition of new copies", $defaultCondition, CardCondition.choices)
                    RowDivider(inset: 16)
                    choice("Currency", $currency, Money.menu(with: currency))
                    RowDivider(inset: 16)
                    choice("Paper for binder inserts", $paper, Paper.allCases.map { ($0.title, $0.rawValue) })
                }
            }
            if owned.count > 0 {
                RowPanel {
                    Button { emptying = true } label: { RowLabel(title: "Remove all cards", detail: "Empties your collection. A backup is saved first.", symbol: "trash.fill", energy: .fire, chevron: false) }
                        .buttonStyle(.plain).accessibilityIdentifier("remove-all")
                }
            }
            RowPanel { NavigationLink(value: Route.about) { RowLabel(title: "About and sources", detail: "Where the data comes from", symbol: "info", energy: .normal) }.buttonStyle(.plain) }
            Note("Everything you record stays on this iPhone. There are no accounts and no cloud sync.")
        }
        .sensoryFeedback(.selection, trigger: palette)
        .confirmationDialog("Remove all \(cardCount(owned.count))?", isPresented: $emptying, titleVisibility: .visible) {
            Button("Remove \(cardCount(owned.count))", role: .destructive) { app.remove((try? context.fetch(FetchDescriptor<Holding>())) ?? [], in: context) }
        } message: { Text("They leave your collection and its portfolios. Your binders, lists and wishlist stay as they are. A backup is saved first.") }
        .navigationTitle("Settings").navigationBarTitleDisplayMode(.inline)
    }

    private func starter(_ p: Palette) -> some View {
        let on = palette == p.rawValue
        return Button { withAnimation(.snappy) { palette = p.rawValue } } label: {
            VStack(spacing: 9) {
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(p.energy.field).frame(height: 62)
                    .overlay { Image(systemName: p.energy.symbol).font(.system(size: 26, weight: .bold)).foregroundStyle(.white) }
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
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.body.weight(.medium)); Text(detail).font(.footnote).foregroundStyle(.quiet) }
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
    }
    private func choice<V: Hashable>(_ title: String, _ value: Binding<V>, _ options: [(name: String, value: V)]) -> some View {
        MenuRow(title, value, options).font(.body).padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 50)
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
                        Note(h.cards == h.cardsExact ? "Every card has one." : "\(plural(h.cards - h.cardsExact, "card has", "cards have")) no picture published by the source.")
                    }
                    .surface()
                }
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "Versions")
                    VStack(alignment: .leading, spacing: 14) {
                        ProgressRow(title: "With their own picture", have: h.variantsExact, total: h.variants)
                        Note(h.variants == h.variantsExact ? "Every version has one." : [
                            h.variantsNoSource > 0 ? "\(plural(h.variantsNoSource, "version has", "versions have")) no picture at the source." : nil,
                            h.variantsBorrowed > 0 ? "For \(h.variantsBorrowed.formatted()) the source only reuses another version's picture." : nil].compactMap { $0 }.joined(separator: " "))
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
                            Button { withAnimation { context.delete(r) } } label: { Image(systemName: "trash").foregroundStyle(.quiet).hitTarget() }.accessibilityLabel("Delete report").padding(.trailing, 8)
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
    @Environment(AppModel.self) private var app
    @State private var exportURL: URL?
    @State private var importing = false
    @State private var message: String?
    @State private var saved: [(file: URL, at: Date)] = []
    @State private var every = false
    var body: some View {
        PageColumn {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "Save a backup", subtitle: "One file with your collection, portfolios, binders, unfinished pages, lists, wishlist, art picks and profile.")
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
                SectionHeader(title: "Restore", subtitle: "Brings back what is missing. Everything you have now stays, and is saved to a file first.")
                Button("Choose a backup file") { importing = true }.buttonStyle(.softPill)
                FilesHere(kind: "json") { restore($0) }
                Note("A binder or list you've changed since comes back beside the one you have, marked “(backup)”.")
            }
            if let message { Text(message).font(.callout.weight(.medium)).accessibilityIdentifier("backup-message") }
            if !saved.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeader(title: "On this iPhone", subtitle: "Yours, and the ones Pocket Archive saved by itself. Tap one to restore it.")
                    RowPanel {
                        let shown = every ? saved : Array(saved.prefix(5))
                        ForEach(shown, id: \.file) { s in
                            Button { restore(s.file) } label: {
                                RowLabel(title: name(s.file), detail: s.at.formatted(date: .abbreviated, time: .shortened), symbol: "clock.arrow.circlepath", energy: .grass, chevron: false)
                            }
                            .buttonStyle(.plain).accessibilityIdentifier("saved-backup")
                            if s.file != shown.last?.file { RowDivider() }
                        }
                    }
                    if saved.count > 5 && !every { Button("Show all \(saved.count)") { withAnimation { every = true } }.buttonStyle(.softPill) }
                }
            }
        }
        .onAppear { saved = BackupService.saved() }
        .onChange(of: exportURL) { saved = BackupService.saved() }
        .navigationTitle("Backup and restore").navigationBarTitleDisplayMode(.inline)
        .onChange(of: app.selectedTab) { exportURL = nil }   // on another tab things may change, and this file wouldn't have them
        .filePicker(isPresented: $importing) { restore($0) } missed: { message = "No file came over from the Files app." }
    }

    private func name(_ file: URL) -> String {
        let n = file.lastPathComponent
        return n.hasPrefix(BackupService.beforeRemoving) ? "Before cards were removed" : n.hasPrefix(BackupService.beforeRestoring) ? "Before a restore" : "Backup"
    }

    private func restore(_ url: URL) {
        defer { saved = BackupService.saved() }
        do {
            let r = try BackupService.restore(from: url, context: context)
            message = r.added == 0 ? "Everything in this backup is here already. Nothing was changed."
                : "\(plural(r.added, "item")) came back." + (r.kept == 0 ? "" : r.kept == 1 ? " One was here already and stays as it is." : " \(r.kept) were here already and stay as they are.")
            exportURL = nil
        }
        catch is DecodingError { message = "This isn't a backup made by Pocket Archive." }
        catch { message = error.localizedDescription }
    }
}
