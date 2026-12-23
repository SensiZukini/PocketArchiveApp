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
            RootView()
                .environment(model)
                .modelContainer(container)
                .onAppear {
                    #if DEBUG
                    if model.launch.demoCollection, let c = model.catalog { DemoCollection.fill(container.mainContext, from: c) }
                    #endif
                    model.applyLaunchRoutes()
                    // iOS only lists the app under Files → On My iPhone once its Documents folder has something in it.
                    let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                    let readme = docs.appendingPathComponent("Put your .papack file here.txt")
                    if !FileManager.default.fileExists(atPath: readme.path) {
                        try? Data("Move your Pocket Archive .papack file, or all of its numbered parts, into this folder, then open Profile → Data status in the app and tap Install.\n".utf8).write(to: readme)
                    }
                }
                // Tapping a .papack in Files, or Share → Pocket Archive, opens it here.
                .onOpenURL { url in
                    guard url.pathExtension.lowercased() == "papack" else { return }
                    model.pendingPacks.append(url)
                    model.selectedTab = .profile
                    model.profilePath = NavigationPath([Route.dataStatus])
                }
        }
    }
}
