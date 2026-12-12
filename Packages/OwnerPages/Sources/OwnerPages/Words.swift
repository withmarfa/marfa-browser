import Foundation
import Marfa

/// Every word the owner pages show, in one place so the String Catalog and the copy stay in step.
///
/// Each case is a key in the package's `Localizable.xcstrings`, which holds the words themselves. Words with a name,
/// a count or a time in them are the functions in the extension below.
enum Words: String, CaseIterable, Sendable {
    // MARK: failure
    case failureUnreadableAnswer = "failure.unreadableAnswer"
    case failureOffline = "failure.offline"
    case failureSignedOut = "failure.signedOut"
    case failureRemovedElsewhere = "failure.removedElsewhere"
    case failureChangedKeepingDraft = "failure.changedKeepingDraft"
    case failureChanged = "failure.changed"
    case failureInstanceChanged = "failure.instanceChanged"
    case failureNotConfirmed = "failure.notConfirmed"
    case failureConfirmationNeeded = "failure.confirmationNeeded"
    case failureAppSignInRequired = "failure.appSignInRequired"

    // MARK: permission
    case permissionNotAllowed = "permission.notAllowed"

    // MARK: refusal
    case refusalRestoreRunning = "refusal.restoreRunning"
    case refusalWriteContention = "refusal.writeContention"
    case refusalStoreUnavailable = "refusal.storeUnavailable"
    case refusalChangedDuringCall = "refusal.changedDuringCall"
    case refusalUpdateNotReady = "refusal.updateNotReady"
    case refusalUpdateUnavailable = "refusal.updateUnavailable"
    case refusalJobUnknown = "refusal.jobUnknown"
    case refusalJobRunning = "refusal.jobRunning"
    case refusalNoBackupDestination = "refusal.noBackupDestination"
    case refusalBackupNotFound = "refusal.backupNotFound"
    case refusalBackupPartsMissing = "refusal.backupPartsMissing"
    case refusalEntryUnrestorable = "refusal.entryUnrestorable"
    case refusalEnforcementUnreadable = "refusal.enforcementUnreadable"
    case refusalLinkTaken = "refusal.linkTaken"
    case refusalSourceTaken = "refusal.sourceTaken"
    case refusalBlobNotFound = "refusal.blobNotFound"
    case refusalCopiesBelowMinimum = "refusal.copiesBelowMinimum"
    case refusalCopyHeldByBackup = "refusal.copyHeldByBackup"
    case refusalAddressChangeUnconfirmed = "refusal.addressChangeUnconfirmed"
    case refusalAddressCheckFailed = "refusal.addressCheckFailed"
    case refusalCloudLinkExists = "refusal.cloudLinkExists"
    case refusalCloudUnavailable = "refusal.cloudUnavailable"
    case refusalNoPublicListener = "refusal.noPublicListener"
    case refusalBulkJobNotFound = "refusal.bulkJobNotFound"
    case refusalPurgeNotConfirmed = "refusal.purgeNotConfirmed"
    case refusalBulkCapUnknown = "refusal.bulkCapUnknown"
    case refusalIdempotencyKeyReused = "refusal.idempotencyKeyReused"
    case refusalTypeInUse = "refusal.typeInUse"
    case refusalTypeHasSubtypes = "refusal.typeHasSubtypes"
    case refusalInvalidTransition = "refusal.invalidTransition"
    case refusalPrivateAddress = "refusal.privateAddress"
    case refusalWebhookCapUnknown = "refusal.webhookCapUnknown"
    case refusalOther = "refusal.other"

    // MARK: redelivery
    case redeliveryWebhookInactive = "redelivery.webhookInactive"
    case redeliveryCredentialUnavailable = "redelivery.credentialUnavailable"
    case redeliveryDeliveryNotFailed = "redelivery.deliveryNotFailed"
    case redeliveryDeliveryExpired = "redelivery.deliveryExpired"
    case redeliveryRefused = "redelivery.refused"

    // MARK: locked
    case lockedPasskeys = "locked.passkeys"
    case lockedBrowsers = "locked.browsers"
    case lockedApps = "locked.apps"
    case lockedTypes = "locked.types"
    case lockedLinks = "locked.links"
    case lockedPlugins = "locked.plugins"
    case lockedSources = "locked.sources"
    case lockedNetwork = "locked.network"
    case lockedFileStorage = "locked.fileStorage"
    case lockedConnectors = "locked.connectors"
    case lockedWebhooks = "locked.webhooks"
    case lockedBackups = "locked.backups"
    case lockedHousekeeping = "locked.housekeeping"
    case lockedMonitoring = "locked.monitoring"
    case lockedLimits = "locked.limits"
    case lockedActivity = "locked.activity"

    // MARK: state
    case stateOpening = "state.opening"
    case stateNoMarfa = "state.noMarfa"
    case stateNotAnswering = "state.notAnswering"

    // MARK: allowedTo
    case allowedToAuditRead = "allowedTo.auditRead"
    case allowedToBackupsManage = "allowedTo.backupsManage"
    case allowedToBlobsManage = "allowedTo.blobsManage"
    case allowedToConfigManage = "allowedTo.configManage"
    case allowedToConnectorsManage = "allowedTo.connectorsManage"
    case allowedToGrantsManage = "allowedTo.grantsManage"
    case allowedToInstanceMaintain = "allowedTo.instanceMaintain"
    case allowedToInstanceRead = "allowedTo.instanceRead"
    case allowedToItemsPurge = "allowedTo.itemsPurge"
    case allowedToKeysManage = "allowedTo.keysManage"
    case allowedToKeysMint = "allowedTo.keysMint"
    case allowedToSchemaWrite = "allowedTo.schemaWrite"
    case allowedToSignInsManage = "allowedTo.signInsManage"
    case allowedToWebhooksManage = "allowedTo.webhooksManage"

    // MARK: account
    case accountTooManyAttempts = "account.tooManyAttempts"

    // MARK: draft
    case draftAddressNotMade = "draft.addressNotMade"
    case draftKeyNotMade = "draft.keyNotMade"

    // MARK: key
    case keyNarrowedElsewhere = "key.narrowedElsewhere"

    // MARK: plugins
    case pluginsCatalogUnavailable = "plugins.catalogUnavailable"

    // MARK: type
    case typeFromApps = "type.fromApps"
    case typeFromPlugins = "type.fromPlugins"
    case typeFromMarfa = "type.fromMarfa"
    case typeDefinitionUnsupported = "type.definitionUnsupported"
    case typeChangeFailed = "type.changeFailed"
    case typeNameRule = "type.nameRule"

    // MARK: webhook
    case webhookEnterAddress = "webhook.enterAddress"
    case webhookChooseEvent = "webhook.chooseEvent"

    // MARK: draft
    case draftWebhookNotMade = "draft.webhookNotMade"

    // MARK: section
    case sectionOverview = "section.overview"
    case sectionTypes = "section.types"
    case sectionTags = "section.tags"
    case sectionPlugins = "section.plugins"
    case sectionHosts = "section.hosts"
    case sectionFolders = "section.folders"
    case sectionWebhooks = "section.webhooks"
    case sectionYou = "section.you"
    case sectionSignIns = "section.signIns"
    case sectionApps = "section.apps"
    case sectionKeys = "section.keys"
    case sectionBackups = "section.backups"
    case sectionStorage = "section.storage"
    case sectionSettings = "section.settings"
    case sectionActivity = "section.activity"
    case sectionJobs = "section.jobs"
    case sectionThisMac = "section.thisMac"
    case sectionGroupWhatItHolds = "section.group.whatItHolds"
    case sectionGroupWhatConnects = "section.group.whatConnects"
    case sectionGroupWhoGetsIn = "section.group.whoGetsIn"
    case sectionGroupHowItRuns = "section.group.howItRuns"
    case sectionOther = "section.other"
    case sectionUnbuilt = "section.unbuilt"

    /// The words as a string.
    var string: String { String(localized: String.LocalizationValue(rawValue), bundle: .module) }
}

extension Words {
    /// The package's resource bundle, which holds the String Catalog.
    static var catalog: Bundle { .module }

    private static let bundle = LocalizedStringResource.BundleDescription.atURL(Bundle.module.bundleURL)

    /// The catalog keys of the words below.
    static let formattedKeys: Set<String> = [
        "failure.notCuredBySignIn",
        "permission.notAllowedNeeds",
        "permission.notAllowedTo",
        "refusal.bulkCap",
        "refusal.webhookCap",
        "state.lastAnswered",
        "state.lastAnsweredToday",
        "state.signedOut",
    ]

    static func failureNotCuredBySignIn(_ scope: String) -> String {
        String(
            localized: LocalizedStringResource(
                "failure.notCuredBySignIn",
                defaultValue: "Your Marfa refused this: it needs “\(scope)”, which signing in again doesn’t give.",
                bundle: bundle))
    }

    /// What the credential may not do, when no permission is named: "You haven’t allowed this yet: it needs “scope”."
    static func permissionNotAllowedNeeds(_ scope: String) -> String {
        String(
            localized: LocalizedStringResource(
                "permission.notAllowedNeeds", defaultValue: "You haven’t allowed this yet: it needs “\(scope)”.",
                bundle: bundle))
    }

    /// "You haven’t allowed managing webhooks.", from the phrase ``allowedTo(_:)`` gives.
    static func permissionNotAllowedTo(_ what: String) -> String {
        String(
            localized: LocalizedStringResource(
                "permission.notAllowedTo", defaultValue: "You haven’t allowed \(what).", bundle: bundle))
    }

    static func refusalBulkCap(_ cap: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "refusal.bulkCap", defaultValue: "That is more than \(cap) at once. Choose fewer.", bundle: bundle))
    }

    static func refusalWebhookCap(_ cap: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "refusal.webhookCap", defaultValue: "A Marfa holds at most \(cap) webhooks.", bundle: bundle))
    }

    static func stateSignedOut(_ server: String) -> String {
        String(
            localized: LocalizedStringResource(
                "state.signedOut", defaultValue: "\(server) ended the app’s sign-in. Sign in again to go on.",
                bundle: bundle))
    }

    /// Says when the Marfa last answered, for an answer given today.
    static func stateLastAnsweredToday(at answered: Date) -> String {
        let time = answered.formatted(.dateTime.hour().minute())
        return String(
            localized: LocalizedStringResource(
                "state.lastAnsweredToday", defaultValue: "Last answered today, \(time). The app keeps trying.",
                bundle: bundle))
    }

    /// Says when the Marfa last answered, for an answer given on an earlier day.
    static func stateLastAnswered(on answered: Date) -> String {
        let when = answered.formatted(.dateTime.day().month(.wide).hour().minute())
        return String(
            localized: LocalizedStringResource(
                "state.lastAnswered", defaultValue: "Last answered \(when). The app keeps trying.",
                bundle: bundle))
    }

    /// What a permission lets the app do, to finish "You haven’t allowed ...".
    static func allowedTo(_ permission: InstancePermission) -> String {
        switch permission {
        case .auditRead: Words.allowedToAuditRead.string
        case .backupsManage: Words.allowedToBackupsManage.string
        case .blobsManage: Words.allowedToBlobsManage.string
        case .configManage: Words.allowedToConfigManage.string
        case .connectorsManage: Words.allowedToConnectorsManage.string
        case .grantsManage: Words.allowedToGrantsManage.string
        case .instanceMaintain: Words.allowedToInstanceMaintain.string
        case .instanceRead: Words.allowedToInstanceRead.string
        case .itemsPurge: Words.allowedToItemsPurge.string
        case .keysManage: Words.allowedToKeysManage.string
        case .keysMint: Words.allowedToKeysMint.string
        case .schemaWrite: Words.allowedToSchemaWrite.string
        case .signInsManage: Words.allowedToSignInsManage.string
        case .webhooksManage: Words.allowedToWebhooksManage.string
        }
    }
}
