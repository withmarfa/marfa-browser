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

    @objc private func picked(_ panel: NSColorPanel) {
        onPick?(ColourValue(panel.color))
    }
}
