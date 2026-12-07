import AppKit
import BrowserCore

/// The Mac's colour panel, opened for one colour of the person's own at a time.
///
/// The panel sends each colour the person picks, and the choice that asked for it keeps the last one.
@MainActor
final class ColourPanel: NSObject {
    private var onPick: ((ColourValue) -> Void)?

    /// Opens the panel on `current`, and calls `onPick` with each colour picked until another choice opens it.
    func open(current: ColourValue?, onPick: @escaping (ColourValue) -> Void) {
        self.onPick = onPick
        let panel = NSColorPanel.shared
        panel.showsAlpha = false
        if let current { panel.color = current.nsColor }
        panel.setTarget(self)
        panel.setAction(#selector(picked(_:)))
        panel.makeKeyAndOrderFront(nil)
    }

    /// Closes the panel and lets go of it, so it never sends a colour to a pane that has gone.
    func close() {
        guard onPick != nil else { return }
        onPick = nil
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.orderOut(nil)
    }

    @objc private func picked(_ panel: NSColorPanel) {
        onPick?(ColourValue(panel.color))
    }
}
