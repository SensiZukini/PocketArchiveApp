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

// MARK: As wide as the screen

/// Is as wide as it is offered to be, whatever is in it. What is wider only reaches over the edge.
///
/// A scroll view is as wide as its content, and some things on a page are sized by the scroll view. A line of text may take a hair
/// more than it was offered: then the page grew by that hair, the picture sized by the page grew with it, and so on without end.
private struct Offered: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(proposal) ?? .zero
        return CGSize(width: proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? size.width, height: size.height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: proposal.height))
    }
    func explicitAlignment(of guide: HorizontalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGFloat? { nil }
}

extension View {
    /// For the content of every page that scrolls up and down: nothing on it can make the page wider than the screen.
    func pageWide() -> some View { Offered { self } }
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
    /// What the page is about at the moment, as in `PageColumn`.
    var about = ""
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
                .background(alignment: .top) { if let light, theme.glow > 0 { Backdrop(light: light) } }
                .id(pageStart).pageWide()
            }
            .scrollDismissesKeyboard(.immediately)
            .startsOver(about, proxy)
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
            .onChange(of: tab) { if pinned { proxy.scrollTo(Top.self == EmptyView.self ? pageStart : Self.mark, anchor: .top) } }   // a new tab starts at its beginning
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
