import SwiftUI

/// "1, 3 to 5 and 9"
func partList(_ parts: [Int]) -> String {
    var runs: [ClosedRange<Int>] = []
    for p in parts.sorted() {
        if let last = runs.last, last.upperBound + 1 == p { runs[runs.count - 1] = last.lowerBound...p } else { runs.append(p...p) }
    }
    let names = runs.flatMap { r in r.count > 2 ? ["\(r.lowerBound) to \(r.upperBound)"] : r.map { "\($0)" } }
    guard let last = names.last, names.count > 1 else { return names.first ?? "" }
    return names.dropLast().joined(separator: ", ") + " and " + last
}

struct DataStatusView: View {
    @Environment(AppModel.self) private var app
    @State private var importing = false
    @State private var notChosen: String?   // why the picker handed nothing over
    @State private var discarding = false
    @State private var deleting: LocalPack?
    @Environment(\.theme) private var theme
    @Environment(\.scenePhase) private var scene
    private var installer: PackInstaller { app.installer }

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
                        fact("Source", "\(c.meta["source"] ?? "") \(c.meta["source_release"] ?? c.meta["source_version"] ?? "")")
                        fact("Built", c.meta["built_at"].map { longDate(String($0.prefix(10))) } ?? "–")
                        fact("Snapshot", String((c.meta["source_snapshot_sha256"] ?? "").prefix(12)))
                        fact("Prices", app.gates.isOpen(.prices) ? "Every day (TCGplayer, Cardmarket)" : !OnlineSource.prices.isBuiltIn() ? "Not in this version of the app" : app.pricesAreOff ? "Switched off" : "Not in this pack")
                        fact("App version", Self.appVersion)
                    }
                    .surface()
                    if c.isFixture { Note("Test fixture: not a production catalog.") }
                }
            }
            if let u = installer.unfinished { unfinishedPack(u) }
            install
            if let c = app.catalog { included(c) } else { fact("App version", Self.appVersion).padding(.horizontal, 4) }
        }
        .navigationTitle("Data status").navigationBarTitleDisplayMode(.inline)
        // Any file: providers like OneDrive don't always tag .papack with our type, which grays it out.
        // The importer checks the PAPACK01 header itself and rejects anything else.
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): notChosen = nil; installer.start(urls)
            case .failure(let error): notChosen = error.localizedDescription
            }
        }
        .confirmationDialog("Discard the unfinished pack?", isPresented: $discarding, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { installer.discard() }
        } message: { Text("The parts already copied into the app are removed. Your installed catalog and your collection stay as they are.") }
        .confirmationDialog("Delete these pack files?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { p in
            Button("Delete \(plural(p.files.count, "file"))", role: .destructive) { installer.delete(p) }
        } message: { p in Text("\(isOlder(p) ? "Your installed catalog is newer and needs nothing from them." : "The app has already copied everything it needs from them.") This frees \(size(p.bytes)). Keep a copy elsewhere if you may want to install it again.") }
        .task { await installer.look() }
        .onChange(of: scene) { if scene == .active { Task { await installer.look() } } }   // back from the Files app
        .task(id: app.pendingPacks) {
            guard !app.pendingPacks.isEmpty else { return }
            installer.start(app.pendingPacks)
            app.pendingPacks = []
        }
        .accessibilityIdentifier("data-status")
    }

    // MARK: Installing

    private var install: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: installer.unfinished != nil ? "Add the missing parts" : app.catalog == nil ? "Install your catalog pack" : "Install a newer pack",
                          subtitle: "A pack is one .papack file, or numbered parts. Put them into the Pocket Archive folder on this iPhone, and they show up here.")
            // Packs copied in over USB (Apple Devices / Finder file sharing) land in Documents.
            if !installer.localPacks.isEmpty {
                let packs = installer.localPacks.filter { !isOlder($0) } + installer.localPacks.filter(isOlder)
                RowPanel {
                    ForEach(packs) { p in
                        if isOlder(p) {
                            Button { deleting = p } label: {
                                RowLabel(title: "Delete older pack files", detail: "Pack \(p.version) · \(plural(p.files.count, "file")) · \(size(p.bytes))", symbol: "trash.fill", chevron: false)
                            }
                            .buttonStyle(.plain).disabled(installer.busy).accessibilityIdentifier("delete-older-pack")
                        } else { localRow(p) }
                        if p != packs.last { RowDivider() }
                    }
                }
            }
            if installer.busy {
                VStack(alignment: .leading, spacing: 10) {
                    if let p = installer.progress {
                        if let part = p.part, let parts = p.parts { Text("Part \(part) of \(parts)").font(.headline) }
                        Text("Checking and copying \(p.done.formatted()) of \(p.total.formatted()) files").font(.subheadline.weight(.medium))
                        ProgressTrack(value: Double(p.bytes) / Double(max(p.totalBytes, 1)))
                    } else {
                        HStack(spacing: 10) { ProgressView(); Text("Opening the pack").font(.subheadline.weight(.medium)) }
                    }
                    Note("You can leave this page. Keep Pocket Archive open until it's done.")
                    Button("Cancel import", role: .destructive) { installer.cancel() }.font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity, alignment: .leading).surface()
            } else {
                FolderWay(steps: installer.localPacks.isEmpty ? ["Get the pack's files onto this iPhone, for example with iCloud Drive or a cable.", "In the Files app, move them to On My iPhone and Pocket Archive.", "Come back to this page and tap Install."] : [], file: "pack files") { importing = true }
            }
            if let notChosen { Text(notChosen).font(.callout.weight(.medium)) }
            if let message = installer.message { Text(message).font(.callout.weight(.medium)).accessibilityIdentifier("import-message") }
            Note("Every file is checked first, and your old catalog stays until the new one is complete. If it gets interrupted, just start again.")
        }
    }

    private func isOlder(_ p: LocalPack) -> Bool { app.catalog.map { installer.isOlder(p, than: $0.meta["built_at"]) } ?? false }

    @ViewBuilder private func localRow(_ p: LocalPack) -> some View {
        let here = installer.installed.flatMap { $0.catalogSHA == p.sha ? $0 : nil }, installed = here != nil && (here?.needed ?? []).isEmpty   // or installed without some of its pictures
        let needed = installer.unfinished?.catalogSHA == p.sha ? installer.unfinished?.needed : here?.needed   // nil: not known yet, so all of them
        let wanted = p.files.filter { f in needed?.contains(f.part ?? 0) ?? true }
        let spare = LocalPack(sha: p.sha, version: p.version, created: p.created, parts: p.parts, files: installed ? p.files : p.files.filter { f in !wanted.contains(f) })
        if let parts = p.parts, !installed {
            Button { installer.start(wanted.map(\.url)) } label: {
                RowLabel(title: wanted.isEmpty ? "No new parts here" : here == nil ? "Install \(plural(wanted.count, "part"))" : "Add \(plural(wanted.count, "part")) with pictures",
                         detail: "Pack \(p.version) · parts \(partList(p.files.compactMap(\.part))) of \(parts) are on this iPhone", symbol: "shippingbox.fill", chevron: false)
            }
            .buttonStyle(.plain).disabled(installer.busy || wanted.isEmpty).accessibilityIdentifier("install-local-parts")
        }
        if p.parts != nil, !spare.files.isEmpty {
            if !installed { RowDivider() }
            Button { deleting = spare } label: {
                RowLabel(title: "Delete installed pack files", detail: "\(plural(spare.files.count, "file")) you no longer need · \(size(spare.bytes))", symbol: "trash.fill", chevron: false)
            }
            .buttonStyle(.plain).disabled(installer.busy).accessibilityIdentifier("delete-local-pack")
        }
        if p.parts == nil {
            Button { installer.start(p.files.map(\.url)) } label: { RowLabel(title: "Install \(p.files[0].url.lastPathComponent)", detail: "Found on this iPhone", symbol: "shippingbox.fill", chevron: false) }
                .buttonStyle(.plain).disabled(installer.busy).accessibilityIdentifier("install-local-pack")
        }
    }

    private func unfinishedPack(_ u: StagedPack) -> some View {
        let needed = u.needed ?? [], parts = u.parts ?? 0, essential = u.essential ?? []
        return VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: u.catalogSHA == installer.installed?.catalogSHA ? "More pictures, not complete yet" : "New pack, not complete yet", subtitle: app.catalog == nil ? "The catalog opens once the last part is in." : "Your installed catalog stays in use until the last part is in.")
            VStack(alignment: .leading, spacing: 12) {
                ProgressRow(title: "Parts in", have: parts - (u.needed?.count ?? parts), total: parts)
                Text(u.needed == nil ? "No part is complete yet." : "Still needed: \(needed.count == 1 ? "part" : "parts") \(partList(needed)).").font(.callout.weight(.medium)).accessibilityIdentifier("parts-needed")
                if u.isUsable {
                    Button("Use it without them") { installer.finish() }.buttonStyle(.pill).disabled(installer.busy).accessibilityIdentifier("use-pack")
                    Note(PictureSupply.shared.mode == .off ? "All they hold is card pictures. You can add them later, or let the app load pictures while you browse: Settings, Card pictures."
                         : "All they hold is card pictures. Those load while you browse, and you can add the parts later.")
                } else if !essential.isEmpty, essential.count < needed.count {
                    Note("The catalog needs \(essential.count == 1 ? "part" : "parts") \(partList(essential)). The others hold only card pictures, which can also load while you browse.")
                }
                if u.essential == nil { Note("Add part 1 early. It tells the app which pictures you already have, so you may need fewer parts.") }
                Button("Discard this pack", role: .destructive) { discarding = true }.font(.subheadline.weight(.semibold)).disabled(installer.busy)
            }
            .surface()
        }
    }

    private func included(_ c: CatalogStore) -> some View {
        let gates = c.gates().filter { !["era_logos", "set_logos"].contains($0.section) }   // older packs held logos; the app loads them from CardCorpus instead
        return VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "What this catalog includes", subtitle: "Sections open only when their data passed its checks.")
            RowPanel {
                ForEach(gates) { g in
                    let open = app.gates.isOpen(Feature(rawValue: g.section) ?? .historyMuseum)
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: open ? "checkmark.circle.fill" : "minus.circle").foregroundStyle(open ? theme.gold : Color.primary.opacity(0.3))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(g.section.replacingOccurrences(of: "_", with: " ").capitalized.replacingOccurrences(of: "Pokedex", with: "Species")).font(.body.weight(.medium))
                            Text(g.reason).font(.footnote).foregroundStyle(.quiet)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .accessibilityElement(children: .combine).accessibilityValue(open ? "Open" : "Closed")
                    if g != gates.last { RowDivider(inset: 46) }
                }
            }
        }
    }

    private func fact(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline) { Text(k).foregroundStyle(.quiet); Spacer(minLength: 12); Text(v).fontWeight(.medium).multilineTextAlignment(.trailing).textSelection(.enabled) }
            .font(.subheadline).accessibilityElement(children: .combine)
    }
    private func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
}
