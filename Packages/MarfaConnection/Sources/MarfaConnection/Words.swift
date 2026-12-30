import Foundation

/// Every word this package shows a person, in one place so the String Catalog and the copy stay in step.
///
/// Each case is a key in the package's `Localizable.xcstrings`, which holds the words themselves. Words with a number or
/// a name in them are the functions in the extension below.
enum Words: String, CaseIterable, Sendable {
    // MARK: account
    case accountAllowMoreClosed = "account.allowMoreClosed"
    case accountNoMarfa = "account.noMarfa"

    // MARK: address
    case addressEmpty = "address.empty"
    case addressNotAnAddress = "address.notAnAddress"

    // MARK: change
    case changeBin = "change.bin"
    case changeDetails = "change.details"
    case changeFile = "change.file"
    case changeLink = "change.link"
    case changeNew = "change.new"
    case changeOther = "change.other"
    case changeRestore = "change.restore"
    case changeTag = "change.tag"
    case changeText = "change.text"
    case changeType = "change.type"

    // MARK: choice
    case choiceCancel = "choice.cancel"
    case choiceDiscard = "choice.discard"
    case choiceKeepCopy = "choice.keepCopy"
    case choiceSendFirst = "choice.sendFirst"
    case choiceSignOut = "choice.signOut"
    case choiceStay = "choice.stay"

    // MARK: data
    case dataBinNeedsMarfa = "data.binNeedsMarfa"
    case dataFilterGroups = "data.filterGroups"
    case dataNotHereYet = "data.notHereYet"

    // MARK: delete
    case deleteChanged = "delete.changed"
    case deleteGone = "delete.gone"
    case deleteInBin = "delete.inBin"
    case deleteNotInBin = "delete.notInBin"
    case deletePurgeChanged = "delete.purgeChanged"
    case deleteStopped = "delete.stopped"
    case deleteWaiting = "delete.waiting"

    // MARK: download
    case downloadCantReach = "download.cantReach"
    case downloadNotAllowed = "download.notAllowed"
    case downloadOutOfTime = "download.outOfTime"
    case downloadSignInRefused = "download.signInRefused"
    case downloadStopped = "download.stopped"
    case downloadStorageFull = "download.storageFull"
    case downloadWork = "download.work"

    // MARK: file
    case fileName = "file.name"

    // MARK: held
    case heldKeptWillSend = "held.keptWillSend"
    case heldRetryChanged = "held.retryChanged"
    case heldRetryNothing = "held.retryNothing"
    case heldThisMarfa = "held.thisMarfa"
    case heldTitleNotSent = "held.titleNotSent"
    case heldTitleReached = "held.titleReached"
    case heldWaitingOn = "held.waitingOn"

    // MARK: organise
    case organiseAddressInvalid = "organise.addressInvalid"
    case organiseFilterGroups = "organise.filterGroups"
    case organiseRenamedElsewhere = "organise.renamedElsewhere"
    case organiseTypeUnknown = "organise.typeUnknown"

    // MARK: making
    case makingCollectionGone = "making.collectionGone"
    case makingNotCreatable = "making.notCreatable"

    // MARK: permission
    case permissionAuditRead = "permission.auditRead"
    case permissionBackupsManage = "permission.backupsManage"
    case permissionBlobsManage = "permission.blobsManage"
    case permissionConfigManage = "permission.configManage"
    case permissionConnectorsManage = "permission.connectorsManage"
    case permissionGrantsManage = "permission.grantsManage"
    case permissionInstanceMaintain = "permission.instanceMaintain"
    case permissionInstanceRead = "permission.instanceRead"
    case permissionItemsPurge = "permission.itemsPurge"
    case permissionKeysManage = "permission.keysManage"
    case permissionKeysMint = "permission.keysMint"
    case permissionSchemaWrite = "permission.schemaWrite"
    case permissionSignInsManage = "permission.signInsManage"
    case permissionWebhooksManage = "permission.webhooksManage"

    // MARK: picture
    case pictureMissing = "picture.missing"

    // MARK: save
    case saveBlockedAncestorUnavailable = "save.blockedAncestorUnavailable"
    case saveBlockedConflictUnresolved = "save.blockedConflictUnresolved"
    case saveBlockedCredentialRefused = "save.blockedCredentialRefused"
    case saveBlockedFailingAlone = "save.blockedFailingAlone"
    case saveBlockedInstanceChanged = "save.blockedInstanceChanged"
    case saveBlockedKeySpent = "save.blockedKeySpent"
    case saveBlockedRecordUnread = "save.blockedRecordUnread"
    case saveBlockedServerRestored = "save.blockedServerRestored"
    case saveClosing = "save.closing"
    case saveDead = "save.dead"
    case saveGone = "save.gone"
    case saveInBin = "save.inBin"
    case saveKeptItsOwn = "save.keptItsOwn"
    case saveKeyChanging = "save.keyChanging"
    case saveNoAnswer = "save.noAnswer"
    case saveNoTitleField = "save.noTitleField"
    case saveNotHereYet = "save.notHereYet"
    case saveNotSent = "save.notSent"
    case saveNotSentUnread = "save.notSentUnread"
    case saveRefusedLink = "save.refusedLink"
    case saveRefusedMissing = "save.refusedMissing"
    case saveRefusedPlain = "save.refusedPlain"
    case saveRefusedTransition = "save.refusedTransition"
    case saveRefusedType = "save.refusedType"
    case saveTooLarge = "save.tooLarge"

    // MARK: shell
    case shellNoServer = "shell.noServer"
    case shellTrashInvalid = "shell.trashInvalid"

    // MARK: signOut
    case signOutAllowingMore = "signOut.allowingMore"
    case signOutCopyClosed = "signOut.copyClosed"
    case signOutNoticeTitle = "signOut.noticeTitle"
    case signOutNotConfirmed = "signOut.notConfirmed"
    case signOutSignedOutTitle = "signOut.signedOutTitle"
    case signOutUnsentChanged = "signOut.unsentChanged"
    case signOutUntitled = "signOut.untitled"
    case signOutWindowClosed = "signOut.windowClosed"

    // MARK: store
    case storeInvalidInstanceID = "store.invalidInstanceID"

    // MARK: waitedFor
    case waitedForChange = "waitedFor.change"
    case waitedForFile = "waitedFor.file"
    case waitedForItem = "waitedFor.item"
    case waitedForLink = "waitedFor.link"

    /// The words as a string.
    var string: String { String(localized: String.LocalizationValue(rawValue), bundle: .module) }
}

extension Words {
    /// The package's resource bundle, which holds the String Catalog.
    static var catalog: Bundle { .module }

    private static let bundle = LocalizedStringResource.BundleDescription.atURL(Bundle.module.bundleURL)

    /// The catalog keys of the words below.
    static let formattedKeys: Set<String> = [
        "account.exportLacking", "account.exportLackingOne", "account.exportUnchecked", "address.plainHTTP",
        "connection.differentMarfa", "connection.firstOpen", "data.filter",
        "grant.changingExtension", "grant.changingLinks", "grant.changingType", "grant.readingExtension",
        "grant.readingLinks", "grant.readingType", "held.discardRemoves", "held.discardRemovesKeeping",
        "held.forSignIn", "held.permission", "held.waiting", "held.sentInstead", "held.stay", "held.titleWaiting",
        "held.refused", "held.setAside", "held.source", "held.keySpent", "held.behind",
        "organise.fieldNotText", "organise.needsField", "save.blockedGrant", "save.blockedSource",
        "save.notSentWaitedFor", "save.refusedField", "save.refusedGrant", "save.refusedWhy", "save.refusedError",
        "save.tooLargeBy", "signOut.failureLine", "signOut.kept", "signOut.reached",
        "signOut.stillSignedIn", "signOut.textNotKept",
    ]

    /// Why an export is not at the name the owner chose, and where it is, for an archive that lacks the contents of
    /// `missing` files, or whose file list could not be read when `missing` is `nil`.
    static func exportKeptApart(missing: Int?, wanted: URL, keptAt: URL) -> String {
        let name = wanted.lastPathComponent
        let path = NSString(string: keptAt.path(percentEncoded: false)).abbreviatingWithTildeInPath
        switch missing {
        case nil:
            return String(
                localized: LocalizedStringResource(
                    "account.exportUnchecked",
                    defaultValue:
                        "The export couldn’t be checked for missing files, so it isn’t saved as \(name). It’s kept at \(path). Move it to keep it.",
                    bundle: bundle))
        case 1?:
            return String(
                localized: LocalizedStringResource(
                    "account.exportLackingOne",
                    defaultValue:
                        "The export lacks the contents of 1 file, so it isn’t saved as \(name). It’s kept at \(path). Move it to keep it.",
                    bundle: bundle))
        case let count?:
            return String(
                localized: LocalizedStringResource(
                    "account.exportLacking",
                    defaultValue:
                        "The export lacks the contents of \(count.formatted()) files, so it isn’t saved as \(name). It’s kept at \(path). Move it to keep it.",
                    bundle: bundle))
        }
    }

    static func addressPlainHTTP(_ origin: String) -> String {
        String(
            localized: LocalizedStringResource(
                "address.plainHTTP",
                defaultValue:
                    "\(origin) is not encrypted, so anyone on the way could read the sign-in. Use an https address. Plain http is only for a Marfa on this Mac.",
                bundle: bundle))
    }

    static func connectionDifferentMarfa(_ host: String) -> String {
        String(
            localized: LocalizedStringResource(
                "connection.differentMarfa",
                defaultValue:
                    "\(host) is now a different Marfa from the one the app opened before, so its copy was closed. Try again to open the Marfa that is there now.",
                bundle: bundle))
    }

    static func connectionFirstOpen(_ host: String, reason: String) -> String {
        String(
            localized: LocalizedStringResource(
                "connection.firstOpen",
                defaultValue: "The app has not opened \(host) before, so it needs to reach it first. \(reason)",
                bundle: bundle))
    }

    static func dataFilter(_ reason: String) -> String {
        String(
            localized: LocalizedStringResource(
                "data.filter", defaultValue: "The list could not be narrowed: \(reason)", bundle: bundle))
    }

    // MARK: Grants

    static func grantChangingExtension(_ name: String) -> String {
        String(
            localized: LocalizedStringResource(
                "grant.changingExtension", defaultValue: "changing \(name) data", bundle: bundle))
    }

    static func grantChangingLinks(_ name: String) -> String {
        String(
            localized: LocalizedStringResource(
                "grant.changingLinks", defaultValue: "changing links of type \(name)", bundle: bundle))
    }

    static func grantChangingType(_ name: String) -> String {
        String(
            localized: LocalizedStringResource(
                "grant.changingType", defaultValue: "changing items of type \(name)", bundle: bundle))
    }

    static func grantReadingExtension(_ name: String) -> String {
        String(
            localized: LocalizedStringResource(
                "grant.readingExtension", defaultValue: "reading \(name) data", bundle: bundle))
    }

    static func grantReadingLinks(_ name: String) -> String {
        String(
            localized: LocalizedStringResource(
                "grant.readingLinks", defaultValue: "reading links of type \(name)", bundle: bundle))
    }

    static func grantReadingType(_ name: String) -> String {
        String(
            localized: LocalizedStringResource(
                "grant.readingType", defaultValue: "reading items of type \(name)", bundle: bundle))
    }

    // MARK: Unsent changes

    /// One change, or the count, with nothing kept on this Mac.
    static func heldDiscardRemoves(_ removed: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "held.discardRemoves",
                defaultValue: "Discard Changes removes \(removed) changes that this Mac is not sending.",
                bundle: bundle))
    }

    /// The changes removed and the others kept on this Mac, each with its own plural.
    static func heldDiscardRemovesKeeping(_ removed: Int, kept: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "held.discardRemovesKeeping",
                defaultValue:
                    "Discard Changes removes \(removed) changes that this Mac is not sending, and keeps the other \(kept) on this Mac.",
                bundle: bundle))
    }

    static func heldForSignIn(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "held.forSignIn",
                defaultValue: "\(count) changes can be sent only after you sign in to this Marfa again.",
                bundle: bundle))
    }

    static func heldPermission(_ missing: String, count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "held.permission",
                defaultValue: "Your sign-in does not allow \(missing), so your Marfa does not accept \(count) changes.",
                bundle: bundle))
    }

    /// Changes that add items from sources the owner has not allowed this app, `sources` naming each once.
    static func heldSource(_ sources: String, count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "held.source",
                defaultValue:
                    "This Mac sends \(count) changes only after the owner of this Marfa allows this app to add items from \(sources).",
                bundle: bundle))
    }

    /// What happens to the unsent changes of a question that only waits, for one change or several.
    static func heldStay(_ count: Int, host: String) -> String {
        String(
            localized: LocalizedStringResource(
                "held.stay",
                defaultValue: "\(count) changes stay on this Mac and send when you sign in to \(host) again.",
                bundle: bundle))
    }

    static func heldTitleWaiting(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "held.titleWaiting", defaultValue: "Sign out with \(count) changes waiting to send?", bundle: bundle))
    }

    static func heldWaiting(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "held.waiting", defaultValue: "\(count) changes have not reached your Marfa yet.", bundle: bundle))
    }

    static func heldSentInstead(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "held.sentInstead",
                defaultValue:
                    "\(count) changes you chose to discard reached your Marfa before this Mac could discard them.",
                bundle: bundle))
    }

    static func heldRefused(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "held.refused",
                defaultValue: "Your Marfa refused \(count) changes, so this Mac will not send them.", bundle: bundle))
    }

    static func heldSetAside(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "held.setAside", defaultValue: "This Mac set aside \(count) changes and will not send them.",
                bundle: bundle))
    }

    /// Writes blocked on a spent key after the driver released them once, which the next driver releases once more.
    static func heldKeySpent(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "held.keySpent",
                defaultValue:
                    "Your Marfa did not accept \(count) changes after this Mac sent them again. This Mac tries them once more after you sign in to this Marfa again.",
                bundle: bundle))
    }

    static func heldBehind(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "held.behind",
                defaultValue:
                    "\(count) changes depend on changes that have not reached your Marfa, so this Mac sends them only after they do.",
                bundle: bundle))
    }

    // MARK: Permissions and saves

    static func saveBlockedGrant(_ missing: String) -> String {
        String(
            localized: LocalizedStringResource(
                "save.blockedGrant",
                defaultValue: "Your sign-in does not allow \(missing), so your Marfa did not accept this change.",
                bundle: bundle))
    }

    static func saveBlockedSource(_ source: String) -> String {
        String(
            localized: LocalizedStringResource(
                "save.blockedSource",
                defaultValue:
                    "This Mac sends this change only after the owner of this Marfa allows this app to add items from \(source).",
                bundle: bundle))
    }

    static func saveRefusedField(_ field: String, message: String) -> String {
        String(
            localized: LocalizedStringResource(
                "save.refusedField", defaultValue: "Your Marfa did not accept \(field): \(message)", bundle: bundle))
    }

    static func saveRefusedGrant(_ missing: String) -> String {
        String(
            localized: LocalizedStringResource(
                "save.refusedGrant",
                defaultValue: "Your sign-in does not allow \(missing), so the change was not saved.", bundle: bundle))
    }

    static func saveRefusedWhy(_ why: String) -> String {
        String(
            localized: LocalizedStringResource(
                "save.refusedWhy", defaultValue: "Your Marfa did not accept this change: \(why)", bundle: bundle))
    }

    /// - Parameter waitedFor: what the change needed first, such as “the new item”.
    static func saveNotSentWaitedFor(_ waitedFor: String) -> String {
        String(
            localized: LocalizedStringResource(
                "save.notSentWaitedFor",
                defaultValue: "This Mac did not send this change, because \(waitedFor) it needs was not saved.",
                bundle: bundle))
    }

    static func saveRefusedError(_ sentence: String) -> String {
        String(
            localized: LocalizedStringResource(
                "save.refusedError", defaultValue: "The change was not saved: \(sentence)", bundle: bundle))
    }

    static func saveTooLarge(over: String) -> String {
        String(
            localized: LocalizedStringResource(
                "save.tooLargeBy",
                defaultValue:
                    "This change is \(over) more than your Marfa takes at once, so it isn’t saved to your Marfa. Shorten the text to send it.",
                bundle: bundle))
    }

    // MARK: Changing a type

    static func organiseNeedsField(_ label: String) -> String {
        String(localized: LocalizedStringResource("organise.needsField", defaultValue: "\(label)", bundle: bundle))
    }

    static func organiseFieldNotText(_ label: String) -> String {
        String(localized: LocalizedStringResource("organise.fieldNotText", defaultValue: "\(label)", bundle: bundle))
    }

    // MARK: Signing out

    static func signOutFailureLine(_ name: String, reason: String) -> String {
        String(
            localized: LocalizedStringResource(
                "signOut.failureLine", defaultValue: "\(name): \(reason)", bundle: bundle))
    }

    /// How many changes stay on this Mac after signing out, for one or several.
    static func signOutKept(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "signOut.kept",
                defaultValue:
                    "\(count) changes stay on this Mac. The ones that can still be sent go when you sign in to this Marfa again.",
                bundle: bundle))
    }

    /// Names the discarded items that had already reached the Marfa, an untitled one as Untitled.
    static func signOutReached(_ titles: [String]) -> String {
        let names = titles.map { title in
            let untitled = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            return "\u{201C}\(untitled ? Words.signOutUntitled.string : title)\u{201D}"
        }
        return String(
            localized: LocalizedStringResource(
                "signOut.reached",
                defaultValue:
                    "\(names.count) items, \(names.formatted(.list(type: .and))), had already reached your Marfa, so Discard Changes did not remove them. If you do not want them, delete them in your Marfa.",
                bundle: bundle))
    }

    static func signOutStillSignedIn(_ why: String) -> String {
        String(
            localized: LocalizedStringResource(
                "signOut.stillSignedIn", defaultValue: "You are still signed in. \(why)", bundle: bundle))
    }

    static func signOutTextNotKept(_ reason: String) -> String {
        String(
            localized: LocalizedStringResource(
                "signOut.textNotKept",
                defaultValue: "Some text could not be saved, so you are still signed in.\n\(reason)", bundle: bundle))
    }
}
