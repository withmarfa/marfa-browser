import Foundation
import Marfa

/// The words to show a person for a failure, which no package shows in the core's own message.
public enum ErrorWords {
    /// What a change made while its Marfa is closing says.
    public static var copyClosed: String { Words.errorCopyClosed.string }

    /// What a change made while the copy fills says.
    public static var copyUpdating: String { Words.errorCopyUpdating.string }

    /// What a call the person stopped says.
    public static var stopped: String { Words.errorStopped.string }

    /// The words for `error`: ours for the failures of the copy, the error's own where it words itself, else what the
    /// system says.
    public static func reason(for error: any Error) -> String {
        if case MarfaError.closed = error { return copyClosed }
        if case MarfaError.network = error { return Words.errorNetworkUnreachable.string }
        if case MarfaError.canceled = error { return stopped }
        if case MarfaError.hydrationIncomplete = error { return copyUpdating }
        if let error = error as? any LocalizedError, let text = error.errorDescription { return text }
        return error.localizedDescription
    }
}
