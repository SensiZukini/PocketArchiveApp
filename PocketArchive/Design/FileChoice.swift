import SwiftUI
import UniformTypeIdentifiers

// A file from elsewhere on the phone, in two ways: the app's own folder in the Files app, and the Files app's picker.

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
/// however it was signed, so this is the first way to hand it a file.
struct FilesHere: View {
    let kind: String
    /// The spacing of the stack it stands in: an empty list takes no room.
    let gap: CGFloat
    let take: (URL) -> Void
    @Environment(\.scenePhase) private var scene
    @State private var files: [URL] = []

    static let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static func find(_ kind: String, in folder: URL = folder) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension.lowercased() == kind }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {   // there also when it is empty, or it would never look
            if !files.isEmpty {
                RowPanel {
                    ForEach(files, id: \.self) { file in
                        Button { take(file) } label: {
                            RowLabel(title: file.lastPathComponent, detail: "In the Pocket Archive folder. Tap to open.", symbol: "doc.fill", chevron: false)
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("file-here")
                        if file != files.last { RowDivider() }
                    }
                }
            }
        }
        .padding(.top, files.isEmpty ? -gap : 0)
        .onAppear { files = Self.find(kind) }
        .onChange(of: scene) { withAnimation { files = Self.find(kind) } }   // back from the Files app
    }
}

/// How a file gets into the app's own folder: the steps, a button that goes there, and the picker for those it works for.
struct FolderWay: View {
    var steps: [String] = []
    /// What is looked for, as in "Pick the backup from somewhere else".
    let file: String
    let pick: () -> Void
    @Environment(\.theme) private var theme
    @State private var stayed = false   // the Files app didn't open

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !steps.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { n, step in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text("\(n + 1)").font(.subheadline.weight(.bold)).monospacedDigit().foregroundStyle(theme.accent).frame(minWidth: 14)
                            Text(step).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).surface()
            }
            Button { Task { stayed = await !Self.open() } } label: { Label("Open the Pocket Archive folder", systemImage: "folder.fill") }
                .buttonStyle(steps.isEmpty ? .softPill : .pill).accessibilityIdentifier("open-folder")
            if stayed { Note("Open the Files app yourself: Browse, On My iPhone, Pocket Archive.") }
            Button("Pick \(file) from somewhere else", action: pick)
                .font(.subheadline.weight(.semibold)).foregroundStyle(theme.accent).frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle()).buttonStyle(.plain).accessibilityIdentifier("pick-file")
        }
    }

    /// The folder's place in the Files app. False when that didn't open.
    static func open(_ folder: URL = FilesHere.folder) async -> Bool {
        guard let url = address(folder) else { return false }
        return await UIApplication.shared.open(url)
    }
    static func address(_ folder: URL) -> URL? {
        var c = URLComponents(); c.scheme = "shareddocuments"; c.host = ""; c.path = folder.path
        return c.url
    }
}
