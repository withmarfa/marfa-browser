import AppKit
import MarfaConnection

/// The alerts a sign-out shows when no window is open to show its question or notice in.
enum SignOutAlerts {
    static let standalone = SignOutPrompt.Standalone(ask: ask, tell: tell)

    /// Asks `question` in an alert of its own, with a button for each choice in the order the question gives.
    static func ask(_ question: SignOutQuestion) async -> UnsentChoice {
        let alert = NSAlert()
        alert.messageText = question.title
        alert.informativeText = question.message
        for choice in question.choices {
            let button = alert.addButton(withTitle: question.title(of: choice))
            if choice == .stay { button.keyEquivalent = "\u{1b}" }
            if choice == .discard { button.hasDestructiveAction = true }
        }
        let index = alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return question.choices.indices.contains(index) ? question.choices[index] : .stay
    }

    /// Shows `notice` in an alert of its own.
    static func tell(_ notice: SignOutPrompt.Notice) {
        let alert = NSAlert()
        alert.messageText = notice.title
        alert.informativeText = notice.message
        alert.addButton(withTitle: "OK")
        _ = alert.runModal()
    }
}
