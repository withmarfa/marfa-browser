import Foundation
import Marfa
import MarfaAPI

/// Why a call of the owner's pages did not do what was asked, in terms a page can act on.
///
/// Every case says what happened in plain words through ``message``, and none carries a secret or the owner's text.
enum OwnerFailure: Error, Hashable, Sendable {
    /// The Marfa could not be reached, so nothing was sent or the answer did not come back.
    case offline
    /// The sign-in ended. The owner signs in again.
    case signedOut
    /// The credential lacks a permission or an access scope, which the Marfa names where it does.
    case notPermitted(String?, access: RefusedAccess? = nil)
    /// The Marfa refused for want of an access scope that signing in again does not give: one no owner sign-in holds, or
    /// a permission the sign-in holds already, as when a narrowing would give a key more than it holds.
    case notCuredBySignIn(String, access: RefusedAccess? = nil)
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
    /// The page has the owner confirm with ``OwnerContext/confirmItsYou(using:maxAgeSeconds:)`` and then does it again, as
    /// ``OwnerContext/callConfirming(with:_:)`` does for one call.
    case confirmationNeeded
    /// The call can only be made from an app the owner signed in to, not from a key.
    case appSignInRequired
    /// The Marfa refused for a reason the page can word.
    case refused(OwnerRefusal)
    /// The Marfa refused the values sent, in its own words.
    case rejected(String)
    /// Something else went wrong.
    case failed(String)

    init(_ error: MarfaError) {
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
                let details = server?.details?.object
                let access = RefusedAccess(details?["grant"]?.object)
                self = .notPermitted(details?["required_scope"]?.string ?? access?.scope, access: access)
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
    var isConflict: Bool {
        if case .changed = self { true } else { false }
    }

    /// The version of the changed row, where the Marfa named it.
    var currentVersion: Int? {
        if case .changed(let version, _) = self { version } else { nil }
    }

    /// The revision of the changed type, where the Marfa named it.
    var currentRevision: String? {
        if case .changed(_, let revision) = self { revision } else { nil }
    }

    /// Whether the owner can sign in again to fix this: a missing permission, or an app sign-in a key cannot give.
    var offersSignIn: Bool {
        switch self {
        case .notPermitted, .signedOut, .appSignInRequired: true
        default: false
        }
    }

    /// Whether the owner can confirm it is them to do this, and then try again.
    var offersConfirmation: Bool {
        switch self {
        case .confirmationNeeded, .notConfirmed: true
        default: false
        }
    }

    /// Whether what the call named no longer exists, so a page that lists it takes it off the list.
    var isGone: Bool {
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

    /// What the owner reads: what did not happen and why, with the way forward.
    var message: String { message(keepingDraft: false) }

    /// As ``message``, saying that the owner's changes are kept where the page holds them.
    ///
    /// A page that holds nothing the owner typed uses ``message``, which promises no more than that nothing was overwritten.
    func message(keepingDraft: Bool) -> String {
        switch self {
        case .offline:
            Words.failureOffline.string
        case .signedOut:
            Words.failureSignedOut.string
        case .notPermitted(let scope, let access):
            access.map { Words.permissionNotAllowedNeeds($0.words) } ?? Self.permissionLine(scope)
        case .notCuredBySignIn(let scope, let access):
            Words.failureNotCuredBySignIn(access?.words ?? scope)
        case .notFound:
            Words.failureRemovedElsewhere.string
        case .changed:
            keepingDraft
                ? Words.failureChangedKeepingDraft.string
                : Words.failureChanged.string
        case .instanceChanged:
            Words.failureInstanceChanged.string
        case .notConfirmed:
            Words.failureNotConfirmed.string
        case .confirmationNeeded:
            keepingDraft
                ? Words.failureConfirmationNeededKeepingDraft.string
                : Words.failureConfirmationNeeded.string
        case .appSignInRequired:
            Words.failureAppSignInRequired.string
        case .refused(let refusal): Self.line(for: refusal)
        case .rejected(let words), .failed(let words): words
        }
    }

    /// One line naming what the credential isn't allowed to do.
    static func permissionLine(_ scope: String?) -> String {
        guard let scope else { return Words.permissionNotAllowed.string }
        guard let permission = InstancePermission(rawValue: scope) else {
            return Words.permissionNotAllowedNeeds(scope)
        }
        return Words.permissionNotAllowedTo(Words.allowedTo(permission))
    }

    private static func line(for refusal: OwnerRefusal) -> String {
        switch refusal {
        case .restoreRunning:
            Words.refusalRestoreRunning.string
        case .writeContention:
            Words.refusalWriteContention.string
        case .storeUnavailable:
            Words.refusalStoreUnavailable.string
        case .changedDuringCall, .changedSinceRead:
            Words.refusalChangedDuringCall.string
        case .updateNotReady:
            Words.refusalUpdateNotReady.string
        case .updateUnavailable:
            Words.refusalUpdateUnavailable.string
        case .housekeepingJobNotFound:
            Words.refusalJobUnknown.string
        case .housekeepingJobRunning:
            Words.refusalJobRunning.string
        case .noBackupDestination:
            Words.refusalNoBackupDestination.string
        case .backupNotFound:
            Words.refusalBackupNotFound.string
        case .backupFilesMissing, .backupPartsMissing:
            Words.refusalBackupPartsMissing.string
        case .entryUnrestorable:
            Words.refusalEntryUnrestorable.string
        case .enforcementUnreadable:
            Words.refusalEnforcementUnreadable.string
        case .linkTaken:
            Words.refusalLinkTaken.string
        case .sourceHeld, .keySourceTaken:
            Words.refusalSourceTaken.string
        case .blobNotFound, .blobCopyNotFound:
            Words.refusalBlobNotFound.string
        case .copiesBelowMinimum:
            Words.refusalCopiesBelowMinimum.string
        case .copyHeldByBackup:
            Words.refusalCopyHeldByBackup.string
        case .signInAddressChangeUnconfirmed:
            Words.refusalAddressChangeUnconfirmed.string
        case .signInAddressCheckFailed:
            Words.refusalAddressCheckFailed.string
        case .cloudLinkExists:
            Words.refusalCloudLinkExists.string
        case .cloudUnavailable:
            Words.refusalCloudUnavailable.string
        case .noPublicListener:
            Words.refusalNoPublicListener.string
        case .bulkJobNotFound:
            Words.refusalBulkJobNotFound.string
        case .purgeNotConfirmed:
            Words.refusalPurgeNotConfirmed.string
        case .bulkCapExceeded(let cap):
            cap.map { Words.refusalBulkCap($0) }
                ?? Words.refusalBulkCapUnknown.string
        case .idempotencyKeyReused:
            Words.refusalIdempotencyKeyReused.string
        case .signInNotFound, .passkeyNotFound, .keyNotFound, .grantNotFound, .appVendorNotFound, .webhookNotFound,
            .edgeTypeNotFound, .endpointNotFound, .deliveryNotFound:
            Words.failureRemovedElsewhere.string
        case .edgeTypeInUse, .typeInUse:
            Words.refusalTypeInUse.string
        case .typeHasSubtypes:
            Words.refusalTypeHasSubtypes.string
        case .invalidTransition:
            Words.refusalInvalidTransition.string
        case .privateAddressRefused:
            Words.refusalPrivateAddress.string
        case .webhookCap(let cap):
            cap.map { Words.refusalWebhookCap($0) }
                ?? Words.refusalWebhookCapUnknown.string
        case .redeliveryRefused(let reason): Self.line(for: reason)
        @unknown default:
            Words.refusalOther.string
        }
    }

    private static func line(for reason: WebhookRedeliveryReason) -> String {
        switch reason {
        case .webhookInactive: Words.redeliveryWebhookInactive.string
        case .credentialUnavailable:
            Words.redeliveryCredentialUnavailable.string
        case .deliveryNotFailed: Words.redeliveryDeliveryNotFailed.string
        case .deliveryExpired: Words.redeliveryDeliveryExpired.string
        default: Words.redeliveryRefused.string
        }
    }
}
