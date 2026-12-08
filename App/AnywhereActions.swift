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
            ShownWindow.bringForward(browserWindows)
        case .searchItems:
            ShownWindow.bringForward(browserWindows)
            navigation.askForPalette(.items)
        }
    }
}

/// Brings the app's browser window in front of the app the person is in.
@MainActor
private enum ShownWindow {
    /// Brings the browser window forward, opening one when there is none, even when only Settings or an item window is
    /// open.
    ///
    /// `NSApp.activate()` is only a request, which the system grants when the app in front has yielded to this one, and
    /// no other app will have. The system's own request to open the app, the one a Dock click makes, is not subject to
    /// that. It opens a window of the app's first scene, the browser, when no window is visible, so the scene's own
    /// action opens one only when another window is visible.
    static func bringForward(_ windows: BrowserWindows) {
        if let window = windows.window(ordered: NSApp.orderedWindows) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else if NSApp.windows.contains(where: \.isVisible) {
            windows.open()
        }
        NSApp.activate()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
    }
}
