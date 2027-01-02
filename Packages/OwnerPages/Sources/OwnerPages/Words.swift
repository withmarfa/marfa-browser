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
    case failureConfirmationNeededKeepingDraft = "failure.confirmationNeededKeepingDraft"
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
    case lockedSettings = "locked.settings"

    // MARK: actions
    case actionRunNow = "action.runNow"
    case actionRunOnThisMac = "action.runOnThisMac"
    case actionConfirmClock = "action.confirmClock"
    case actionConfirm = "action.confirm"
    case actionStop = "action.stop"
    case actionStopOnThisMac = "action.stopOnThisMac"
    case confirmClockTitle = "confirmClock.title"
    case confirmClockMessage = "confirmClock.message"

    // MARK: jobs
    case jobsDescription = "jobs.description"
    case jobsColumnJob = "jobs.column.job"
    case jobsColumnName = "jobs.column.name"
    case jobsColumnRuns = "jobs.column.runs"
    case jobsColumnLastRun = "jobs.column.lastRun"
    case jobsColumnOutcome = "jobs.column.outcome"
    case jobsColumnNextRun = "jobs.column.nextRun"
    case jobsHeldCaption = "jobs.heldCaption"
    case jobNever = "job.never"
    case jobStatusRunning = "job.status.running"
    case jobStatusSucceeded = "job.status.succeeded"
    case jobStatusFailed = "job.status.failed"
    case jobStatusHeld = "job.status.held"
    case jobStatusNotRun = "job.status.notRun"
    case jobEveryMinute = "job.every.minute"
    case jobEveryHour = "job.every.hour"
    case jobEveryDay = "job.every.day"
    case jobAttentionCheck = "job.title.attentionCheck"
    case jobAuditCleanup = "job.title.auditCleanup"
    case jobBackup = "job.title.backup"
    case jobBlobIntegrity = "job.title.blobIntegrity"
    case jobBlobOrphans = "job.title.blobOrphans"
    case jobBlobReplicate = "job.title.blobReplicate"
    case jobBulkActionGC = "job.title.bulkActionGC"
    case jobCredentialCleanup = "job.title.credentialCleanup"
    case jobTransferCleanup = "job.title.transferCleanup"
    case jobEnrichmentSweep = "job.title.enrichmentSweep"
    case jobEventLogCleanup = "job.title.eventLogCleanup"
    case jobFeedExpiry = "job.title.feedExpiry"
    case jobHeartbeat = "job.title.heartbeat"
    case jobInboundDeliveryCleanup = "job.title.inboundDeliveryCleanup"
    case jobReleaseCheck = "job.title.releaseCheck"
    case jobTableRowCleanup = "job.title.tableRowCleanup"
    case jobTrashPurge = "job.title.trashPurge"
    case jobVersionThinning = "job.title.versionThinning"

    // MARK: activity
    case activityAll = "activity.all"
    case activityColumnWhen = "activity.column.when"
    case activityColumnWho = "activity.column.who"
    case activityColumnWhat = "activity.column.what"
    case activityColumnAction = "activity.column.action"
    case activityKindAccess = "activity.kind.access"
    case activityKindData = "activity.kind.data"
    case activityKindSettings = "activity.kind.settings"
    case activityKindHousekeeping = "activity.kind.housekeeping"
    case activityEmpty = "activity.empty"
    case activityShowAll = "activity.showAll"
    case activityServer = "activity.server"
    case activityReadingNotRecorded = "activity.readingNotRecorded"
    case activityItem = "activity.item"
    case activityItemUntitled = "activity.itemUntitled"
    case activityItemNotHeld = "activity.itemNotHeld"
    case activityCreated = "activity.verb.created"
    case activityEdited = "activity.verb.edited"
    case activityChanged = "activity.verb.changed"
    case activityDeleted = "activity.verb.deleted"
    case activityAdded = "activity.verb.added"
    case activityRemoved = "activity.verb.removed"
    case activityRevoked = "activity.verb.revoked"
    case activityRestored = "activity.verb.restored"
    case activityDeletedForGood = "activity.verb.deletedForGood"
    case activityMovedToBin = "activity.verb.movedToBin"
    case activityTagged = "activity.verb.tagged"
    case activityUntagged = "activity.verb.untagged"
    case activityRetagged = "activity.verb.retagged"
    case activityMoved = "activity.verb.moved"
    case activityExported = "activity.verb.exported"
    case activityUploaded = "activity.verb.uploaded"
    case activityRestoredArchive = "activity.verb.restoredArchive"
    case activityClaimed = "activity.verb.claimed"
    case activityChangedInBatch = "activity.verb.changedInBatch"
    case activityDeletionsSettled = "activity.verb.deletionsSettled"
    case activityExtensionChanged = "activity.verb.extensionChanged"
    case activityExtensionRemoved = "activity.verb.extensionRemoved"
    case activityRowsChanged = "activity.verb.rowsChanged"
    case activityRowsUndone = "activity.verb.rowsUndone"
    case activityIconChanged = "activity.verb.iconChanged"
    case activityIconRemoved = "activity.verb.iconRemoved"
    case activityFetched = "activity.verb.fetched"
    case activityQueued = "activity.verb.queued"
    case activityPartDone = "activity.verb.partDone"
    case activityCancelled = "activity.verb.cancelled"
    case activityUpdateStarted = "activity.verb.updateStarted"
    case activityClockConfirmed = "activity.verb.clockConfirmed"
    case activitySecretReplaced = "activity.verb.secretReplaced"
    case activitySentAgain = "activity.verb.sentAgain"
    case activityRewriteRequested = "activity.verb.rewriteRequested"
    case activityRewriteFinished = "activity.verb.rewriteFinished"
    case activityAdopted = "activity.verb.adopted"
    case activityLinkingStarted = "activity.verb.linkingStarted"
    case activityLinked = "activity.verb.linked"
    case activityLinkingFailed = "activity.verb.linkingFailed"
    case activityUnlinked = "activity.verb.unlinked"
    case activitySignInAddressChanged = "activity.verb.signInAddressChanged"
    case activityExpiredFromFeed = "activity.verb.expiredFromFeed"
    case activityOldVersionsRemoved = "activity.verb.oldVersionsRemoved"
    case activityDetailsFilledIn = "activity.verb.detailsFilledIn"
    case activityLostCopyRemoved = "activity.verb.lostCopyRemoved"
    case activityCopyRemoved = "activity.verb.copyRemoved"
    case activityCopyMade = "activity.verb.copyMade"
    case activityEndedUnused = "activity.verb.endedUnused"
    case activitySignedIn = "activity.verb.signedIn"
    case activitySignInFailed = "activity.verb.signInFailed"
    case activitySignedOut = "activity.verb.signedOut"
    case activityCodeIssued = "activity.verb.codeIssued"
    case activitySetupCodeIssued = "activity.verb.setupCodeIssued"
    case activitySetupCodeUsed = "activity.verb.setupCodeUsed"
    case activityRecoveryCodeIssued = "activity.verb.recoveryCodeIssued"
    case activityAccessNarrowed = "activity.verb.accessNarrowed"
    case activityAllowedAgain = "activity.verb.allowedAgain"
    case activityTokenIssued = "activity.verb.tokenIssued"
    case activityUsedTokenSentAgain = "activity.verb.usedTokenSentAgain"
    case activityPasswordChanged = "activity.verb.passwordChanged"
    case activityPasswordReset = "activity.verb.passwordReset"
    case activityInstalled = "activity.verb.installed"
    case activityRenamed = "activity.verb.renamed"
    case activityPaused = "activity.verb.paused"
    case activityResumed = "activity.verb.resumed"
    case activityRunRequested = "activity.verb.runRequested"
    case activityScheduleChanged = "activity.verb.scheduleChanged"
    case activityScheduleRemoved = "activity.verb.scheduleRemoved"
    case activityRecoveryCodeUsed = "activity.verb.recoveryCodeUsed"
    case activitySignInCodeUsedAgain = "activity.verb.signInCodeUsedAgain"
    case activityAssigned = "activity.verb.assigned"
    case activityWhatEdge = "activity.what.edge"
    case activityWhatType = "activity.what.type"
    case activityWhatEdgeType = "activity.what.edgeType"
    case activityWhatSource = "activity.what.source"
    case activityWhatKey = "activity.what.key"
    case activityWhatWebhook = "activity.what.webhook"
    case activityWhatWebhookDelivery = "activity.what.webhookDelivery"
    case activityWhatConnector = "activity.what.connector"
    case activityWhatHost = "activity.what.host"
    case activityWhatPlugin = "activity.what.plugin"
    case activityWhatPasskey = "activity.what.passkey"
    case activityWhatOwner = "activity.what.owner"
    case activityWhatApp = "activity.what.app"
    case activityWhatSignIn = "activity.what.signIn"
    case activityWhatCloudLink = "activity.what.cloudLink"
    case activityWhatFile = "activity.what.file"
    case activityWhatTransfer = "activity.what.transfer"
    case activityWhatBulkChange = "activity.what.bulkChange"
    case activityWhatWebAddress = "activity.what.webAddress"
    case activityWhatExport = "activity.what.export"
    case activityWhatArchive = "activity.what.archive"
    case activityWhatInboundAddress = "activity.what.inboundAddress"
    case activityWhatAppMaker = "activity.what.appMaker"
    case activityWhatFileStore = "activity.what.fileStore"

    // MARK: settings
    case settingsGroupGeneral = "settings.group.general"
    case settingsGroupRetention = "settings.group.retention"
    case settingsGroupReading = "settings.group.reading"
    case settingsGroupAccess = "settings.group.access"
    case settingsSecretSet = "settings.secret.set"
    case settingsSecretNotSet = "settings.secret.notSet"
    case settingsUnitDays = "settings.unit.days"
    case settingsUnitHours = "settings.unit.hours"
    case settingsUnitSeconds = "settings.unit.seconds"
    case settingsUnitBytes = "settings.unit.bytes"
    case settingsNoMatch = "settings.noMatch"
    case settingsSearch = "settings.search"
    case settingsClearSearch = "settings.clearSearch"
    case settingsNotNumber = "settings.notNumber"
    case settingsStillSaving = "settings.stillSaving"
    case settingsStillConfirming = "settings.stillConfirming"
    case settingsReadOnly = "settings.readOnly"

    // MARK: folders
    case foldersCaption = "folders.caption"
    case foldersFollowing = "folders.following"
    case foldersPaused = "folders.paused"
    case foldersEmpty = "folders.empty"
    case foldersEmptyDetail = "folders.emptyDetail"
    case foldersColumnFolder = "folders.column.folder"
    case foldersColumnWhere = "folders.column.where"
    case foldersColumnStatus = "folders.column.status"
    case foldersStopped = "folders.stopped"
    case foldersUnlisted = "folders.unlisted"
    case foldersStopTitle = "folders.stop.title"
    case foldersStopThisMacDetail = "folders.stop.thisMacDetail"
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
    case typeChangeFailed = "type.changeFailed"
    case typeCreateFirst = "type.createFirst"
    case typeWork = "type.work"
    case typeWorkOutOfTime = "type.workOutOfTime"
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
    case typeExpanded = "type.expanded"
    case typeCollapsed = "type.collapsed"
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
    case actionShowHosts = "action.showHosts"
    case actionShowLog = "action.showLog"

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
    case storageNoScanResult = "storage.noScanResult"

    // MARK: action, for plugins and hosts
    case actionAddHost = "action.addHost"
    case actionApply = "action.apply"
    case actionApplyToRecordsHere = "action.applyToRecordsHere"
    case actionBrowsePlugins = "action.browsePlugins"
    case actionCopy = "action.copy"
    case actionInstall = "action.install"
    case actionSetUp = "action.setUp"
    case actionInstallFromFile = "action.installFromFile"
    case actionMove = "action.move"
    case actionNewLink = "action.newLink"
    case actionPreview = "action.preview"
    case actionReplace = "action.replace"
    case actionResume = "action.resume"
    case actionSave = "action.save"
    case actionSet = "action.set"
    case actionChooseFile = "action.chooseFile"
    case actionClear = "action.clear"
    case actionUseDefault = "action.useDefault"
    case actionSignIn = "action.signIn"

    // MARK: plugins
    case filterAll = "filter.all"
    case filterConnectors = "filter.connectors"
    case filterTypeFamilies = "filter.typeFamilies"
    case pluginsLead = "plugins.lead"
    case pluginsNoneTitle = "plugins.noneTitle"
    case pluginsNoneDetail = "plugins.noneDetail"
    case pluginsRemoveCaption = "plugins.removeCaption"
    case connectorsAlphaCaption = "plugins.connectorsAlpha"
    case catalogUnreachableTitle = "plugins.catalogUnreachable"
    case catalogUnprovenTitle = "plugins.catalogUnprovenTitle"
    case catalogUnproven = "plugins.catalogUnproven"
    case catalogProofOutdated = "plugins.catalogProofOutdated"
    case catalogProofUnavailable = "plugins.catalogProofUnavailable"
    case searchPlugins = "plugins.search"
    case activitySearch = "activity.search"
    case pluginActive = "plugin.active"
    case pluginPaused = "plugin.paused"
    case pluginNeedsYou = "plugin.needsYou"
    case pluginFailed = "plugin.failed"
    case pluginUpdateAvailable = "plugin.updateAvailable"
    case pluginInstalled = "plugin.installed"
    case pluginInstalling = "plugin.installing"
    case pluginTypeOne = "plugin.typeOne"
    case edgeTypeOne = "plugin.edgeTypeOne"
    case pluginRunsOnNoHost = "plugin.runsOnNoHost"
    case pluginNotRunYet = "plugin.status.notRunYet"
    case pluginWaiting = "plugin.status.waiting"
    case pluginAskedToRun = "plugin.status.askedToRun"
    case nextChooseHost = "plugin.next.chooseHost"
    case nextFillInRequired = "plugin.next.fillInRequired"
    case pluginRunsOnThisMac = "plugin.runsOnThisMac"

    // MARK: install
    case installBundleAltered = "install.bundleAltered"
    case installBundleUnreachable = "install.bundleUnreachable"
    case installCanceled = "install.canceled"
    case installCarriesGuidance = "install.carriesGuidance"
    case installChildConflict = "install.childConflict"
    case installFileRefused = "install.fileRefused"
    case installFileUnreadable = "install.fileUnreadable"
    case installNarrows = "install.narrows"
    case installProofOutdated = "install.proofOutdated"
    case installProofUnavailable = "install.proofUnavailable"
    case installSourceHeld = "install.sourceHeld"
    case installTypeExists = "install.typeExists"
    case installUnproven = "install.unproven"
    case installVersionOlder = "install.versionOlder"

    // MARK: remove
    case removeKeepsItems = "remove.keepsItems"
    case removeConnectorGoes = "remove.connectorGoes"
    case removeConnectorSettingsGo = "remove.connectorSettingsGo"
    case removeSourceKeeps = "remove.sourceKeeps"
    case removedKeptItems = "remove.keptItems"

    // MARK: plugin page
    case headingWhereItRuns = "plugin.heading.whereItRuns"
    case headingSettings = "plugin.heading.settings"
    case headingSignIn = "plugin.heading.signIn"
    case headingWhereRecordsLand = "plugin.heading.whereRecordsLand"
    case headingPreviews = "plugin.heading.previews"
    case headingRuns = "plugin.heading.runs"
    case headingTypes = "plugin.heading.types"
    case notRunYet = "plugin.notRunYet"
    case runsEvery = "plugin.runsEvery"
    case runsOn = "plugin.runsOn"
    case hostInstallingHere = "plugin.hostInstalling"
    case previewNoHost = "plugin.previewNoHost"
    case intervalHour = "interval.hour"
    case intervalDay = "interval.day"
    case settingRequired = "plugin.settingRequired"
    case settingUsesDefault = "plugin.settingUsesDefault"
    case settingsMissingCaption = "plugin.settingsMissing"
    case secretSet = "plugin.secretSet"
    case secretNotSet = "plugin.secretNotSet"
    case signInAddressRefused = "plugin.signInAddressRefused"
    case secretUnreadable = "plugin.secretUnreadable"
    case secretPrompt = "plugin.secretPrompt"
    case secretTypeAgain = "plugin.secretTypeAgain"
    case secretNothingEntered = "plugin.secretNothingEntered"
    case secretPasteAgain = "plugin.secretPasteAgain"
    case secretFileNotText = "plugin.secretFileNotText"
    case secretFileTooLarge = "plugin.secretFileTooLarge"
    case secretFileUnreadable = "plugin.secretFileUnreadable"
    case removeSecretDetail = "plugin.removeSecret"
    case removeRequiredSecretDetail = "plugin.removeRequiredSecret"
    case signInSignedIn = "signIn.signedIn"
    case signInWaiting = "signIn.waiting"
    case signInRequired = "signIn.required"
    case signInFailed = "signIn.failed"
    case signInExpired = "signIn.expired"
    case labelType = "plugin.labelType"
    case labelTier = "plugin.labelTier"
    case kindNotBroughtIn = "plugin.kindNotBroughtIn"
    case rewriteDetail = "rewrite.detail"
    case rewriteNothingTitle = "rewrite.nothingTitle"
    case rewriteNothingDetail = "rewrite.nothingDetail"
    case rewriteOneTitle = "rewrite.oneTitle"
    case rewriteWaitingCaption = "rewrite.waiting"
    case previewCaption = "preview.caption"
    case previewRow = "preview.row"
    case previewWaiting = "preview.waiting"
    case previewFailed = "preview.failed"
    case previewNoRecord = "preview.noRecord"
    case typesStayCaption = "plugin.typesStay"

    // MARK: hosts
    case hostsLead = "hosts.lead"
    case hostsNoneTitle = "hosts.noneTitle"
    case hostsNoneDetail = "hosts.noneDetail"
    case headingMachines = "hosts.machines"
    case addHostMessage = "hosts.addMessage"
    case hostNamePrompt = "hosts.namePrompt"
    case linkCaption = "hosts.linkCaption"
    case hostLinkedNotSeen = "hosts.linkedNotSeen"
    case hostNotLinked = "hosts.notLinked"
    case hostRevokedOne = "hosts.revokedOne"
    case removeHostRevokes = "hosts.removeRevokes"
    case moveConnectorTitle = "hosts.moveTitle"
    case noHost = "hosts.noHost"
    case columnConnector = "hosts.column.connector"
    case columnVersion = "hosts.column.version"
    case columnKey = "hosts.column.key"
    case columnRunsOn = "hosts.column.runsOn"
    case keyCreated = "hosts.keyCreated"
    case keyNotYet = "hosts.keyNotYet"
    case draftHostNotMade = "draft.hostNotMade"
    // MARK: commands of the access pages
    case actionRename = "action.rename"
    case actionRenameMenu = "action.renameMenu"
    case actionRemove = "action.remove"
    case actionRemoveMenu = "action.removeMenu"
    case actionEnd = "action.end"
    case actionEndMenu = "action.endMenu"
    case actionCancel = "action.cancel"
    case actionDone = "action.done"
    case actionChange = "action.change"
    case actionCopied = "action.copied"
    case actionRevoke = "action.revoke"
    case actionRevokeMenu = "action.revokeMenu"
    case actionShowMore = "action.showMore"
    case actionGiveLess = "action.giveLess"
    case actionGiveLessMenu = "action.giveLessMenu"

    // MARK: time
    case timeNow = "time.now"
    case timeNever = "time.never"
    case timeToday = "time.today"
    case timeTomorrow = "time.tomorrow"
    case timeYesterday = "time.yesterday"
    case timeTodayInSentence = "time.todayInSentence"
    case timeYesterdayInSentence = "time.yesterdayInSentence"

    // MARK: column
    case columnName = "column.name"
    case columnLastUsed = "column.lastUsed"
    case columnSince = "column.since"
    case columnExpires = "column.expires"
    case columnApp = "column.app"
    case columnKind = "column.kind"
    case columnItems = "column.items"
    case columnSettings = "column.settings"
    case columnOwnData = "column.ownData"
    case columnLabel = "column.label"
    case columnSource = "column.source"
    case columnAccess = "column.access"
    case columnCreatedBy = "column.createdBy"

    // MARK: access levels
    case accessReadAndEdit = "access.readAndEdit"
    case accessReadOnly = "access.readOnly"
    case accessNone = "access.none"
    case accessFull = "access.full"

    // MARK: access, as the page where the owner allows an app words it
    case accessItems = "access.items"
    case accessCustomTypes = "access.customTypes"
    case accessBuiltInTypes = "access.builtInTypes"
    case accessSharedTypes = "access.sharedTypes"
    case accessAppsData = "access.appsData"
    case accessLinks = "access.links"
    case accessItemDetails = "access.itemDetails"
    case accessDefinitions = "access.definitions"
    case accessDataTypes = "access.dataTypes"
    case accessRelationshipTypes = "access.relationshipTypes"
    case accessEmail = "access.email"
    case accessAvatar = "access.avatar"

    // MARK: you
    case youProfile = "you.profile"
    case youName = "you.name"
    case youUsername = "you.username"
    case youUsernameDetail = "you.usernameDetail"
    case youEmail = "you.email"
    case youEmailDetail = "you.emailDetail"
    case youPassword = "you.password"
    case youPasswordDetail = "you.passwordDetail"
    case youChangePassword = "you.changePassword"
    case youCurrentPassword = "you.currentPassword"
    case youNewPassword = "you.newPassword"
    case youPasswordChanged = "you.passwordChanged"
    case youPasskeys = "you.passkeys"
    case youAddPasskey = "you.addPasskey"
    case youNoPasskeys = "you.noPasskeys"
    case youPasskeyUnnamed = "you.passkeyUnnamed"
    case youPasskeyAddressRefused = "you.passkeyAddressRefused"
    case youRenamePasskey = "you.renamePasskey"
    case youRemovePasskeyMessage = "you.removePasskeyMessage"
    case youSignedInHere = "you.signedInHere"

    // MARK: sign-ins
    case signInsLead = "signIns.lead"
    case signInsBrowsers = "signIns.browsers"
    case signInsApps = "signIns.apps"
    case signInsKeys = "signIns.keys"
    case signInsOthers = "signIns.others"
    case signInsEndAllBrowsers = "signIns.endAllBrowsers"
    case signInsEndAllApps = "signIns.endAllApps"
    case signInsEndAllKeys = "signIns.endAllKeys"
    case signInsEndAllOthers = "signIns.endAllOthers"
    case signInsEndAllBrowsersTitle = "signIns.endAllBrowsersTitle"
    case signInsEndAllAppsTitle = "signIns.endAllAppsTitle"
    case signInsEndAllKeysTitle = "signIns.endAllKeysTitle"
    case signInsEndAllOthersTitle = "signIns.endAllOthersTitle"
    case signInsEndAllBrowsersMessage = "signIns.endAllBrowsersMessage"
    case signInsEndAllAppsMessage = "signIns.endAllAppsMessage"
    case signInsEndAllAppsButOwnMessage = "signIns.endAllAppsButOwnMessage"
    case signInsEndAllKeysMessage = "signIns.endAllKeysMessage"
    case signInsEndAllKeysButOwnMessage = "signIns.endAllKeysButOwnMessage"
    case signInsEndAllOthersMessage = "signIns.endAllOthersMessage"
    case signInsEndAll = "signIns.endAll"
    case signInsEndAllAndRevoke = "signIns.endAllAndRevoke"
    case signInsThisApp = "signIns.thisApp"
    case signInsRename = "signIns.rename"
    case signInsEndBrowserMessage = "signIns.endBrowserMessage"
    case signInsEndAppMessage = "signIns.endAppMessage"
    case signInsEndKeyMessage = "signIns.endKeyMessage"
    case signInsEndOtherMessage = "signIns.endOtherMessage"
    case signInsEndAndRevoke = "signIns.endAndRevoke"
    case signInsKeyMadeOne = "signIns.keyMadeOne"
    case signInsCantTellOwn = "signIns.cantTellOwn"
    case signInsEmpty = "signIns.empty"

    // MARK: apps
    case appsLead = "apps.lead"
    case appsCaption = "apps.caption"
    case appsKindApp = "apps.kindApp"
    case appsKindWeb = "apps.kindWeb"
    case appsKindCommandLine = "apps.kindCommandLine"
    case appsNoOwnData = "apps.noOwnData"
    case appsItemOne = "apps.itemOne"
    case appsShowData = "apps.showData"
    case appsGiveDataMenu = "apps.giveDataMenu"
    case appsDeleteDataMenu = "apps.deleteDataMenu"
    case appsDisconnectMenu = "apps.disconnectMenu"
    case appsDisconnect = "apps.disconnect"
    case appsDisconnectMessage = "apps.disconnectMessage"
    case appsRevokeKeys = "apps.revokeKeys"
    case appsRevokeKeysNone = "apps.revokeKeysNone"
    case appsRevokeKeysOne = "apps.revokeKeysOne"
    case appsDeleteOwnData = "apps.deleteOwnData"
    case appsDeleteOwnDataOverCap = "apps.deleteOwnDataOverCap"
    case appsDataNone = "apps.dataNone"
    case appsDeleteDataMessage = "apps.deleteDataMessage"
    case appsDeletePermanently = "apps.deletePermanently"
    case appsGiveDataTitle = "apps.giveDataTitle"
    case appsGiveDataData = "apps.giveDataData"
    case appsGiveDataTo = "apps.giveDataTo"
    case appsGiveData = "apps.giveData"
    case appsNoOtherApps = "apps.noOtherApps"
    case appsLessAccessTitle = "apps.lessAccessTitle"
    case appsEmpty = "apps.empty"
    case appsEmptyDetail = "apps.emptyDetail"

    // MARK: keys
    case keysLead = "keys.lead"
    case keysNewKey = "keys.newKey"
    case keysNewKeyButton = "keys.newKeyButton"
    case keysNewKeyMessage = "keys.newKeyMessage"
    case keysOwnerKeyNeedsManage = "keys.ownerKeyNeedsManage"
    case keysLabel = "keys.label"
    case keysSource = "keys.source"
    case keysSourceDetail = "keys.sourceDetail"
    case keysItems = "keys.items"
    case keysItemTypes = "keys.itemTypes"
    case keysItemTypesDetail = "keys.itemTypesDetail"
    case keysAllTypes = "keys.allTypes"
    case keysLinks = "keys.links"
    case keysProfile = "keys.profile"
    case keysOwnerTasks = "keys.ownerTasks"
    case keysOwnerTasksDetail = "keys.ownerTasksDetail"
    case keysTasksNone = "keys.tasksNone"
    case keysTasksBackups = "keys.tasksBackups"
    case keysTasksSettings = "keys.tasksSettings"
    case keysTasksWebhooks = "keys.tasksWebhooks"
    case keysTasksActivity = "keys.tasksActivity"
    case keysTasksAll = "keys.tasksAll"
    case keysTasksKeep = "keys.tasksKeep"
    case keysTaskOne = "keys.taskOne"
    case keysExpires = "keys.expires"
    case keysIn30Days = "keys.in30Days"
    case keysIn90Days = "keys.in90Days"
    case keysIn1Year = "keys.in1Year"
    case keysCreateKey = "keys.createKey"
    case keysCreatedTitle = "keys.createdTitle"
    case keysCreatedMessage = "keys.createdMessage"
    case keysYou = "keys.you"
    case keysChangeExpiryMenu = "keys.changeExpiryMenu"
    case keysChangeExpiry = "keys.changeExpiry"
    case keysLessAccessTitle = "keys.lessAccessTitle"
    case keysRevokeMessage = "keys.revokeMessage"
    case keysEmpty = "keys.empty"
    case keysEmptyDetail = "keys.emptyDetail"

    // MARK: webhooks page
    case webhooksNew = "webhooks.new"
    case webhooksNewButton = "webhooks.newButton"
    case webhooksLead = "webhooks.lead"
    case webhooksEmpty = "webhooks.empty"
    case webhooksEmptyDetail = "webhooks.emptyDetail"
    case webhooksSending = "webhooks.sending"
    case webhooksPaused = "webhooks.paused"
    case webhooksActive = "webhooks.active"
    case webhooksEdit = "webhooks.edit"
    case webhooksPause = "webhooks.pause"
    case webhooksResume = "webhooks.resume"
    case webhooksReplaceSecret = "webhooks.replaceSecret"
    case webhooksShowDeliveries = "webhooks.showDeliveries"
    case webhooksDelete = "webhooks.delete"
    case webhooksNotOwn = "webhooks.notOwn"
    case webhooksNotOwnCanDelete = "webhooks.notOwnCanDelete"
    case webhooksDeleteMessage = "webhooks.deleteMessage"
    case webhooksDeleteConfirm = "webhooks.deleteConfirm"
    case webhooksReplaceTitle = "webhooks.replaceTitle"
    case webhooksReplaceMessage = "webhooks.replaceMessage"
    case webhooksReplaceConfirm = "webhooks.replaceConfirm"
    case webhooksCancel = "webhooks.cancel"
    case webhookNewMessage = "webhook.newMessage"
    case webhookEditTitle = "webhook.editTitle"
    case webhookAddress = "webhook.address"
    case webhookAddressPrompt = "webhook.addressPrompt"
    case webhookEvents = "webhook.events"
    case webhookTypeFilter = "webhook.typeFilter"
    case webhookTypeFilterPrompt = "webhook.typeFilterPrompt"
    case webhookCreate = "webhook.create"
    case webhookSave = "webhook.save"
    case webhookConflict = "webhook.conflict"
    case webhookUseCurrent = "webhook.useCurrent"
    case webhookKeepMine = "webhook.keepMine"
    case webhookSecretTitle = "webhook.secretTitle"
    case webhookSecretMessage = "webhook.secretMessage"
    case webhookCopy = "webhook.copy"
    case webhookCopied = "webhook.copied"
    case webhookDone = "webhook.done"
    case deliveriesWhen = "deliveries.when"
    case deliveriesEvent = "deliveries.event"
    case deliveriesOutcome = "deliveries.outcome"
    case deliveriesAnswer = "deliveries.answer"
    case deliveriesTries = "deliveries.tries"
    case deliveriesRedeliver = "deliveries.redeliver"
    case deliveriesShowMore = "deliveries.showMore"
    case deliveriesHide = "deliveries.hide"
    case deliveriesEmpty = "deliveries.empty"
    case deliveriesCaption = "deliveries.caption"
    case deliverySucceeded = "delivery.succeeded"
    case deliveryFailed = "delivery.failed"
    case deliveryTryingAgain = "delivery.tryingAgain"
    case deliverySending = "delivery.sending"
    case deliveryNotSent = "delivery.notSent"
    case backupsBackUpNow = "backups.backUpNow"
    case backupsBackingUp = "backups.backingUp"
    case backupsWhereTheyGo = "backups.whereTheyGo"
    case backupsFolder = "backups.folder"
    case backupsBucket = "backups.bucket"
    case backupsNowhere = "backups.nowhere"
    case backupsNowhereDetail = "backups.nowhereDetail"
    case backupsShowSettings = "backups.showSettings"
    case backupsBackUp = "backups.backUp"
    case backupsEveryHour = "backups.everyHour"
    case backupsEverySixHours = "backups.everySixHours"
    case backupsEveryDay = "backups.everyDay"
    case backupsNever = "backups.never"
    case backupsList = "backups.list"
    case backupsTaken = "backups.taken"
    case backupsSize = "backups.size"
    case backupsRestore = "backups.restore"
    case backupsRestoring = "backups.restoring"
    case backupsCaption = "backups.caption"
    case backupsEmpty = "backups.empty"
    case backupsEmptyDetail = "backups.emptyDetail"
    case backupsRestoreMessage = "backups.restoreMessage"
    case backupsCancel = "backups.cancel"
    case backupsArchives = "backups.archives"
    case backupsExportTitle = "backups.exportTitle"
    case backupsExportDetail = "backups.exportDetail"
    case backupsExport = "backups.export"
    case backupsExporting = "backups.exporting"
    case backupsRestoreArchiveTitle = "backups.restoreArchiveTitle"
    case backupsRestoreArchiveDetail = "backups.restoreArchiveDetail"
    case backupsRestoreArchive = "backups.restoreArchive"
    case backupsReportTitle = "backups.reportTitle"
    case backupsReportNothing = "backups.reportNothing"
    case backupsReportSecrets = "backups.reportSecrets"
    case backupsReportNotRestored = "backups.reportNotRestored"
    case backupsReportFilesMissing = "backups.reportFilesMissing"
    case backupsDone = "backups.done"
    case backupsReportItems = "backups.reportItems"
    case backupsReportDuplicates = "backups.reportDuplicates"
    case backupsReportFiles = "backups.reportFiles"
    case backupsReportTypes = "backups.reportTypes"
    case backupsReportSettings = "backups.reportSettings"
    case backupsReportPlugins = "backups.reportPlugins"
    case backupsReportLinks = "backups.reportLinks"
    case backupsFilesLost = "backups.filesLost"
    case backupsFromAnother = "backups.fromAnother"
    case backupsRestoreFromAnotherMessage = "backups.restoreFromAnotherMessage"
    case backupsRestoreArchiveMessage = "backups.restoreArchiveMessage"
    case backupsWhereUnknown = "backups.whereUnknown"
    case backupsReportPrevious = "backups.reportPrevious"
    case backupsReportTypesWithoutWriter = "backups.reportTypesWithoutWriter"

    // MARK: apple bridge
    case bridgeHeading = "plugin.bridge.heading"
    case bridgeName = "plugin.bridge.name"
    case bridgeCaption = "plugin.bridge.caption"
    case bridgePermissions = "plugin.bridge.permissions"
    case bridgeApproval = "plugin.bridge.approval"
    case actionShowThisMac = "action.showThisMac"
    case actionTurnOn = "action.turnOn"
    case actionRestart = "action.restart"
    case actionApprove = "action.approve"
    case actionApproveAgain = "action.approveAgain"
    case actionAcceptNewSize = "action.acceptNewSize"
    case actionOpenSystemSettings = "action.openSystemSettings"
    case bridgeOff = "plugin.bridge.off"
    case bridgeStarting = "plugin.bridge.starting"
    case bridgeFailed = "plugin.bridge.failed"
    case bridgeNotRunning = "plugin.bridge.notRunning"
    case bridgeLoginItems = "plugin.bridge.loginItems"
    case bridgeAnother = "plugin.bridge.another"
    case bridgeNotInThisBuild = "plugin.bridge.notInThisBuild"
    case bridgeInstalling = "plugin.bridge.installing"
    case bridgeUnrecognized = "plugin.bridge.unrecognized"
    case bridgeFullDiskAccess = "plugin.bridge.fullDiskAccess"
    case bridgeReadOnlyEnough = "plugin.bridge.readOnlyEnough"
    case bridgeNotApproved = "plugin.bridge.notApproved"
    case bridgeApproving = "plugin.bridge.approving"
    case bridgeNoKey = "plugin.bridge.noKey"
    case bridgeKeyElsewhere = "plugin.bridge.keyElsewhere"
    case bridgeNotStored = "plugin.bridge.notStored"
    case bridgeKeyKept = "plugin.bridge.keyKept"
    case bridgeRevokeMessage = "plugin.bridge.revokeMessage"
    case bridgeAvailable = "plugin.bridge.available"
    case bridgeAvailableAll = "plugin.bridge.availableAll"
    case bridgeAvailableReading = "plugin.bridge.availableReading"
    case bridgeReasonNotSupported = "plugin.bridge.reason.notSupported"
    case removeBridgeRevokes = "remove.bridgeRevokes"
    case nextBridgeRunHere = "plugin.next.bridgeRunHere"
    case nextBridgeTurnOn = "plugin.next.bridgeTurnOn"
    case nextBridgeNotRunning = "plugin.next.bridgeNotRunning"
    case nextBridgeFullDiskAccess = "plugin.next.bridgeFullDiskAccess"
    case nextBridgeApprove = "plugin.next.bridgeApprove"
    case nextBridgeChoosePort = "plugin.next.bridgeChoosePort"
    case moveBridgeHere = "plugin.bridge.moveHere"

    /// The words as a string.
    var string: String { String(localized: String.LocalizationValue(rawValue), bundle: .module) }
}

extension Words {
    /// The package's resource bundle, which holds the String Catalog.
    static var catalog: Bundle { .module }

    static let bundle = LocalizedStringResource.BundleDescription.atURL(Bundle.module.bundleURL)

    /// The catalog keys of the words below.
    static let formattedKeys: Set<String> = accessFormattedKeys.union(bridgeFormattedKeys).union([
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
        "plugin.typeCount",
        "plugin.edgeTypeCount",
        "plugin.detailConnector",
        "plugin.detailTypeFamily",
        "plugin.runsOnHost",
        "plugin.version",
        "plugin.by",
        "plugin.removed",
        "remove.title",
        "plugin.needsMarfa",
        "plugin.noResultsFor",
        "plugin.installedFromFile",
        "plugin.updatedFromFile",
        "plugin.unchangedFromFile",
        "plugin.lastRunSucceeded",
        "plugin.lastRunFailed",
        "plugin.signInTo",
        "plugin.next.fillIn",
        "plugin.next.signIn",
        "plugin.hostNotLinked",
        "plugin.movedWhileInstalling",
        "install.needsNewerServer",
        "remove.keeps",
        "remove.kept",
        "remove.registrations",
        "remove.sourceKept",
        "remove.sourceKeptNoState",
        "interval.default",
        "interval.minutes",
        "interval.hours",
        "rewrite.title",
        "preview.lands",
        "preview.landsUntitled",
        "preview.asked",
        "hosts.connectorsOn",
        "hosts.linkedSeen",
        "hosts.thisMacHost",
        "hosts.thisMacLine",
        "hosts.linkWaiting",
        "hosts.linkFor",
        "hosts.removed",
        "hosts.revoked",
        "hosts.left",
        "hosts.removeLeaves",
        "hosts.moveRevokes",
        "hosts.moveRevokesNoHost",
        "hosts.linkedElsewhere",
        "hosts.runsOnFor",
        "type.subtypeCount",
        "type.addFieldFirst",
        "activity.kept",
        "activity.items",
        "activity.edges",
        "folders.copyListed",
        "folders.unsent",
        "job.every.seconds",
        "job.every.hours",
        "job.every.minutes",
        "job.tomorrowAt",
        "job.dayTime",
        "webhooks.deleteTitle",
        "webhooks.registeredBy",
        "webhooks.typeOnly",
        "deliveries.title",
        "backups.restoreTitle",
        "backups.restoreArchiveTitleNamed",
        "backups.exported",
        "backups.keptLackingOne",
        "backups.keptLacking",
        "backups.keptUnchecked",
        "backups.every",
        "backups.tookBackup",
    ])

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

    /// "Today at 09:14" or "2 Dec 2026 at 22:05", for a moment in a table, in the owner's time zone.
    static func moment(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }

    /// "3 Oct", a day the page names.
    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated))
    }

    // MARK: Plugins

    /// "3 types", for any count but one.
    static func typeCount(_ count: Int) -> String {
        String(localized: LocalizedStringResource("plugin.typeCount", defaultValue: "\(count) types", bundle: bundle))
    }

    /// "2 edge types", for any count but one.
    static func edgeTypeCount(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "plugin.edgeTypeCount", defaultValue: "\(count) edge types", bundle: bundle))
    }

    /// "Connector. Version 0.4.0.", what a connector plugin is.
    static func detailConnector(_ version: String) -> String {
        String(
            localized: LocalizedStringResource(
                "plugin.detailConnector", defaultValue: "Connector. Version \(version).", bundle: bundle))
    }

    /// "Add or cancel the new field for Note first.", why a quit stops while a field the owner has started is not added.
    static func typeAddFieldFirst(_ type: String) -> String {
        String(
            localized: LocalizedStringResource(
                "type.addFieldFirst", defaultValue: "Add or cancel the new field for \(type) first.", bundle: bundle))
    }

    /// "Type family. Version 1.2.0.", what a plugin of types alone is.
    static func detailTypeFamily(_ version: String) -> String {
        String(
            localized: LocalizedStringResource(
                "plugin.detailTypeFamily", defaultValue: "Type family. Version \(version).", bundle: bundle))
    }

    /// "It runs on Studio Mac.", the host a connector runs on.
    static func runsOnHost(_ host: String) -> String {
        String(
            localized: LocalizedStringResource("plugin.runsOnHost", defaultValue: "It runs on \(host).", bundle: bundle)
        )
    }

    /// "Version 0.4.0", a plugin's version under its title.
    static func version(_ version: String) -> String {
        String(localized: LocalizedStringResource("plugin.version", defaultValue: "Version \(version)", bundle: bundle))
    }

    /// "By WithMarfa", who made a plugin.
    static func by(_ maker: String) -> String {
        String(localized: LocalizedStringResource("plugin.by", defaultValue: "By \(maker)", bundle: bundle))
    }

    /// "Removed Tickets", the note after a plugin is removed.
    static func pluginRemoved(_ name: String) -> String {
        String(localized: LocalizedStringResource("plugin.removed", defaultValue: "Removed \(name)", bundle: bundle))
    }

    /// "Remove Tickets?", the title of the alert before a plugin or a host is removed.
    static func removeTitle(_ name: String) -> String {
        String(localized: LocalizedStringResource("remove.title", defaultValue: "Remove \(name)?", bundle: bundle))
    }

    /// "Needs Marfa 0.0.140 or later", why a published plugin cannot be installed.
    static func needsMarfa(_ release: String) -> String {
        String(
            localized: LocalizedStringResource(
                "plugin.needsMarfa", defaultValue: "Needs Marfa \(release) or later", bundle: bundle))
    }

    /// "No plugin matches “cal”."
    static func noResultsFor(_ search: String) -> String {
        String(
            localized: LocalizedStringResource(
                "plugin.noResultsFor", defaultValue: "No plugin matches “\(search)”.", bundle: bundle))
    }

    /// "Installed Tickets 1.2.0.", the note after a file installs a new plugin.
    static func installedFromFile(_ title: String, _ version: String) -> String {
        String(
            localized: LocalizedStringResource(
                "plugin.installedFromFile", defaultValue: "Installed \(title) \(version).", bundle: bundle))
    }

    /// "Updated Tickets to 1.2.0.", the note after a file updates a plugin.
    static func updatedFromFile(_ title: String, _ version: String) -> String {
        String(
            localized: LocalizedStringResource(
                "plugin.updatedFromFile", defaultValue: "Updated \(title) to \(version).", bundle: bundle))
    }

    /// "Tickets 1.2.0 is already installed.", the note after a file changes nothing.
    static func unchangedFromFile(_ title: String, _ version: String) -> String {
        String(
            localized: LocalizedStringResource(
                "plugin.unchangedFromFile", defaultValue: "\(title) \(version) is already installed.", bundle: bundle))
    }

    /// "Last run today at 09:16.", where `when` is a phrase from ``when(_:now:calendar:)``.
    static func lastRunSucceeded(_ when: String) -> String {
        String(
            localized: LocalizedStringResource(
                "plugin.lastRunSucceeded", defaultValue: "Last run \(when).", bundle: bundle))
    }

    /// "Last run failed today at 09:16.", where `when` is a phrase from ``when(_:now:calendar:)``.
    static func lastRunFailed(_ when: String) -> String {
        String(
            localized: LocalizedStringResource(
                "plugin.lastRunFailed", defaultValue: "Last run failed \(when).", bundle: bundle))
    }

    /// "Sign in to Raindrop.io", the button that starts a connector's sign-in.
    static func signInTo(_ source: String) -> String {
        String(
            localized: LocalizedStringResource("plugin.signInTo", defaultValue: "Sign in to \(source)", bundle: bundle))
    }

    /// "Fill in Feeds.", the next step of a connector with one required setting empty.
    static func nextFillIn(_ label: String) -> String {
        String(
            localized: LocalizedStringResource("plugin.next.fillIn", defaultValue: "Fill in \(label).", bundle: bundle))
    }

    /// "Sign in to Raindrop.io.", the next step of a connector whose service needs a sign-in.
    static func nextSignIn(_ source: String) -> String {
        String(
            localized: LocalizedStringResource(
                "plugin.next.signIn", defaultValue: "Sign in to \(source).", bundle: bundle))
    }

    /// "Mac mini isn’t linked yet.", a connector's host that has not linked.
    static func hostNotLinked(_ host: String) -> String {
        String(
            localized: LocalizedStringResource(
                "plugin.hostNotLinked", defaultValue: "\(host) isn’t linked yet.", bundle: bundle))
    }

    /// "It now runs on Server, chosen while this Mac’s host was being installed.", when Run on This Mac found its
    /// connector put on another host.
    static func movedWhileInstalling(_ host: String) -> String {
        String(
            localized: LocalizedStringResource(
                "plugin.movedWhileInstalling",
                defaultValue: "It now runs on \(host), chosen while this Mac’s host was being installed.",
                bundle: bundle))
    }

    /// Why a plugin was not installed: it needs a later Marfa than the one running.
    static func installNeedsNewerServer(_ marfa: String, _ server: String) -> String {
        String(
            localized: LocalizedStringResource(
                "install.needsNewerServer",
                defaultValue: "This plugin needs Marfa \(marfa) or later. Your Marfa runs \(server).", bundle: bundle))
    }

    /// "Your Marfa keeps its 3 types and 1 edge type, and every item of them.", before a removal.
    static func removeKeeps(_ types: String) -> String {
        String(
            localized: LocalizedStringResource(
                "remove.keeps", defaultValue: "Your Marfa keeps its \(types), and every item of them.", bundle: bundle))
    }

    /// "Kept its 3 types and every item of them.", after a removal.
    static func removedKept(_ types: String) -> String {
        String(
            localized: LocalizedStringResource(
                "remove.kept", defaultValue: "Kept its \(types), and every item of them.", bundle: bundle))
    }

    /// The registrations of the connector that a removal took away.
    static func removedRegistrations(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "remove.registrations", defaultValue: "Connector registrations removed: \(count).", bundle: bundle))
    }

    /// What the source keeps after a removal, when it had state.
    static func removedSourceKept(_ agreements: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "remove.sourceKept",
                defaultValue:
                    "The source keeps what it had read, and its agreements (\(agreements)), for a later install.",
                bundle: bundle))
    }

    /// What the source keeps after a removal, when it had read nothing yet.
    static func removedSourceKeptNoState(_ agreements: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "remove.sourceKeptNoState",
                defaultValue: "The source keeps its agreements (\(agreements)) for a later install.", bundle: bundle))
    }

    /// "Default (Every 15 minutes)", the interval a connector runs at unless set.
    static func intervalDefault(_ interval: String) -> String {
        String(
            localized: LocalizedStringResource(
                "interval.default", defaultValue: "Default (\(interval))", bundle: bundle))
    }

    /// "Every 15 Minutes", an interval in minutes.
    static func intervalMinutes(_ minutes: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "interval.minutes", defaultValue: "Every \(minutes) Minutes", bundle: bundle))
    }

    /// "Every 6 Hours", an interval in hours.
    static func intervalHours(_ hours: Int) -> String {
        String(
            localized: LocalizedStringResource("interval.hours", defaultValue: "Every \(hours) Hours", bundle: bundle))
    }

    /// "Move 12 Records?", for any count but zero and one.
    static func rewriteTitle(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource("rewrite.title", defaultValue: "Move \(count) Records?", bundle: bundle))
    }

    /// "Lands as Bookmark: “Reading list”.", or "Lands as Bookmark." for a record with no title.
    static func previewLands(_ type: String, _ title: String) -> String {
        if title.isEmpty {
            return String(
                localized: LocalizedStringResource(
                    "preview.landsUntitled", defaultValue: "Lands as \(type).", bundle: bundle))
        }
        return String(
            localized: LocalizedStringResource(
                "preview.lands", defaultValue: "Lands as \(type): “\(title)”.", bundle: bundle))
    }

    /// "Asked today at 09:16.", where `when` is a phrase from ``when(_:now:calendar:)``.
    static func previewAsked(_ when: String) -> String {
        String(localized: LocalizedStringResource("preview.asked", defaultValue: "Asked \(when).", bundle: bundle))
    }

    // MARK: Hosts

    /// "Connectors on Studio Mac", the heading of a host's connectors.
    static func connectorsOn(_ host: String) -> String {
        String(
            localized: LocalizedStringResource(
                "hosts.connectorsOn", defaultValue: "Connectors on \(host)", bundle: bundle))
    }

    /// "Linked. Last seen today at 09:16.", where `when` is a phrase from ``when(_:now:calendar:)``.
    static func hostLinkedSeen(_ when: String) -> String {
        String(
            localized: LocalizedStringResource(
                "hosts.linkedSeen", defaultValue: "Linked. Last seen \(when).", bundle: bundle))
    }

    /// "MacBook Pro (This Mac)", this Mac's host where hosts are listed.
    static func thisMacHost(_ host: String) -> String {
        String(
            localized: LocalizedStringResource("hosts.thisMacHost", defaultValue: "\(host) (This Mac)", bundle: bundle))
    }

    /// "This Mac. Linked. Last seen a minute ago.", the line of this Mac's host on Hosts.
    static func thisMacLine(_ line: String) -> String {
        String(
            localized: LocalizedStringResource("hosts.thisMacLine", defaultValue: "This Mac. \(line)", bundle: bundle))
    }

    /// "Waiting to link. Its link works until today at 09:31.", a host not yet linked.
    static func hostLinkWaiting(_ when: String) -> String {
        String(
            localized: LocalizedStringResource(
                "hosts.linkWaiting", defaultValue: "Waiting to link. Its link works until \(when).", bundle: bundle))
    }

    /// "Link for Studio Mac", the title of the sheet that shows a host's link.
    static func linkFor(_ host: String) -> String {
        String(localized: LocalizedStringResource("hosts.linkFor", defaultValue: "Link for \(host)", bundle: bundle))
    }

    /// "Removed Studio Mac", the note after a host is removed.
    static func hostRemoved(_ host: String) -> String {
        String(localized: LocalizedStringResource("hosts.removed", defaultValue: "Removed \(host)", bundle: bundle))
    }

    /// "3 keys revoked.", for any count but one.
    static func hostRevoked(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource("hosts.revoked", defaultValue: "\(count) keys revoked.", bundle: bundle))
    }

    /// "No host runs Raindrop.io and Readwise now.", after a host is removed.
    static func hostLeft(_ connectors: String) -> String {
        String(
            localized: LocalizedStringResource(
                "hosts.left", defaultValue: "No host runs \(connectors) now.", bundle: bundle))
    }

    /// "Then no host runs Raindrop.io.", in the alert before a host is removed.
    static func removeHostLeaves(_ connectors: String) -> String {
        String(
            localized: LocalizedStringResource(
                "hosts.removeLeaves", defaultValue: "Then no host runs \(connectors).", bundle: bundle))
    }

    /// What moving a connector away from `host` revokes.
    static func moveRevokes(_ host: String) -> String {
        String(
            localized: LocalizedStringResource(
                "hosts.moveRevokes",
                defaultValue:
                    "This revokes the key \(host) made for this connector. The host it moves to makes a new one.",
                bundle: bundle))
    }

    /// What moving a connector from `host` to no host revokes, and that it waits until a host is chosen.
    static func moveRevokesToNoHost(_ host: String) -> String {
        String(
            localized: LocalizedStringResource(
                "hosts.moveRevokesNoHost",
                defaultValue:
                    "This revokes the key \(host) made for this connector. It doesn’t run until you choose a host.",
                bundle: bundle))
    }

    /// Why Run on This Mac can't link this Mac's host: it is linked to the Marfa at `address`.
    static func hostLinkedElsewhere(_ address: String) -> String {
        String(
            localized: LocalizedStringResource(
                "hosts.linkedElsewhere",
                defaultValue:
                    "The connector host on this Mac is linked to \(address). Remove it on This Mac to link it here.",
                bundle: bundle))
    }

    /// "Runs On for Raindrop.io", the name a screen reader gives a connector's host pop-up.
    static func runsOnFor(_ connector: String) -> String {
        String(
            localized: LocalizedStringResource(
                "hosts.runsOnFor", defaultValue: "Runs On for \(connector)", bundle: bundle))
    }

    /// "Delete the webhook to hooks.example.com?", where `host` is the address's host.
    static func webhookDeleteTitle(_ host: String) -> String {
        String(
            localized: LocalizedStringResource(
                "webhooks.deleteTitle", defaultValue: "Delete the webhook to \(host)?", bundle: bundle))
    }

    /// "Registered by Claude Code.", for a webhook another app or a key registered.
    static func webhookRegisteredBy(_ name: String) -> String {
        String(
            localized: LocalizedStringResource(
                "webhooks.registeredBy", defaultValue: "Registered by \(name).", bundle: bundle))
    }

    /// "user.bookmark only.", for a webhook that sends one type's events.
    static func webhookTypeOnly(_ type: String) -> String {
        String(localized: LocalizedStringResource("webhooks.typeOnly", defaultValue: "\(type) only.", bundle: bundle))
    }

    /// "Deliveries to hooks.example.com", where `host` is the address's host.
    static func deliveriesTitle(_ host: String) -> String {
        String(
            localized: LocalizedStringResource(
                "deliveries.title", defaultValue: "Deliveries to \(host)", bundle: bundle))
    }

    /// "Restore the backup from today at 03:00?", where `when` is a phrase from ``when(_:now:calendar:)``.
    static func backupRestoreTitle(_ when: String) -> String {
        String(
            localized: LocalizedStringResource(
                "backups.restoreTitle", defaultValue: "Restore the backup from \(when)?", bundle: bundle))
    }

    /// "Restore Marfa 2026-12-12.tar?", where `name` is the archive's file name.
    static func archiveRestoreTitle(_ name: String) -> String {
        String(
            localized: LocalizedStringResource(
                "backups.restoreArchiveTitleNamed", defaultValue: "Restore \(name)?", bundle: bundle))
    }

    /// "Saved 212 MB to Marfa 2026-12-12.tar.", after an archive is exported.
    static func archiveExported(_ size: String, _ name: String) -> String {
        String(
            localized: LocalizedStringResource(
                "backups.exported", defaultValue: "Saved \(size) to \(name).", bundle: bundle))
    }

    /// Why an exported archive is not at the name the owner chose, and where it is.
    ///
    /// "The archive lacks the contents of 3 files, so it isn’t saved as Marfa.tar. It’s kept at ~/Downloads/Marfa.tar.incomplete.
    /// Move it to keep it."
    static func archiveKeptApart(_ kept: ArchiveKeptApart) -> String {
        let name = kept.wanted.lastPathComponent
        let path = NSString(string: kept.keptAt.path(percentEncoded: false)).abbreviatingWithTildeInPath
        switch kept.missing {
        case nil:
            return String(
                localized: LocalizedStringResource(
                    "backups.keptUnchecked",
                    defaultValue:
                        "The archive couldn’t be checked for missing files, so it isn’t saved as \(name). It’s kept at \(path). Move it to keep it.",
                    bundle: bundle))
        case 1?:
            return String(
                localized: LocalizedStringResource(
                    "backups.keptLackingOne",
                    defaultValue:
                        "The archive lacks the contents of 1 file, so it isn’t saved as \(name). It’s kept at \(path). Move it to keep it.",
                    bundle: bundle))
        case let count?:
            return String(
                localized: LocalizedStringResource(
                    "backups.keptLacking",
                    defaultValue:
                        "The archive lacks the contents of \(count.formatted()) files, so it isn’t saved as \(name). It’s kept at \(path). Move it to keep it.",
                    bundle: bundle))
        }
    }

    /// "Every 30 minutes, when anything changed", for an interval the pop-up has no choice for.
    static func backupEvery(_ interval: String) -> String {
        String(
            localized: LocalizedStringResource(
                "backups.every", defaultValue: "Every \(interval), when anything changed", bundle: bundle))
    }

    /// "Took a backup of 212 MB.", after Back Up Now.
    static func tookBackup(_ size: String) -> String {
        String(
            localized: LocalizedStringResource(
                "backups.tookBackup", defaultValue: "Took a backup of \(size).", bundle: bundle))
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

extension Words {
    /// What a connector reported, such as a run's summary or why it failed, as a sentence.
    ///
    /// Its first word takes a capital when it is all small letters, so "iCloud" and a web address keep theirs, and it
    /// ends with a period unless it ends already. The connector's advice to set settings from the command line is left
    /// out when every setting it names is in `filled`, the settings the page fills itself.
    static func reported(_ text: String, filled: Set<String> = []) -> String {
        var sentence = text.trimmingCharacters(in: .whitespacesAndNewlines)
        sentence.replace(/\. Set (?:it|them)(?: again)? with (?<commands>`[^`]+`(?:, `[^`]+`)*)/) { advice in
            let named = advice.commands.split(separator: ", ").map { command in
                command.split(separator: " ").last?.prefix { $0 != "=" && $0 != "`" } ?? ""
            }
            return named.allSatisfy { filled.contains(String($0)) } ? "" : String(advice.output.0)
        }
        if sentence.prefixMatch(of: /\p{Ll}[\p{Ll}'’-]*[,:;]?(?:\s|$)/) != nil, let first = sentence.first {
            sentence = first.uppercased() + sentence.dropFirst()
        }
        if let last = sentence.last, !".!?…".contains(last) { sentence += "." }
        return sentence
    }
}
