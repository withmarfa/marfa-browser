import CoreGraphics

/// The spacing scale: 2, 4, 6, 8, 12, 16, 24, 32 and 48.
///
/// Every gap on a page is one of these, named by its role where it has one. The few values off the scale are the Mac's
/// own dialog margin, the gap inside a row, a few optical insets and line widths; an inset only one part draws is a
/// private constant of that part.
public enum Spacing {
    /// Inside a small label: an icon and its word in a tag.
    public static let step4: CGFloat = 4
    /// Inside a control: an icon and its word in a button, and buttons side by side in the bar.
    public static let step6: CGFloat = 6
    /// Inside a compact row, and between text buttons side by side.
    public static let step8: CGFloat = 8
    /// Inside a list row.
    public static let step12: CGFloat = 12
    /// Inside a surface: the panel's inner edge, and between two sections in the panel.
    public static let step16: CGFloat = 16
    /// Around a page: its side margin, and between a card and the next.
    public static let step24: CGFloat = 24
    /// Between the sections of a page.
    public static let step32: CGFloat = 32
    /// Above a page's title, or above its crumb.
    public static let step48: CGFloat = 48

    /// From a heading, a section's or a group's, to the box of what it heads: a card's face, a tile, a row's fill; and
    /// from a page's crumb to its title.
    public static let headingGap: CGFloat = step8
    /// Between two cards of a grid, across and down, and between two cards in a line.
    public static let gutter: CGFloat = step24
    /// Above a group's heading that is not the list's first, from the box of what comes before it.
    public static let groupBreak: CGFloat = step24
    /// Between the sections of any page, down the page and side by side.
    public static let section: CGFloat = step32

    /// How far a row inside another steps in, in every list, menu, dialog and the sidebar.
    public static let nestedStep: CGFloat = step24

    /// The one text edge, on both sides of a group.
    ///
    /// A title, a heading, a row's words, a table's cells and a caption start this far in from the group's edge, and
    /// words at a row's end, such as Show All, end this far in from the other. A fill or a capsule round words reaches
    /// the edge, with its words this far inside it.
    public static let textEdge: CGFloat = step12
    /// How far a sheet sits in from the window's sides and foot, and from the sheet beside it.
    public static let sheetInset: CGFloat = step8
    /// How far a dialog's words and buttons sit in from its edge, and between its body and its buttons: the Mac's own
    /// sheet and alert margin.
    public static let dialogInset: CGFloat = 20
    /// A page's side margin.
    public static let pageMargin: CGFloat = step24

    /// Between a title and the line under it, a quiet label and its value, and a link group's label and its rows.
    public static let tight: CGFloat = 2
    /// Between a title's icon, its words and its count, between a notice's words and its detail, between two lines of
    /// facts, and between a list row's leading mark and its name.
    public static let related: CGFloat = 10

    // Optical insets, off the scale, each shared by the few parts that draw the same thing.

    /// In from the edge of a tag's words, in a row and in the panel.
    public static let tagInset: CGFloat = 7
    /// In from the edge of a bottom bar value's words, in the bar and in Quick Add.
    public static let valueInset: CGFloat = 9
    /// In from the edge of a floating surface's rows: the status popover, a floating notice, the actions panel, and a
    /// choice row with an icon.
    public static let statusInset: CGFloat = 14
    /// Between a refused change's name and its reason, and the width of a vertical rule.
    public static let hairline: CGFloat = 1
    /// Between two segments of a usage bar, and between two chips.
    public static let segment: CGFloat = 2
}

/// The sizes the design draws an icon at, as the height of the box a symbol sits in.
public enum IconSize {
    /// An icon in a regular icon button.
    public static let button: CGFloat = 15
    /// An icon in a small icon button.
    public static let smallButton: CGFloat = 12
    /// An icon beside a pop-up's words and in a bottom bar button.
    public static let glyph: CGFloat = 13
    /// Bold and Italic in the formatting bar, and an action's icon in the actions panel.
    public static let formatting: CGFloat = 14
    /// The rest of the formatting bar's icons: Strikethrough, Highlight, Code, Link, the lists and the blocks.
    public static let formattingSymbol: CGFloat = 16
    /// The close cross in a notice and the play mark in a bottom bar.
    public static let mark: CGFloat = 10
    /// The close cross in the selection bar.
    public static let selectionClose: CGFloat = 11
    /// The cross that removes a filter token.
    public static let tokenRemove: CGFloat = 8
    /// The chevron between a page crumb's parts, and the one that unfolds the bottom bar.
    public static let crumbChevron: CGFloat = 9
    /// The chevron at the end of a row that starts something.
    public static let rowChevron: CGFloat = 11
}

/// The heights of rows.
public enum RowHeight {
    /// A settings row, everywhere.
    public static let settings: CGFloat = 44
    /// A list row.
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
    /// The unit after a number's field, such as days or seconds, kept even when there is none so the fields line up.
    public static let unit: CGFloat = 56
}

/// The widths of a list row's columns, which keep their width while the name takes the room left.
public enum ColumnWidth {
    /// An item's type.
    public static let type: CGFloat = 128
    /// Where an item came from, and when an item went to the Bin.
    public static let source: CGFloat = 164
    /// Library or Feed.
    public static let tier: CGFloat = 84
    /// A time or a short date, at the row's end.
    public static let time: CGFloat = 64
    /// A time in a recording, down to `h:mm:ss`, in the callout style.
    public static let clock: CGFloat = 56
    /// A day, or a day and a time, such as when an item leaves the Bin.
    public static let date: CGFloat = 112
    /// How many a row holds.
    public static let count: CGFloat = 72
    /// When a sign-in was last used, which can be a day and a time.
    public static let lastUsed: CGFloat = 160
    /// When a sign-in ends, which can carry a status dot.
    public static let expires: CGFloat = 140
    /// A short value in a table of Your Marfa: a day, a kind, who made a key.
    public static let shortValue: CGFloat = 120
    /// A short value that may be two words, such as Created By or a day and a time on a narrow table.
    public static let narrowValue: CGFloat = 110
    /// An access word in a table of Your Marfa, such as Read and Edit, or a key's source.
    public static let access: CGFloat = 130
    /// An app's own data: a count over its namespace.
    public static let ownData: CGFloat = 150
    /// What a key reaches, in a few words.
    public static let reach: CGFloat = 230
}

/// The heights and widths the parts are built to.
public enum PartSize {
    /// The window's bar, and an item's own bar.
    public static let bar: CGFloat = 48
    /// The bottom bar.
    public static let bottomBar: CGFloat = 40
    /// The bottom bar, folded.
    public static let bottomBarFolded: CGFloat = 32
    /// A button in the bottom bar.
    public static let bottomBarButton: CGFloat = 28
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
    /// The desk's width from which the panel sits fixed beside the page and not over it.
    public static let wideDesk: CGFloat = 1600
    /// The panel's foot.
    public static let panelFoot: CGFloat = 40
    /// The label of a property in the panel, before its value.
    public static let propertyLabel: CGFloat = 80
    /// The tag picker's width.
    public static let tagPicker: CGFloat = 260
    /// The most the tag picker's rows are tall before they scroll.
    public static let tagPickerRows: CGFloat = 240
    /// The least width an item's name has in a list row before any column but the time is shown.
    public static let nameMinimum: CGFloat = 320
    /// The least width of a table's name column where the name is short and the table has many columns, as a table of
    /// apps or keys has.
    public static let shortNameMinimum: CGFloat = 200
    /// The base width of an owner table's name column: the room a name keeps before a column after it is dropped.
    public static let ownerNameBase: CGFloat = 120
    /// The list, folded to a column beside an open item.
    public static let foldedList: CGFloat = 320
    /// The list of Your Marfa's sections, at the left of a page of Your Marfa, at the base text size.
    public static let sectionList: CGFloat = 216
    /// How far the bottom bar sits above its page's foot.
    public static let bottomBarLift: CGFloat = 28
    /// The room a page keeps clear at its foot for the bottom bar: the bar, its lift and 12 above it.
    public static let bottomBarRoom: CGFloat = bottomBar + bottomBarLift + Spacing.step12
    /// The least width of a text button at a row's end and in a dialog's foot.
    public static let textButtonMinimum: CGFloat = 80
    /// A notice, at least: on Home, or floating over a page.
    public static let notice: CGFloat = 38
    /// The row of type tabs above a list.
    public static let tabRow: CGFloat = 52
    /// The row of filter tokens under the tabs, with 12 clear below the tokens.
    public static let filterRow: CGFloat = 40
    /// The status popover.
    public static let statusPopover: CGFloat = 340
    /// The most the status popover's list of refused changes is high before it scrolls.
    public static let statusRefusedList: CGFloat = 320
    /// A dialog or a small sheet.
    public static let dialog: CGFloat = 440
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
    /// The least room a notice's detail takes before it is left out: an ellipsis and a few letters.
    public static let noticeDetailMinimum: CGFloat = 48
    /// The icon in a collection's title row.
    public static let titleIcon: CGFloat = 20
    /// The height of a page crumb.
    public static let crumb: CGFloat = 16
    /// The most a collection's description is wide.
    public static let description: CGFloat = 640
    /// The most rows of waiting changes a popover lists before it says how many more.
    public static let popoverRows = 5
    /// A section's heading on Home.
    public static let sectionHeading: CGFloat = 24
    /// A favourite on Home.
    public static let tile: CGFloat = 36
    /// The list of ways things arrive in an empty Marfa.
    public static let ways: CGFloat = 420
    /// A row in that list.
    public static let wayRow: CGFloat = 52
    /// The most an empty list's detail is wide.
    public static let emptyDetail: CGFloat = 360
    /// The room under an empty page's message, which lifts it above the middle.
    public static let emptyLift: CGFloat = 60
    /// The band a recording's waveform is drawn in.
    public static let waveform: CGFloat = 72
    /// One bar of the waveform.
    public static let waveBar: CGFloat = 3
    /// The space between two bars of the waveform.
    public static let waveGap: CGFloat = 2
    /// The least height of a waveform's bar, for a quiet moment.
    public static let waveFloor: CGFloat = 4
    /// The scrubber of a recording in the bottom bar.
    public static let scrubber: CGFloat = 300
    /// A recording's waveform in the bottom bar, where it takes the scrubber's place.
    public static let barWaveform = CGSize(width: 240, height: 18)
    /// The ring that fills as a recording plays, around play in the folded bottom bar.
    public static let playRing: CGFloat = 22
    /// The line of that ring.
    public static let playRingLine: CGFloat = 2
    /// A video's picture, width to height, until the file says its own.
    public static let videoRatio: CGFloat = 16.0 / 9.0
    /// The most cards across a gallery.
    public static let galleryColumns = 5
    /// The narrowest a gallery's card is drawn at the base text size: a narrower gallery shows fewer cards across,
    /// never narrower cards.
    static let galleryCardLeast: CGFloat = 176

    /// The cards across a gallery `width` wide, its text edges included, at the interface text size: as many as keep
    /// each card at least ``galleryCardLeast`` wide, which grows with larger text, from one to ``galleryColumns``.
    public static func galleryColumns(width: CGFloat, textSize: CGFloat) -> Int {
        let least = galleryCardLeast * max(1, textSize / TextStyle.baseSize)
        let fit = ((width - 2 * Spacing.textEdge + Spacing.gutter) / (least + Spacing.gutter)).rounded(.down)
        return Int(min(max(fit, 1), CGFloat(galleryColumns)))
    }
    /// The cards in a section of Home, on one line.
    public static let homeCards = 5
    /// The favourites Home shows as tiles.
    public static let homeFavourites = 12
    /// The rows in a list on Home, such as the Feed's.
    public static let homeRows = 4

    /// The palette, at most: the window less ``paletteMargin`` at each side where the window is narrower.
    public static let palette: CGFloat = 720
    /// The least room the palette leaves between itself and the window's sides and foot.
    public static let paletteMargin: CGFloat = Spacing.step24
    /// How far down the window the palette's top sits, as a share of the window's height.
    public static let paletteTop: CGFloat = 0.12
    /// The palette's field row.
    public static let paletteField: CGFloat = 56
    /// The most the palette's list is tall before it scrolls.
    public static let paletteList: CGFloat = 460
    /// A result in the palette: a name and one line under it.
    public static let paletteItemRow: CGFloat = 48
    /// A command in the palette.
    public static let paletteCommandRow: CGFloat = RowHeight.list
    /// A group heading in the palette.
    public static let paletteHeading: CGFloat = 26
    /// The palette's message when nothing is found.
    public static let paletteEmpty: CGFloat = 160
    /// The palette's mode button, a circle.
    public static let paletteLens: CGFloat = 32
    /// The magnifier in the palette's mode button.
    public static let paletteLensGlyph: CGFloat = 16
    /// The Command symbol in the palette's mode button.
    public static let paletteLensCommand: CGFloat = 15
    /// The capsule at the palette's foot.
    public static let paletteBar: CGFloat = 32
    /// A button in that capsule.
    public static let paletteBarButton: CGFloat = 28
    /// How far the capsule sits in from the palette's foot and its trailing side.
    public static let paletteBarInset: CGFloat = 10
    /// The Actions panel.
    public static let actionsPanel: CGFloat = 300
    /// The Actions panel's field.
    public static let actionsField: CGFloat = 36
    /// How far above the capsule's top the Actions panel's foot sits.
    public static let actionsGap: CGFloat = Spacing.step8
    /// The most actions the panel shows before its list scrolls above the field.
    public static let actionsRows = 10
    /// Quick Add, as wide as the card draws it when it has the room.
    public static let quickAdd: CGFloat = 680
    /// The column of a key row's key and its word in Quick Add.
    public static let quickAddKeyLabel: CGFloat = 92
    /// A row of what a key offers in Quick Add.
    public static let quickAddKeyRow: CGFloat = 30
    /// An offer in a Quick Add key row, at most, cut with an ellipsis beyond it.
    public static let quickAddOffer: CGFloat = 200
    /// A chip's value in Quick Add, at most, cut with an ellipsis beyond it.
    public static let quickAddChipValue: CGFloat = 280
    /// The name of a property a new item's type requires, before its control.
    public static let requiredFieldLabel: CGFloat = 100
    /// The adding files dialog.
    public static let addFilesDialog: CGFloat = 520
    /// The accent edge the adding files dialog shows inside its own while files are dragged over it.
    public static let addFilesDropEdge: CGFloat = 4
    /// The files the adding files dialog lists before its list scrolls.
    public static let addFilesRows = 6

    /// A settings pane's head, which carries its name, and the room the window's own buttons take beside the list.
    public static let settingsHead: CGFloat = 52
    /// A settings pane's foot, when it has one.
    public static let settingsFoot: CGFloat = 48

    /// The setup window's width.
    public static let setupWindow: CGFloat = 400
    /// The setup window's height on every step: as tall as its tallest, setting up on this Mac with a refusal.
    public static let setupWindowHeight: CGFloat = 505
    /// The setup window's one column, which every part in it shares.
    public static let setupColumn: CGFloat = 300
    /// The room above the setup window's mark, which holds the window's buttons.
    public static let setupTop: CGFloat = 48
    /// The room under the setup window's last line.
    public static let setupFoot: CGFloat = 32
    /// The Marfa mark at the top of the setup window.
    public static let setupMark: CGFloat = 56
    /// The tick on that mark once a Marfa is ready.
    public static let setupMarkTick: CGFloat = 20
    /// The least width of the words of a command in the setup window's foot, which makes the command 112 wide.
    public static let setupCommand: CGFloat = 84
    /// The setup window's last line.
    public static let setupLastLine: CGFloat = 24
    /// The line under the setup window's slot, which a step that asks for something keeps even when it is empty.
    public static let setupUnder: CGFloat = 16
    /// A choice row in the setup window.
    public static let setupChoice: CGFloat = 60
    /// A field with its label inside the box, and the line that waits in its place.
    public static let labelField: CGFloat = 50
    /// The dot of a step still to come.
    public static let stepDot: CGFloat = 5
    /// The square before a row's name that holds its icon.
    public static let rowTile: CGFloat = 28
    /// The square a page's title holds its icon in, beside the title.
    public static let tileLarge: CGFloat = 32
    /// The files bar of a usage meter.
    public static let usageBar: CGFloat = 10
    /// The least width a segment of the usage bar is drawn at, so that a small kind still shows.
    public static let usageSliver: CGFloat = 2
    /// The square of a usage legend's entry.
    public static let swatch: CGFloat = 8
    /// The room a table keeps at its end for a row's own buttons, when it has any.
    public static let tableActions: CGFloat = 180
    /// The room a table keeps at its end for two small buttons, such as Rename and End.
    public static let tableTwoActions: CGFloat = 150
    /// The room a table keeps at its end for its More button alone.
    public static let tableMore: CGFloat = 52
    /// A wider dialog, which holds a key's settings or its value.
    public static let wideDialog: CGFloat = 520
    /// The tallest a list in a dialog grows before it scrolls, such as an app's items or its scopes.
    public static let dialogList: CGFloat = 320
    /// The dot of a row's status.
    public static let statusDot: CGFloat = 7
}

/// The widths of a page's column, not counting its side margins.
public enum PageWidth: CGFloat, CaseIterable, Sendable {
    /// The narrowest column an item's text can be set in.
    ///
    /// The Editor settings' Wide sample takes `.sound`'s width, so changing either changes the sample's proportions.
    case narrow = 540
    /// A list or Home.
    case list = 1080
    /// The column an item's text is read in.
    case reading = 640
    /// A recording's page: its title, its waveform and its transcript.
    case sound = 800
    /// Every page of Your Marfa and This Mac, so each page's column starts and ends where the others' do. It is wide
    /// enough for a table to show every column.
    case yourMarfa = 960
}

/// How faint a control is while it has nothing to do.
enum ControlFade {
    /// An icon alone, such as Back on the bar.
    static let iconButton = 0.3
}

/// The corner radii, apart from a command button's, which is a capsule.
public enum Radius {
    /// Tags, tiers, an item named in text and a stepper.
    ///
    /// A legend's colour swatch.
    public static let swatch: CGFloat = 2
    public static let label: CGFloat = 5
    /// Fields in a row, pop-ups, a filter token and a keycap.
    public static let input: CGFloat = 6
    /// The search field, a place on the bar, and a compact or sidebar row.
    public static let field: CGFloat = 7
    /// A list row, advice and a tip.
    public static let row: CGFloat = 8
    /// A settings group, notices, and the least a sheet's corner takes.
    public static let surface: CGFloat = 10
    /// The panel and popovers.
    public static let float: CGFloat = 12
    /// The palette and Quick Add, which float over the window.
    public static let command: CGFloat = 20
    /// The corner of a macOS 27 window with a toolbar.
    ///
    /// Apple publishes no value: the macOS 27.2 SDK (`NSView.cornerConfiguration`) and WWDC26 session 289, "Modernize
    /// your AppKit app", give none. This is measured from Marfa Browser's windows on macOS 27 (about 14 to 18 points).
    public static let windowCorner: CGFloat = 16
    /// A sheet's corner: the window's less the sheet's inset, and never under `surface`.
    ///
    /// The two curves then share a center. It is the same wherever the sheet sits, so two sheets side by side match.
    public static let sheet: CGFloat = max(windowCorner - Spacing.sheetInset, surface)
}
