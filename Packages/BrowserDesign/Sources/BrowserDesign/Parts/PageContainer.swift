import SwiftUI

/// Where a page's first part sits under the top of its sheet.
public enum PageTop: Sendable, CaseIterable {
    /// The first part brings its own room: a list's ``TypeTabs`` sit flush at the sheet's top, 52 high, and a
    /// ``PageTitle`` or a ``PageCrumb`` starts its own distance under it.
    case flush
    /// An item's page under its own ``ItemBar``: the item's heading starts 32 under the bar.
    case item

    /// The space above the page's first part.
    public var inset: CGFloat {
        switch self {
        case .flush: 0
        case .item: Spacing.step32
        }
    }
}

/// The content of a page sheet: the page's column, the scroll view it scrolls in, and the room it keeps at its top
/// and foot, so that every page takes its insets from one place.
///
/// The column is no wider than its kind allows (1,080 for a list or Home, 640 for an item read), with 24 margins at
/// each side, in the middle of the sheet. Its first part starts `top` under the sheet's top. Its foot keeps 24 clear,
/// or room for the floating bottom bar when the page shows one, so the last row can scroll clear of the bar. A `foot`,
/// such as Home's status line, stays at the bottom of the sheet under the scroll view, in the same column.
///
/// A page whose main part scrolls by itself, such as an item's heading and text in the editor's web view, takes the
/// form that does not scroll (``init(_:top:spacing:content:scrolling:)``): the column holds only what stays put at the
/// top, such as advice about the item, and the part that scrolls fills the rest of the sheet from edge to edge.
///
/// A page that holds a message in place of its content, such as a list with no row, takes the form with a header and a
/// message (``init(spacing:header:message:foot:)``): the header sits where it does on a full page, and the message, such
/// as an ``EmptyState`` or a ``LoadingSpinner``, takes the room under it.
///
/// Put it inside a ``PageSheet``. To scroll to a row, wrap it in a `ScrollViewReader`.
public struct PageContainer<Content: View, Foot: View>: View {
    private let width: PageWidth
    private let top: PageTop
    private let spacing: CGFloat
    private let hasBottomBar: Bool
    private let scrolls: Bool
    private let content: Content
    /// What stays at the bottom of the sheet in the form that scrolls, or the part that scrolls by itself.
    private let foot: Foot

    /// Creates a page.
    ///
    /// - Parameters:
    ///   - width: The kind of page, which sets the column's greatest width.
    ///   - top: Where the page's first part sits under the sheet's top.
    ///   - spacing: The space between the page's parts: 0 for a list, 32 between Home's sections.
    ///   - hasBottomBar: Whether the page shows a floating bottom bar, which needs room at the foot.
    ///   - content: The page.
    ///   - foot: What stays at the bottom of the sheet, under the scroll view.
    public init(
        _ width: PageWidth = .list, top: PageTop = .flush, spacing: CGFloat = 0, hasBottomBar: Bool = false,
        @ViewBuilder content: () -> Content, @ViewBuilder foot: () -> Foot
    ) {
        self.width = width
        self.top = top
        self.spacing = spacing
        self.hasBottomBar = hasBottomBar
        self.scrolls = true
        self.content = content()
        self.foot = foot()
    }

    /// Creates a page whose main part scrolls by itself.
    ///
    /// The column holds `content` and does not scroll. `scrolling` fills the sheet under it from edge to edge, so it
    /// can keep its own column and scroll under a floating bottom bar. It keeps its own room at its foot: 24, or
    /// `PartSize.bottomBarRoom` under a floating bottom bar, as the form that scrolls keeps.
    ///
    /// - Parameters:
    ///   - width: The kind of page, which sets the column's greatest width.
    ///   - top: Where the page's first part sits under the sheet's top.
    ///   - spacing: The space between the parts in the column.
    ///   - content: What stays put in the column at the top, such as advice about the item. With nothing in it and
    ///     `top` flush, the part that scrolls starts at the sheet's top.
    ///   - scrolling: The part that scrolls by itself, such as an item's heading and text in the editor's web view.
    public init(
        _ width: PageWidth, top: PageTop, spacing: CGFloat = 0, @ViewBuilder content: () -> Content,
        @ViewBuilder scrolling: () -> Foot
    ) {
        self.width = width
        self.top = top
        self.spacing = spacing
        self.hasBottomBar = false
        self.scrolls = false
        self.content = content()
        self.foot = scrolling()
    }

    public var body: some View {
        VStack(spacing: 0) {
            if scrolls {
                ScrollView {
                    PageColumn(width, spacing: spacing) {
                        content
                    }
                    .padding(.top, top.inset)
                    .padding(.bottom, PageFoot.room(hasBottomBar: hasBottomBar))
                }
                PageColumn(width) { foot }
            } else {
                PageColumn(width, spacing: spacing) {
                    content
                }
                .padding(.top, top.inset)
                foot
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The room a page keeps clear under its last part.
enum PageFoot {
    /// 24, or room for the floating bottom bar when the page shows one, so the last line can scroll clear of the bar.
    static func room(hasBottomBar: Bool) -> CGFloat {
        hasBottomBar ? PartSize.bottomBarRoom : Spacing.step24
    }
}

extension PageContainer where Foot == EmptyView {
    /// Creates a page with nothing at its foot.
    ///
    /// - Parameters:
    ///   - width: The kind of page, which sets the column's greatest width.
    ///   - top: Where the page's first part sits under the sheet's top.
    ///   - spacing: The space between the page's parts: 0 for a list, 32 between Home's sections.
    ///   - hasBottomBar: Whether the page shows a floating bottom bar, which needs room at the foot.
    ///   - content: The page.
    public init(
        _ width: PageWidth = .list, top: PageTop = .flush, spacing: CGFloat = 0, hasBottomBar: Bool = false,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            width, top: top, spacing: spacing, hasBottomBar: hasBottomBar, content: content, foot: { EmptyView() })
    }
}

/// What tops a page and the message that stands in place of its content, together as tall as the page shows.
public struct PageMessage<Header: View, Message: View>: View {
    private let spacing: CGFloat
    private let header: Header
    private let message: Message

    fileprivate init(spacing: CGFloat, header: Header, message: Message) {
        self.spacing = spacing
        self.header = header
        self.message = message
    }

    public var body: some View {
        AtLeastAsTall {
            // The height the page shows, less the foot room the container adds under this.
            Color.clear.containerRelativeFrame(.vertical) { height, _ in
                max(0, height - PageFoot.room(hasBottomBar: false))
            }
            VStack(alignment: .leading, spacing: spacing) {
                header
                message
            }
        }
    }
}

extension PageContainer {
    /// Creates a page that holds a message in place of its content.
    ///
    /// The message takes the room under the header. In a window too short for both, the page scrolls, so nothing is
    /// pushed up under the bar.
    ///
    /// - Parameters:
    ///   - width: The kind of page, which sets the column's greatest width.
    ///   - spacing: The space between the header and the message.
    ///   - header: What tops the page, as on the full page.
    ///   - message: What stands in place of the content. It is offered all the room left, so it can centre itself.
    ///   - foot: What stays at the bottom of the sheet, under the scroll view.
    public init<Header: View, Message: View>(
        _ width: PageWidth = .list, spacing: CGFloat = 0, @ViewBuilder header: () -> Header,
        @ViewBuilder message: () -> Message, @ViewBuilder foot: () -> Foot
    ) where Content == PageMessage<Header, Message> {
        let page = PageMessage(spacing: spacing, header: header(), message: message())
        self.init(width, content: { page }, foot: foot)
    }
}

extension PageContainer where Foot == EmptyView {
    /// Creates a page that holds a message in place of its content, with nothing at its foot.
    ///
    /// - Parameters:
    ///   - width: The kind of page, which sets the column's greatest width.
    ///   - header: What tops the page, as on the full page.
    ///   - message: What stands in place of the content.
    public init<Header: View, Message: View>(
        _ width: PageWidth = .list, @ViewBuilder header: () -> Header, @ViewBuilder message: () -> Message
    ) where Content == PageMessage<Header, Message> {
        self.init(width, header: header, message: message, foot: { EmptyView() })
    }
}

/// Lays its views over the height of the tallest, offering each the whole of it.
///
/// A scroll view offers its content no height, so a message cannot be centred in it by filling what it is offered.
private struct AtLeastAsTall: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let offered = ProposedViewSize(width: proposal.width, height: nil)
        let sizes = subviews.map { $0.sizeThatFits(offered) }
        return CGSize(
            width: proposal.width ?? sizes.map(\.width).max() ?? 0, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for subview in subviews {
            subview.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
        }
    }
}

#if DEBUG
struct PageContainerGallery: View {
    var body: some View {
        VStack(spacing: Spacing.step16) {
            sheet {
                PageContainer {
                    TypeTabs(
                        [
                            TypeTab(id: "all", name: Words.allTab.string, count: 4812),
                            TypeTab(id: "notes", name: "Notes", count: 312),
                            TypeTab(id: "bookmarks", name: "Bookmarks", count: 540),
                        ], selection: .constant("all"), onFilter: nothing)
                    rows
                }
            }
            sheet {
                PageContainer(spacing: Spacing.pageSection) {
                    PageTitle(Text(Words.home))
                    rows
                } foot: {
                    Text(verbatim: "Up to date").textStyle(.callout).foregroundStyle(DesignColor.textSecondary)
                        .padding(.horizontal, Spacing.textEdge).padding(.bottom, Spacing.step16)
                }
            }
            sheet {
                PageContainer(.reading, top: .item, hasBottomBar: true) {
                    ItemHeading(
                        Text(verbatim: "Walk from Belém to Cais do Sodré"),
                        line: Text(Words.recorded(.now)))
                    Text(verbatim: "Four nights in Lisbon, 14 to 18 May. We stay in Alfama and keep two days free.")
                        .textStyle(.reading)
                        .padding(.top, Spacing.step24)
                }
                .bottomBar {
                    BottomBar {
                        BarButton(.minus, .zoomOut, iconSize: IconSize.smallButton) {}
                        BarValue(Text(verbatim: "100%"), .zoom) {}
                        BarButton(.plus, .zoomIn, iconSize: IconSize.smallButton) {}
                    }
                }
            }
            // A folded bar tucks into the page's corner: a player's, then a PDF's beside a floating panel.
            sheet {
                PageContainer(.reading, top: .item, hasBottomBar: true) {
                    ItemHeading(
                        Text(verbatim: "Call with the builder"), line: Text(Words.recorded(.now)))
                }
                .bottomBar {
                    BottomBar(isFolded: .constant(true)) {
                        EmptyView()
                    } folded: {
                        Button {
                        } label: {
                            PlayRing(isPlaying: false, played: 0.38)
                        }
                        .buttonStyle(BarIconButtonStyle())
                        .accessibilityLabel(Text(Words.play))
                    }
                }
            }
            sheet {
                PageContainer(.reading, top: .item, hasBottomBar: true) {
                    ItemHeading(Text(verbatim: "Boiler service certificate"))
                }
                .bottomBar {
                    BottomBar(isFolded: .constant(true)) {
                        EmptyView()
                    } folded: {
                        BarValue(Text(Words.page(1, of: 3)), .page) {}
                    }
                }
                .floatingPanel(isShown: true) {
                    Panel { Tags(["household", "2026"]) }
                }
            }
            sheet {
                PageContainer(.reading, top: .flush) {
                    Advice(Text(verbatim: "A connector keeps this item, so it’s meant to be read only."))
                        .padding(.top, PageTop.item.inset)
                        .padding(.bottom, Spacing.step24)
                } scrolling: {
                    ScrollView {
                        PageColumn(.reading) {
                            ItemHeading(
                                Text(verbatim: "Lisbon in May: what we decided"), line: Text(Words.edited(.now)))
                            Text(verbatim: "The heading and the text scroll under the advice, which stays put.")
                                .textStyle(.reading)
                                .padding(.vertical, Spacing.step24)
                        }
                    }
                }
            }
            sheet {
                PageContainer {
                    PageTitle(Text(Words.home))
                } message: {
                    EmptyState(
                        Text(Words.emptyListTitle), detail: Text(Words.emptyListDetail),
                        actionTitle: Text(Words.newItem), onAction: nothing)
                }
            }
            sheet {
                PageContainer {
                    PageTitle(Text(Words.home))
                } message: {
                    LoadingSpinner()
                }
            }
        }
        .foregroundStyle(DesignColor.text)
        .frame(width: 900)
        .padding(Spacing.step16)
        .background(WindowTint.system.deskColor)
    }

    private func sheet(@ViewBuilder _ content: () -> some View) -> some View {
        PageSheet { content() }.frame(height: 260)
    }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(["Tram 28: the full route", "Packing list for Lisbon", "31 highlights"], id: \.self) { name in
                ListRow {
                    TypeIcon(nil, family: .of(type: "core.note"))
                } name: {
                    RowName(Text(verbatim: name))
                }
            }
        }
    }
}

#Preview("Light") {
    PageContainerGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    PageContainerGallery().preferredColorScheme(.dark)
}
#endif
