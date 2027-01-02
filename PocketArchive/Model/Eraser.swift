import Foundation
import SwiftData
import SwiftUI

/// What the app keeps in files beside the store of its records: everything that says something about the person who uses it.
struct PersonalFiles {
    var support, documents, temporary: URL
    static var standard: PersonalFiles {
        let fm = FileManager.default
        return PersonalFiles(support: fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0], documents: fm.urls(for: .documentDirectory, in: .userDomainMask)[0], temporary: fm.temporaryDirectory)
    }

    /// Scans that wait with their photos, designs of binder pages, the prices of sets, and pictures that were looked at.
    static let folders = ["Scans", "Spreads", "Prices", "Pictures"]
    /// Stores that couldn't be opened once and were put aside (`BackupService.quarantineStore`).
    static let setAside = "PocketArchive-quarantine-"

    func all(backups: Bool) -> [URL] {
        let fm = FileManager.default
        func inside(_ folder: URL) -> [URL] { (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] }
        return Self.folders.map { support.appendingPathComponent($0, isDirectory: true) }.filter { fm.fileExists(atPath: $0.path) }
            + inside(support).filter { $0.lastPathComponent.hasPrefix(Self.setAside) }
            + inside(documents.appendingPathComponent("Inbox", isDirectory: true))   // files other apps handed over
            + inside(temporary)                                                      // PDFs that were made
            + (backups ? inside(documents.appendingPathComponent("Backups", isDirectory: true)) : [])
    }

    /// Takes them away. Gives back the names of those that are still there.
    func erase(backups: Bool) -> [String] {
        let fm = FileManager.default
        return all(backups: backups).filter { (try? fm.removeItem(at: $0)) == nil && fm.fileExists(atPath: $0.path) }.map(\.lastPathComponent)
    }

    /// Forgets every setting but what was said about prices and pictures: someone who said no to them doesn't want them back.
    static func eraseSettings(_ d: UserDefaults, domain: String?) {
        let kept = OnlineConsent.keys.union([PictureSupply.key])
        for key in (domain.flatMap(d.persistentDomain(forName:)) ?? [:]).keys where !kept.contains(key) { d.removeObject(forKey: key) }
    }
}

extension UserSchema {
    /// Takes every record out, all or none.
    static func erase(_ context: ModelContext) throws {
        try context.inOnePiece {
            func each<T: PersistentModel>(_: T.Type) throws { for r in try context.fetch(FetchDescriptor<T>()) { context.delete(r) } }
            for m in models { try each(m) }
        }
    }
}

extension AppModel {
    /// Back to the app as it was on its first day, but for the catalog. Every page is closed while it happens (`isErasing`), because none
    /// may read a record that isn't there any more.
    func eraseEverything(backups: Bool, in context: ModelContext) async {
        guard !isErasing else { return }
        made = nil; isScanning = false; pageTurn = nil; waitingImport = nil; portfolio = nil; appraisal = nil
        for tab in AppTab.allCases { popToRoot(tab) }
        isErasing = true
        try? await Task.sleep(for: .seconds(0.6))   // until the pages are gone
        do { try UserSchema.erase(context) } catch {
            isErasing = false
            made = Made(text: "Nothing was erased: \(error.localizedDescription)")
            return
        }
        basket.removeAll(); basket.target = nil
        await PriceService.shared.forget()
        await OnlinePictures.shared.forget()
        try? FileManager.default.removeItem(at: SpreadDrafts.standard.folder)
        var left: [String] = []
        if !launch.inMemory {
            left = PersonalFiles.standard.erase(backups: backups)
            PersonalFiles.eraseSettings(.standard, domain: Bundle.main.bundleIdentifier)
            scope = .both; counting = Counting()
        }
        gone = []
        selectedTab = .explore
        isErasing = false
        made = Made(text: left.isEmpty ? (backups ? "Everything you recorded is erased" : "Everything you recorded is erased. The backups are still here.")
            : "Your records are erased, but \(plural(left.count, "file")) couldn't be removed. Try again under Privacy and data.")
    }
}

/// In place of every page while the records go.
struct ErasingView: View {
    var body: some View {
        VStack(spacing: 14) { ProgressView(); Text("Erasing").font(.headline) }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(.systemBackground)).accessibilityElement(children: .combine)
    }
}
