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
    case arrowUp = "arrow.up"
    case arrowDown = "arrow.down"
    case arrowRight = "arrow.right"
    /// A row that is inside another.
    case child = "arrow.turn.down.right"
    case home = "house"
    case search = "magnifyingglass"
    case command = "command"
    case recent = "clock"
    case external = "arrow.up.right.square"
    case browser = "safari"

    // MARK: The bar and lists

    case display = "slider.horizontal.3"
    case plus = "plus"
    case minus = "minus"
    case filter = "line.3.horizontal.decrease"
    case more = "ellipsis"
    case info = "info.circle"
    case close = "xmark"
    case check = "checkmark"
    case sidebar = "sidebar.left"
    case sidebarTrailing = "sidebar.right"
    case list = "list.bullet"
    case gallery = "square.grid.2x2"
    case columns = "rectangle.split.3x1"
    case sort = "arrow.up.arrow.down"
    case view = "rectangle.grid.1x2"
    case grip = "line.3.horizontal"
    case window = "macwindow"
    case newWindow = "macwindow.badge.plus"
    case quickLook = "eye"
    case hide = "eye.slash"
    case warning = "exclamationmark.triangle"
    case sync = "arrow.triangle.2.circlepath"
    case retry = "arrow.clockwise"
    case cloud = "cloud"

    // MARK: Acting on an item

    case star = "star"
    case starFilled = "star.fill"
    case link = "link"
    case bin = "trash"
    case archive = "archivebox"
    case library = "books.vertical"
    case feed = "tray"
    /// Move to Library, where it needs a symbol of its own.
    case keep = "tray.and.arrow.down"
    case tag = "tag"
    case collection = "square.stack.3d.up"
    case pin = "pin"
    case share = "square.and.arrow.up"
    case edit = "pencil"
    case rename = "pencil.line"
    case copy = "document.on.document"
    case undo = "arrow.uturn.backward"
    case history = "clock.arrow.circlepath"
    case folder = "folder"
    case paperclip = "paperclip"
    case comment = "text.bubble"
    case download = "arrow.down.circle"
    case upload = "arrow.up.document"
    case addCircle = "plus.circle"
    case removeCircle = "minus.circle"
    case removeCircleFilled = "minus.circle.fill"
    case clear = "xmark.circle.fill"
    /// A checklist in text, and the panel with Customise Panel.
    case checklist = "checklist"

    // MARK: A task's status

    case taskNotStarted = "circle"
    case taskInProgress = "circle.lefthalf.filled"
    case taskCompleted = "checkmark.circle.fill"
    case taskCancelled = "xmark.circle"
    case taskUnknown = "circle.dashed"

    // MARK: The bottom bar

    case play = "play.fill"
    case pause = "pause.fill"
    case skipBack = "15.arrow.trianglehead.counterclockwise"
    case skipForward = "15.arrow.trianglehead.clockwise"
    case speaker = "speaker.wave.2"
    case captions = "captions.bubble"
    case fullScreen = "arrow.up.left.and.arrow.down.right"
    case zoomIn = "plus.magnifyingglass"
    case zoomOut = "minus.magnifyingglass"
    case fitWidth = "arrow.left.and.right"
    case pages = "rectangle.portrait.on.rectangle.portrait"
    case fold = "chevron.compact.down"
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
    case addRow = "plus.rectangle"

    // MARK: A person's and a company's properties

    case person = "person.crop.circle"
    case envelope = "envelope"
    case phone = "phone"
    case building = "building.2"
    case mapPin = "mappin.and.ellipse"
    case globe = "globe"
    case birthday = "gift"
    case briefcase = "briefcase"
    case calendar = "calendar"
    case number = "number"

    // MARK: Your Marfa and Settings

    case gear = "gearshape"
    case gearFilled = "gearshape.fill"
    case key = "key.horizontal"
    case lock = "lock"
    case shield = "lock.shield"
    case bell = "bell"
    case plugin = "puzzlepiece.extension"
    case server = "server.rack"
    case webhook = "paperplane"
    case activity = "list.bullet.rectangle"
    case devices = "desktopcomputer"
    case types = "cube"
    case jobs = "gearshape.2"
    case bolt = "bolt"
    case paintbrush = "paintbrush.pointed"
    case paintbrushFilled = "paintbrush.pointed.fill"
    case keyboard = "keyboard"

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
