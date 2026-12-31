import SwiftData
import SwiftUI

/// Turns the weekly backup on and says where it goes.
struct WeeklyBackupPanel: View {
    /// Called when a file may have been added.
    let saved: () -> Void
    @Environment(\.modelContext) private var context
    @AppStorage(WeeklyBackup.onKey) private var on = false
    @AppStorage(WeeklyBackup.folderNameKey) private var folder = ""
    @AppStorage(WeeklyBackup.lastKey) private var last = 0.0
    @AppStorage(WeeklyBackup.problemKey) private var problem = ""
    @State private var choosing = false
    @State private var missed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeader(title: "Every week", subtitle: "Saved by itself when you open the app. Pick a folder in iCloud Drive and it survives a lost phone.")
            RowPanel {
                Toggle("Weekly backup", isOn: $on).font(.body.weight(.medium)).padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 56).accessibilityIdentifier("weekly-backup")
                if on {
                    RowDivider(inset: 16)
                    Button { choosing = true } label: { RowLabel(title: "Folder", value: folder.isEmpty ? "On this iPhone" : folder) }.buttonStyle(.plain).accessibilityIdentifier("weekly-folder")
                    if !folder.isEmpty {
                        RowDivider(inset: 16)
                        Button { WeeklyBackup.useThisPhone(); run() } label: { RowLabel(title: "Keep them on this iPhone instead", chevron: false) }.buttonStyle(.plain)
                    }
                }
            }
            if on {
                if missed && folder.isEmpty {
                    Note("No folder came back from the Files app. If you did pick one, iOS doesn't let this copy of the app keep it. Your backups are still saved on this iPhone: in the Files app they're under On My iPhone → Pocket Archive → Backups, and you can copy them anywhere.")
                }
                if !problem.isEmpty { Note(problem) }
                else if last > 0 { Note("Last one: \(Date(timeIntervalSince1970: last).formatted(date: .abbreviated, time: .shortened)). The latest \(WeeklyBackup.kept) are kept.") }
            }
        }
        .onChange(of: on) { if on { run() } }
        .folderPicker(isPresented: $choosing) { url in
            missed = false
            do { try WeeklyBackup.choose(url); run() } catch { problem = "That folder can't be used: \(error.localizedDescription)" }
        } missed: { missed = true }
    }

    private func run() { Task { await WeeklyBackup.run(context); saved() } }
}
