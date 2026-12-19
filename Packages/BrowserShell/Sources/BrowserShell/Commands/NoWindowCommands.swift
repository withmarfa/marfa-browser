import BrowserCore

/// What the File and Go menus do while no browser window has the keyboard, which includes every browser window closed.
///
/// A command that makes an item, searches or goes to a place is handed to the browser through the shared
/// `NavigationHub`, as an item's own window hands one over, and the browser window comes forward, opened first when none
/// is open. The window that opens takes the request (`takesHandedRequests`). A command that acts on an item has nothing
/// to act on, so it stays dimmed.
public struct NoWindowCommands {
    /// The name the Window menu shows for the browser window, which is the app's.
    let windowTitle: String
    /// Whether a Marfa is open, since a browser window with none cannot run the commands.
    private let isMarfaOpen: Bool
    private let navigation: NavigationHub
    private let showBrowser: @MainActor () -> Void

    /// - Parameters:
    ///   - windowTitle: The name of the browser window, for the Window menu's item that shows it.
    ///   - isMarfaOpen: Whether a Marfa is open.
    ///   - navigation: The navigation the browser windows share.
    ///   - showBrowser: Brings a browser window forward, opening one when there is none.
    public init(
        windowTitle: String, isMarfaOpen: Bool, navigation: NavigationHub,
        showBrowser: @escaping @MainActor () -> Void
    ) {
        self.windowTitle = windowTitle
        self.isMarfaOpen = isMarfaOpen
        self.navigation = navigation
        self.showBrowser = showBrowser
    }

    /// The commands that run with no window to act on.
    static let commands: [BrowserCommand] = [
        .newItem, .quickAdd, .searchItems, .searchCommands, .goHome, .goAllItems, .goLibrary, .goFeed, .goBin,
        .goViews, .goCollections,
    ]

    func isEnabled(_ command: BrowserCommand) -> Bool {
        isMarfaOpen && Self.commands.contains { $0.id == command.id }
    }

    /// Hands `command` to a browser window and brings it forward, if it runs with no window.
    @MainActor func perform(_ command: BrowserCommand) {
        guard isEnabled(command) else { return }
        navigation.askToRun(command)
        showBrowser()
    }

    /// Brings a browser window forward, opening one when there is none.
    @MainActor func show() {
        showBrowser()
    }
}
