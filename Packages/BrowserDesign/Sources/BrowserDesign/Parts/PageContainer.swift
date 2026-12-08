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
/// Put it inside a ``PageSheet``. To scroll to a row, wrap it in a `ScrollViewReader`.
public struct PageContainer<Content: View, Foot: View>: View {
    private let width: PageWidth
    private let top: PageTop
    private let spacing: CGFloat
    private let hasBottomBar: Bool
    private let content: Content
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
        self.content = content()
        self.foot = foot()
    }

    public var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                PageColumn(width, spacing: spacing) {
                    content
                }
                .padding(.top, top.inset)
                .padding(.bottom, Self.footRoom(hasBottomBar: hasBottomBar))
            }
            PageColumn(width) { foot }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    /// The room kept clear under the page's last part.
    static func footRoom(hasBottomBar: Bool) -> CGFloat {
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
                        title: .constant("Lisbon in May: what we decided"), placeholder: Text(verbatim: "Title"),
                        edited: Text(Words.edited("just now")))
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
        }
        .foregroundStyle(DesignColor.text)
        .frame(width: 900)
        .padding(Spacing.step16)
        .background(WindowTint.system.deskColor)
    }

    private func sheet(@ViewBuilder _ content: () -> some View) -> some View {
        PageSheet { content() }.frame(height: 300)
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
