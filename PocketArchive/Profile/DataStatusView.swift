import SwiftUI

/// Pack files found in the app's own folder: one whole pack, or the parts of one.
struct LocalPack: Identifiable, Equatable {
    struct File: Equatable { let url: URL; let part: Int?; let bytes: Int64 }
    let sha: String
    let version: String
    let parts: Int?
    var files: [File]
    var id: String { sha + (parts == nil ? files[0].url.lastPathComponent : "") }
    var bytes: Int64 { files.reduce(0) { $0 + $1.bytes } }

    /// Reads only each file's table of contents.
    static func find(in folders: [URL]) -> [LocalPack] {
        var out: [LocalPack] = []
        for folder in folders {
            let urls = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
                .filter { $0.pathExtension.lowercased() == "papack" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            for url in urls {
                guard let h = try? FileHandle(forReadingFrom: url) else { continue }
                defer { try? h.close() }
                guard let (m, start) = try? PackImporter.readManifest(h) else { continue }
                let file = File(url: url, part: m.part, bytes: Int64(start) + m.total_bytes)
                if m.part != nil, let i = out.firstIndex(where: { $0.sha == m.catalog_sha256 && $0.parts != nil }) {
                    if !out[i].files.contains(where: { $0.part == m.part }) { out[i].files.append(file) }
                } else { out.append(LocalPack(sha: m.catalog_sha256, version: m.pack_version, parts: m.parts, files: [file])) }
            }
        }
        return out
    }
}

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
    @State private var progress: PackProgress?
    @State private var message: String?
    @State private var task: Task<Void, Never>?
    @State private var localPacks: [LocalPack] = []
    @State private var unfinished: StagedPack?
    @State private var installedSHA: String?
    @State private var discarding = false
    @State private var deleting: LocalPack?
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
                        fact("Source", "\(c.meta["source"] ?? "") \(c.meta["source_release"] ?? c.meta["source_version"] ?? "")")
                        fact("Built", c.meta["built_at"].map { longDate(String($0.prefix(10))) } ?? "–")
                        fact("Snapshot", String((c.meta["source_snapshot_sha256"] ?? "").prefix(12)))
                        fact("Prices", app.gates.isOpen(.prices) ? "Live (TCGplayer, Cardmarket)" : "Not connected")
                        fact("App version", Self.appVersion)
                    }
                    .surface()
                    if c.isFixture { Note("Test fixture: not a production catalog.") }
                }
            }
            if let u = unfinished { unfinishedPack(u) }
            install
            if let c = app.catalog { included(c) } else { fact("App version", Self.appVersion).padding(.horizontal, 4) }
        }
        .navigationTitle("Data status").navigationBarTitleDisplayMode(.inline)
        // Any file: providers like OneDrive don't always tag .papack with our type, which greys it out.
        // The importer checks the PAPACK01 header itself and rejects anything else.
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { start(urls) }
        }
        .confirmationDialog("Discard the unfinished pack?", isPresented: $discarding, titleVisibility: .visible) {
            Button("Discard", role: .destructive) { PackImporter.discardUnfinished(); message = nil; Task { await look() } }
        } message: { Text("The parts already copied into the app are removed. Your installed catalog and your collection stay as they are.") }
        .confirmationDialog("Delete these pack files?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible, presenting: deleting) { p in
            Button("Delete \(plural(p.files.count, "file"))", role: .destructive) { for f in p.files { try? FileManager.default.removeItem(at: f.url) }; Task { await look() } }
        } message: { p in Text("The app has already copied everything it needs from them. This frees \(size(p.bytes)). Keep a copy elsewhere if you may want to install it again.") }
        .task { await look() }
        .task(id: app.pendingPacks) {
            guard !app.pendingPacks.isEmpty, task == nil else { return }
            let urls = app.pendingPacks
            app.pendingPacks = []
            start(urls)
        }
        .accessibilityIdentifier("data-status")
    }

    // MARK: Installing

    private var install: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: app.catalog == nil ? "Install your catalog pack" : "Install a newer pack",
                          subtitle: "Copy the .papack file, or its numbered parts, to this iPhone with Files, OneDrive, iCloud Drive, Finder or Apple Devices, then choose them here.")
            // Packs copied in over USB (Apple Devices / Finder file sharing) land in Documents.
            if !localPacks.isEmpty {
                RowPanel {
                    ForEach(localPacks) { p in
                        localRow(p)
                        if p != localPacks.last { RowDivider() }
                    }
                }
            }
            if let p = progress, task != nil {
                VStack(alignment: .leading, spacing: 10) {
                    if let part = p.part, let parts = p.parts { Text("Part \(part) of \(parts)").font(.headline) }
                    Text("Checking and copying \(p.done.formatted()) of \(p.total.formatted()) files").font(.subheadline.weight(.medium))
                    ProgressTrack(value: Double(p.bytes) / Double(max(p.totalBytes, 1)))
                    Button("Cancel import", role: .destructive) { task?.cancel() }.font(.subheadline.weight(.semibold))
                }
                .surface()
            } else {
                Button(unfinished == nil ? "Choose pack files" : "Choose more parts") { importing = true }.buttonStyle(.pill).disabled(task != nil).accessibilityIdentifier("choose-pack")
            }
            if let message { Text(message).font(.callout.weight(.medium)).accessibilityIdentifier("import-message") }
            Note("The import checks free space and every file's checksum. It can resume if interrupted, and only switches catalogs once everything is verified.")
        }
    }

    @ViewBuilder private func localRow(_ p: LocalPack) -> some View {
        let needed = unfinished?.catalogSHA == p.sha ? unfinished?.needed : nil   // nil: not known yet, so all of them
        let wanted = p.files.filter { f in needed?.contains(f.part ?? 0) ?? true }
        let spare = LocalPack(sha: p.sha, version: p.version, parts: p.parts, files: p.sha == installedSHA ? p.files : p.files.filter { f in !wanted.contains(f) })
        if let parts = p.parts, p.sha != installedSHA {
            Button { start(wanted.map(\.url)) } label: {
                RowLabel(title: wanted.isEmpty ? "No new parts here" : "Install \(plural(wanted.count, "part"))",
                         detail: "Pack \(p.version) · parts \(partList(p.files.compactMap(\.part))) of \(parts) are on this iPhone", symbol: "shippingbox.fill", energy: .electric, chevron: false)
            }
            .buttonStyle(.plain).disabled(task != nil || wanted.isEmpty).accessibilityIdentifier("install-local-parts")
        }
        if p.parts != nil, !spare.files.isEmpty {
            if p.sha != installedSHA { RowDivider() }
            Button { deleting = spare } label: {
                RowLabel(title: "Delete installed pack files", detail: "\(plural(spare.files.count, "file")) you no longer need · \(size(spare.bytes))", symbol: "trash.fill", energy: .normal, chevron: false)
            }
            .buttonStyle(.plain).disabled(task != nil).accessibilityIdentifier("delete-local-pack")
        }
        if p.parts == nil {
            Button { start(p.files.map(\.url)) } label: { RowLabel(title: "Install \(p.files[0].url.lastPathComponent)", detail: "Found on this iPhone", symbol: "shippingbox.fill", energy: .electric, chevron: false) }
                .buttonStyle(.plain).disabled(task != nil).accessibilityIdentifier("install-local-pack")
        }
    }

    private func unfinishedPack(_ u: StagedPack) -> some View {
        let needed = u.needed ?? [], parts = u.parts ?? 0
        return VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "New pack, not complete yet", subtitle: app.catalog == nil ? "The catalog opens once the last part is in." : "Your installed catalog stays in use until the last part is in.")
            VStack(alignment: .leading, spacing: 12) {
                ProgressRow(title: "Parts in", have: parts - (u.needed?.count ?? parts), total: parts)
                Text(u.needed == nil ? "No part is complete yet." : "Still needed: \(needed.count == 1 ? "part" : "parts") \(partList(needed)).").font(.callout.weight(.medium)).accessibilityIdentifier("parts-needed")
                if u.done?.contains(1) == false { Note("Add part 1 early. It tells the app which pictures you already have, so you may need fewer parts.") }
                Button("Discard this pack", role: .destructive) { discarding = true }.font(.subheadline.weight(.semibold)).disabled(task != nil)
            }
            .surface()
        }
    }

    private func included(_ c: CatalogStore) -> some View {
        let gates = c.gates().filter { $0.section != "era_logos" }   // packs built before eras took their logos from the set logos
        return VStack(alignment: .leading, spacing: 14) {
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
    }

    private func fact(_ k: String, _ v: String) -> some View {
        HStack(alignment: .firstTextBaseline) { Text(k).foregroundStyle(.secondary); Spacer(minLength: 12); Text(v).fontWeight(.medium).multilineTextAlignment(.trailing).textSelection(.enabled) }
            .font(.subheadline).accessibilityElement(children: .combine)
    }
    private func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    /// What's in the app's folder (USB and Files copies, and files shared to the app) and what is half installed.
    private func look() async {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let found = await Task.detached { (LocalPack.find(in: [docs, docs.appendingPathComponent("Inbox")]), PackImporter.unfinished(), PackImporter.installedSHA()) }.value
        localPacks = found.0; unfinished = found.1; installedSHA = found.2
    }

    private func start(_ urls: [URL]) {
        guard task == nil, !urls.isEmpty else { return }
        message = nil; progress = nil
        UIApplication.shared.isIdleTimerDisabled = true   // several parts take minutes, and a locked iPhone pauses the copy
        task = Task { @MainActor in
            do {
                // By name, so that part 1 comes first: it tells which of the others are needed.
                for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                    let m = try await PackImporter().importPack(from: url) { p in Task { @MainActor in if task != nil { progress = p } } }
                    progress = nil
                    if let u = PackImporter.unfinished() {
                        unfinished = u
                        let part = m.part ?? 1
                        message = u.done?.contains(part) == true ? "Part \(part) of \(u.parts ?? 1) is in." : "Part \(part) isn't needed: this iPhone already has its pictures."
                    } else {
                        message = "Installed catalog pack \(m.pack_version)."
                        app.reloadCatalog()
                        break   // complete: any files left hold nothing the app still needs
                    }
                }
            } catch is CancellationError {
                message = "Import paused. Choose the same file again to resume."
            } catch {
                message = error.localizedDescription
            }
            progress = nil
            await look()
            task = nil
            UIApplication.shared.isIdleTimerDisabled = false
            if !app.pendingPacks.isEmpty { let next = app.pendingPacks; app.pendingPacks = []; start(next) }
        }
    }
}
