import SwiftUI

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

/// Which way of keeping a page's top in place is on trial (-trial n). Goes away once the Mac has measured them.
enum Trial { static let n = UserDefaults.standard.integer(forKey: "trial") }

private struct PageTopKey: EnvironmentKey { static let defaultValue = PageTop() }
extension EnvironmentValues { var pageTop: PageTop { get { self[PageTopKey.self] } set { self[PageTopKey.self] = newValue } } }
@MainActor final class PageTop {
    nonisolated init() {}
    var isThere = true
    var go: () -> Void = {}
    static let mark = "page-top"
}

struct HoldsTop: ViewModifier {
    @State private var top = PageTop()
    @State private var edge: CGFloat = 0
    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            Group { if Trial.n == 1 || Trial.n == 4 { content.defaultScrollAnchor(.top) } else { content } }
                .environment(\.pageTop, top)
                .onAppear { top.go = { proxy.scrollTo(PageTop.mark, anchor: .top) } }
        }
    }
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
                .modifier(TopMark())
            }
            .modifier(HoldsTop())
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

struct TopMark: ViewModifier {
    @Environment(\.pageTop) private var top
    func body(content: Content) -> some View {
        content.id(PageTop.mark).onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView(axis: .vertical)).minY > -12 } action: { top.isThere = $0 }
    }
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
