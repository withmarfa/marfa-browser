import BrowserCore
import Foundation

/// Runs one sign-out at a time, and lets a quit or a disconnect save the text fields while one runs.
///
/// While a sign-out runs, its driver refuses every save but those its own flush makes. So before a quit or a disconnect
/// saves the text fields, ``flush(_:reportShown:)`` answers the open question Stay Signed In, and every question asked
/// after it, and waits for the sign-out to return, for no longer than `patience`. Then the copy takes the saves again,
/// and a save it still refuses comes back held, which the quit's report offers to quit anyway.
@MainActor
public final class SignOutRunner {
    private let prompt: SignOutPrompt
    private var running: Task<SignOutResult, Never>?
    /// Whether a quit or a disconnect has said to stay signed in, so a question asked again is not shown.
    private var staying = false
    private let patience: Duration

    /// - Parameters:
    ///   - prompt: Shows the sign-out's question and takes the person's answer.
    ///   - patience: How long ``flush(_:reportShown:)`` waits for a running sign-out to return.
    public init(prompt: SignOutPrompt, patience: Duration = UnsavedText.patience) {
        self.prompt = prompt
        self.patience = patience
    }

    /// Whether a sign-out is running.
    public var isRunning: Bool { running != nil }

    /// Signs `connection` out, asking through the prompt, and tells the person through it when they stay signed in for
    /// a reason they did not choose (titled Not Signed Out), or when they sign out and something stays behind: changes
    /// on this Mac, a discarded new item on their Marfa, or a sign-in the Marfa did not confirm ending (titled Signed
    /// Out).
    ///
    /// - Returns: How the sign-out ended, or `nil` when one was already running and this did nothing.
    public func signOut(_ connection: Connection, flushing text: UnsavedText) async -> SignOutResult? {
        guard running == nil else { return nil }
        staying = false
        let prompt = prompt
        let task = Task { @MainActor [weak self] in
            await connection.signOut(flushing: text) { question in
                if self?.staying == true { return .stay }
                return await prompt.ask(question)
            }
        }
        running = task
        let result = await task.value
        running = nil
        staying = false
        prompt.finished(result)
        return result
    }

    /// Stays signed in if a sign-out is running, waits for it to return or for `patience` to pass, then asks every text
    /// field to save.
    ///
    /// A sign-out can run a long time, such as sending a long queue or ending the sign-in at the Marfa. It goes on
    /// running when the wait ends.
    ///
    /// - Parameter reportShown: Whether the caller shows the person the report, as
    ///   ``UnsavedText/flushAll(reportShown:)`` takes it.
    public func flush(_ text: UnsavedText, reportShown: Bool) async -> FlushReport {
        if let running {
            staying = true
            prompt.answer(.stay)
            _ = await TaskWait.value(of: running, within: patience)
        }
        return await text.flushAll(reportShown: reportShown)
    }
}
