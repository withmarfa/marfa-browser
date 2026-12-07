import AppKit
import AppSettings
import BrowserCore

extension AppRoot {
    /// Connects the shortcuts that work in any app to what they do, and asks the Mac for the ones the person set.
    func startAnywhereShortcuts() {
        shortcuts.anywhere.perform = { [weak self] action in self?.perform(action) }
        shortcuts.activateAnywhere()
    }

    private func perform(_ action: AnywhereShortcut) {
        switch action {
        case .showApp:
            ShownWindow.bringForward()
        case .searchItems:
            ShownWindow.bringForward()
            navigation.go(to: .search(""))
        }
    }
}

/// Brings the app's window in front of the app the person is in.
@MainActor
private enum ShownWindow {
    /// Brings the window forward, making one when the app has none.
    ///
    /// `NSApp.activate()` is only a request, which the system grants when the app in front has yielded to this one, and
    /// no other app will have. The system's own request to open the app, the one a Dock click makes, is not subject to
    /// that, and it also makes a window when the app has none.
    static func bringForward() {
        if let window = NSApp.orderedWindows.first(where: isBrowserWindow)
            ?? NSApp.windows.first(where: isBrowserWindow)
        {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        }
        NSApp.activate()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
    }

    /// A window of the browser, not the settings window or a panel.
    private static func isBrowserWindow(_ window: NSWindow) -> Bool {
        window.canBecomeMain && !(window is NSPanel) && window.identifier?.rawValue.contains("Settings") != true
    }
}
