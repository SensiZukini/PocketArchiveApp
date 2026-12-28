import SwiftUI
import UniformTypeIdentifiers

// A file from elsewhere on the phone, in two ways: the Files app's picker, and the app's own folder there.

extension View {
    /// The Files app's picker, set to hand over a copy of the file.
    ///
    /// SwiftUI's `fileImporter` opens the original where it lies. On an app that a sideloading tool has signed again, the picker can then
    /// open as usual and never hand the file over, without telling the app. Others report the same and that a copy avoids part of it, so
    /// `FilesHere` is offered beside it: that way needs no picker at all.
    /// `missed` is called when the picker closes and no file came, whether it was closed on purpose or failed: the page has to say so.
    func filePicker(isPresented: Binding<Bool>, take: @escaping (URL) -> Void, missed: @escaping () -> Void) -> some View {
        modifier(FilePickerSheet(isPresented: isPresented, folder: false, take: take, missed: missed))
    }
    /// The same for a folder. There is no copy of a folder to ask for, so on a sideloaded app it may not come: `missed` matters all the more.
    func folderPicker(isPresented: Binding<Bool>, take: @escaping (URL) -> Void, missed: @escaping () -> Void) -> some View {
        modifier(FilePickerSheet(isPresented: isPresented, folder: true, take: take, missed: missed))
    }
}

private struct FilePickerSheet: ViewModifier {
    @Binding var isPresented: Bool
    let folder: Bool
    let take: (URL) -> Void
    let missed: () -> Void
    @State private var came = false
    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) { if isPresented { came = false } }
            .sheet(isPresented: $isPresented, onDismiss: { if !came { missed() } }) {
                FilePicker(folder: folder, take: { came = true; take($0) }) { isPresented = false }.ignoresSafeArea()
            }
    }
}

private struct FilePicker: UIViewControllerRepresentable {
    let folder: Bool
    let take: (URL) -> Void
    let close: () -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        // Any file: not every app tags what it writes, and an untagged one would be gray. What it is shows when it is read.
        let c = UIDocumentPickerViewController(forOpeningContentTypes: [folder ? .folder : .item], asCopy: !folder)
        c.delegate = context.coordinator
        #if DEBUG
        if LaunchOptions.parse().demoFile != nil { c.directoryURL = FilesHere.folder }
        #endif
        return c
    }
    func updateUIViewController(_ c: UIDocumentPickerViewController, context: Context) { context.coordinator.picker = self }
    func makeCoordinator() -> Delegate { Delegate(picker: self) }

    final class Delegate: NSObject, UIDocumentPickerDelegate {
        var picker: FilePicker
        init(picker: FilePicker) { self.picker = picker }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            picker.close()
            if let url = urls.first { picker.take(url) }
        }
        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { picker.close() }
    }
}

/// Files of one kind that lie in the app's own folder, "On My iPhone → Pocket Archive" in the Files app. The app may always read those,
/// however it was signed. The Files app shows that folder only once something is in it, so an empty one gets its folder for backups early.
struct FilesHere: View {
    let kind: String
    let take: (URL) -> Void
    @Environment(\.scenePhase) private var scene
    @State private var files: [URL] = []

    static let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static func find(_ kind: String, in folder: URL = folder) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == kind }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if files.isEmpty {
                Note("If the file can't be picked, move it to On My iPhone → Pocket Archive in the Files app. It then shows up here.")
            } else {
                RowPanel {
                    ForEach(files, id: \.self) { file in
                        Button { take(file) } label: {
                            RowLabel(title: file.lastPathComponent, detail: "In the Pocket Archive folder", symbol: "doc.fill", chevron: false)
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("file-here")
                        if file != files.last { RowDivider() }
                    }
                }
            }
        }
        .onAppear {
            if (try? FileManager.default.contentsOfDirectory(atPath: Self.folder.path).isEmpty) == true {
                try? FileManager.default.createDirectory(at: Self.folder.appendingPathComponent("Backups"), withIntermediateDirectories: false)
            }
            files = Self.find(kind)
        }
        .onChange(of: scene) { files = Self.find(kind) }   // back from the Files app
    }
}
