import SwiftUI

/// Pack files found in the app's own folder: one whole pack, or the parts of one.
struct LocalPack: Identifiable, Equatable {
    struct File: Equatable { let url: URL; let part: Int?; let bytes: Int64 }
    let sha: String
    let version: String
    let created: String   // like 2026-12-24T05:26:17+00:00, always UTC: the order of the texts is the order in time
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
                } else { out.append(LocalPack(sha: m.catalog_sha256, version: m.pack_version, created: m.created, parts: m.parts, files: [file])) }
            }
        }
        return out
    }
}

/// Installs pack files one after another. It lives as long as the app, not the Data status page, so leaving that page
/// neither stops an install nor lets a second one start beside it.
@Observable @MainActor
final class PackInstaller {
    private(set) var progress: PackProgress?
    private(set) var message: String?
    private(set) var busy = false
    private(set) var localPacks: [LocalPack] = []
    private(set) var unfinished: StagedPack?
    private(set) var installed: StagedPack?   // what is known of the installed pack, if it came in parts
    @ObservationIgnored var onInstalled: () -> Void = {}
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var queue: [URL] = []   // handed over while busy

    /// What's in the app's folder (USB and Files copies, and files shared to the app) and what is half installed.
    func look() async {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0], idle = !busy
        let found = await Task.detached {
            let packs = LocalPack.find(in: [docs, docs.appendingPathComponent("Inbox")])
            return (packs, PackImporter.unfinished(), PackImporter.installed(completedBy: idle ? packs : []))
        }.value
        localPacks = found.0; unfinished = found.1; installed = found.2
    }

    /// Whether a pack was made before the installed catalog, so that it can only take the app back. `built` is when that catalog
    /// was built, for an installed pack that doesn't say when it was made itself. A pack that was begun is never old.
    func isOlder(_ p: LocalPack, than built: String?) -> Bool {
        guard p.sha != installed?.catalogSHA, p.sha != unfinished?.catalogSHA, let made = installed?.created ?? built else { return false }
        return p.created < made
    }

    func start(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard !busy else { queue += urls; return }
        busy = true; message = nil; progress = nil
        UIApplication.shared.isIdleTimerDisabled = true   // several parts take minutes, and a locked iPhone pauses the copy
        task = Task {
            do {
                // By name, so that part 1 comes first: it tells which of the others are needed.
                for url in urls.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                    let m = try await PackImporter().importPack(from: url) { p in Task { @MainActor in self.progress = p } }
                    if let u = PackImporter.unfinished() {
                        unfinished = u
                        let part = m.part ?? 1
                        message = u.done?.contains(part) == true ? "Part \(part) of \(u.parts ?? 1) is in." : "Part \(part) isn't needed: this iPhone already has what's in it."
                    } else if let part = m.part, PackImporter.installed()?.needed?.isEmpty == false {   // installed without some pictures, and this part has none of those
                        message = "Part \(part) isn't needed: this iPhone already has what's in it."
                    } else {
                        message = "Installed catalog pack \(m.pack_version)."
                        onInstalled()
                        break   // complete: any files left hold nothing the app still needs
                    }
                }
            } catch is CancellationError {
                message = "Import paused. Choose the same file again to resume."
            } catch {
                message = error.localizedDescription
            }
            await rest()
        }
    }
    private func rest() async {
        await look()
        UIApplication.shared.isIdleTimerDisabled = false
        busy = false
        let next = queue
        queue = []
        start(next)
    }

    /// Uses the unfinished pack as it is. All it lacks is card pictures.
    func finish() {
        guard !busy else { return }
        busy = true; message = nil; progress = nil
        task = Task {
            do {
                if let version = try await Task.detached(priority: .userInitiated, operation: { try PackImporter.finishWithoutPictures() }).value {
                    message = "Installed catalog pack \(version). You can add its other parts at any time."
                    onInstalled()
                } else { message = "This pack still needs other parts first." }
            } catch { message = error.localizedDescription }
            await rest()
        }
    }

    /// Takes the pack's card pictures off this iPhone, but for these. Gives back what went wrong, if anything did.
    func removePictures(except keep: Set<String>) async -> String? {
        guard !busy else { return "A pack is being installed. Try again when it's done." }
        busy = true
        var problem: String?
        do { try await Task.detached(priority: .userInitiated) { try PackImporter.removePictures(except: keep) }.value } catch { problem = error.localizedDescription }
        await rest()
        return problem
    }

    func cancel() { task?.cancel() }

    func discard() {
        guard !busy else { return }
        PackImporter.discardUnfinished(); message = nil
        Task { await look() }
    }

    func delete(_ p: LocalPack) {
        guard !busy else { return }
        for f in p.files { try? FileManager.default.removeItem(at: f.url) }
        Task { await look() }
    }
}
