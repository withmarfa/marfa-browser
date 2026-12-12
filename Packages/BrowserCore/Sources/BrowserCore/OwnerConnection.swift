import Foundation

/// Where the app's connection to the Marfa stands, as a page of Your Marfa needs to know it.
public enum OwnerConnection: Hashable, Sendable {
    /// The Marfa is being opened.
    case opening
    /// No Marfa is open.
    case notConnected
    /// The Marfa ended the app's sign-in.
    case signedOut
    /// The Marfa is not answering. `lastAnswered` is when it last did, where that is known.
    case notAnswering(lastAnswered: Date?)
    /// The Marfa answers.
    case connected
}
