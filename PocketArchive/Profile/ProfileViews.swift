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
    @Environment(\.modelContext) private var context
    @Query private var profiles: [UserProfile]
    @Query private var holdings: [Holding]

    var body: some View {
        let profile = profiles.first
        let level = CollectorLevel.level(for: CollectorLevel.uniqueTargets(holdings))
        List {
            Section {
                HStack(spacing: 14) {
                    Avatar(data: profile?.avatarData).frame(width: 64, height: 64)
                    VStack(alignment: .leading) {
                        Text(profile?.name.isEmpty == false ? profile!.name : "Guest collector").font(.sectionTitle)
                        Text("Collector level \(level)").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let profile { NavigationLink("Edit profile") { ProfileEditor(profile: profile).screenBackground() } }
            }
            Section("Collector card") {
                let cards = app.catalog?.cards(ids: Array(Set(holdings.map(\.cardID)))) ?? []
                HStack {
                    mini("\(holdings.reduce(0) { $0 + $1.quantity })", "copies")
                    mini("\(Set(cards.compactMap(\.paintingID)).count)", "artworks")
                    mini("\(Set(cards.map(\.setID)).count)", "sets")
                    mini("\(Set(cards.compactMap(\.credit)).count)", "artists")
                }
                if app.gates.isOpen(.catalog) {
                    NavigationLink(value: Route.page(.stats)) { Label("Collection statistics", systemImage: "chart.bar.xaxis") }
                }
            }
            Section("Account") {
                Label("Guest mode: everything stays on this iPhone.", systemImage: "iphone")
                Text("Accounts and cloud sync: setup required (no backend is configured in this build).").font(.caption).foregroundStyle(.secondary)
            }
            Section("Settings") {
                NavigationLink { SettingsView().screenBackground() } label: { Label("Settings", systemImage: "gearshape") }.accessibilityIdentifier("open-settings")
                NavigationLink(value: Route.dataStatus) { Label("Data status & catalog pack", systemImage: "externaldrive") }.accessibilityIdentifier("open-data-status")
                if app.catalog != nil {
                    NavigationLink(value: Route.imageHealth) { Label("Image health", systemImage: "photo.on.rectangle") }
                    NavigationLink { ImageReviewView().screenBackground() } label: { Label("Image review", systemImage: "checkmark.rectangle.stack") }
                }
                NavigationLink(value: Route.about) { Label("About the catalog & sources", systemImage: "info.circle") }
            }
        }
        .navigationTitle("Profile")
        .task { if profiles.isEmpty { context.insert(UserProfile()) } }   // an empty profile record, not sample data
    }
}

extension ProfileHome {
    func mini(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) { Text(v).font(.headline.monospacedDigit()); Text(l).font(.caption2).foregroundStyle(.secondary) }
            .frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

struct Avatar: View {
    let data: Data?
    var body: some View {
        Group {
            if let data, let img = UIImage(data: data) { Image(uiImage: img).resizable().scaledToFill() }
            else { Image(systemName: "person.crop.circle.fill").resizable().foregroundStyle(.secondary) }
        }
        .clipShape(Circle()).accessibilityLabel("Avatar")
    }
}

struct ProfileEditor: View {
    @Bindable var profile: UserProfile
    @State private var avatarItem: PhotosPickerItem?
    @State private var bannerItem: PhotosPickerItem?
    var body: some View {
        Form {
            Section("Profile") {
                TextField("Name", text: $profile.name)
                TextField("Bio", text: $profile.bio, axis: .vertical)
                Picker("Preferred language", selection: $profile.preferredLanguage) { ForEach(LanguageScope.allCases) { Text($0.label).tag($0.rawValue) } }
            }
            Section("Avatar") {
                Avatar(data: profile.avatarData).frame(width: 80, height: 80)
                PhotosPicker("Choose avatar", selection: $avatarItem, matching: .images)
                if profile.avatarData != nil { Button("Remove avatar", role: .destructive) { profile.avatarData = nil } }
            }
            Section("Banner") {
                if let d = profile.bannerData, let img = UIImage(data: d) { Image(uiImage: img).resizable().scaledToFill().frame(height: 90).clipped() }
                PhotosPicker("Choose banner", selection: $bannerItem, matching: .images)
                if profile.bannerData != nil { Button("Remove banner", role: .destructive) { profile.bannerData = nil } }
            }
            Section { Text("Photos are center-cropped and re-encoded on device, which strips location and other metadata.").font(.caption) }
        }
        .navigationTitle("Edit profile")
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
    @AppStorage("style") private var style = ThemeStyle.subtle.rawValue
    @AppStorage("density") private var density = Density.regular.rawValue
    @AppStorage("defaultCondition") private var defaultCondition = CardCondition.nm.rawValue
    @AppStorage("currency") private var currency = "USD"
    @AppStorage("printPaper") private var paper = Paper.a4.rawValue
    @Environment(AppModel.self) private var app

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Mode", selection: $appearance) { ForEach(AppearanceMode.allCases) { Text($0.rawValue.capitalized).tag($0.rawValue) } }
                Picker("Palette", selection: $palette) { ForEach(Palette.allCases) { Text($0.title).tag($0.rawValue) } }
                Picker("Style", selection: $style) { ForEach(ThemeStyle.allCases) { Text($0.rawValue.capitalized).tag($0.rawValue) } }
                Picker("Density", selection: $density) { ForEach(Density.allCases) { Text($0.rawValue.capitalized).tag($0.rawValue) } }
                Text("Reduce Motion and text size follow your iPhone's Accessibility settings.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Language") { ScopePicker() }
            Section("Collection defaults") {
                Picker("Default condition", selection: $defaultCondition) { ForEach(CardCondition.allCases) { Text($0.rawValue).tag($0.rawValue) } }
                Picker("Pricing currency", selection: $currency) { ForEach(["USD", "EUR", "GBP", "JPY", "CAD", "AUD"], id: \.self) { Text($0) } }
            }
            Section("Binder & printing") {
                Picker("Default paper", selection: $paper) { ForEach(Paper.allCases) { Text($0.title).tag($0.rawValue) } }
            }
            if !app.gates.isOpen(.scanner) {
                Section("Scanner") { Text("The scanner is not part of this build: it hasn't passed validation on iPhone.").font(.caption) }
            }
            Section("Data") { NavigationLink("Backup & restore") { BackupView().screenBackground() } }
        }
        .navigationTitle("Settings")
    }
}

struct DataStatusView: View {
    @Environment(AppModel.self) private var app
    @State private var importing = false
    @State private var progress: PackProgress?
    @State private var message: String?
    @State private var task: Task<Void, Never>?
    @State private var localPacks: [URL] = []

    /// "2.0.0 (57)": the build number is the CI run that made the IPA, so it matches the release name.
    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }

    var body: some View {
        List {
            Section("Catalog") {
                if let c = app.catalog {
                    LabeledContent("Source", value: "\(c.meta["source"] ?? "") \(c.meta["source_version"] ?? "")")
                    LabeledContent("Built", value: c.meta["built_at"] ?? "–")
                    LabeledContent("Snapshot", value: String((c.meta["source_snapshot_sha256"] ?? "").prefix(12)))
                    if c.isFixture { Text("Test fixture: not a production catalog.").foregroundStyle(.orange) }
                } else {
                    Text("No catalog installed.").foregroundStyle(.secondary)
                }
                LabeledContent("Prices", value: app.gates.isOpen(.prices) ? "Live (TCGplayer, Cardmarket)" : "Not connected")
                LabeledContent("App version", value: Self.appVersion)
            }
            Section("Install catalog pack") {
                Text("Copy your .papack file to the iPhone (Files app, e.g. via OneDrive or iCloud Drive, or Finder/Apple Devices file sharing), then choose it here. The import checks free space, verifies every file's checksum, can resume if interrupted, and only switches catalogs after everything verifies.")
                    .font(.caption)
                Button("Choose pack file…") { importing = true }.disabled(task != nil).accessibilityIdentifier("choose-pack")
                // Packs copied in over USB (Apple Devices / Finder file sharing) land in Documents.
                ForEach(localPacks, id: \.self) { url in
                    Button("Install \(url.lastPathComponent)") { start(url) }
                        .disabled(task != nil).accessibilityIdentifier("install-local-pack")
                }
                if let p = progress {
                    ProgressView(value: Double(p.bytes), total: Double(max(p.totalBytes, 1))) {
                        Text("\(p.done) / \(p.total) files")
                    }
                    Button("Cancel import", role: .destructive) { task?.cancel() }
                }
                if let message { Text(message).font(.caption).accessibilityIdentifier("import-message") }
            }
            if let c = app.catalog {
                Section("Release gates") {
                    ForEach(c.gates()) { g in
                        VStack(alignment: .leading, spacing: 2) {
                            Label(g.section, systemImage: app.gates.isOpen(Feature(rawValue: g.section) ?? .historyMuseum) ? "checkmark.circle" : "xmark.circle")
                            Text(g.reason).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Data status")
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
        List {
            if let c = app.catalog {
                let h = c.imageHealth()
                Section("Cards") {
                    LabeledContent("With an exact image", value: "\(h.cardsExact) of \(h.cards)")
                    LabeledContent("No image published by source", value: "\(h.cards - h.cardsExact)")
                }
                Section("Documented variants") {
                    LabeledContent("With their own exact image", value: "\(h.variantsExact) of \(h.variants)")
                    LabeledContent("Source has no picture", value: "\(h.variantsNoSource)")
                    LabeledContent("Source only reuses a sibling's picture", value: "\(h.variantsBorrowed)")
                }
                Section { Text("Borrowed pictures are never shown as a different variant. Where no exact image exists the app says so instead of substituting.").font(.caption) }
                if c.isFixture { Section { Text("Fixture: images are intentionally absent.").font(.caption) } }
            }
        }
        .navigationTitle("Image health")
    }
}

struct ImageReviewView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \ImageReport.date, order: .reverse) private var reports: [ImageReport]
    var body: some View {
        List {
            Section { Text("Your reports of wrong images, stored on this device. Approving or rejecting records your decision; candidate replacement images are not fetched automatically.").font(.caption) }
            ForEach(reports) { r in
                VStack(alignment: .leading) {
                    Text(r.cardID).font(.caption.monospaced())
                    Text(r.reason).font(.callout)
                    Text(r.date.formatted()).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .onDelete { $0.map { reports[$0] }.forEach { context.delete($0) } }
        }
        .overlay { if reports.isEmpty { EmptyStateView(symbol: "checkmark.rectangle.stack", title: "No reports", message: "") } }
        .navigationTitle("Image review")
    }
}

struct BackupView: View {
    @Environment(\.modelContext) private var context
    @State private var exportURL: URL?
    @State private var importing = false
    @State private var message: String?
    var body: some View {
        Form {
            Section("Export") {
                Button("Create backup file") {
                    do { exportURL = try BackupService.export(context: context); message = nil } catch { message = error.localizedDescription }
                }
                if let exportURL { ShareLink(item: exportURL) { Label("Save or share backup", systemImage: "square.and.arrow.up") } }
            }
            Section("Restore") {
                Text("Restoring first saves an automatic backup of what's on this device now, then adds the backup's items.").font(.caption)
                Button("Restore from backup…") { importing = true }
            }
            if let message { Text(message).font(.caption) }
        }
        .navigationTitle("Backup & restore")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { r in
            guard case .success(let url) = r else { return }
            do { let n = try BackupService.restore(from: url, context: context); message = "Restored \(plural(n, "item")). A pre-restore backup was saved." }
            catch { message = error.localizedDescription }
        }
    }
}
