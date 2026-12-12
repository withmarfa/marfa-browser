import AppKit
import MarfaAPI

/// How a webhook's delivery ended, in the owner's words, and whether it is marked.
///
/// Colour means something needs the owner: a delivery that succeeded or was not sent is plain words; one that failed
/// takes the orange dot, and one still being tried the spinner of work under way.
struct DeliveryOutcome: Hashable, Sendable {
    enum Mark: Hashable, Sendable {
        /// It failed, and the owner may send it again.
        case needsYou
        /// Marfa is still trying it.
        case working
    }

    let words: String
    let mark: Mark?

    init(_ delivery: WebhookDelivery) {
        switch delivery.status {
        case .succeeded:
            words = Words.deliverySucceeded.string
            mark = nil
        case .failed:
            words = Words.deliveryFailed.string
            mark = .needsYou
        case .pending:
            words = delivery.attempt > 0 ? Words.deliveryTryingAgain.string : Words.deliverySending.string
            mark = .working
        case .canceled:
            words = Words.deliveryNotSent.string
            mark = nil
        case .other(let name):
            words = name
            mark = nil
        }
    }
}

/// Puts a secret on a pasteboard for the owner to paste once.
///
/// The markers ask clipboard managers not to show or keep it (nspasteboard.org).
@MainActor
enum SecretPasteboard {
    static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    static let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    static func copy(_ secret: String, to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.declareTypes([.string, concealed, transient], owner: nil)
        pasteboard.setString(secret, forType: .string)
        pasteboard.setData(Data(), forType: concealed)
        pasteboard.setData(Data(), forType: transient)
    }
}
