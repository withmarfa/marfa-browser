import AppKit
import BrowserCore
import BrowserDesign
import MarfaConnection

/// The alerts a sign-out shows when no window is open to show its question or notice in.
enum SignOutAlerts {
    static let standalone = SignOutPrompt.Standalone(ask: ask, tell: tell, end: { asking?.end(with: .stop) })

    /// The alert of the question on screen, which a quit ends with Stay Signed In.
    @MainActor private static var asking: StandaloneAlert.Handle?

    /// Asks `question` in an alert of its own, with a button for each choice in the order the question gives.
    @MainActor static func ask(_ question: SignOutQuestion) async -> UnsentChoice {
        let alert = NSAlert()
        alert.messageText = question.title
        alert.informativeText = question.message
        for choice in question.choices {
            let button = alert.addButton(withTitle: question.title(of: choice))
            if choice == .stay { button.keyEquivalent = "\u{1b}" }
            if choice == .discard { button.hasDestructiveAction = true }
        }
        let handle = StandaloneAlert.Handle()
        asking = handle
        let answer = await StandaloneAlert.show(alert, handle: handle)
        if asking === handle { asking = nil }
        let index = answer.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
        return question.choices.indices.contains(index) ? question.choices[index] : .stay
    }

    /// Shows `notice` in an alert of its own, and goes on: nothing waits for it to be read.
    static func tell(_ notice: SignOutPrompt.Notice) {
        let alert = NSAlert()
        alert.messageText = notice.title
        alert.informativeText = notice.message
        alert.addButton(withTitle: BrowserCore.Words.actionOK.string)
        Task { _ = await StandaloneAlert.show(alert) }
    }
}
