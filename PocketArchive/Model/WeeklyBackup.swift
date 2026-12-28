import Foundation
import SwiftData

/// A backup every week, if you ask for it: into the app's own folder on the iPhone, or into any folder you choose in Files, such as one in
/// iCloud Drive. It runs when the app is opened. Only the app's own weekly files are ever cleared away, and only the oldest.
enum WeeklyBackup {
    static let prefix = "PocketArchive-weekly", week: TimeInterval = 7 * 24 * 3600, kept = 8
    /// Where the settings are kept.
    static let onKey = "weeklyBackup", folderKey = "weeklyBackupFolder", folderNameKey = "weeklyBackupFolderName", lastKey = "weeklyBackupLast", problemKey = "weeklyBackupProblem"

    static func isDue(on: Bool, last: Date?, now: Date) -> Bool {
        guard on else { return false }
        guard let last, last <= now else { return true }   // never, or the clock was turned back
        return now.timeIntervalSince(last) >= week
    }
    /// Weekly files beyond the latest ones. Their names begin with the date, so they sort by it.
    static func outdated(_ names: [String]) -> [String] {
        Array(names.filter { $0.hasPrefix(prefix + "-") && $0.hasSuffix(".json") }.sorted(by: >).dropFirst(kept))
    }

    @MainActor static func runIfDue(_ context: ModelContext, defaults: UserDefaults = .standard, now: Date = Date()) async {
        let last = defaults.double(forKey: lastKey)
        guard isDue(on: defaults.bool(forKey: onKey), last: last > 0 ? Date(timeIntervalSince1970: last) : nil, now: now) else { return }
        await run(context, defaults: defaults, now: now)
    }

    @MainActor private static var running = false
    @MainActor static func run(_ context: ModelContext, defaults: UserDefaults = .standard, home: URL = BackupService.backupDir, now: Date = Date()) async {
        guard !running else { return }
        running = true
        defer { running = false }
        do {
            let all = try BackupService.snapshot(context)
            // An empty app has nothing to keep, and its files would push out the ones that hold something.
            guard !(all.holdings.isEmpty && all.wishes.isEmpty && all.binders.isEmpty && all.lists.isEmpty) else { return }
            let name = BackupService.fileName(prefix, at: now), mark = defaults.data(forKey: folderKey)
            let reached = try await Task.detached(priority: .utility) { () -> Bool in
                let data = try BackupService.encoded(all)
                if let mark, let folder = open(mark) {
                    defer { folder.stopAccessingSecurityScopedResource() }
                    if (try? put(data, name, in: folder)) != nil { return true }
                }
                try put(data, name, in: home, options: [.atomic, .completeFileProtection])
                return mark == nil
            }.value
            // The folder is tried again tomorrow; until then this one is on the iPhone.
            defaults.set((reached ? now : now.addingTimeInterval(24 * 3600 - week)).timeIntervalSince1970, forKey: lastKey)
            defaults.set(reached ? "" : "Your folder couldn't be reached, so the last one was saved on this iPhone. Choose the folder again if this stays.", forKey: problemKey)
        } catch {
            defaults.set("The last weekly backup didn't work: \(error.localizedDescription)", forKey: problemKey)
        }
    }

    /// Remembers a folder chosen in Files.
    static func choose(_ folder: URL, defaults: UserDefaults = .standard) throws {
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        defaults.set(try folder.bookmarkData(), forKey: folderKey)
        defaults.set(folder.lastPathComponent, forKey: folderNameKey)
    }
    static func useThisPhone(defaults: UserDefaults = .standard) {
        for key in [folderKey, folderNameKey, problemKey] { defaults.removeObject(forKey: key) }
    }

    private static func open(_ mark: Data) -> URL? {
        var old = false
        guard let url = try? URL(resolvingBookmarkData: mark, bookmarkDataIsStale: &old), url.startAccessingSecurityScopedResource() else { return nil }
        return url
    }
    static func put(_ data: Data, _ name: String, in folder: URL, options: Data.WritingOptions = .atomic) throws {
        var problem: NSError?, failed: Error?
        NSFileCoordinator().coordinate(writingItemAt: folder.appendingPathComponent(name), options: .forReplacing, error: &problem) { url in
            do { try data.write(to: url, options: options) } catch { failed = error }
        }
        if let error = failed ?? problem { throw error }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for n in outdated(names) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(n)) }
    }
}
