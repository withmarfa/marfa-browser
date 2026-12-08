import AppKit
import AppSettings
import BrowserCore
import BrowserShell
import SwiftUI

extension AppRoot {
    /// Connects the shortcuts that work in any app to what they do, and asks the Mac for the ones the person set.
    func startAnywhereShortcuts() {
        shortcuts.anywhere.perform = { [weak self] action in self?.perform(action) }
        shortcuts.activateAnywhere()
    }

    /// Takes the panel over another app down as the Marfa it works on closes; Quick Add's text is reported, not added.
    func closeAnywherePanel() {
        anywherePanel?.close()
        anywherePanel = nil
    }

    private func perform(_ action: AnywhereShortcut) {
        switch action {
        case .showApp:
            ShownWindow.bringForward(browserWindows)
        case .searchItems:
            // In Marfa Browser itself, the window's own palette opens, where its commands work too.
            if NSApp.isActive, browserWindows.window(ordered: NSApp.orderedWindows) != nil {
                ShownWindow.bringForward(browserWindows)
                navigation.askForPalette(.items)
            } else if let panel = panelForOpenMarfa() {
                panel.showSearch()
            } else {
                ShownWindow.bringForward(browserWindows)
                navigation.askForPalette(.items)
            }
        case .quickAdd:
            if let panel = panelForOpenMarfa() {
                Task { await panel.showQuickAdd() }
            } else {
                // With no Marfa open, the browser window says why.
                ShownWindow.bringForward(browserWindows)
            }
        }
    }

    /// The panel for the Marfa open now, made the first time and again for another Marfa, or `nil` while none is open.
    private func panelForOpenMarfa() -> AnywherePanel? {
        guard let shell else {
            closeAnywherePanel()
            return nil
        }
        if let anywherePanel, anywherePanel.serves(shell.backend) { return anywherePanel }
        closeAnywherePanel()
        let (preferences, windows) = (preferences, browserWindows)
        let panel = AnywherePanel(
            services: shell.services, backend: shell.backend, setAside: shell.setAside,
            decorate: { AnyView($0.appearance(of: preferences)) },
            bringForward: { ShownWindow.bringForward(windows) })
        anywherePanel = panel
        return panel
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
