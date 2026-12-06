import AppKit
import BrowserCore
import SwiftUI

/// Saves the text of a window's editors before the window closes, and keeps the window open when some of it cannot be
/// kept.
///
/// SwiftUI owns the window's delegate, so the guard stands in front of it and passes every other call on. A window has
/// one guard, which the editors in it hold; it steps aside when the last of them lets it go.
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

    /// The guard of `window`, put in place when it has none.
    static func guarding(_ window: NSWindow, unsavedText: UnsavedText) -> EditorWindowGuard {
        if let existing = window.delegate as? EditorWindowGuard { return existing }
        return EditorWindowGuard(window: window, unsavedText: unsavedText)
    }

    init(
        window: NSWindow, unsavedText: UnsavedText,
        close: @escaping @MainActor (NSWindow) -> Void = { $0.performClose(nil) },
        tell: @escaping Tell = EditorWindowGuard.alert
    ) {
        self.window = window
        self.unsavedText = unsavedText
        self.close = close
        self.tell = tell
        previous = window.delegate
        super.init()
        window.delegate = self
    }

    isolated deinit {
        // The window's weak reference to a guard that is going away already reads as nil.
        if let window, window.delegate == nil || window.delegate === self { window.delegate = previous }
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
        guard previous?.windowShouldClose?(sender) != false else { return false }
        let registrations = editors.values.flatMap { $0() }
        guard !registrations.isEmpty else { return true }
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
