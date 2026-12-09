/// A modifier key in a shortcut.
public struct CommandModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let command = CommandModifiers(rawValue: 1 << 0)
    public static let shift = CommandModifiers(rawValue: 1 << 1)
    public static let option = CommandModifiers(rawValue: 1 << 2)
    public static let control = CommandModifiers(rawValue: 1 << 3)
}

/// A key and the modifiers held with it.
public struct CommandShortcut: Hashable, Sendable {
    public var key: Character
    public var modifiers: CommandModifiers

    public init(_ key: Character, _ modifiers: CommandModifiers = .command) {
        self.key = key
        self.modifiers = modifiers
    }
}

/// The menu a command appears in.
public struct MenuName: Hashable, Sendable, RawRepresentable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let file = MenuName(rawValue: "file")
    public static let edit = MenuName(rawValue: "edit")
    public static let view = MenuName(rawValue: "view")
    public static let go = MenuName(rawValue: "go")
    public static let window = MenuName(rawValue: "window")
    /// A command that is in no menu, such as one only the palette offers.
    public static let none = MenuName(rawValue: "none")
}

/// One command of the app: its identifier, its words, its default shortcut and its menu.
///
/// The menus, the palette and the Shortcuts settings pane all read these. A command is a static value, not a case
/// of an enum, so a package adds its own in an extension and lists them in its own `commands` array. No package edits
/// another's commands.
public struct BrowserCommand: Hashable, Sendable, Identifiable {
    /// The command's stable identifier.
    ///
    /// A person's changed shortcut is stored under it, so it never changes.
    public let id: String
    /// The words shown in a menu and in the palette.
    public let title: String
    public let defaultShortcut: CommandShortcut?
    public let menu: MenuName

    public init(id: String, title: String, defaultShortcut: CommandShortcut? = nil, menu: MenuName = .none) {
        self.id = id
        self.title = title
        self.defaultShortcut = defaultShortcut
        self.menu = menu
    }

    /// The shortcut the command has when the person has chosen `overrides`: their own choice where there is one, with
    /// `nil` for none, else the command's default.
    public func shortcut(overriddenBy overrides: [String: CommandShortcut?]) -> CommandShortcut? {
        if let chosen = overrides[id] { return chosen }
        return defaultShortcut
    }
}

extension BrowserCommand {
    public static let newItem = BrowserCommand(
        id: "item.new", title: "New Item", defaultShortcut: CommandShortcut("n"), menu: .file)
    /// Opens the palette on items, or switches the open palette to items.
    public static let searchItems = BrowserCommand(
        id: "search.items", title: "Search Items", defaultShortcut: CommandShortcut("f", [.command, .option]),
        menu: .go)
    public static let openInNewWindow = BrowserCommand(
        id: "item.open-in-new-window", title: "Open in New Window",
        defaultShortcut: CommandShortcut("o", [.command, .option]), menu: .file)
    public static let back = BrowserCommand(
        id: "navigation.back", title: "Back", defaultShortcut: CommandShortcut("["), menu: .go)
    public static let forward = BrowserCommand(
        id: "navigation.forward", title: "Forward", defaultShortcut: CommandShortcut("]"), menu: .go)
    public static let settings = BrowserCommand(
        id: "settings", title: "Settings…", defaultShortcut: CommandShortcut(","), menu: .none)

    /// The commands the foundation defines.
    ///
    /// A package's own commands are in its own `commands` array.
    public static let foundation: [BrowserCommand] = [
        .newItem, .searchItems, .openInNewWindow, .back, .forward, .settings,
    ]
}

/// Every command of the app, gathered in one place for the menus, the palette and the Shortcuts pane.
public struct CommandCatalog: Sendable {
    /// The commands in the order they were given, each identifier once.
    ///
    /// A later command with an identifier already listed is dropped, so one package cannot replace another's command.
    public let commands: [BrowserCommand]

    public init(_ groups: [BrowserCommand]...) {
        var seen = Set<String>()
        commands = groups.flatMap { $0 }.filter { seen.insert($0.id).inserted }
    }

    /// The command with this identifier.
    public func command(id: String) -> BrowserCommand? {
        commands.first { $0.id == id }
    }

    /// The commands that belong in `menu`.
    public func commands(in menu: MenuName) -> [BrowserCommand] {
        commands.filter { $0.menu == menu }
    }
}
