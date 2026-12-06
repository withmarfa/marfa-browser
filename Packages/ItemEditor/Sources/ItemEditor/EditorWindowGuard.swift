import AppKit
import BrowserCore
import SwiftUI

/// Saves the text of a window's editors before the window closes, and keeps the window open when some of it cannot be
/// kept.
///
/// SwiftUI owns the window's delegate (its window controller, which handles closing and restoration itself). SwiftUI's
/// `dismissalConfirmationDialog` shows a dialog on every close while its condition holds, and any action but cancel
/// lets the window close as soon as the action returns, so it cannot wait for a save or keep the window open when the
/// save fails. So the guard stands in front of that delegate, passes every other call on, and asks it whether the window
/// may close only once the text is kept. When SwiftUI sets a delegate again, the guard
/// steps in front of the new one. A window has one guard, which the editors in it hold; it steps aside when the last of
/// them lets it go.
@MainActor
final class EditorWindowGuard: NSObject, NSWindowDelegate {
    /// Tells the person why the window stayed open.
    typealias Tell = @MainActor (_ window: NSWindow, _ report: FlushReport) -> Void

    nonisolated(unsafe) private weak var previous: (any NSWindowDelegate)?
    private(set) weak var window: NSWindow?
    private let unsavedText: UnsavedText
    private let close: @MainActor (NSWindow) -> Void
    private let tell: Tell
    private var editors: [ObjectIdentifier: () -> [UnsavedText.Registration]] = [:]
    private var flushing: Task<Void, Never>?
    private var approved = false
    private var watch: NSKeyValueObservation?

    /// The guard of `window`, put in place when it has none.
    static func guarding(_ window: NSWindow, unsavedText: UnsavedText) -> EditorWindowGuard {
        if let existing = window.delegate as? EditorWindowGuard { return existing }
        return EditorWindowGuard(window: window, unsavedText: unsavedText)
    }

    init(
        window: NSWindow, unsavedText: UnsavedText,
        close: @escaping @MainActor (NSWindow) -> Void = EditorWindowGuard.closeKept,
        tell: @escaping Tell = EditorWindowGuard.alert
    ) {
        self.window = window
        self.unsavedText = unsavedText
        self.close = close
        self.tell = tell
        previous = window.delegate
        super.init()
        window.delegate = self
        watch = window.observe(\.delegate) { [weak self] window, _ in
            MainActor.assumeIsolated { self?.delegateChanged(in: window) }
        }
    }

    isolated deinit {
        watch?.invalidate()
        // The window's weak reference to a guard that is going away already reads as nil.
        if let window, window.delegate == nil || window.delegate === self { window.delegate = previous }
    }

    /// Steps in front of a delegate set after the guard.
    private func delegateChanged(in window: NSWindow) {
        guard let delegate = window.delegate, delegate !== self else { return }
        previous = delegate
        window.delegate = self
    }

    /// Saves the text of `session` before the window closes.
    func add(_ session: EditorSession) {
        editors[ObjectIdentifier(session)] = { [weak session] in session?.registrations ?? [] }
    }

    func remove(_ session: EditorSession) {
        editors[ObjectIdentifier(session)] = nil
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if approved { return previous?.windowShouldClose?(sender) != false }
        // A window does not close under a sheet, and the sheet may be the guard's own report.
        guard sender.attachedSheet == nil else { return false }
        let registrations = editors.values.flatMap { $0() }
        guard !registrations.isEmpty else { return previous?.windowShouldClose?(sender) != false }
        guard flushing == nil else { return false }
        flushing = Task { [weak self, weak sender] in
            guard let self else { return }
            let report = await unsavedText.flush(registrations)
            flushing = nil
            guard let sender else { return }
            guard report.canProceed else {
                tell(sender, report)
                return
            }
            approved = true
            close(sender)
            approved = false
        }
        return false
    }

    /// Waits for a flush the guard started, for tests.
    func settle() async {
        await flushing?.value
    }

    nonisolated override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || previous?.responds(to: selector) == true
    }

    nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
        previous?.responds(to: selector) == true ? previous : super.forwardingTarget(for: selector)
    }

    /// Closes `window` once its text is kept, as the person asked.
    ///
    /// A window with no close button closes only when asked in code, so the guard asks its delegate and closes it.
    private static func closeKept(_ window: NSWindow) {
        guard window.styleMask.contains(.closable) else {
            if window.delegate?.windowShouldClose?(window) != false { window.close() }
            return
        }
        window.performClose(nil)
    }

    private static func alert(_ window: NSWindow, _ report: FlushReport) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "Your Text Isn’t Saved Yet", bundle: .module)
        let reasons = report.failures.map { "\($0.name): \($0.reason)" }.joined(separator: "\n")
        alert.informativeText = reasons + "\n\n" + String(localized: "The window stays open.", bundle: .module)
        alert.beginSheetModal(for: window)
    }
}

/// Tells its owner which window it is in, whenever that changes.
struct WindowReader: NSViewRepresentable {
    let changed: @MainActor (NSWindow?) -> Void

    func makeNSView(context: Context) -> Reader {
        let view = Reader()
        view.changed = changed
        return view
    }

    func updateNSView(_ view: Reader, context: Context) {
        view.changed = changed
        changed(view.window)
    }

    final class Reader: NSView {
        var changed: (@MainActor (NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            changed?(window)
        }
    }
}
