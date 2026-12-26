import SwiftUI
import UIKit

/// Keeps the bar with the back button below the clock. Now and then iOS lays it out as if there were no status bar and leaves it
/// there, at the very top of the screen, until something else moves it. Whenever a bar has moved or a page has come, this looks
/// where it stands once everything is at rest, and has it laid out again if need be.
@MainActor final class BarKeeper {
    private static let keepers = NSMapTable<UINavigationController, BarKeeper>.weakToStrongObjects()
    private weak var stack: UINavigationController?
    private var moves: NSKeyValueObservation?
    private var due = false

    static func keep(_ stack: UINavigationController) {
        let k = keepers.object(forKey: stack) ?? BarKeeper(stack)
        keepers.setObject(k, forKey: stack)
        k.look()
    }

    private init(_ stack: UINavigationController) {
        self.stack = stack
        moves = stack.navigationBar.layer.observe(\.position) { [weak self] _, _ in
            MainActor.assumeIsolated {
                #if DEBUG
                if let self, let s = self.stack { BarLog.moved(s) }
                #endif
                self?.look()
            }
        }
    }

    private func look() {
        guard !due else { return }
        due = true
        DispatchQueue.main.async { [weak self] in self?.due = false; self?.check() }
    }

    private func check() {
        guard let stack, isTooHigh(stack) else { return }
        if let c = stack.transitionCoordinator, c.animate(alongsideTransition: nil, completion: { [weak self] _ in self?.look() }) { return }
        #if DEBUG
        BarLog.found(stack)
        if BarLog.leaves { return }
        #endif
        stack.view.setNeedsLayout(); stack.view.layoutIfNeeded()
        #if DEBUG
        BarLog.write("  laid out again: \(BarLog.place(stack))")
        #endif
        guard isTooHigh(stack) else { return }
        stack.setNavigationBarHidden(true, animated: false); stack.setNavigationBarHidden(false, animated: false)
        #if DEBUG
        BarLog.write("  hidden and shown: \(BarLog.place(stack))")
        #endif
    }

    /// Only for a stack that begins at the top of the screen. A sheet's own bar has no clock above it.
    private func isTooHigh(_ stack: UINavigationController) -> Bool {
        guard let page = stack.viewIfLoaded, let window = page.window, !stack.isNavigationBarHidden,
              let clock = window.windowScene?.statusBarManager?.statusBarFrame.height, clock > 0,
              page.convert(page.bounds, to: window).minY < 1 else { return false }
        return stack.navigationBar.convert(stack.navigationBar.bounds, to: window).minY < clock - 8
    }

    /// Lies behind every page and finds the stack it belongs to.
    struct Finder: UIViewRepresentable {
        final class Mark: UIView {
            override func didMoveToWindow() {
                super.didMoveToWindow()
                guard window != nil else { return }
                var r = next
                while let at = r, !(at is UINavigationController) { r = at.next }
                if let stack = r as? UINavigationController { BarKeeper.keep(stack) }
            }
        }
        func makeUIView(context: Context) -> Mark { let m = Mark(); m.isUserInteractionEnabled = false; m.isAccessibilityElement = false; return m }
        func updateUIView(_ m: Mark, context: Context) {}
    }
}
