import BrowserDesign
import Foundation
import SwiftUI

/// How a list lays out its rows, which says where each arrow goes.
struct ListGrid: Equatable {
    /// How many items sit in a line: 1 for a list.
    let columns: Int

    static let list = ListGrid(columns: 1)
    static let gallery = ListGrid(columns: PartSize.galleryColumns)
}

/// Where a key moves the selection to.
enum ListMove: Equatable {
    /// By this many items in the order of the list: 1 for Right, and a line's worth for Down.
    case by(Int)
    case first
    case last
    /// By this many lines as the gallery draws them, where each day starts a line: down when positive.
    case rows(Int)
    /// By this many pages.
    case page(Int)

    /// The item this move reaches from `current`, or `current` when the selection stays where it is.
    ///
    /// With nothing selected, a move forward reaches the first item and a move back the last.
    /// - Parameters:
    ///   - current: The item the selection ends at, or `nil` for none.
    ///   - count: How many items the list holds, at least 1.
    ///   - grid: How the items sit in lines.
    ///   - page: How many items a page moves.
    func target(from current: Int?, count: Int, grid: ListGrid, page: Int) -> Int {
        let last = count - 1
        guard let current else {
            switch self {
            case .first: return 0
            case .last: return last
            case .by(let delta): return delta >= 0 ? 0 : last
            case .rows(let rows): return rows >= 0 ? 0 : last
            case .page(let pages): return pages >= 0 ? 0 : last
            }
        }
        switch self {
        case .first: return 0
        case .last: return last
        case .page(let pages): return min(max(current + pages * page, 0), last)
        // The rows are the ones the gallery draws, which only the page model knows.
        case .rows: return current
        case .by(let delta):
            let reached = current + delta
            if (0...last).contains(reached) { return reached }
            // A step past the last line still reaches a last line that is short; one past either end stays.
            let lastLine = last / grid.columns
            return delta > 0 && current / grid.columns < lastLine ? last : current
        }
    }
}

/// What a key does in a list.
enum ListKeyAction: Equatable {
    case move(ListMove, extending: Bool)
    case open
    case quickLook
    case clearSelection
    case delete
    /// Option-Command-Delete, which puts back what is in the Bin.
    case restore
    /// Letters typed to select the row that starts with them.
    case type(String)
    /// The key is the list's, and held down: it acts once for each press, so the repeat does nothing.
    case nothing
}

extension KeyEquivalent {
    /// The Delete key as the Mac sends it: U+007F, from key code 51.
    ///
    /// Neither `delete` (U+0008) nor `deleteForward` (U+F728) is that character, so a key press from the Mac's own
    /// Delete matches only this one. A menu takes `delete` for the same key.
    static let macDelete = KeyEquivalent("\u{7F}")
}

/// The keys a list answers.
@MainActor
enum ListKeys {
    /// What `key` does in a list laid out as `grid`, or `nil` when the list does not use it.
    ///
    /// Only the arrows and the page keys repeat while held. Every other key acts once for each press, so a held Delete
    /// deletes once. Delete moves to the Bin, with or without Command, and Option-Command-Delete puts back. Otherwise
    /// Option changes nothing: the HIG gives Option-Up and Option-Down no meaning in a table, and gives Option
    /// "less-common commands", so they move as the plain arrows do. Command and Control belong to the menus and the
    /// system, and VoiceOver's own keys are Control and Option together.
    ///
    /// - Parameters:
    ///   - characters: What the key types, for the letters a person types to jump to a row.
    ///   - isTyping: Whether letters were typed a moment ago, when Space joins them.
    static func action(
        for key: KeyEquivalent, characters: String = "", modifiers: EventModifiers = [], isRepeat: Bool,
        grid: ListGrid = .list, isTyping: Bool = false
    ) -> ListKeyAction? {
        let shift = modifiers.contains(.shift)
        let claimed = !modifiers.contains(.command) && !modifiers.contains(.control)
        let columns = grid.columns
        let once: ListKeyAction
        switch key {
        case .upArrow where claimed: return .move(columns > 1 ? .rows(-1) : .by(-1), extending: shift)
        case .downArrow where claimed: return .move(columns > 1 ? .rows(1) : .by(1), extending: shift)
        case .leftArrow where columns > 1 && claimed: return .move(.by(-1), extending: shift)
        case .rightArrow where columns > 1 && claimed: return .move(.by(1), extending: shift)
        case .home where claimed: return .move(.first, extending: shift)
        case .end where claimed: return .move(.last, extending: shift)
        case .pageUp where claimed: return .move(.page(-1), extending: shift)
        case .pageDown where claimed: return .move(.page(1), extending: shift)
        case .return: once = .open
        case .space: once = isTyping && claimed ? .type(" ") : .quickLook
        case .escape: once = .clearSelection
        case .delete, .deleteForward, .macDelete:
            once = modifiers.isSuperset(of: [.command, .option]) ? .restore : .delete
        default:
            guard claimed, Self.isTypable(characters) else { return nil }
            once = .type(characters)
        }
        if case .type = once { return once }
        return isRepeat ? .nothing : once
    }

    /// Whether `characters` are letters, digits or marks a person types to find a row, and not a control or a key of
    /// the function row.
    static func isTypable(_ characters: String) -> Bool {
        !characters.isEmpty
            && characters.unicodeScalars.allSatisfy {
                !CharacterSet.controlCharacters.contains($0) && !(0xF700...0xF8FF).contains($0.value)
            }
    }

    /// Acts on the key and returns whether the list uses it.
    static func handle(_ press: KeyPress, model: ShellModel, grid: ListGrid) -> Bool {
        let action = action(
            for: press.key, characters: press.characters, modifiers: press.modifiers,
            isRepeat: press.phase == .repeat, grid: grid, isTyping: model.page.isTypingToSelect)
        guard let action else { return false }
        act(action, model: model, grid: grid)
        return true
    }

    /// Does what `action` does in the list, and has the list bring the row the selection moved to into view.
    static func act(_ action: ListKeyAction, model: ShellModel, grid: ListGrid) {
        let moved: Int?
        switch action {
        case .move(let move, let extending): moved = model.page.moveSelection(move, extending: extending, grid: grid)
        case .type(let characters): moved = model.page.typeToSelect(characters)
        case .open:
            model.perform(.openItem)
            return
        case .quickLook:
            model.toggleQuickLook()
            return
        case .clearSelection:
            model.page.selection.clear(keepingPlace: true)
            return
        case .delete:
            model.perform(.moveToBin)
            return
        case .restore:
            model.perform(.restore)
            return
        case .nothing: return
        }
        if let moved { model.page.reveal(moved) }
    }
}

/// The letters a person types to select a row, kept for about a second.
struct TypedPrefix: Equatable {
    /// How long a pause ends the letters typed so far.
    static let patience: TimeInterval = 1

    private(set) var text = ""
    private var last: Date?

    /// Whether letters were typed within the last second.
    func isActive(at now: Date) -> Bool {
        guard let last, !text.isEmpty else { return false }
        return now.timeIntervalSince(last) < Self.patience
    }

    /// Adds `characters` to what was typed, or starts afresh after a pause, and returns the text to look for.
    mutating func add(_ characters: String, at now: Date) -> String {
        if !isActive(at: now) { text = "" }
        text += characters
        last = now
        return text
    }

    mutating func reset() {
        text = ""
        last = nil
    }
}
