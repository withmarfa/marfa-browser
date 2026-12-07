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
            navigation.go(to: .search(""))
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
    /// that. It makes a window only when none is visible, so it is asked for only when another window is, and a new
    /// browser window is opened by the scene's own action.
    static func bringForward(_ windows: BrowserWindows) {
        if let window = windows.window(ordered: NSApp.orderedWindows) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            windows.open()
        }
        NSApp.activate()
        guard NSApp.windows.contains(where: \.isVisible) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.addsToRecentItems = false
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
    }
}
