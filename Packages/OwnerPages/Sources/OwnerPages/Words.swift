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
    case stateFailed = "state.failed"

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
    case typeCreateFirst = "type.createFirst"
    case typeChecking = "type.checking"
    case typeNameRule = "type.nameRule"

    // MARK: types page
    case typeGroupYours = "type.group.yours"
    case typeGroupMarfa = "type.group.marfa"
    case typeGroupPlugins = "type.group.plugins"
    case typeGroupApps = "type.group.apps"
    case typeNewButton = "type.newButton"
    case typeAddField = "type.addField"
    case typeDelete = "type.delete"
    case typeFields = "type.fields"
    case typeName = "type.name"
    case typePlural = "type.plural"
    case typeDescription = "type.description"
    case typeIdentifier = "type.identifier"
    case typeIdentifierFixed = "type.identifierFixed"
    case typeItems = "type.items"
    case typeFeed = "type.feed"
    case typeFeedBin = "type.feedBin"
    case typeFeedNever = "type.feedNever"
    case typeFeed7 = "type.feed7"
    case typeFeed30 = "type.feed30"
    case typeFeed90 = "type.feed90"
    case typeFeedKept = "type.feedKept"
    case typeDeleteTitle = "type.deleteTitle"
    case typeDeleteMessage = "type.deleteMessage"
    case typeConflict = "type.conflict"
    case typeUseCurrent = "type.useCurrent"
    case typeUseCurrentHelp = "type.useCurrent.help"
    case typeKeepMine = "type.keepMine"
    case typeNewTitle = "type.newTitle"
    case typeNewMessage = "type.newMessage"
    case typeNewName = "type.newName"
    case typeNewLabel = "type.newLabel"
    case typeNewPlural = "type.newPlural"
    case typeNewCreate = "type.newCreate"
    case typeCancel = "type.cancel"
    case typeAdd = "type.add"
    case typeShowItems = "type.showItems"
    case typeIcon = "type.icon"
    case typeIconDefault = "type.iconDefault"
    case typeChoicesPlaceholder = "type.choicesPlaceholder"
    case typeExpand = "type.expand"
    case typeCollapse = "type.collapse"
    case typeKind = "type.kind"
    case typeRequired = "type.required"
    case typeDetails = "type.details"
    case typeNoFields = "type.noFields"
    case typeNoFieldsDetail = "type.noFieldsDetail"
    case typeFieldName = "type.fieldName"
    case typeFieldLabel = "type.fieldLabel"
    case kindText = "type.kind.string"
    case kindNumber = "type.kind.number"
    case kindInteger = "type.kind.integer"
    case kindBoolean = "type.kind.boolean"
    case kindURL = "type.kind.url"
    case kindEmail = "type.kind.email"
    case kindDatetime = "type.kind.datetime"
    case kindDate = "type.kind.date"
    case kindEnum = "type.kind.enum"
    case kindStatus = "type.kind.status"
    case kindArray = "type.kind.array"
    case kindObject = "type.kind.object"
    case kindThumbnail = "type.kind.thumbnail"
    case tagsLead = "tags.lead"
    case tagsSearch = "tags.search"
    case tagsMarfaOwn = "tags.marfaOwn"
    case tagsYours = "tags.yours"
    case tagsFavoriteNote = "tags.favoriteNote"
    case tagsConflictedNote = "tags.conflictedNote"
    case tagsEmpty = "tags.empty"
    case tagsEmptyDetail = "tags.emptyDetail"
    case tagsNoMatch = "tags.noMatch"
    case tagsStillArriving = "tags.stillArriving"
    case tagsStale = "tags.stale"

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
    case sectionOther = "section.other"
    case sectionUnbuilt = "section.unbuilt"

    // MARK: state reading
    case stateReading = "state.reading"

    // MARK: notice
    case noticeCantConnect = "notice.cantConnect"
    case noticeNotAllowed = "notice.notAllowed"

    // MARK: action
    case actionTryAgain = "action.tryAgain"
    case actionSignInAgain = "action.signInAgain"
    case actionShow = "action.show"
    case actionDismiss = "action.dismiss"
    case actionSignOut = "action.signOut"
    case actionCheckForUpdates = "action.checkForUpdates"
    case actionUpdate = "action.update"
    case actionSyncNow = "action.syncNow"
    case actionShowStorage = "action.showStorage"
    case actionShowBackups = "action.showBackups"

    // MARK: overview
    case overviewNeedsYou = "overview.needsYou"
    case overviewMarfa = "overview.marfa"
    case overviewNotChecked = "overview.notChecked"
    case overviewCheckFailed = "overview.checkFailed"
    case overviewUpdating = "overview.updating"
    case overviewSync = "overview.sync"
    case overviewNothingWaiting = "overview.nothingWaiting"
    case overviewWaitingOne = "overview.waitingOne"
    case overviewNeverSynced = "overview.neverSynced"
    case overviewNothingNeeds = "overview.nothingNeeds"
    case overviewBackups = "overview.backups"
    case overviewNoBackups = "overview.noBackups"

    // MARK: usage
    case usageTitle = "usage.title"
    case usageItems = "usage.items"
    case usageFiles = "usage.files"
    case usageFileOne = "usage.fileOne"
    case usageFreeSpace = "usage.freeSpace"
    case usageDatabase = "usage.database"
    case usageMemory = "usage.memory"
    case usagePictures = "usage.pictures"
    case usageAudioVideo = "usage.audioVideo"
    case usagePDFs = "usage.pdfs"
    case usageOther = "usage.other"

    // MARK: storage
    case storageWhereKept = "storage.whereKept"
    case storageCopyCaption = "storage.copyCaption"
    case storageRemoveUnused = "storage.removeUnused"
    case storageKeepUnusedFor = "storage.keepUnusedFor"
    case storageDayOne = "storage.dayOne"
    case storageUnderOneDay = "storage.underOneDay"
    case storageKindDisk = "storage.kind.disk"
    case storageKindFolder = "storage.kind.folder"
    case storageKindBucket = "storage.kind.bucket"
    case storageMinCopies = "storage.minCopies"
    case storageCopyOne = "storage.copyOne"
    case storageUnused = "storage.unused"
    case storageNoneUnused = "storage.noneUnused"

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
        "overview.release",
        "overview.updateAvailable",
        "overview.lastUpdated",
        "overview.checked",
        "overview.waiting",
        "overview.updated",
        "overview.lastBackup",
        "usage.fileCount",
        "usage.ofTotal",
        "storage.inUseSince",
        "storage.removed",
        "storage.copies",
        "storage.days",
        "storage.unusedSummary",
        "storage.unusedOne",
        "storage.found",
        "time.todayAt",
        "time.dayAt",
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

    /// "Marfa 0.0.133", the release the Marfa runs.
    static func release(_ release: String) -> String {
        String(
            localized: LocalizedStringResource(
                "overview.release", defaultValue: "Marfa \(release)", bundle: bundle))
    }

    /// "Version 0.0.134 is available.", for a newer release than the one the Marfa runs.
    static func updateAvailable(_ release: String) -> String {
        String(
            localized: LocalizedStringResource(
                "overview.updateAvailable", defaultValue: "Version \(release) is available.", bundle: bundle))
    }

    /// "Last updated on 28 November.", where `day` is a date from ``longDay(_:)``.
    static func lastUpdated(_ day: String) -> String {
        String(
            localized: LocalizedStringResource(
                "overview.lastUpdated", defaultValue: "Last updated on \(day).", bundle: bundle))
    }

    /// "28 November", a day with the month spelt out.
    static func longDay(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.wide))
    }

    /// "3 days", for any count but one.
    static func days(_ count: Int) -> String {
        String(localized: LocalizedStringResource("storage.days", defaultValue: "\(count) days", bundle: bundle))
    }

    /// "Checked today at 09:16.", where `when` is a phrase from ``when(_:now:calendar:)``.
    static func checked(_ when: String) -> String {
        String(
            localized: LocalizedStringResource(
                "overview.checked", defaultValue: "Checked \(when).", bundle: bundle))
    }

    /// "3 changes waiting to send.", for any count but one.
    static func waiting(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "overview.waiting", defaultValue: "\(count) changes waiting to send.", bundle: bundle))
    }

    /// "Updated today at 09:16.", where `when` is a phrase from ``when(_:now:calendar:)``.
    static func updated(_ when: String) -> String {
        String(
            localized: LocalizedStringResource(
                "overview.updated", defaultValue: "Updated \(when).", bundle: bundle))
    }

    /// "Last backup today at 03:00.", where `when` is a phrase from ``when(_:now:calendar:)``.
    static func lastBackup(_ when: String) -> String {
        String(
            localized: LocalizedStringResource(
                "overview.lastBackup", defaultValue: "Last backup \(when).", bundle: bundle))
    }

    /// "2,946 files", for any count but one.
    static func fileCount(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "usage.fileCount", defaultValue: "\(count.formatted()) files", bundle: bundle))
    }

    /// "of 460 GB", the disk's whole size after the free space.
    static func ofTotal(_ size: String) -> String {
        String(localized: LocalizedStringResource("usage.ofTotal", defaultValue: "of \(size)", bundle: bundle))
    }

    /// "In use since 3 Oct", where `day` is a date from ``day(_:)``.
    static func inUseSince(_ day: String) -> String {
        String(
            localized: LocalizedStringResource(
                "storage.inUseSince", defaultValue: "In use since \(day)", bundle: bundle))
    }

    /// "Removed 3 Oct", where `day` is a date from ``day(_:)``.
    static func removed(_ day: String) -> String {
        String(localized: LocalizedStringResource("storage.removed", defaultValue: "Removed \(day)", bundle: bundle))
    }

    /// "2 copies", for any count but one.
    static func copies(_ count: Int) -> String {
        String(localized: LocalizedStringResource("storage.copies", defaultValue: "\(count) copies", bundle: bundle))
    }

    /// "3 unused files, 14 MB", for any count but one.
    static func unusedSummary(_ count: Int, _ size: String) -> String {
        String(
            localized: LocalizedStringResource(
                "storage.unusedSummary", defaultValue: "\(count.formatted()) unused files, \(size)", bundle: bundle))
    }

    /// "1 unused file, 14 MB".
    static func unusedOne(_ size: String) -> String {
        String(
            localized: LocalizedStringResource(
                "storage.unusedOne", defaultValue: "1 unused file, \(size)", bundle: bundle))
    }

    /// "Found today at 04:00.", where `when` is a phrase from ``when(_:now:calendar:)``.
    static func found(_ when: String) -> String {
        String(localized: LocalizedStringResource("storage.found", defaultValue: "Found \(when).", bundle: bundle))
    }

    /// "today at 09:16", for a time today.
    static func todayAt(_ time: String) -> String {
        String(localized: LocalizedStringResource("time.todayAt", defaultValue: "today at \(time)", bundle: bundle))
    }

    /// "on 3 Oct at 09:16", for a time on an earlier day.
    static func dayAt(_ day: String, _ time: String) -> String {
        String(
            localized: LocalizedStringResource(
                "time.dayAt", defaultValue: "on \(day) at \(time)", bundle: bundle))
    }

    /// "today at 09:16" or "on 3 Oct at 09:16", for a moment the page names, in the owner's time zone.
    static func when(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        let time = date.formatted(.dateTime.hour().minute())
        if calendar.isDate(date, inSameDayAs: now) { return todayAt(time) }
        return dayAt(day(date), time)
    }

    /// "3 Oct", a day the page names.
    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated))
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

extension Words {
    /// The owner's name for a field's kind.
    ///
    /// A kind the owner's list does not name is shown as the Marfa names it.
    static func kind(_ name: String) -> String {
        switch name {
        case "string": Words.kindText.string
        case "number": Words.kindNumber.string
        case "integer": Words.kindInteger.string
        case "boolean": Words.kindBoolean.string
        case "url": Words.kindURL.string
        case "email": Words.kindEmail.string
        case "datetime": Words.kindDatetime.string
        case "date": Words.kindDate.string
        case "enum": Words.kindEnum.string
        case "status": Words.kindStatus.string
        case "array": Words.kindArray.string
        case "object": Words.kindObject.string
        case "thumbnail": Words.kindThumbnail.string
        default: name
        }
    }
}
