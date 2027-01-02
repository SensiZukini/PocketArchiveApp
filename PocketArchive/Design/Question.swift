import SwiftUI
import UIKit

/// A question about something that has only just changed. SwiftUI makes the buttons of its own alerts anew when the page behind them
/// is drawn again, and right after a change it still is: whoever presses a button in that moment presses one that is gone. The
/// buttons of this question stay the same until it is answered.
struct Question {
    let title: String, message: String
    let yes: String, no: String
    let agreed: () -> Void
}

extension View {
    /// Asks as soon as there is a question and nothing else is in front of the page, such as a sheet that still closes.
    func asks(_ question: Binding<Question?>) -> some View {
        background { Asker(question: question).frame(width: 0, height: 0) }
    }
}

private struct Asker: UIViewControllerRepresentable {
    @Binding var question: Question?

    final class Host: UIViewController {
        var question: Question?, answered: () -> Void = {}
        private var asking = false, waiting = false

        func ask() {
            guard let q = question, !asking, !waiting else { return }
            guard viewIfLoaded?.window != nil, presentedViewController == nil else {
                waiting = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.waiting = false; self?.ask() }
                return
            }
            asking = true
            let alert = UIAlertController(title: q.title, message: q.message, preferredStyle: .alert)
            func answer(_ then: @escaping () -> Void) -> (UIAlertAction) -> Void {
                { [weak self] _ in
                    self?.question = nil; self?.answered(); self?.asking = false   // before anything changes: it must not be asked twice
                    then()
                }
            }
            alert.addAction(UIAlertAction(title: q.no, style: .cancel, handler: answer {}))
            alert.addAction(UIAlertAction(title: q.yes, style: .default, handler: answer(q.agreed)))
            present(alert, animated: true)
        }
    }
    func makeUIViewController(context: Context) -> Host { Host() }
    func updateUIViewController(_ host: Host, context: Context) {
        host.question = question; host.answered = { question = nil }
        host.ask()
    }
}
