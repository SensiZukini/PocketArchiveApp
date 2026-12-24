import SwiftUI
import UIKit

// How a page behaves as a whole: its big title gives way to the small one in the bar, and tabs stay in reach.

// MARK: One title at a time

private struct HeadingBottom: PreferenceKey {
    static let defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) { value = value ?? nextValue() }
}

private struct PageTitle: ViewModifier {
    let title: String
    @State private var top: CGFloat = 0
    @State private var gone = false
    func body(content: Content) -> some View {
        content
            .onPreferenceChange(HeadingBottom.self) { y in
                let g = y.map { $0 < top + 4 } ?? true
                if g != gone { gone = g }   // only the change matters, not every step of a scroll
            }
            .background { Color.clear.onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { top = $0 } }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title).font(.headline).lineLimit(1).opacity(gone ? 1 : 0).animation(.easeOut(duration: 0.18), value: gone).accessibilityHidden(!gone)
                }
            }
    }
}

extension View {
    /// The page's own big title or logo. The bar repeats it only once this has scrolled away.
    func pageHeading() -> some View {
        background { GeometryReader { g in Color.clear.preference(key: HeadingBottom.self, value: g.frame(in: .global).maxY) } }
    }
    /// The name of a page that has a big heading of its own (`pageHeading`).
    func pageTitle(_ title: String) -> some View { modifier(PageTitle(title: title)) }
}

// MARK: The top of a page

/// Keeps a page at its top while the rows on it change. SwiftUI's lazy stacks move the whole page then, by up to 60 points and
/// also when nobody has scrolled: the heading ends up under the bar, or a gap opens above it.
@MainActor final class PageTop {
    private weak var page: UIScrollView?
    private var watch: NSKeyValueObservation?
    private var until = Date.distantPast
    private var wasThere = true
    /// When something other than a finger last moved the page away from its top.
    private var slipped = Date.distantPast

    nonisolated init() {}

    /// The rows have changed or are about to. If the page was at its top, only a finger moves it for the next second.
    func hold() {
        guard page == nil || isThere || slipped.timeIntervalSinceNow > -0.3 else { return }
        until = Date(timeIntervalSinceNow: 1)
        for t in [0, 0.1, 0.4] { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in self?.moved() } }
    }

    private var isThere: Bool { page.map { abs($0.contentOffset.y + $0.adjustedContentInset.top) < 1 } ?? true }
    private func moved() {
        guard let page else { return }
        if page.isDragging || page.isDecelerating { until = .distantPast }
        else if isThere { }
        else if Date() < until { page.contentOffset.y = -page.adjustedContentInset.top }
        else if wasThere { slipped = Date() }
        wasThere = isThere
    }

    fileprivate func found(_ scroll: UIScrollView?) {
        guard let scroll, scroll !== page else { return }
        page = scroll
        watch = scroll.observe(\.contentOffset) { [weak self] _, _ in MainActor.assumeIsolated { self?.moved() } }
    }
}

private struct PageTopKey: EnvironmentKey { static let defaultValue = PageTop() }
extension EnvironmentValues { var pageTop: PageTop { get { self[PageTopKey.self] } set { self[PageTopKey.self] = newValue } } }

/// Looks for the scroll view it is in.
private struct FindsPage: UIViewRepresentable {
    let top: PageTop
    func makeUIView(context: Context) -> Finder { let v = Finder(); v.top = top; v.isUserInteractionEnabled = false; return v }
    func updateUIView(_ v: Finder, context: Context) {}
    final class Finder: UIView {
        var top: PageTop?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var v = superview
            while let s = v, !(s is UIScrollView) { v = s.superview }
            top?.found(v as? UIScrollView)
        }
    }
}
private struct HoldsTop: ViewModifier {
    @State private var top = PageTop()
    func body(content: Content) -> some View {
        content.environment(\.pageTop, top).background(alignment: .top) { FindsPage(top: top).frame(width: 1, height: 1).accessibilityHidden(true) }
    }
}
private struct HoldsPage<Rows: Equatable>: ViewModifier {
    let rows: Rows
    @Environment(\.pageTop) private var top
    func body(content: Content) -> some View { content.onChange(of: rows, initial: true) { top.hold() } }
}
extension View {
    /// Goes on what a page scrolls, so that the lazy stacks in it can hold the page at its top.
    func holdsTop() -> some View { modifier(HoldsTop()) }
    /// Goes on a lazy stack. `rows` is anything that is different when its rows are; their number will do where all are one size.
    func holdsPage(when rows: some Equatable) -> some View { modifier(HoldsPage(rows: rows)) }
}

// MARK: Pages with tabs

/// A page whose lower part has tabs. What the page is about stands above them; once they reach the top they stay there, so
/// another tab is always one tap away and nothing has to be scrolled past.
struct TabbedPage<Tab: Hashable, Top: View, Content: View>: View {
    var light: PageLight? = nil
    @Binding var tab: Tab
    let segments: [Segment<Tab>]
    /// Off while the page shows something the tabs don't divide, such as search results.
    var showsTabs = true
    @ViewBuilder let top: () -> Top
    @ViewBuilder let content: (Tab) -> Content
    @Environment(\.theme) private var theme
    @Environment(\.barInset) private var barInset
    @State private var edge: CGFloat = 0
    @State private var pinned = false
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 18) { top() }
                    if showsTabs {
                        SegmentBar(selection: $tab, segments: segments)
                            .opacity(pinned ? 0 : 1).accessibilityHidden(pinned)
                            .onGeometryChange(for: Bool.self) { [edge] in $0.frame(in: .global).minY <= edge } action: { pinned = $0 }
                            .id(Self.mark)
                            .padding(.top, Top.self == EmptyView.self ? 0 : 18).padding(.bottom, 18)
                    }
                    VStack(alignment: .leading, spacing: 28) { content(tab) }
                        .frame(maxWidth: .infinity, minHeight: max(0, height - barInset - 92), alignment: .topLeading)   // a short tab can be scrolled up to the bar too
                        .id(tab).transition(.opacity)
                }
                .tint(theme.accent)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Metrics.margin).padding(.top, 8).padding(.bottom, 28)
                .background(alignment: .top) { if let light { Backdrop(light: light) } }
                .holdsTop()
            }
            .scrollDismissesKeyboard(.immediately)
            .overlay(alignment: .top) {
                ZStack(alignment: .top) {
                    Color.clear.frame(height: 0).onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY.rounded() } action: { edge = $0 }
                    if pinned && showsTabs {
                        SegmentBar(selection: $tab, segments: segments)
                            .padding(.horizontal, Metrics.margin).padding(.top, 2).padding(.bottom, 10)
                            .background { theme.paper.opacity(0.97).padding(.top, -200).ignoresSafeArea(edges: .top) }
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .onChange(of: tab) { if pinned { proxy.scrollTo(Self.mark, anchor: .top) } }   // a new tab starts at its beginning
        }
    }
    private static var mark: String { "page-tabs" }
}

/// Two or more things side by side that belong to one row of a page, stacked when the text is very large.
struct SideBySide<Content: View>: View {
    var spacing: CGFloat = 12
    var alignment: VerticalAlignment = .top
    @ViewBuilder let content: () -> Content
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        if typeSize.isAccessibilitySize { VStack(alignment: .leading, spacing: spacing) { content() } }
        else { HStack(alignment: alignment, spacing: spacing) { content() } }
    }
}
