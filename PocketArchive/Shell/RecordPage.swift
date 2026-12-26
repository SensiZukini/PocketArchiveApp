import SwiftData
import SwiftUI
import UIKit

extension AppModel {
    /// Takes one of the user's records out for good. With `page`, the page that shows it closes first: a page must never read a
    /// record that isn't there any more, which would end the app.
    func remove<Record: PersistentModel>(_ record: Record, leaving page: DismissAction? = nil) {
        guard let page else { return takeOut(record) }
        page()
        Task { try? await Task.sleep(for: .seconds(0.6)); takeOut(record) }
    }

    private func takeOut<Record: PersistentModel>(_ record: Record) {
        guard let context = record.modelContext else { return }
        gone.insert(record.persistentModelID)
        if made?.binder === record || made?.list === record { made = nil }
        withAnimation { context.delete(record) }
    }
}

/// The page of one of the user's records. The record can be taken out while this page waits behind another one, such as a wish
/// from the page of its card. Then this page closes as soon as it is seen again.
struct RecordPage<Record: PersistentModel, Page: View>: View {
    let record: Record
    @ViewBuilder let page: () -> Page
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        if app.gone.contains(record.persistentModelID) || record.modelContext == nil {
            PageColumn { EmptyStateView(symbol: "checkmark", title: "Removed", message: "") }
                .background { WhenSeen { dismiss() } }
        } else { page() }
    }
}

/// Acts once the page it lies on is in front and has come to rest. SwiftUI's own `onAppear` may come while a page still waits behind another.
private struct WhenSeen: UIViewControllerRepresentable {
    let act: () -> Void
    final class Watcher: UIViewController {
        var act: (() -> Void)?
        override func viewDidAppear(_ animated: Bool) { super.viewDidAppear(animated); act?(); act = nil }
    }
    func makeUIViewController(context: Context) -> Watcher { let w = Watcher(); w.act = act; return w }
    func updateUIViewController(_ w: Watcher, context: Context) {}
}
