import BrowserCore

/// What a shell model with no window of its own, such as the panel over another app, hands to a browser window: what
/// the window would otherwise do or show itself.
struct ShellElsewhere {
    /// Opens an item in a browser window, in the way given or the person's own.
    var open: @MainActor (_ itemID: String, _ opening: ItemOpening?) -> Void
    /// Tells the person of a problem in a browser window.
    var tell: @MainActor (_ problem: String) -> Void
    /// Shows the palette's commands in a browser window, which they act on.
    var searchCommands: @MainActor () -> Void
}
