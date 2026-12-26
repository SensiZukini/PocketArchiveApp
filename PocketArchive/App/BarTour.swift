#if DEBUG
import SwiftUI
import UIKit

/// What the bars do, written to a file named with -barLog. With -barLeave a bar that stands wrong stays there.
@MainActor enum BarLog {
    static let path: String? = { let a = ProcessInfo.processInfo.arguments; return a.firstIndex(of: "-barLog").flatMap { $0 + 1 < a.count ? a[$0 + 1] : nil } }()
    static let leaves = ProcessInfo.processInfo.arguments.contains("-barLeave")
    private static let file: FileHandle? = path.flatMap { p in
        if !FileManager.default.fileExists(atPath: p) { FileManager.default.createFile(atPath: p, contents: nil) }
        let f = FileHandle(forWritingAtPath: p); f?.seekToEndOfFile(); return f
    }
    private static let began = Date()
    private static var stacks = 0

    static func write(_ s: String) {
        guard let file else { return }
        file.write(Data("\(String(format: "%8.3f", Date().timeIntervalSince(began))) \(s)\n".utf8))
    }
    static func place(_ s: UINavigationController) -> String {
        let v = s.view!, b = s.navigationBar, w = v.window
        return "bar \(b.frame) hidden \(s.isNavigationBarHidden) | page \(v.frame) in window \(w.map { "\(v.convert(v.bounds, to: $0))" } ?? "none") safe \(v.safeAreaInsets.top)/\(w?.safeAreaInsets.top ?? -1)"
            + " | clock \(w?.windowScene?.statusBarManager?.statusBarFrame.height ?? -1) hidden \(w?.windowScene?.statusBarManager?.isStatusBarHidden ?? false) | pages \(s.viewControllers.count) moving \(s.transitionCoordinator != nil) alpha \(v.alpha)/\(v.superview?.alpha ?? -1)"
    }
    static func moved(_ s: UINavigationController) {
        guard path != nil else { return }
        write("moved \(place(s))")
        guard s.navigationBar.frame.minY < 20, !s.isNavigationBarHidden, stacks < 14 else { return }
        stacks += 1
        write("  by " + Thread.callStackSymbols.dropFirst(3).prefix(48).map { $0.split(separator: " ", omittingEmptySubsequences: true).dropFirst(1).filter { !$0.hasPrefix("0x") }.joined(separator: " ").prefix(130) }.joined(separator: "\n     "))
    }
    static func found(_ s: UINavigationController) { write("TOO HIGH \(place(s))") }
}

/// Changes pages and tabs in all kinds of haste, as a finger does and XCTest can't: it waits until everything is at rest.
@MainActor enum BarTour {
    private static var begun = false
    static func start(_ model: AppModel, list: UserList?) {
        guard !begun, ProcessInfo.processInfo.arguments.contains("-barTour"), let list, let cards = model.catalog.map({ list.cards(in: $0, scope: model.scope, owned: Owned()) }), cards.count > 1 else { return }
        begun = true
        Task { await run(model, list, cards); BarLog.write("done") }
    }
    private static func bars() -> String {
        var out: [String] = []
        func go(_ c: UIViewController) {
            if let n = c as? UINavigationController, let w = n.view.window { out.append("\(Int(n.navigationBar.convert(n.navigationBar.bounds, to: w).minY))/\(n.viewControllers.count)\(n.isNavigationBarHidden ? "h" : "")") }
            c.children.forEach(go); if let p = c.presentedViewController { go(p) }
        }
        for s in UIApplication.shared.connectedScenes { for w in (s as? UIWindowScene)?.windows ?? [] { if let r = w.rootViewController { go(r) } } }
        return out.joined(separator: " ")
    }
    private static func rest(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    private static func note(_ what: String) async { await rest(1.3); BarLog.write("AFTER \(what): \(bars())") }

    private static func run(_ m: AppModel, _ list: UserList, _ cards: [Card]) async {
        await rest(3); BarLog.write("AFTER launch: \(bars())")
        m.open(list); await note("the list, Profile never seen before")
        let card = Route.card(cards[0].id), waits = [0.02, 0.08, 0.16, 0.25, 0.35, 0.5, 0.7]
        for w in waits { m.profilePath.append(card); await rest(w); m.profilePath.removeLast(); await note("card and back after \(w)") }
        for w in waits {
            m.profilePath.append(card); await rest(1.2); m.profilePath.removeLast(); await rest(w); m.profilePath.append(card); await note("back and in again after \(w)")
            m.profilePath.removeLast(); await note("  and back")
        }
        for w in waits {
            m.profilePath.append(card); await rest(w); withAnimation(.snappy(duration: 0.26)) { m.selectedTab = .explore }; await note("another tab \(w) after a card opens")
            withAnimation(.snappy(duration: 0.26)) { m.selectedTab = .profile }; await note("  and there again")
            m.profilePath.removeLast(); await rest(w); withAnimation(.snappy(duration: 0.26)) { m.selectedTab = .pokedex }; await note("another tab \(w) after a card closes")
            withAnimation(.snappy(duration: 0.26)) { m.selectedTab = .profile }; await note("  and there again")
        }
        for w in waits {
            m.profilePath = NavigationPath(); await rest(1.2); m.selectedTab = .artists; await rest(1.2)
            m.open(list); await rest(w); m.profilePath.append(card); await note("a list from another tab, a card after \(w)")
            m.profilePath.removeLast(); await note("  and back")
        }
        for w in waits {
            m.selectedTab = .artists; await rest(1); m.open(list); await note("the same list from another tab")
            m.isScanning = true; await rest(w + 0.5); m.isScanning = false; await note("scanner for \(w + 0.5)")
        }
        for w in waits { m.profilePath.append(card); m.isScanning = true; await rest(w + 0.3); m.profilePath.removeLast(); m.isScanning = false; await note("scanner over a card, closed together after \(w + 0.3)") }
    }
}
#endif
