import SwiftUI

// What makes a binder on the screen feel like the one on the shelf.

/// A sticker on a binder's cover.
enum CoverSticker: String, CaseIterable, Identifiable {
    case star, heart, flame, bolt, leaf, moon, crown, paw
    var id: String { rawValue }
    var symbol: String { self == .paw ? "pawprint.fill" : rawValue + ".fill" }
    var color: Color {
        switch self {
        case .star, .crown: Color(hex: "F2AE00"); case .heart: Color(hex: "D43F85"); case .flame: Color(hex: "E4512B"); case .bolt: Color(hex: "B87C00")
        case .leaf: Color(hex: "2C9655"); case .moon: Color(hex: "344FA0"); case .paw: Color(hex: "713612")
        }
    }
}

struct StickerView: View {
    let sticker: CoverSticker
    var size: CGFloat = 38
    var body: some View {
        Image(systemName: sticker.symbol).font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(sticker.color)
            .frame(width: size, height: size).background(.white, in: Circle()).shadow(color: .black.opacity(0.28), radius: 1.5, y: 1).accessibilityHidden(true)
    }
}

/// The color of a cover, and a sticker for it.
struct CoverSheet: View {
    @Bindable var binder: Binder
    let first: Card?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    private let columns = [GridItem(.adaptive(minimum: 52), spacing: 10)]
    var body: some View {
        PaperNavigationStack {
            PageColumn(spacing: 26) {
                BinderCover(name: binder.name, first: first, look: binder.look).frame(width: 190).frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Color")
                    LazyVGrid(columns: columns, spacing: 10) {
                        choice(on: binder.coverRaw.isEmpty, "Like its first card") { binder.coverRaw = "" } label: { Text("Auto").font(.footnote.weight(.semibold)).frame(width: 44, height: 44).background(theme.well, in: Circle()) }
                        ForEach(Energy.types) { e in
                            choice(on: binder.coverRaw == e.rawValue, e.title) { binder.coverRaw = e.rawValue } label: { Circle().fill(e.field).frame(width: 44, height: 44) }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Sticker")
                    LazyVGrid(columns: columns, spacing: 10) {
                        choice(on: binder.stickerRaw.isEmpty, "No sticker") { binder.stickerRaw = "" } label: { Text("None").font(.footnote.weight(.semibold)).frame(width: 44, height: 44).background(theme.well, in: Circle()) }
                        ForEach(CoverSticker.allCases) { s in
                            choice(on: binder.stickerRaw == s.rawValue, s.rawValue.capitalized) { binder.stickerRaw = s.rawValue } label: { StickerView(sticker: s, size: 44) }
                        }
                    }
                }
            }
            .navigationTitle("Cover").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("cover-done") } }
        }
        .sensoryFeedback(.selection, trigger: binder.coverRaw + binder.stickerRaw)
    }
    private func choice<L: View>(on: Bool, _ name: String, _ act: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        Button(action: act, label: label).buttonStyle(.pressable).padding(4)
            .overlay { Circle().strokeBorder(on ? theme.ink : .clear, lineWidth: 2.5) }
            .accessibilityLabel(name).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// How a cover looks: its own color and sticker, and how much it has been through.
struct CoverLook {
    var color: Energy?
    var sticker: CoverSticker?
    /// 0 for a new one, 1 after a year on the shelf.
    var wear = 0.0
    static func wear(since made: Date, now: Date = Date()) -> Double { min(1, max(0, now.timeIntervalSince(made) / (365 * 24 * 3600))) }
}
extension Binder {
    var look: CoverLook { CoverLook(color: Energy(rawValue: coverRaw), sticker: CoverSticker(rawValue: stickerRaw), wear: CoverLook.wear(since: createdAt)) }
}

/// The outer corners of a cover rub off with time.
struct WornCorners: View {
    let wear: Double
    var body: some View {
        ZStack {
            corner(.topTrailing, 30)
            corner(.bottomTrailing, 38)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    private func corner(_ at: UnitPoint, _ size: CGFloat) -> some View {
        RadialGradient(colors: [.white.opacity(0.42 * wear), .white.opacity(0.12 * wear), .clear], center: at, startRadius: 4, endRadius: size)
    }
}

/// Light on the plastic of a pocket.
struct PocketShine: View {
    var body: some View {
        CardShape().fill(LinearGradient(stops: [.init(color: .white.opacity(0.20), location: 0), .init(color: .white.opacity(0.05), location: 0.24), .init(color: .clear, location: 0.26),
                                                .init(color: .clear, location: 0.62), .init(color: .white.opacity(0.08), location: 0.64), .init(color: .clear, location: 0.80)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing))
            .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// A page that swings around the rings of its binder.
struct PageTurn: ViewModifier {
    /// 0 lies flat, 1 is turned away.
    let turned: Double
    let left: Bool
    func body(content: Content) -> some View {
        content.rotation3DEffect(.degrees((left ? 80 : -80) * turned), axis: (x: 0, y: 1, z: 0), anchor: left ? .trailing : .leading, perspective: 0.45).opacity(1 - turned)
    }
    static func transition(left: Bool, still: Bool) -> AnyTransition {
        still ? .opacity : .modifier(active: PageTurn(turned: 1, left: left), identity: PageTurn(turned: 0, left: left))
    }
}

/// Pages whose last card has been celebrated. Each gets it once.
enum FinishedPages {
    private static let key = "finishedPages"
    /// Whether this is the first time the page is seen full. Asking counts as seeing.
    static func isNew(_ page: UUID, defaults: UserDefaults = .standard) -> Bool {
        var seen = defaults.stringArray(forKey: key) ?? []
        guard !seen.contains(page.uuidString) else { return false }
        seen.append(page.uuidString); defaults.set(seen, forKey: key)
        return true
    }
}
extension BinderPage {
    /// Every pocket holds a card you have.
    func isFinished(_ status: PocketStatusResolver) -> Bool { !slots.isEmpty && slots.allSatisfy { $0.ref.map(status.isOwned) == true } }
}

/// A stamp and a glint, the first time a page is full.
struct PageCelebration: ViewModifier {
    let page: UUID
    let finished: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.theme) private var theme
    @State private var stamped = false
    func body(content: Content) -> some View {
        content
            .overlay {
                if stamped {
                    Lettering("Page complete", .title).foregroundStyle(Color(hex: "2A1C00")).padding(.horizontal, 18).padding(.vertical, 8)
                        .background(theme.gold, in: ButtonShape()).rotationEffect(.degrees(-7)).shadow(color: .black.opacity(0.25), radius: 8, y: 4)
                        .transition(reduceMotion ? .opacity : .scale(scale: 1.6).combined(with: .opacity)).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .sensoryFeedback(.success, trigger: stamped) { _, now in now }
            .task(id: finished) {
                guard finished, FinishedPages.isNew(page) else { return }
                try? await Task.sleep(for: .milliseconds(450))
                withAnimation(.snappy(duration: 0.3)) { stamped = true }
                AccessibilityNotification.Announcement("Page complete").post()
                try? await Task.sleep(for: .seconds(2))
                withAnimation(.easeOut(duration: 0.4)) { stamped = false }
            }
    }
}
