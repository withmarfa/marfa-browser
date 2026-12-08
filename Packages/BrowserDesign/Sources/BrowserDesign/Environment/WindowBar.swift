import AppKit
import SwiftUI

/// Which bar a main window has, which Settings sets.
public enum WindowBar: String, CaseIterable, Sendable {
    /// The design's own bar, 48 high on the desk, with the window's buttons in it.
    case standard
    /// The system's toolbar, with no band, over a page that fills the window.
    case native
}

extension EnvironmentValues {
    /// The bar of a main window, which Settings sets.
    @Entry public var windowBar: WindowBar = .standard
}

extension View {
    /// Places the window's close, minimise and zoom buttons in the middle of a bar of `height` at the window's top, for
    /// as long as this view is in the window.
    ///
    /// SwiftUI has no say in where the buttons sit, and the title bar leaves them at the middle of its own 32 points,
    /// so AppKit moves them, and again after every change that lays the title bar out afresh: a resize, a change of key
    /// window and leaving full screen. In full screen the buttons are AppKit's. When the view goes, the buttons go back
    /// where they were.
    ///
    /// - Parameters:
    ///   - height: The bar's height.
    ///   - room: Set to the room the buttons take at the bar's start, from the window's leading edge to the space after
    ///     the zoom button, or to 0 in full screen, where they are not there. A window with no buttons, such as one
    ///     drawn offscreen, keeps the design's room for them.
    public func windowButtons(centredIn height: CGFloat, room: Binding<CGFloat>) -> some View {
        background(WindowButtonsPlacement(height: height, room: room))
    }
}

private struct WindowButtonsPlacement: NSViewRepresentable {
    let height: CGFloat
    @Binding var room: CGFloat

    func makeNSView(context: Context) -> PlacementView { PlacementView() }

    func updateNSView(_ view: PlacementView, context: Context) {
        view.height = height
        view.onRoom = { room in
            if self.room != room { self.room = room }
        }
        // Placing reports the room, which writes the bar's state, and SwiftUI must not have its state written while
        // it updates a view.
        Task { @MainActor [weak view] in view?.place() }
    }

    static func dismantleNSView(_ view: PlacementView, coordinator: ()) {
        view.restore()
    }

    final class PlacementView: NSView {
        var height = PartSize.bar
        var onRoom: (CGFloat) -> Void = { _ in }
        private var observers: [any NSObjectProtocol] = []
        /// Where the title bar and its buttons were before they were moved, to put them back.
        private var original: (height: CGFloat, buttons: [NSWindow.ButtonType: CGFloat])?
        private weak var placedWindow: NSWindow?

        isolated deinit {
            observers.forEach(NotificationCenter.default.removeObserver)
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if newWindow !== window { restore() }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window else { return }
            let replace: [Notification.Name] = [
                NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification,
                NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
                NSWindow.didExitFullScreenNotification, NSWindow.didEnterFullScreenNotification,
            ]
            observers = replace.map { name in
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.place() }
                }
            }
            observers.append(
                NotificationCenter.default.addObserver(
                    forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.restore() }
                })
            // The title bar is laid out after the view joins the window.
            DispatchQueue.main.async { [weak self] in self?.place() }
        }

        private static let kinds: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]

        func place() {
            guard let window else { return }
            if window.styleMask.contains(.fullScreen) {
                onRoom(0)
                return
            }
            guard let container = window.standardWindowButton(.closeButton)?.superview?.superview else {
                onRoom(PartSize.windowButtons)
                return
            }
            if original == nil || placedWindow !== window {
                var buttons: [NSWindow.ButtonType: CGFloat] = [:]
                for kind in Self.kinds {
                    if let button = window.standardWindowButton(kind) { buttons[kind] = button.frame.origin.y }
                }
                original = (container.frame.height, buttons)
                placedWindow = window
            }
            // The title bar's container grows to the bar's height, so the buttons have room at its middle.
            var frame = container.frame
            if frame.height != height {
                frame.origin.y = window.frame.height - height
                frame.size.height = height
                container.frame = frame
            }
            var trailing: CGFloat = 0
            for kind in Self.kinds {
                guard let button = window.standardWindowButton(kind) else { continue }
                var origin = button.frame.origin
                origin.y = ((container.frame.height - button.frame.height) / 2).rounded()
                button.setFrameOrigin(origin)
                trailing = max(trailing, button.convert(button.bounds, to: nil).maxX)
            }
            onRoom(trailing > 0 ? trailing + Spacing.windowButtonsTrail : PartSize.windowButtons)
        }

        func restore() {
            guard let original, let window = placedWindow else { return }
            self.original = nil
            placedWindow = nil
            guard let container = window.standardWindowButton(.closeButton)?.superview?.superview else { return }
            var frame = container.frame
            frame.origin.y = window.frame.height - original.height
            frame.size.height = original.height
            container.frame = frame
            for kind in Self.kinds {
                guard let button = window.standardWindowButton(kind), let y = original.buttons[kind] else { continue }
                button.setFrameOrigin(NSPoint(x: button.frame.origin.x, y: y))
            }
            container.superview?.needsLayout = true
        }
    }
}
