import SwiftUI

/// The SF Symbols the app's controls use, named by what each is for.
///
/// A control's icon is always one of these. An item type's icon is a ``TypeIcon``.
public enum Symbol: String, CaseIterable, Sendable {
    // MARK: Moving around

    case back = "chevron.left"
    case forward = "chevron.right"
    case chevronUp = "chevron.up"
    case chevronDown = "chevron.down"
    /// The end of a pop-up.
    case chevronUpDown = "chevron.up.chevron.down"
    case home = "house"
    case search = "magnifyingglass"
    /// A status that needs the owner, drawn as a dot beside its words.
    case statusDot = "circle.fill"
    case command = "command"
    case recent = "clock"
    case external = "arrow.up.right.square"

    // MARK: The bar and lists

    case display = "slider.horizontal.3"
    case plus = "plus"
    case minus = "minus"
    case filter = "line.3.horizontal.decrease"
    case more = "ellipsis"
    case info = "info.circle"
    case close = "xmark"
    case check = "checkmark"
    case sidebarTrailing = "sidebar.right"
    case list = "list.bullet"
    case gallery = "square.grid.2x2"
    case columns = "rectangle.split.3x1"
    case sort = "arrow.up.arrow.down"
    case view = "rectangle.grid.1x2"
    case window = "macwindow"
    case newWindow = "macwindow.badge.plus"
    case quickLook = "eye"
    case warning = "exclamationmark.triangle"
    case sync = "arrow.triangle.2.circlepath"

    // MARK: Acting on an item

    case star = "star"
    case starFilled = "star.fill"
    case link = "link"
    case bin = "trash"
    case archive = "archivebox"
    case library = "books.vertical"
    case feed = "tray"
    case tag = "tag"
    case collection = "square.stack.3d.up"
    case share = "square.and.arrow.up"
    case edit = "pencil"
    case rename = "pencil.line"
    case undo = "arrow.uturn.backward"
    case history = "clock.arrow.circlepath"
    case paperclip = "paperclip"
    case upload = "arrow.up.document"
    case openWith = "arrow.up.forward.app"
    case saveCopy = "square.and.arrow.down"
    case print = "printer"
    /// A checklist in text, and the panel with Customize Panel.
    case checklist = "checklist"

    // MARK: A task's status, by its group

    case taskNotStarted = "circle"
    case taskInProgress = "circle.lefthalf.filled"
    case taskCompleted = "checkmark.circle.fill"
    case taskCanceled = "xmark.circle"
    /// A task that is late, where its card has no room for the date.
    case overdue = "exclamationmark.circle.fill"

    // MARK: The bottom bar

    case play = "play.fill"
    case pause = "pause.fill"
    case skipBack = "15.arrow.trianglehead.counterclockwise"
    case skipForward = "15.arrow.trianglehead.clockwise"
    case fullScreen = "arrow.up.left.and.arrow.down.right"
    case bold = "bold"
    case italic = "italic"
    case strikethrough = "strikethrough"
    case highlighter = "highlighter"
    case code = "chevron.left.forwardslash.chevron.right"
    case codeBlock = "apple.terminal"
    case textSize = "textformat.size"
    case textFormat = "textformat"
    case numberedList = "list.number"
    case quote = "text.quote"
    case table = "tablecells"

    // MARK: A person's and a company's properties

    case person = "person.crop.circle"
    case globe = "globe"

    // MARK: Your Marfa and Settings

    case gear = "gearshape"
    case plugin = "puzzlepiece.extension"
    case server = "server.rack"
    case devices = "desktopcomputer"
    case types = "cube"
    case bolt = "bolt"
    case paintbrush = "paintbrush.pointed"
    case keyboard = "keyboard"
    /// A passkey or a key.
    case key = "key.horizontal"
    /// A computer that serves a Marfa.
    case host = "display"
    case folder = "folder"
    case webhook = "paperplane"
    /// The ways in to a Marfa: its sign-ins.
    case signIns = "lock.shield"
    case activity = "list.bullet.rectangle"
    case jobs = "gearshape.2"

    /// The symbol's name, for controls that take one.
    public var systemName: String { rawValue }
}

extension Image {
    /// Creates an image of one of the app's symbols.
    public init(symbol: Symbol) {
        self.init(systemName: symbol.rawValue)
    }
}

extension Label where Title == Text, Icon == Image {
    /// Creates a label from one of the app's standard words and one of its symbols.
    public init(_ words: Words, symbol: Symbol) {
        self.init {
            Text(words)
        } icon: {
            Image(symbol: symbol)
        }
    }
}
