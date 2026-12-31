import SwiftUI
import SwiftData

@main
struct PocketArchiveApp: App {
    @State private var model = AppModel()
    private let container: ModelContainer

    init() {
        NavigationLook.apply()
        let launch = LaunchOptions.parse()
        let schema = Schema(UserSchema.models)
        // UI tests use an in-memory store so every run starts empty; real users start empty too (no samples).
        let config = ModelConfiguration("PocketArchive", schema: schema, isStoredInMemoryOnly: launch.inMemory)
        do {
            container = try ModelContainer(for: schema, configurations: [config])
        } catch {
            // Never silently wipe user data: keep the old store file aside, then start a fresh one.
            BackupService.quarantineStore(named: "PocketArchive")
            container = try! ModelContainer(for: schema, configurations: [config])
        }
    }

    var body: some Scene {
        WindowGroup {
            Whole()
                .environment(model)
                .modelContainer(container)
                .onAppear {
                    guard !model.hasBegun else { return }   // the pages come up again after everything was erased
                    model.hasBegun = true
                    URLCache.shared.removeAllCachedResponses()   // older versions let the system keep answers with prices here
                    #if DEBUG
                    if model.launch.demoCollection, let c = model.catalog { DemoCollection.fill(container.mainContext, from: c, pile: model.launch.demoPile) }
                    SpeedTour.start(model, container.mainContext)
                    if let file = model.launch.demoFile.map({ URL(fileURLWithPath: $0) }), let data = try? Data(contentsOf: file) { try? data.write(to: FilesHere.folder.appendingPathComponent(file.lastPathComponent)) }
                    if let file = model.launch.demoImport { model.takeCollection(URL(fileURLWithPath: file)) }
                    #endif
                    model.applyLaunchRoutes()
                    // iOS only lists the app under Files → On My iPhone once its Documents folder has something in it.
                    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    let readme = docs.appendingPathComponent("Put files for Pocket Archive here.txt")
                    let words = Data("""
                    Files you put into this folder show up in the app, under Profile → Settings:

                    Catalog pack (.papack): Catalog pack
                    Collection from Collectr (.csv): Import from Collectr
                    Backup of Pocket Archive (.json): Backup and restore

                    """.utf8)
                    if (try? Data(contentsOf: readme)) != words { try? words.write(to: readme) }
                    let before = docs.appendingPathComponent("Put your .papack file here.txt")   // up to build 104
                    if (try? String(contentsOf: before, encoding: .utf8))?.hasPrefix("Move your Pocket Archive .papack file") == true { try? FileManager.default.removeItem(at: before) }
                }
                // Tapping a .papack in Files, or Share → Pocket Archive, opens it here. So does a collection exported from Collectr.
                .onOpenURL { url in
                    if url.pathExtension.lowercased() == "csv" { model.takeCollection(url) }
                    guard url.pathExtension.lowercased() == "papack" else { return }
                    model.pendingPacks.append(url)
                    model.selectedTab = .profile
                    model.profilePath = NavigationPath([Route.dataStatus])
                }
        }
    }
}

private struct Whole: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if model.isErasing { ErasingView() } else {
            RootView().modifier(CountsCollection())   // out here, because the root view is drawn again with every change of tab
        }
    }
}
