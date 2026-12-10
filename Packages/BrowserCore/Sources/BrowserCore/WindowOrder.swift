import AppKit
import Observation
import SwiftUI

/// The order in which the person used a set of windows, the one used last at the end.
///
/// A window that appears while it is active is the one used last. One that appears while another app is in front goes
/// behind every window listed already, because the person has not used it yet. Activating a window makes it the one used
/// last, and closing one removes it.
@MainActor @Observable
public final class WindowOrder {
    private var order: [UUID] = []

    public init() {}

    /// The window used last, or `nil` when none is listed.
    public var last: UUID? { order.last }

    /// Lists `window` as one that appeared, `active` or not.
    ///
    /// A window already listed stays where it is unless it appears active.
    public func appeared(_ window: UUID, active: Bool) {
        if active {
            activated(window)
        } else if !order.contains(window) {
            order.insert(window, at: 0)
        }
    }

    /// Makes `window` the one used last.
    public func activated(_ window: UUID) {
        order.removeAll { $0 == window }
        order.append(window)
    }

    /// Takes `window` off the list.
    ///
    /// Returns whether it was listed; closing one that is not listed does nothing.
    @discardableResult
    public func closed(_ window: UUID) -> Bool {
        guard order.contains(window) else { return false }
        order.removeAll { $0 == window }
        return true
    }
}

extension View {
    /// Reports this window's appearance, activation and close to `order`, as the window `id`.
    ///
    /// `onClose` runs after `order` has dropped the window, once per close. SwiftUI keeps the Settings window's view
    /// when the window closes, so there `readsWindowClose` reads the close from the window itself as well as from the
    /// view disappearing.
    public func tracksWindow(
        in order: WindowOrder, as id: UUID, readsWindowClose: Bool = false, onClose: @escaping () -> Void = {}
    ) -> some View {
        modifier(TracksWindow(order: order, id: id, readsWindowClose: readsWindowClose, onClose: onClose))
    }
}

private struct TracksWindow: ViewModifier {
    let order: WindowOrder
    let id: UUID
    let readsWindowClose: Bool
    let onClose: () -> Void
    @Environment(\.appearsActive) private var appearsActive

    func body(content: Content) -> some View {
        content
            .onAppear { order.appeared(id, active: appearsActive) }
            .onChange(of: appearsActive) { _, active in
                if active { order.activated(id) }
            }
            .onDisappear(perform: close)
            .background {
                if readsWindowClose { WindowCloseReader(action: close) }
            }
    }

    private func close() {
        if order.closed(id) { onClose() }
    }
}

/// Calls `action` when the window that holds this view closes.
private struct WindowCloseReader: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> CloseView { CloseView() }

    func updateNSView(_ view: CloseView, context: Context) { view.action = action }

    final class CloseView: NSView {
        var action: (() -> Void)?
        private var observer: (any NSObjectProtocol)?

        isolated deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard let window else { return }
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.action?() }
            }
        }
    }
}
