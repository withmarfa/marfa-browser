import AppKit
import SwiftUI

/// Which bar a main window has, which Settings sets.
public enum WindowBar: String, CaseIterable, Sendable {
    /// The design's own bar, ``PartSize/bar`` high on the desk, with the window's buttons in it.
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
    /// window, leaving full screen, and any time AppKit moves the title bar or a button itself, as it does when the
    /// window's title or appearance changes. In full screen the buttons are AppKit's. When the view goes, the buttons go
    /// back where they were.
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
        /// What tells of AppKit moving the title bar or its buttons, which it does whenever it lays the title bar out
        /// again, such as when the window's title or appearance changes.
        private var frameObservers: [any NSObjectProtocol] = []
        /// The views whose frames are watched, and whether each told of its frame changes before.
        private var watched: [(view: NSView, posted: Bool)] = []
        /// Where the title bar and its buttons were before they were moved, to put them back.
        private var original: (height: CGFloat, buttons: [NSWindow.ButtonType: CGFloat])?
        private weak var placedWindow: NSWindow?
        private var isPlacementPending = false
        /// How many placements in a row AppKit's moves made that each had to move something back, so that AppKit and
        /// this never move the buttons back and forth for ever.
        private var movesInARow = 0

        isolated deinit {
            observers.forEach(NotificationCenter.default.removeObserver)
            frameObservers.forEach(NotificationCenter.default.removeObserver)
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
        /// From the zoom button to Back.
        private static let trail: CGFloat = 14

        func place() {
            movesInARow = 0
            placeButtons()
        }

        /// Places the buttons after AppKit has moved one, once AppKit's own layout has finished: a frame written while
        /// AppKit lays the title bar out is laid out again at once.
        private func placeAfterAppKit() {
            guard !isPlacementPending else { return }
            isPlacementPending = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                isPlacementPending = false
                guard movesInARow < 4 else { return }
                if placeButtons() { movesInARow += 1 } else { movesInARow = 0 }
            }
        }

        /// Places the title bar's container and its buttons, and says whether anything had to move.
        @discardableResult private func placeButtons() -> Bool {
            guard let window else { return false }
            if window.styleMask.contains(.fullScreen) {
                unwatch()
                onRoom(0)
                return false
            }
            guard let container = window.standardWindowButton(.closeButton)?.superview?.superview else {
                unwatch()
                onRoom(PartSize.windowButtons)
                return false
            }
            if original == nil || placedWindow !== window {
                var buttons: [NSWindow.ButtonType: CGFloat] = [:]
                for kind in Self.kinds {
                    if let button = window.standardWindowButton(kind) { buttons[kind] = button.frame.origin.y }
                }
                original = (container.frame.height, buttons)
                placedWindow = window
            }
            // The title bar's container grows to the bar's height, so the buttons have room at its middle. A frame is
            // written only when it differs, so once everything is in place nothing is placed again.
            var moved = false
            var frame = container.frame
            frame.origin.y = window.frame.height - height
            frame.size.height = height
            if container.frame != frame {
                container.frame = frame
                moved = true
            }
            var trailing: CGFloat = 0
            var buttons: [NSView] = []
            for kind in Self.kinds {
                guard let button = window.standardWindowButton(kind) else { continue }
                buttons.append(button)
                var origin = button.frame.origin
                origin.y = ((container.frame.height - button.frame.height) / 2).rounded()
                if button.frame.origin != origin {
                    button.setFrameOrigin(origin)
                    moved = true
                }
                trailing = max(trailing, button.convert(button.bounds, to: nil).maxX)
            }
            watch([container] + buttons)
            onRoom(trailing > 0 ? trailing + Self.trail : PartSize.windowButtons)
            return moved
        }

        /// Places the buttons again whenever AppKit moves one of `views`.
        private func watch(_ views: [NSView]) {
            guard watched.map(\.view) != views else { return }
            unwatch()
            watched = views.map { ($0, $0.postsFrameChangedNotifications) }
            frameObservers = views.map { view in
                view.postsFrameChangedNotifications = true
                return NotificationCenter.default.addObserver(
                    forName: NSView.frameDidChangeNotification, object: view, queue: nil
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.placeAfterAppKit() }
                }
            }
        }

        private func unwatch() {
            frameObservers.forEach(NotificationCenter.default.removeObserver)
            frameObservers = []
            for (view, posted) in watched { view.postsFrameChangedNotifications = posted }
            watched = []
        }

        func restore() {
            unwatch()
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
