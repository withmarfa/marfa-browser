import AppKit
import BrowserCore

/// What this window's keyboard was doing as the palette or Quick Add opened, so it can be given back as they close.
struct KeyboardHolding {
    /// The window these views are in, which the window's view sets.
    var window: (@MainActor () -> NSWindow?)?
    /// What held the keyboard as the palette or Quick Add opened.
    private(set) weak var before: NSResponder?
    private var start: Start?

    /// Where the window was as the palette or Quick Add opened.
    // periphery:ignore - Equality compares each field, which tells SwiftUI when to run again.
    struct Start: Equatable {
        var place: Place
        var itemID: String?
        var newItemID: UUID?
    }

    @MainActor mutating func opened(at start: Start) {
        guard self.start == nil else { return }
        self.start = start
        let responder = window?()?.firstResponder
        // A text field's keyboard is its field editor, which goes when editing ends, so the field is what is kept.
        if let editor = responder as? NSTextView, editor.isFieldEditor, let field = editor.delegate as? NSResponder {
            before = field
        } else {
            before = responder
        }
    }

    /// Ends the note of the opening, and returns where the window was and what held the keyboard.
    mutating func closed() -> (start: Start, before: NSResponder?)? {
        guard let start else { return nil }
        defer {
            self.start = nil
            before = nil
        }
        return (start, before)
    }
}

extension ShellModel {
    /// What makes a list on screen look again at taking the keyboard.
    var listFocusCue: ListFocusCue { ListFocusCue(returns: listKeyboardReturns, isHidden: placeIsHidden) }

    /// Whether the palette or Quick Add shows.
    var overlayIsOpen: Bool { paletteHost.palette.isShown || quickAddHost.quickAdd != nil }

    /// Notes what holds the keyboard as the palette or Quick Add opens.
    func noteKeyboardBeforeOverlay() {
        keyboard.opened(at: placeNow)
    }

    private var placeNow: KeyboardHolding.Start {
        .init(place: place, itemID: navigation.openItemID, newItemID: sheets.newItem?.id)
    }

    /// Gives the keyboard back as the palette or Quick Add closes, unless the close moved the window to another place,
    /// item or sheet.
    ///
    /// What held it before gets it again when that was a field or the editor, which a list never takes it from, and
    /// otherwise the list takes it.
    func overlayClosed() {
        guard let noted = keyboard.closed(), noted.start == placeNow, !hasSheetOpen, let window = keyboard.window?()
        else { return }
        let before = noted.before
        if ListFocus.mayTake(from: before, in: window) {
            // The field that held the keyboard may still be fading out, so it lets go first.
            window.makeFirstResponder(window.contentView)
            listKeyboardReturns += 1
        } else if let before, (before as? NSView)?.window === window {
            window.makeFirstResponder(before)
        }
    }

    private var hasSheetOpen: Bool {
        sheets.hasSheetOpen || deletes.confirmation != nil
    }
}
