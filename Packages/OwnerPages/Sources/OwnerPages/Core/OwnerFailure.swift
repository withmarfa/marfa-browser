import Foundation
import Marfa
import MarfaAPI

/// Why a call of the owner's pages did not do what was asked, in terms a page can act on.
///
/// Every case says what happened in plain words through ``message``, and none carries a secret or the owner's text.
public enum OwnerFailure: Error, Hashable, Sendable {
    /// The Marfa could not be reached, so nothing was sent or the answer did not come back.
    case offline
    /// The sign-in ended. The owner signs in again.
    case signedOut
    /// The credential lacks a permission, which the Marfa names where it does.
    case notPermitted(String?)
    /// The Marfa refused for want of an access scope that signing in again does not give: one no owner sign-in holds, or
    /// a permission the sign-in holds already, as when a narrowing would give a key more than it holds.
    case notCuredBySignIn(String)
    /// What the call named is gone, such as a key revoked somewhere else.
    case notFound
    /// What the page read has changed since. `version` and `revision` are the current ones where the Marfa says them.
    case changed(version: Int?, revision: String?)
    /// Another Marfa answers at the address. Nothing was sent to it.
    case instanceChanged
    /// The owner closed, declined or did not pass the sign-in that confirms it is them.
    case notConfirmed
    /// The Marfa wants the owner to confirm it is them before it does this: they signed in longer ago than it allows.
    ///
    /// The page has the owner confirm with ``OwnerContext/confirmItsYou(maxAgeSeconds:)`` and then does it again.
    case confirmationNeeded
    /// The call can only be made from an app the owner signed in to, not from a key.
    case appSignInRequired
    /// The Marfa refused for a reason the page can word.
    case refused(OwnerRefusal)
    /// The Marfa refused the values sent, in its own words.
    case rejected(String)
    /// Something else went wrong.
    case failed(String)

    public init(_ error: MarfaError) {
        if let refusal = error.ownerRefusal {
            switch refusal {
            case .changedSinceRead(let version): self = .changed(version: version, revision: error.currentRevision)
            default: self = .refused(refusal)
            }
            return
        }
        if case .mappingStale(let version)? = error.connectorRefusal {
            self = .changed(version: version, revision: nil)
        } else if error.isOffline {
            self = .offline
        } else if error.isKeyRefusal {
            self = .signedOut
        } else {
            switch error {
            case .forbidden("access_denied", _, _):
                self = .notConfirmed
            case .forbidden(_, _, let server):
                self = .notPermitted(server?.details?.object?["required_scope"]?.string)
            case .notFound:
                self = .notFound
            case .versionConflict:
                self = .changed(version: error.currentVersion, revision: error.currentRevision)
            case .instanceChanged:
                self = .instanceChanged
            case .confirmationRequired:
                self = .confirmationNeeded
            case .canceled:
                self = .notConfirmed
            case .appSignInRequired:
                self = .appSignInRequired
            case .validation(_, let message, _, _):
                self = .rejected(message)
            default:
                self = .failed(error.fixedText.sentence)
            }
        }
    }

    /// Whether the Marfa answered that what the page read has changed.
    public var isConflict: Bool {
        if case .changed = self { true } else { false }
    }

    /// The version of the changed row, where the Marfa named it.
    public var currentVersion: Int? {
        if case .changed(let version, _) = self { version } else { nil }
    }

    /// The revision of the changed type, where the Marfa named it.
    public var currentRevision: String? {
        if case .changed(_, let revision) = self { revision } else { nil }
    }

    /// Whether the owner can sign in again to fix this: a missing permission, or an app sign-in a key cannot give.
    public var offersSignIn: Bool {
        switch self {
        case .notPermitted, .signedOut, .appSignInRequired: true
        default: false
        }
    }

    /// Whether the owner can confirm it is them to do this, and then try again.
    public var offersConfirmation: Bool {
        switch self {
        case .confirmationNeeded, .notConfirmed: true
        default: false
        }
    }

    /// Whether what the call named no longer exists, so a page that lists it takes it off the list.
    public var isGone: Bool {
        switch self {
        case .notFound: true
        case .refused(let refusal):
            switch refusal {
            case .signInNotFound, .passkeyNotFound, .keyNotFound, .grantNotFound, .webhookNotFound, .deliveryNotFound,
                .backupNotFound, .endpointNotFound, .edgeTypeNotFound:
                true
            default: false
            }
        default: false
        }
    }

    /// Whether asking again with nothing changed may work.
    public var offersTryAgain: Bool {
        switch self {
        case .offline, .instanceChanged, .failed: true
        default: false
        }
    }

    /// What the owner reads: what did not happen and why, with the way forward.
    public var message: String { message(keepingDraft: false) }

    /// As ``message``, saying that the owner's changes are kept where the page holds them.
    ///
    /// A page that holds nothing the owner typed uses ``message``, which promises no more than that nothing was overwritten.
    public func message(keepingDraft: Bool) -> String {
        switch self {
        case .offline:
            String(localized: "This needs a connection to your Marfa. Nothing was changed.", bundle: .module)
        case .signedOut:
            String(localized: "Your Marfa ended this sign-in. Sign in again to go on.", bundle: .module)
        case .notPermitted(let scope): Self.permissionLine(scope)
        case .notCuredBySignIn(let scope):
            String(
                localized: "Your Marfa refused this: it needs “\(scope)”, which signing in again doesn’t give.",
                bundle: .module)
        case .notFound:
            String(localized: "It was removed somewhere else.", bundle: .module)
        case .changed:
            keepingDraft
                ? String(
                    localized: "It changed somewhere else. Your changes are kept here, and nothing was overwritten.",
                    bundle: .module)
                : String(
                    localized: "It changed somewhere else, so this was not done. Nothing was overwritten.",
                    bundle: .module)
        case .instanceChanged:
            String(localized: "A different Marfa answers at this address. Nothing was changed.", bundle: .module)
        case .notConfirmed:
            String(localized: "Nothing was changed: the sign-in wasn’t confirmed.", bundle: .module)
        case .confirmationNeeded:
            String(localized: "Confirm it’s you to do this. Nothing was changed.", bundle: .module)
        case .appSignInRequired:
            String(
                localized: "This needs the app you signed in with, not a key. Sign in again to do it.", bundle: .module)
        case .refused(let refusal): Self.line(for: refusal)
        case .rejected(let words), .failed(let words): words
        }
    }

    /// One line naming what the credential isn't allowed to do.
    static func permissionLine(_ scope: String?) -> String {
        guard let scope else { return String(localized: "You haven’t allowed this yet.", bundle: .module) }
        guard let permission = InstancePermission(rawValue: scope) else {
            return String(localized: "You haven’t allowed this yet: it needs “\(scope)”.", bundle: .module)
        }
        return String(localized: "You haven’t allowed \(OwnerWords.allowedTo(permission)).", bundle: .module)
    }

    private static func line(for refusal: OwnerRefusal) -> String {
        switch refusal {
        case .restoreRunning:
            String(localized: "A restore is running. Try again when it has finished.", bundle: .module)
        case .writeContention:
            String(localized: "Your Marfa is busy with another change. Try again in a moment.", bundle: .module)
        case .storeUnavailable:
            String(localized: "The place files are kept can’t be reached right now.", bundle: .module)
        case .changedDuringCall, .changedSinceRead:
            String(localized: "It changed while this was happening. Read it again and then retry.", bundle: .module)
        case .updateNotReady:
            String(localized: "The update isn’t ready to install yet.", bundle: .module)
        case .updateUnavailable:
            String(localized: "There is no update to install.", bundle: .module)
        case .housekeepingJobNotFound:
            String(localized: "Your Marfa doesn’t know that job.", bundle: .module)
        case .housekeepingJobRunning:
            String(localized: "That job is already running.", bundle: .module)
        case .noBackupDestination:
            String(localized: "Choose where backups go first.", bundle: .module)
        case .backupNotFound:
            String(localized: "That backup is no longer there.", bundle: .module)
        case .backupFilesMissing, .backupPartsMissing:
            String(
                localized: "Some of what this backup needs is missing, so it can’t be restored whole.", bundle: .module)
        case .entryUnrestorable:
            String(localized: "Part of this backup can’t be read.", bundle: .module)
        case .enforcementUnreadable:
            String(localized: "The write rules couldn’t be read. Nothing was changed.", bundle: .module)
        case .linkTaken:
            String(localized: "Another link already uses that name.", bundle: .module)
        case .sourceHeld, .keySourceTaken:
            String(localized: "Another key or plugin already holds that source.", bundle: .module)
        case .blobNotFound, .blobCopyNotFound:
            String(localized: "That file is no longer stored there.", bundle: .module)
        case .copiesBelowMinimum:
            String(localized: "This would leave fewer copies of a file than the minimum.", bundle: .module)
        case .copyHeldByBackup:
            String(localized: "A backup holds this copy, so it can’t be removed.", bundle: .module)
        case .signInAddressChangeUnconfirmed:
            String(localized: "Check what this change does, then confirm it.", bundle: .module)
        case .signInAddressCheckFailed:
            String(localized: "The new address couldn’t be checked. Nothing was changed.", bundle: .module)
        case .cloudLinkExists:
            String(localized: "This Marfa is already linked to Marfa Cloud.", bundle: .module)
        case .cloudUnavailable:
            String(localized: "Marfa Cloud isn’t answering right now.", bundle: .module)
        case .noPublicListener:
            String(localized: "This Marfa has no public address to link.", bundle: .module)
        case .bulkJobNotFound:
            String(localized: "That job is no longer there.", bundle: .module)
        case .purgeNotConfirmed:
            String(localized: "Deleting for good needs your confirmation.", bundle: .module)
        case .bulkCapExceeded(let cap):
            cap.map { String(localized: "That is more than \($0) at once. Choose fewer.", bundle: .module) }
                ?? String(localized: "That is more than can be done at once. Choose fewer.", bundle: .module)
        case .idempotencyKeyReused:
            String(localized: "That was already sent. Try again.", bundle: .module)
        case .signInNotFound, .passkeyNotFound, .keyNotFound, .grantNotFound, .appVendorNotFound, .webhookNotFound,
            .edgeTypeNotFound, .endpointNotFound, .deliveryNotFound:
            String(localized: "It was removed somewhere else.", bundle: .module)
        case .edgeTypeInUse, .typeInUse:
            String(localized: "Items still use it, so it can’t be deleted.", bundle: .module)
        case .typeHasSubtypes:
            String(localized: "Other types are built on it, so it can’t be deleted.", bundle: .module)
        case .invalidTransition:
            String(localized: "It can’t move from its present state to that one.", bundle: .module)
        case .privateAddressRefused:
            String(
                localized: "That points at a private address. Allow private addresses first if you mean it.",
                bundle: .module)
        case .webhookCap(let cap):
            cap.map { String(localized: "A Marfa holds at most \($0) webhooks.", bundle: .module) }
                ?? String(localized: "This Marfa holds as many webhooks as it can.", bundle: .module)
        case .redeliveryRefused(let reason): Self.line(for: reason)
        @unknown default:
            String(localized: "Your Marfa refused this.", bundle: .module)
        }
    }

    private static func line(for reason: WebhookRedeliveryReason) -> String {
        switch reason {
        case .webhookInactive: String(localized: "Turn on sending to send this delivery again.", bundle: .module)
        case .credentialUnavailable:
            String(
                localized:
                    "The key or app that made this webhook no longer has access. Make a new webhook for future deliveries.",
                bundle: .module)
        case .deliveryNotFailed: String(localized: "Only failed deliveries can be sent again.", bundle: .module)
        case .deliveryExpired: String(localized: "This delivery expired and can’t be sent again.", bundle: .module)
        default: String(localized: "This delivery can’t be sent again.", bundle: .module)
        }
    }
}
