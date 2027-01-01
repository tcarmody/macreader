import SwiftUI
import DPUI

/// "In this article": the article's headings. Choosing one goes to it, and
/// the section being read is marked.
struct ArticleOutlineView: View {
    let items: [ArticleOutline.Item]
    /// The item being read, if the reader is past the first heading.
    let activeIndex: Int?
    let textColor: Color
    let secondaryColor: Color
    let onSelect: (ArticleOutline.Item) -> Void
    /// Called when a long outline is shortened again, which moves the text
    /// below it a long way up.
    var onShowFewer: () -> Void = {}

    /// A long outline starts short, so the article's text stays within reach.
    @State private var showsAll = false
    private static let shortCount = 8

    /// A long outline keeps to its top-level sections when there are enough
    /// of them; otherwise every heading is listed.
    private var candidates: [ArticleOutline.Item] {
        guard items.count > Self.shortCount else { return items }
        let top = items.filter { $0.depth == 1 }
        return top.count >= ArticleOutline.minimumItems ? top : items
    }

    private var shown: [ArticleOutline.Item] {
        showsAll ? items : Array(candidates.prefix(Self.shortCount))
    }

    /// The listed entry for the section being read: the current heading, or
    /// the nearest listed one before it.
    private var markedIndex: Int? {
        guard let activeIndex else { return nil }
        return shown.last { $0.index <= activeIndex }?.index
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xsmall) {
            Text("IN THIS ARTICLE")
                .font(.caption.weight(.semibold))
                .tracking(0.8)
                .foregroundStyle(secondaryColor)
                .accessibilityLabel("In this article")
                .accessibilityAddTraits(.isHeader)
            ForEach(shown) { item in
                Button {
                    onSelect(item)
                } label: {
                    Text(item.text)
                        .font(.callout)
                        .fontWeight(item.index == markedIndex ? .semibold : .regular)
                        .foregroundStyle(isPast(item) ? secondaryColor : textColor)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, item.depth == 2 ? Spacing.large : 0)
                        .padding(.vertical, Spacing.tight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(item.index == markedIndex ? "Current section" : "")
            }
            if shown.count < items.count || showsAll && items.count > Self.shortCount {
                Button(showsAll ? "Show Fewer" : "Show All \(items.count)") {
                    showsAll.toggle()
                    if !showsAll { onShowFewer() }
                }
                    .buttonStyle(.plain)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.tint)
                    .padding(.top, Spacing.tight)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Spacing.medium)
        .overlay(alignment: .top) { Divider() }
        .overlay(alignment: .bottom) { Divider() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("In this article")
    }

    private func isPast(_ item: ArticleOutline.Item) -> Bool {
        guard let markedIndex else { return false }
        return item.index < markedIndex
    }
}

extension ArticleOutlineView {
    func onShowFewer(_ action: @escaping () -> Void) -> ArticleOutlineView {
        var copy = self
        copy.onShowFewer = action
        return copy
    }
}

/// Where the reader is in an article.
///
/// Nonisolated: `onGeometryChange` needs a Sendable value whose Equatable
/// conformance isn't tied to the main actor, the module's default.
nonisolated struct ArticleReading: Equatable, Sendable {
    /// The heading of the section being read, when the article has an outline.
    var section: String? = nil
    /// That section's place in the outline.
    var sectionIndex: Int? = nil
    /// How much of the article has been read, 0 to 100.
    var percent = 0
    /// Whether the top of the article's text has been scrolled past.
    var hasStarted = false
}

/// An article's text with its outline above it. Lives inside the reader's
/// scroll view: the outline's entries scroll that view to their headings,
/// and `reading` follows the scroll position.
struct OutlinedArticle<Page: View>: View {
    let html: String
    /// Scrolls the reader so the mark with this id is at the top.
    let scrollTo: (String) -> Void
    let textColor: Color
    let secondaryColor: Color
    /// How far below the top of the scroll view a heading counts as being
    /// read, and how much room to leave above a heading when jumping to it.
    /// Larger where bars cover the top of the scroll view.
    var topAllowance: CGFloat = 96
    var spacing: CGFloat = 24
    @Binding var reading: ArticleReading
    /// Builds the page from the marked HTML, and reports where headings are.
    @ViewBuilder let page: (_ html: String, _ onHeadingTops: @escaping ([CGFloat]) -> Void) -> Page

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var outline: ArticleOutline
    @State private var headingTops: [CGFloat] = []

    init(html: String, scrollTo: @escaping (String) -> Void, textColor: Color, secondaryColor: Color,
         topAllowance: CGFloat = 96, spacing: CGFloat = 24, reading: Binding<ArticleReading>,
         @ViewBuilder page: @escaping (_ html: String, _ onHeadingTops: @escaping ([CGFloat]) -> Void) -> Page) {
        self.html = html
        self.scrollTo = scrollTo
        self.textColor = textColor
        self.secondaryColor = secondaryColor
        self.topAllowance = topAllowance
        self.spacing = spacing
        _reading = reading
        self.page = page
        _outline = State(initialValue: ArticleOutline(html: html))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            if outline.isWorthShowing {
                ArticleOutlineView(items: outline.items, activeIndex: reading.sectionIndex,
                                   textColor: textColor, secondaryColor: secondaryColor) { item in
                    jump(to: item)
                }
                // Shortening the list leaves the reader far down a page the
                // web view has not drawn, so go back to the list.
                .onShowFewer { scrollTo(Self.outlineID) }
                .id(Self.outlineID)
            }
            page(outline.html) { headingTops = $0 }
                .overlay(alignment: .topLeading) { anchors }
                .onGeometryChange(for: ArticleReading.self) { proxy in
                    reading(pageHeight: proxy.size.height, visible: proxy.bounds(of: .scrollView))
                } action: { newValue in
                    reading = newValue
                }
        }
        .onChange(of: html) { _, newValue in
            outline = ArticleOutline(html: newValue)
            headingTops = []
        }
        .onDisappear { reading = ArticleReading() }
    }


    /// One invisible mark per heading, laid over the page, for the scroll
    /// view to aim at.
    private var anchors: some View {
        // Stacked end to end, so each mark's own frame starts where its
        // heading's allowance does. (A mark pushed down with padding is found
        // at the top of the page: the scroll view aims at the padded frame.)
        VStack(spacing: 0) {
            if outline.isWorthShowing {
                let marks = anchorTops
                Color.clear.frame(width: 1, height: marks.first ?? 0)
                ForEach(Array(marks.enumerated()), id: \.offset) { index, top in
                    let next = index + 1 < marks.count ? marks[index + 1] : top + 1
                    Color.clear
                        .frame(width: 1, height: max(1, next - top))
                        .id(Self.anchorID(index))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Where each mark starts: a little above its heading, and never above
    /// the mark before it, so the stack's heights stay positive.
    private var anchorTops: [CGFloat] {
        var last: CGFloat = 0
        return headingTops.map { top in
            last = max(last, top - topAllowance * 0.3)
            return last
        }
    }

    private static var outlineID: String { "article-outline" }

    private static func anchorID(_ index: Int) -> String { "outline-\(index)" }

    private func jump(to item: ArticleOutline.Item) {
        guard item.index < headingTops.count else { return }
        let id = Self.anchorID(item.index)
        if reduceMotion {
            scrollTo(id)
        } else {
            withAnimation { scrollTo(id) }
        }
    }

    /// `visible` is the scroll view's visible area in the page's coordinates.
    private func reading(pageHeight: CGFloat, visible: CGRect?) -> ArticleReading {
        guard let visible, pageHeight > 0 else { return ArticleReading() }
        let range = pageHeight - visible.height
        let fraction = range <= 0 ? (visible.minY >= -topAllowance ? 1 : 0) : min(1, max(0, visible.minY / range))
        var active: Int?
        if outline.isWorthShowing,
           let index = ArticleOutline.activeIndex(headingTops: headingTops, viewTop: visible.minY, offset: topAllowance),
           index < outline.items.count {
            active = index
        }
        return ArticleReading(section: active.map { outline.items[$0].text }, sectionIndex: active, percent: Int((fraction * 100).rounded()),
                              hasStarted: visible.minY + topAllowance > 0)
    }
}
