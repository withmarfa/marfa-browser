import CoreGraphics

/// The spacing ladder: every gap and inset on a screen is one of these.
public enum Spacing {
    /// Inside a small label: an icon and its word in a tag.
    public static let step4: CGFloat = 4
    /// Inside a control: an icon and its word in a button, and buttons side by side in the bar.
    public static let step6: CGFloat = 6
    /// Inside a compact row, and between a heading and its first row.
    public static let step8: CGFloat = 8
    /// Inside a list row.
    public static let step12: CGFloat = 12
    /// Inside a surface: the panel's inner edge, and between two sections in the panel.
    public static let step16: CGFloat = 16
    /// Around a page: its side margin, and between a card and the next.
    public static let step24: CGFloat = 24
    /// Between the sections of a page.
    public static let step32: CGFloat = 32
    /// Above a page's title.
    public static let step48: CGFloat = 48

    /// The one text edge: on a page of rows, a title, a heading, a row's words, a table's cells and a caption start
    /// this far in from the group's edge, and controls end this far in from the other.
    public static let textEdge: CGFloat = step12
    /// How far a sheet sits in from the window's sides and foot, and from the sheet beside it.
    public static let sheetInset: CGFloat = step8
    /// A page's side margin.
    public static let pageMargin: CGFloat = step24
    /// Between the sections of a page in Your Marfa.
    public static let pageSection: CGFloat = step32
}

/// The heights of rows.
public enum RowHeight {
    /// A settings row, everywhere.
    public static let settings: CGFloat = 44
    /// A list row, and a group heading after the first.
    public static let list: CGFloat = 36
    /// A compact row, and a table row.
    public static let compact: CGFloat = 32
    /// A row in the sidebar or the list of sections.
    public static let sidebar: CGFloat = 30
    /// The first group heading of a list, and a link in the panel.
    public static let small: CGFloat = 28
}

/// The widths of the controls at the end of a row, where buttons, switches and swatches keep their own size.
public enum ControlWidth {
    /// A pop-up, a shortcut's field or a short value.
    public static let choice: CGFloat = 160
    /// Text typed at length.
    public static let text: CGFloat = 208
    /// A sentence.
    public static let sentence: CGFloat = 320
    /// A number with its unit.
    public static let number: CGFloat = 64
}

/// The heights and widths the parts are built to.
public enum PartSize {
    /// The window's bar, and an item's own bar.
    public static let bar: CGFloat = 48
    /// The bottom bar.
    public static let bottomBar: CGFloat = 44
    /// The bottom bar, folded.
    public static let bottomBarFolded: CGFloat = 32
    /// A button in the bottom bar.
    public static let bottomBarButton: CGFloat = 32
    /// A button, an icon button, the search field and a place on the bar.
    public static let control: CGFloat = 28
    /// A pop-up, a field in a row and a value in the bottom bar's group.
    public static let value: CGFloat = 26
    /// A small button and a filter token.
    public static let smallControl: CGFloat = 24
    /// A tag, a tier and an item named in text.
    public static let label: CGFloat = 20
    /// An icon in a row, a button or a menu.
    public static let icon: CGFloat = 16
    /// An icon in the sidebar and in a small icon button's label.
    public static let smallIcon: CGFloat = 14
    /// A chevron.
    public static let chevron: CGFloat = 10
    /// The panel, floating or fixed.
    public static let panel: CGFloat = 300
    /// The panel's foot.
    public static let panelFoot: CGFloat = 40
    /// The list, folded to a column beside an open item.
    public static let foldedList: CGFloat = 320
    /// Home's sidebar.
    public static let sidebar: CGFloat = 232
    /// The list of sections in Your Marfa.
    public static let sectionList: CGFloat = 216
    /// How far the bottom bar sits above its page's foot.
    public static let bottomBarLift: CGFloat = 28
    /// The least width of a text button at a row's end and in a dialog's foot.
    public static let textButtonMinimum: CGFloat = 80
    /// A notice on Home, at least.
    public static let notice: CGFloat = 38
    /// The row of type tabs above a list.
    public static let tabRow: CGFloat = 52
    /// The row of filter tokens under the tabs, with 12 clear below the tokens.
    public static let filterRow: CGFloat = 40
    /// The status popover.
    public static let statusPopover: CGFloat = 340
    /// The bar that shows how far the first catch-up has come.
    public static let progressBar: CGFloat = 4
    /// The filter editor.
    public static let filterEditor: CGFloat = 440
    /// The pop-up that says what a condition filters on.
    public static let filterField: CGFloat = 120
    /// The pop-up that says how a condition filters, in words.
    public static let filterOperator: CGFloat = 108
    /// The most conditions a view takes.
    public static let filterConditionLimit = 10
    /// A page's title row, at least.
    public static let titleRow: CGFloat = 28
    /// The most a collection's description is wide.
    public static let description: CGFloat = 640
    /// The most rows of waiting changes a popover lists before it says how many more.
    public static let popoverRows = 5
}

/// The widths of a page's column, not counting its side margins.
public enum PageWidth: CGFloat, CaseIterable, Sendable {
    /// A list or Home.
    case list = 1080
    /// The column an item's text is read in.
    case reading = 640
    /// A page of settings in Your Marfa.
    case settings = 720
    /// A page with a table in Your Marfa.
    case table = 960
}

/// The corner radii, apart from a command's, which is a capsule.
public enum Radius {
    /// Tags, tiers, an item named in text and a stepper.
    public static let label: CGFloat = 5
    /// Fields in a row, pop-ups, a filter token and a keycap.
    public static let input: CGFloat = 6
    /// The search field, a place on the bar, and a compact or sidebar row.
    public static let field: CGFloat = 7
    /// A list row, a card's preview, advice and a tip.
    public static let row: CGFloat = 8
    /// A sheet, a settings group and notices.
    public static let surface: CGFloat = 10
    /// The panel and popovers.
    public static let float: CGFloat = 12
}
