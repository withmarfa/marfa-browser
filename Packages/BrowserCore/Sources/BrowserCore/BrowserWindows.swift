import AppKit

/// The browser windows that are open, and how to open one.
///
/// Item windows and the settings window are never listed, so a shortcut that brings the browser forward cannot raise
/// one of them. The browser window's view adds its window while it is open, and the window leaves the list when it
/// closes.
///
/// This list keeps no order of its own, unlike ``WindowOrder``: the shortcuts that work from any app must follow the real
/// window order, including windows this app does not track, so callers pass `window(ordered:)` AppKit's own
/// (`NSApp.orderedWindows`).
///
/// A browser window never joins a window tab group: the Standard bar is drawn in the window's content, where AppKit's
/// tab bar would sit over it.
@MainActor
public final class BrowserWindows {
    /// The identifier of the browser's scene, for opening a window of it.
    ///
    /// The system keeps each window's frame under its scene's identifier.
    public static let sceneID = "main"

    private let windows = NSHashTable<NSWindow>.weakObjects()
    private var closeObservers: [ObjectIdentifier: any NSObjectProtocol] = [:]

    /// Opens a new browser window, set by the browser's scene.
    public var open: () -> Void = {}

    public init() {}

    /// Lists `window` as a browser window until it closes, and keeps it out of window tabs.
    public func add(_ window: NSWindow) {
        guard closeObservers[ObjectIdentifier(window)] == nil else { return }
        window.tabbingMode = .disallowed
        windows.add(window)
        closeObservers[ObjectIdentifier(window)] = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self, weak window] _ in
            MainActor.assumeIsolated {
                guard let self, let window else { return }
                self.remove(window)
            }
        }
    }

    /// Takes `window` off the list.
    public func remove(_ window: NSWindow) {
        windows.remove(window)
        if let observer = closeObservers.removeValue(forKey: ObjectIdentifier(window)) {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    /// The browser window to bring forward: the one nearest the front of `ordered`, or any other that is open, or `nil`.
    public func window(ordered: [NSWindow]) -> NSWindow? {
        ordered.first { windows.contains($0) } ?? windows.allObjects.first
    }
}
