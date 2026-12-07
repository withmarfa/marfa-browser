import AppKit
import AppSettings
import BrowserCore

extension AppRoot {
    /// Connects the shortcuts that work in any app to what they do, and asks the Mac for the ones the person set.
    func startAnywhereShortcuts() {
        shortcuts.anywhere.perform = { [weak self] action in self?.perform(action) }
        shortcuts.anywhere.activate()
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
    static func bringForward() {
        NSApp.activate()
        if let window = NSApp.orderedWindows.first(where: isBrowserWindow)
            ?? NSApp.windows.first(where: { $0.isMiniaturized && isBrowserWindow($0) })
        {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            // Opening the app again is what the Dock's icon does: the app opens a window when it has none.
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: .init())
        }
    }

    /// A window of the browser, not the settings window or a panel.
    private static func isBrowserWindow(_ window: NSWindow) -> Bool {
        window.canBecomeMain && !(window is NSPanel) && window.identifier?.rawValue.contains("Settings") != true
    }
}
