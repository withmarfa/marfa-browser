import BrowserCore
import SwiftUI
import WebKit

/// The page's web view, which takes no keyboard, click or drop once it is locked.
final class EditorWebKitView: WKWebView, TypingSurface {
    private(set) var locked = false
    /// The text's own history, which the controller sets.
    var history: @MainActor () -> TypingHistory? = { nil }

    var typingHistory: TypingHistory? { history() }

    /// Takes the page out of the person's reach while the editor saves before it goes.
    func lock() {
        locked = true
        if let window, let responder = window.firstResponder as? NSView,
            responder === self || responder.isDescendant(of: self)
        {
            window.makeFirstResponder(nil)
        }
        unregisterDraggedTypes()
    }

    override var acceptsFirstResponder: Bool { !locked && super.acceptsFirstResponder }

    override func becomeFirstResponder() -> Bool { !locked && super.becomeFirstResponder() }

    override func hitTest(_ point: NSPoint) -> NSView? { locked ? nil : super.hitTest(point) }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        !locked && super.performKeyEquivalent(with: event)
    }

    // MARK: The right-click menu

    /// The menu's items that turn on what changes typed words, which the editor keeps off (`keepTypedWordsAsTyped`).
    ///
    /// WebKit names its items with these identifiers, and has none for Correct Spelling Automatically, which is found
    /// by its action.
    private static let wordChangingIdentifiers: Set<String> = [
        "WKMenuItemIdentifierSubstitutionsMenu", "WKMenuItemIdentifierSmartQuotes",
        "WKMenuItemIdentifierSmartDashes", "WKMenuItemIdentifierTextReplacement",
    ]
    private static let wordChangingActions: Set<Selector> = [
        #selector(NSTextView.toggleAutomaticSpellingCorrection(_:)),
        #selector(NSTextView.toggleAutomaticQuoteSubstitution(_:)),
        #selector(NSTextView.toggleAutomaticDashSubstitution(_:)),
        #selector(NSTextView.toggleAutomaticTextReplacement(_:)),
    ]

    /// Takes out of `menu`, and the menus inside it, the items that turn text replacement, automatic spelling
    /// correction and smart quotes and dashes back on for this editor.
    static func removeWordChangingItems(from menu: NSMenu) {
        for item in menu.items.reversed() {
            if item.identifier.map({ wordChangingIdentifiers.contains($0.rawValue) }) == true
                || item.action.map(wordChangingActions.contains) == true
            {
                menu.removeItem(item)
            } else if let submenu = item.submenu {
                removeWordChangingItems(from: submenu)
            }
        }
    }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        Self.removeWordChangingItems(from: menu)
        super.willOpenMenu(menu, with: event)
    }

    // MARK: Files dropped on the text

    /// What a drop of files does.
    enum FileDrop: Equatable {
        /// The pictures go into the text where they are dropped.
        case pictures
        /// The files go to the window's Add Files.
        case addFiles
        case refused
    }

    /// Whether pictures dropped now could go in the text.
    var takesPictures: @MainActor () -> Bool = { false }
    /// Puts dropped pictures into the text, at a point in the page's view.
    var dropPictures: @MainActor ([URL], CGPoint) -> Void = { _, _ in }
    /// What a drop of other files does, or `nil` when the window takes none.
    var addFiles: DroppedFilesAction?
    /// What the drag over the view now does, or `nil` for a drag that carries no files, which WebKit takes.
    private var fileDrop: FileDrop?

    /// What a drop of `files` does: pictures go into the text when it takes them, and any other drop of files goes to
    /// Add Files.
    func fileDrop(for files: [URL]) -> FileDrop {
        if takesPictures(), files.allSatisfy({ EditorPictures.mimeType(of: $0) != nil }) { return .pictures }
        return addFiles == nil ? .refused : .addFiles
    }

    private static func files(on pasteboard: NSPasteboard) -> [URL] {
        pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        let files = Self.files(on: sender.draggingPasteboard)
        guard !files.isEmpty else {
            fileDrop = nil
            return super.draggingEntered(sender)
        }
        fileDrop = fileDrop(for: files)
        return fileDrop == .refused ? [] : .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard let fileDrop else { return super.draggingUpdated(sender) }
        return fileDrop == .refused ? [] : .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        guard fileDrop != nil else { return super.draggingExited(sender) }
        fileDrop = nil
    }

    override func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard let fileDrop else { return super.prepareForDragOperation(sender) }
        return fileDrop != .refused
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard let fileDrop else { return super.performDragOperation(sender) }
        let files = Self.files(on: sender.draggingPasteboard)
        switch fileDrop {
        case .pictures:
            // The page counts its points from its top left.
            let point = convert(sender.draggingLocation, from: nil)
            dropPictures(files, CGPoint(x: point.x, y: isFlipped ? point.y : bounds.height - point.y))
            return true
        case .addFiles:
            return addFiles?(files) ?? false
        case .refused:
            return false
        }
    }

    override func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {
        guard fileDrop != nil else { return super.concludeDragOperation(sender) }
        fileDrop = nil
    }

    // MARK: The pointer over what floats on the text

    /// Whether another view of the window is in front of the web view at `point`, in the window's coordinates.
    ///
    /// The formatting bar, a notice and the floating panel are drawn over the text.
    func isCovered(at point: NSPoint) -> Bool {
        guard window?.contentView != nil else { return false }
        guard let front = frontView(at: point) else { return true }
        return !(front === self || front.isDescendant(of: self))
    }

    /// The view of the window that a click at `point` would reach.
    private func frontView(at point: NSPoint) -> NSView? {
        guard let content = window?.contentView else { return nil }
        return content.hitTest(content.superview?.convert(point, from: nil) ?? point)
    }

    /// Keeps a move over a part that floats on the text from WebKit.
    ///
    /// A tracking area takes every move inside it, whatever is drawn in front, and WebKit sets the pointer for the
    /// text under it on each one, so the I-beam would show over a button that floats on the text.
    override func mouseMoved(with event: NSEvent) {
        guard isCovered(at: event.locationInWindow) else { return super.mouseMoved(with: event) }
        restoreArrow(at: event.locationInWindow)
    }

    override func mouseEntered(with event: NSEvent) {
        guard isCovered(at: event.locationInWindow) else { return super.mouseEntered(with: event) }
        restoreArrow(at: event.locationInWindow)
    }

    /// Puts the arrow back over a part that draws no pointer of its own.
    ///
    /// WebKit answers the last move it was given after the pointer has gone on, so its I-beam can arrive late. An
    /// AppKit control in front, such as a text field in the panel, keeps the pointer it sets.
    private func restoreArrow(at point: NSPoint) {
        let front = frontView(at: point)
        if front is NSControl || front is NSText { return }
        if NSCursor.current !== NSCursor.arrow { NSCursor.arrow.set() }
    }
}

/// Shows the controller's web view.
struct EditorWebView: NSViewRepresentable {
    let controller: EditorPageController

    func makeNSView(context: Context) -> NSView {
        controller.webView.addFiles = context.environment.addDroppedFiles
        return controller.webView
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        controller.webView.addFiles = context.environment.addDroppedFiles
    }
}
