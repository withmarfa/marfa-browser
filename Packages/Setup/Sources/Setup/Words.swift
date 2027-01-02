import Foundation
import Marfa

/// Every word the setup window shows, in one place so the String Catalog and the copy stay in step.
///
/// Each case is a key in the package's `Localizable.xcstrings`, which holds the words themselves. Words with a name in
/// them are the functions in the extension below.
enum Words: String, CaseIterable, Sendable {
    // MARK: actions
    case actionBack = "action.back"
    case actionCancel = "action.cancel"
    case actionContinue = "action.continue"
    case actionContinueInBrowser = "action.continueInBrowser"
    case actionCopyCommand = "action.copyCommand"
    case actionDone = "action.done"
    case actionDontQuit = "action.dontQuit"
    case actionInstall = "action.install"
    case actionInstallAnyway = "action.installAnyway"
    case actionKeepInstalling = "action.keepInstalling"
    case actionLookAgain = "action.lookAgain"
    case actionOpenPageAgain = "action.openPageAgain"
    case actionQuit = "action.quit"
    case actionSetUpNewOne = "action.setUpNewOne"
    case actionSetUpOne = "action.setUpOne"
    case actionShowLog = "action.showLog"
    case actionSignIn = "action.signIn"
    case actionStartAndContinue = "action.startAndContinue"
    case actionStopInstalling = "action.stopInstalling"
    case actionTryAgain = "action.tryAgain"
    case actionUseDifferentMarfa = "action.useDifferentMarfa"

    // MARK: the address
    case addressLabel = "address.label"
    case addressChecking = "address.checking"

    // MARK: claiming elsewhere (S16, S17)
    case claimSay = "claim.say"
    case claimTitle = "claim.title"

    // MARK: installing (S12, S13, S13c, S13d)
    case installingSay = "installing.say"
    case installingTitle = "installing.title"
    case notInstalledSay = "notInstalled.say"
    case notInstalledTitle = "notInstalled.title"
    case notStartedSay = "notStarted.say"
    case notStartedTitle = "notStarted.title"
    case notUpdatedSay = "notUpdated.say"
    case notUpdatedTitle = "notUpdated.title"
    case proofUnavailableSay = "proofUnavailable.say"
    case stepDownload = "step.download"
    case stepInstall = "step.install"
    case stepStart = "step.start"
    case stopTitle = "stop.title"
    case stopMessage = "stop.message"
    case updatingTitle = "updating.title"

    // MARK: a Marfa that is on this Mac
    case foundTitle = "found.title"
    case foundOlderTitle = "found.olderTitle"
    case foundCantStartSay = "found.cantStartSay"
    case foundCantStartHomebrewSay = "found.cantStartHomebrewSay"
    case foundNoFolderTitle = "found.noFolderTitle"
    case foundNoFolderSay = "found.noFolderSay"
    case homebrewTitle = "homebrew.title"
    case homebrewDetail = "homebrew.detail"

    // MARK: last lines
    case lastHaveOne = "last.haveOne"
    case lastNoMarfa = "last.noMarfa"

    // MARK: choosing the owner (S14)
    case ownerTitle = "owner.title"
    case waitAnswer = "wait.answer"
    case waitFinish = "wait.finish"

    // MARK: ready (S15)
    case readyBackups = "ready.backups"
    case readyKeepSettings = "ready.keepSettings"
    case readyKeepSettingsDetail = "ready.keepSettingsDetail"
    case readyTitle = "ready.title"

    // MARK: quitting while Marfa installs
    case quitMessage = "quit.message"
    case quitTitle = "quit.title"

    // MARK: refusals
    case refusalBusy = "refusal.busy"
    case refusalCantReach = "refusal.cantReach"
    case refusalNoAddressYet = "refusal.noAddressYet"
    case refusalNotAnswering = "refusal.notAnswering"
    case refusalNotThisBuild = "refusal.notThisBuild"
    case refusalOwnerUnknown = "refusal.ownerUnknown"

    // MARK: setting up (S10, S11)
    case setUpAnother = "setUp.another"
    case setUpAnotherDetail = "setUp.anotherDetail"
    case setUpSay = "setUp.say"
    case setUpThisMac = "setUp.thisMac"
    case setUpThisMacDetail = "setUp.thisMacDetail"
    case setUpTitle = "setUp.title"
    case thisMacFiles = "thisMac.files"
    case thisMacFilesDetail = "thisMac.filesDetail"
    case thisMacLogin = "thisMac.login"
    case thisMacLoginDetail = "thisMac.loginDetail"
    case thisMacLooking = "thisMac.looking"
    case thisMacOthers = "thisMac.others"
    case thisMacOthersDetail = "thisMac.othersDetail"
    case thisMacTitle = "thisMac.title"

    // MARK: signing in (S5 to S9)
    case signInTitle = "signIn.title"

    // MARK: the window
    case windowTitle = "window.title"

    // MARK: This Mac
    case actionCheckForUpdates = "action.checkForUpdates"
    case actionRemove = "action.remove"
    case actionShowInFinder = "action.showInFinder"
    case actionStart = "action.start"
    case actionStop = "action.stop"
    case actionUpdate = "action.update"
    case quitBridgeInstallMessage = "quit.bridgeInstallMessage"
    case quitBridgeInstallTitle = "quit.bridgeInstallTitle"
    case quitHostInstallMessage = "quit.hostInstallMessage"
    case quitHostInstallTitle = "quit.hostInstallTitle"
    case quitHostRemoveTitle = "quit.hostRemoveTitle"
    case quitHostUpdateMessage = "quit.hostUpdateMessage"
    case quitHostUpdateTitle = "quit.hostUpdateTitle"
    case quitMarfaRemoveTitle = "quit.marfaRemoveTitle"
    case quitRemoveMessage = "quit.removeMessage"
    case pageTitle = "page.title"
    case pageMarfa = "page.marfa"
    case pageHost = "page.host"
    case marfaName = "marfa.name"
    case marfaRunning = "marfa.running"
    case marfaStopped = "marfa.stopped"
    case marfaNotAnswering = "marfa.notAnswering"
    case marfaFiles = "marfa.files"
    case marfaRemoveRow = "marfa.removeRow"
    case marfaCaption = "marfa.caption"
    case marfaHomebrewCaption = "marfa.homebrewCaption"
    case marfaKept = "marfa.kept"
    case marfaFolderMissing = "marfa.folderMissing"
    case startNeedsUpdate = "marfa.startNeedsUpdate"
    case marfaUpdateUnknown = "marfa.updateUnknown"
    case stopMarfaTitle = "stopMarfa.title"
    case stopMarfaMessage = "stopMarfa.message"
    case removeMarfaTitle = "removeMarfa.title"
    case removeMarfaMessage = "removeMarfa.message"
    case workInstalling = "work.installing"
    case workRemoving = "work.removing"
    case workStarting = "work.starting"
    case workStopping = "work.stopping"
    case workUpdating = "work.updating"
    case thisMacChanged = "thisMac.changed"
    case hostName = "host.name"
    case hostNotInstalled = "host.notInstalled"
    case hostNotThisBuild = "host.notThisBuild"
    case hostWhat = "host.what"
    case hostFailed = "host.failed"
    case hostProofUnavailable = "host.proofUnavailable"
    case hostConfirmationNeeded = "host.confirmationNeeded"
    case hostNotConfirmed = "host.notConfirmed"
    case hostKeySignIn = "host.keySignIn"
    case hostLinked = "host.linked"
    case hostNotLinked = "host.notLinked"
    case hostStillListed = "host.stillListed"
    case hostRemovedListingUnknown = "host.removedListingUnknown"
    case hostMakeUnknown = "host.makeUnknown"
    case hostMayBeListed = "host.mayBeListed"
    case hostPersonsHostRuns = "host.personsHostRuns"
    case hostDailyUpdates = "host.dailyUpdates"
    case hostDailyUpdatesDetail = "host.dailyUpdatesDetail"
    case hostRemoveRow = "host.removeRow"
    case hostCaption = "host.caption"
    case removeHostTitle = "removeHost.title"
    case pluginHostFailed = "pluginHost.failed"
    case pluginHostNeedsYou = "pluginHost.needsYou"
    case pluginHostNotRunning = "pluginHost.notRunning"
    case pluginHostProofUnavailable = "pluginHost.proofUnavailable"
    case pluginHostConfirmationNeeded = "pluginHost.confirmationNeeded"
    case pluginHostNotConfirmed = "pluginHost.notConfirmed"
    case pluginHostKeySignIn = "pluginHost.keySignIn"
    case problemAnotherMarfa = "problem.anotherMarfa"

    // MARK: the Apple bridge
    case actionAddShortcut = "action.addShortcut"
    case actionAllowAccess = "action.allowAccess"
    case actionAllowControl = "action.allowControl"
    case actionApprove = "action.approve"
    case actionChange = "action.change"
    case actionLater = "action.later"
    case actionOpenSystemSettings = "action.openSystemSettings"
    case actionRestart = "action.restart"
    case actionRevoke = "action.revoke"
    case actionShowBridgeInFinder = "action.showBridgeInFinder"
    case actionShowThisMac = "action.showThisMac"
    case actionSkip = "action.skip"
    case actionTurnOff = "action.turnOff"
    case actionTurnOn = "action.turnOn"
    case bridgeTitle = "bridge.title"
    case bridgeName = "bridge.name"
    case bridgeCaption = "bridge.caption"
    case bridgeCaptionNone = "bridge.captionNone"
    case bridgeOff = "bridge.off"
    case bridgeFailed = "bridge.failed"
    case bridgeNotRunning = "bridge.notRunning"
    case bridgeNotInThisBuild = "bridge.notInThisBuild"
    case bridgeLoginItems = "bridge.loginItems"
    case bridgeAnother = "bridge.another"
    case bridgePort = "bridge.port"
    case bridgePortDetail = "bridge.portDetail"
    case bridgeRemoveRow = "bridge.removeRow"
    case turnOffBridgeTitle = "turnOffBridge.title"
    case turnOffBridgeOne = "turnOffBridge.one"
    case removeBridgeTitle = "removeBridge.title"
    case removeBridgeMessage = "removeBridge.message"
    case revokeBridgeMessage = "revokeBridge.message"
    case portSheetTitle = "portSheet.title"
    case portSheetMessage = "portSheet.message"
    case portSheetRefusal = "portSheet.refusal"
    case permissionFullDiskAccess = "permission.fullDiskAccess"
    case permissionReminders = "permission.reminders"
    case permissionRemindersDetail = "permission.remindersDetail"
    case permissionNotesShortcut = "permission.notesShortcut"
    case permissionNotesShortcutDetail = "permission.notesShortcutDetail"
    case permissionNotesControl = "permission.notesControl"
    case permissionNotesControlDetail = "permission.notesControlDetail"
    case permissionMusicControl = "permission.musicControl"
    case permissionMusicControlDetail = "permission.musicControlDetail"
    case permissionMediaLibrary = "permission.mediaLibrary"
    case permissionMediaLibraryDetail = "permission.mediaLibraryDetail"
    case permissionOn = "permission.on"
    case permissionOff = "permission.off"
    case permissionNotSetUp = "permission.notSetUp"
    case permissionAddOnly = "permission.addOnly"
    case permissionRestricted = "permission.restricted"
    case permissionAdded = "permission.added"
    case permissionNotAdded = "permission.notAdded"
    case bridgeProblemNotRunning = "bridgeProblem.notRunning"
    case bridgeProblemTimedOut = "bridgeProblem.timedOut"
    case bridgeProblemNotSigned = "bridgeProblem.notSigned"
    case bridgeProblemDamaged = "bridgeProblem.damaged"
    case bridgeProblemStillStopping = "bridgeProblem.stillStopping"
    case bridgeProblemPutBack = "bridgeProblem.putBack"
    case bridgeProblemNoHost = "bridgeProblem.noHost"
    case bridgeProblemHostBusy = "bridgeProblem.hostBusy"
    case bridgeProblemNoConnection = "bridgeProblem.noConnection"
    case bridgeProblemMacOS = "bridgeProblem.macOS"
    case bridgeProblemOwnFolder = "bridgeProblem.ownFolder"
    case walkTurnOnStep = "walk.turnOn.step"
    case walkTurnOnTitle = "walk.turnOn.title"
    case walkTurnOnMessage = "walk.turnOn.message"
    case walkInstalling = "walk.turnOn.installing"
    case walkFullDiskAccessTitle = "walk.fullDiskAccess.title"
    case walkRemindersStep = "walk.reminders.step"
    case walkRemindersTitle = "walk.reminders.title"
    case walkRemindersMessage = "walk.reminders.message"
    case walkRemindersOff = "walk.reminders.off"
    case walkRemindersAddOnly = "walk.reminders.addOnly"
    case walkRestricted = "walk.restricted"
    case walkShortcutDetail = "walk.shortcut.detail"
    case walkShortcutTitle = "walk.shortcut.title"
    case walkNotesControlDetail = "walk.notesControl.detail"
    case walkNotesControlTitle = "walk.notesControl.title"
    case walkNotesControlMessage = "walk.notesControl.message"
    case walkAutomationOff = "walk.automationOff"
    case walkSignInStep = "walk.signIn.step"
    case walkSignInDetail = "walk.signIn.detail"
    case walkSignInTitle = "walk.signIn.title"
    case walkSignInMessage = "walk.signIn.message"
    case walkMusicControlDetail = "walk.musicControl.detail"
    case walkMusicControlTitle = "walk.musicControl.title"
    case walkMusicControlMessage = "walk.musicControl.message"
    case walkMediaLibraryStep = "walk.mediaLibrary.step"
    case walkMediaLibraryDetail = "walk.mediaLibrary.detail"
    case walkMediaLibraryTitle = "walk.mediaLibrary.title"
    case walkMediaLibraryMessage = "walk.mediaLibrary.message"
    case walkMediaLibraryOff = "walk.mediaLibrary.off"
    case walkReadyHosted = "walk.ready.hosted"
    case walkReadyNoHost = "walk.ready.noHost"

    /// The words as a string.
    var string: String { String(localized: String.LocalizationValue(rawValue), bundle: .module) }
}

extension Words {
    /// The package's resource bundle, which holds the String Catalog.
    static var catalog: Bundle { .module }

    private static let bundle = LocalizedStringResource.BundleDescription.atURL(Bundle.module.bundleURL)

    /// The catalog keys of the words below.
    static let formattedKeys: Set<String> = [
        "action.openApp",
        "allow.say",
        "allow.sayOwned",
        "allow.title",
        "bridge.portInUse",
        "bridge.portInUseByBridge",
        "bridge.removed",
        "bridge.running",
        "bridgePlugin.approved",
        "bridgePlugin.available",
        "bridgePlugin.title",
        "bridgePlugin.unavailable",
        "bridge.unrecognized",
        "bridgeProblem.hostNotUpdated",
        "bridgeProblem.notInstalled",
        "bridgeProblem.other",
        "bridgeProblem.refused",
        "found.noOwnerSay",
        "found.noProgramSay",
        "found.olderHomebrewSay",
        "found.olderSay",
        "found.say",
        "found.stoppedSay",
        "host.line.linkedAvailable",
        "host.line.linkedChecked",
        "host.line.linkedCheckedToday",
        "host.line.linkedNotRunning",
        "host.line.linkedNotRunningAvailable",
        "host.line.linkedNotRunningChecked",
        "host.line.linkedNotRunningCheckedToday",
        "host.line.linkedToAvailable",
        "host.line.linkedToChecked",
        "host.line.linkedToCheckedToday",
        "host.line.linkedToNotRunning",
        "host.line.linkedToNotRunningAvailable",
        "host.line.linkedToNotRunningChecked",
        "host.line.linkedToNotRunningCheckedToday",
        "host.line.notLinkedAvailable",
        "host.line.notLinkedChecked",
        "host.line.notLinkedCheckedToday",
        "host.line.notLinkedNotRunning",
        "host.line.notLinkedNotRunningAvailable",
        "host.line.notLinkedNotRunningChecked",
        "host.line.notLinkedNotRunningCheckedToday",
        "host.linkRefused",
        "host.linkedTo",
        "host.mayBeListedElsewhere",
        "host.named",
        "host.notForgotten",
        "host.proofFailed",
        "host.proofOutdated",
        "host.stillListedElsewhere",
        "marfa.filesAt",
        "marfa.filesInHome",
        "marfa.line.notAnsweringLogin",
        "marfa.line.notAnsweringLoginOther",
        "marfa.line.notAnsweringNoLogin",
        "marfa.line.notAnsweringNoLoginOther",
        "marfa.line.runningAvailable",
        "marfa.line.runningLogin",
        "marfa.line.runningLoginOther",
        "marfa.line.runningNoLogin",
        "marfa.line.runningNoLoginOther",
        "marfa.line.stoppedLogin",
        "marfa.line.stoppedLoginOther",
        "marfa.line.stoppedNoLogin",
        "marfa.line.stoppedNoLoginOther",
        "marfa.named",
        "owner.say",
        "owner.sayElsewhere",
        "page.lead",
        "permission.fullDiskAccessDetail",
        "permission.openToCheck",
        "pluginHost.notForgotten",
        "pluginHost.proofFailed",
        "pluginHost.proofOutdated",
        "problem.dailyNotChanged",
        "problem.notChecked",
        "problem.notRemoved",
        "problem.notStarted",
        "problem.notStopped",
        "problem.notUpdated",
        "problem.rolledBack",
        "problem.unreadable",
        "problem.updateFailed",
        "proofFailed.say",
        "proofOutdated.say",
        "proofUnavailable.title",
        "ready.say",
        "refusal.noMarfa",
        "refusal.notAllowed",
        "refusal.notInApplications",
        "refusal.otherAddress",
        "refusal.tooNew",
        "refusal.tooOld",
        "removeMarfa.messageOpen",
        "revokeBridge.title",
        "signIn.say",
        "stopMarfa.messageOpen",
        "thisMac.say",
        "thisMac.sayKept",
        "turnOffBridge.many",
        "walk.approve.message",
        "walk.approve.notStored",
        "walk.approve.title",
        "walk.fullDiskAccess.detail",
        "walk.fullDiskAccess.message",
        "walk.fullDiskAccess.stillOff",
        "walk.ready.title",
        "walk.shortcut.message",
        "work.updatingTo",
    ]

    static func allowSay(_ host: String) -> String {
        String(
            localized: LocalizedStringResource(
                "allow.say", defaultValue: "Answer on the page at \(host). This window continues when you do.",
                bundle: bundle))
    }

    static func allowSayOwned(_ host: String) -> String {
        String(
            localized: LocalizedStringResource(
                "allow.sayOwned",
                defaultValue:
                    "This Marfa already has an owner. Sign in on the page at \(host). This window continues when you do.",
                bundle: bundle))
    }

    static func allowTitle(_ app: String) -> String {
        String(localized: LocalizedStringResource("allow.title", defaultValue: "Allow \(app)", bundle: bundle))
    }

    static func ownerSay(_ app: String) -> String {
        String(
            localized: LocalizedStringResource(
                "owner.say",
                defaultValue: "Choose a username and password on the page that opened, then allow \(app).",
                bundle: bundle))
    }

    static func ownerSayElsewhere(_ app: String) -> String {
        String(
            localized: LocalizedStringResource(
                "owner.sayElsewhere",
                defaultValue:
                    "On the page that opened, enter the setup code from its log. Then choose a username and password, and allow \(app).",
                bundle: bundle))
    }

    static func readySay(_ address: String) -> String {
        String(
            localized: LocalizedStringResource(
                "ready.say", defaultValue: "It runs on this Mac, at \(address).", bundle: bundle))
    }

    static func refusalNoMarfa(_ app: String) -> String {
        String(
            localized: LocalizedStringResource(
                "refusal.noMarfa", defaultValue: "\(app) can’t find a Marfa at this address.", bundle: bundle))
    }

    static func refusalNotAllowed(_ app: String) -> String {
        String(
            localized: LocalizedStringResource(
                "refusal.notAllowed", defaultValue: "\(app) wasn’t allowed. Nothing was shared.", bundle: bundle))
    }

    static func refusalNotInApplications(_ app: String) -> String {
        String(
            localized: LocalizedStringResource(
                "refusal.notInApplications", defaultValue: "Move \(app) to Applications first.", bundle: bundle))
    }

    static func refusalOtherAddress(_ host: String) -> String {
        String(
            localized: LocalizedStringResource(
                "refusal.otherAddress", defaultValue: "This Marfa signs in at \(host). Use that address.",
                bundle: bundle))
    }

    static func refusalTooNew(_ app: String) -> String {
        String(
            localized: LocalizedStringResource(
                "refusal.tooNew", defaultValue: "This Marfa needs a newer \(app). Update it, then try again.",
                bundle: bundle))
    }

    static func refusalTooOld(_ served: String, oldest: String) -> String {
        String(
            localized: LocalizedStringResource(
                "refusal.tooOld",
                defaultValue: "This Marfa runs Marfa \(served). Update it to \(oldest) or later, then try again.",
                bundle: bundle))
    }

    static func signInSay(_ app: String) -> String {
        String(
            localized: LocalizedStringResource(
                "signIn.say",
                defaultValue: "Enter your Marfa’s address. Your browser opens for you to allow \(app).",
                bundle: bundle))
    }

    static func thisMacSay(_ app: String) -> String {
        String(
            localized: LocalizedStringResource(
                "thisMac.say",
                defaultValue:
                    "\(app) installs Marfa and starts it. It runs on this Mac, and only this Mac can reach it.",
                bundle: bundle))
    }

    static func pageLead(_ app: String) -> String {
        String(
            localized: LocalizedStringResource(
                "page.lead",
                defaultValue:
                    "Programs on this Mac that serve your Marfa. \(app) keeps them up to date, and stops or removes them when you ask.",
                bundle: bundle))
    }

    static func proofUnavailableTitle(_ release: String) -> String {
        String(
            localized: LocalizedStringResource(
                "proofUnavailable.title", defaultValue: "Marfa \(release) couldn’t be checked", bundle: bundle))
    }

    static func proofFailedSay(_ app: String) -> String {
        String(
            localized: LocalizedStringResource(
                "proofFailed.say",
                defaultValue: """
                    The check of who made this release failed, so nothing was changed on this Mac. If there’s an \
                    update to \(app), installing it and then trying again may help.
                    """,
                bundle: bundle))
    }

    static func marfaNamed(_ release: String) -> String {
        String(localized: LocalizedStringResource("marfa.named", defaultValue: "Marfa \(release)", bundle: bundle))
    }

    static func filesInHome(_ folder: String) -> String {
        String(
            localized: LocalizedStringResource(
                "marfa.filesInHome", defaultValue: "In \(folder), in your home folder.", bundle: bundle))
    }

    static func filesAt(_ folder: String) -> String {
        String(localized: LocalizedStringResource("marfa.filesAt", defaultValue: "In \(folder).", bundle: bundle))
    }

    static func workUpdatingTo(_ release: String) -> String {
        String(
            localized: LocalizedStringResource(
                "work.updatingTo", defaultValue: "Updating to \(release)", bundle: bundle))
    }

    static func unreadable(_ reason: String) -> String {
        String(
            localized: LocalizedStringResource(
                "problem.unreadable", defaultValue: "Its state can’t be read. \(reason)", bundle: bundle))
    }

    static func notStarted(_ reason: String) -> String {
        String(
            localized: LocalizedStringResource(
                "problem.notStarted", defaultValue: "It didn’t start. \(reason)", bundle: bundle))
    }

    static func notStopped(_ reason: String) -> String {
        String(
            localized: LocalizedStringResource(
                "problem.notStopped", defaultValue: "It didn’t stop. \(reason)", bundle: bundle))
    }

    static func notRemoved(_ reason: String) -> String {
        String(
            localized: LocalizedStringResource(
                "problem.notRemoved", defaultValue: "It wasn’t removed. \(reason)", bundle: bundle))
    }

    static func notUpdated(_ reason: String) -> String {
        String(
            localized: LocalizedStringResource(
                "problem.notUpdated", defaultValue: "It didn’t update. \(reason)", bundle: bundle))
    }

    static func notChecked(_ reason: String) -> String {
        String(
            localized: LocalizedStringResource(
                "problem.notChecked", defaultValue: "It couldn’t check for updates. \(reason)", bundle: bundle))
    }

    static func dailyNotChanged(_ reason: String) -> String {
        String(
            localized: LocalizedStringResource(
                "problem.dailyNotChanged", defaultValue: "The daily check didn’t change. \(reason)", bundle: bundle))
    }

    static func updateFailed(_ release: String) -> String {
        String(
            localized: LocalizedStringResource(
                "problem.updateFailed", defaultValue: "The update to \(release) didn’t finish. The log says why.",
                bundle: bundle))
    }

    static func rolledBack(_ release: String, back: String) -> String {
        String(
            localized: LocalizedStringResource(
                "problem.rolledBack",
                defaultValue: "The update to \(release) didn’t finish, so it went back to \(back).", bundle: bundle))
    }

    static func stopMarfaMessageOpen(_ app: String) -> String {
        String(
            localized: LocalizedStringResource(
                "stopMarfa.messageOpen", defaultValue: "\(app) can’t reach your Marfa until it starts again.",
                bundle: bundle))
    }

    static func removeMarfaMessageOpen(_ app: String) -> String {
        String(
            localized: LocalizedStringResource(
                "removeMarfa.messageOpen",
                defaultValue:
                    "\(app) closes it first. Its folder, with everything your Marfa holds, stays until you delete it.",
                bundle: bundle))
    }

    static func hostNamed(_ release: String) -> String {
        String(
            localized: LocalizedStringResource("host.named", defaultValue: "Connector host \(release)", bundle: bundle))
    }

    static func hostLinkedTo(_ address: String) -> String {
        String(
            localized: LocalizedStringResource("host.linkedTo", defaultValue: "Linked to \(address).", bundle: bundle))
    }

    static func hostStillListedElsewhere(_ address: String) -> String {
        String(
            localized: LocalizedStringResource(
                "host.stillListedElsewhere", defaultValue: "Removed from this Mac. \(address) still lists it.",
                bundle: bundle))
    }

    static func hostNotForgotten(_ reason: String) -> String {
        String(
            localized: LocalizedStringResource(
                "host.notForgotten", defaultValue: "Your Marfa still lists the host from the last install. \(reason)",
                bundle: bundle))
    }

    static func hostMayBeListedElsewhere(_ address: String) -> String {
        String(
            localized: LocalizedStringResource(
                "host.mayBeListedElsewhere",
                defaultValue: "The install didn’t finish. \(address) may still list the connector host.",
                bundle: bundle))
    }

    static func hostProofFailed(_ app: String) -> String {
        String(
            localized: LocalizedStringResource(
                "host.proofFailed",
                defaultValue: """
                    Not installed. The check of who made this release failed. If there’s an update to \(app), \
                    installing it and then trying again may help.
                    """,
                bundle: bundle))
    }

    static func pluginHostNotForgotten(_ reason: String) -> String {
        String(
            localized: LocalizedStringResource(
                "pluginHost.notForgotten",
                defaultValue: """
                    The connector host wasn’t installed, because your Marfa still lists the one from the last \
                    install. \(reason)
                    """,
                bundle: bundle))
    }

    static func pluginHostProofFailed(_ app: String) -> String {
        String(
            localized: LocalizedStringResource(
                "pluginHost.proofFailed",
                defaultValue: """
                    The connector host wasn’t installed, because the check of who made this release failed. If \
                    there’s an update to \(app), installing it and then trying again may help.
                    """,
                bundle: bundle))
    }

    /// Why This Mac's row says no host was installed while the owner had not confirmed it's them.
    static func hostUnconfirmed(_ why: ControlFailure.Unconfirmed) -> Words {
        switch why {
        case .needed: .hostConfirmationNeeded
        case .declined: .hostNotConfirmed
        case .keySignIn: .hostKeySignIn
        }
    }

    /// As ``hostUnconfirmed(_:)``, on a plugin's page.
    static func pluginHostUnconfirmed(_ why: ControlFailure.Unconfirmed) -> Words {
        switch why {
        case .needed: .pluginHostConfirmationNeeded
        case .declined: .pluginHostNotConfirmed
        case .keySignIn: .pluginHostKeySignIn
        }
    }

    static func hostLinkRefused(_ reason: String) -> String {
        String(
            localized: LocalizedStringResource(
                "host.linkRefused", defaultValue: "Your Marfa didn’t make a host for this Mac: \(reason)",
                bundle: bundle))
    }
}

extension Words {
    /// Whether Marfa on this Mac runs and answers, as its row says.
    enum MarfaState: Sendable {
        case running, stopped, notAnswering
    }

    /// What the connector host is linked to, as its row says.
    enum HostLink: Sendable {
        case notLinked, linked
        case linkedTo(String)
    }

    /// What the connector host's last check for an update found, as its row says.
    enum HostCheck: Sendable {
        case notChecked
        case available(String)
        case checkedToday(String)
        case checked(String)
    }

    private static func text(_ key: StaticString, _ value: String.LocalizationValue) -> String {
        String(localized: LocalizedStringResource(key, defaultValue: value, bundle: bundle))
    }

    /// The Marfa row's line when an update is on offer, which it is only while Marfa runs and answers.
    static func marfaRunningAvailable(_ release: String) -> String {
        text("marfa.line.runningAvailable", "Running. Version \(release) is available.")
    }

    /// The Marfa row's line: its state, then when it starts and what can reach it.
    static func marfaLine(_ state: MarfaState, startsAtLogin: Bool, otherDevicesAt address: String?) -> String {
        switch (state, startsAtLogin, address) {
        case (.running, true, nil):
            text("marfa.line.runningLogin", "Running. It starts when you log in, and only this Mac can reach it.")
        case (.running, true, let address?):
            text(
                "marfa.line.runningLoginOther",
                "Running. It starts when you log in, and other devices reach it at \(address).")
        case (.running, false, nil):
            text("marfa.line.runningNoLogin", "Running. It doesn’t start when you log in. Only this Mac can reach it.")
        case (.running, false, let address?):
            text(
                "marfa.line.runningNoLoginOther",
                "Running. It doesn’t start when you log in. Other devices reach it at \(address).")
        case (.stopped, true, nil):
            text("marfa.line.stoppedLogin", "Stopped. It starts when you log in, and only this Mac can reach it.")
        case (.stopped, true, let address?):
            text(
                "marfa.line.stoppedLoginOther",
                "Stopped. It starts when you log in, and other devices reach it at \(address).")
        case (.stopped, false, nil):
            text("marfa.line.stoppedNoLogin", "Stopped. It doesn’t start when you log in. Only this Mac can reach it.")
        case (.stopped, false, let address?):
            text(
                "marfa.line.stoppedNoLoginOther",
                "Stopped. It doesn’t start when you log in. Other devices reach it at \(address).")
        case (.notAnswering, true, nil):
            text(
                "marfa.line.notAnsweringLogin",
                "Running, but not answering. It starts when you log in, and only this Mac can reach it.")
        case (.notAnswering, true, let address?):
            text(
                "marfa.line.notAnsweringLoginOther",
                "Running, but not answering. It starts when you log in, and other devices reach it at \(address).")
        case (.notAnswering, false, nil):
            text(
                "marfa.line.notAnsweringNoLogin",
                "Running, but not answering. It doesn’t start when you log in. Only this Mac can reach it.")
        case (.notAnswering, false, let address?):
            text(
                "marfa.line.notAnsweringNoLoginOther",
                "Running, but not answering. It doesn’t start when you log in. Other devices reach it at \(address).")
        }
    }

    /// The connector host row's line: what it is linked to, whether it runs, and what its last check found.
    static func hostLine(_ link: HostLink, notRunning: Bool = false, check: HostCheck = .notChecked) -> String {
        switch (link, notRunning, check) {
        case (.notLinked, false, .notChecked): hostNotLinked.string
        case (.notLinked, false, .available(let release)):
            text("host.line.notLinkedAvailable", "Not linked to a Marfa. Version \(release) is available.")
        case (.notLinked, false, .checkedToday(let time)):
            text("host.line.notLinkedCheckedToday", "Not linked to a Marfa. Up to date, checked today at \(time).")
        case (.notLinked, false, .checked(let date)):
            text("host.line.notLinkedChecked", "Not linked to a Marfa. Up to date, checked \(date).")
        case (.notLinked, true, .notChecked):
            text("host.line.notLinkedNotRunning", "Not linked to a Marfa. It isn’t running.")
        case (.notLinked, true, .available(let release)):
            text(
                "host.line.notLinkedNotRunningAvailable",
                "Not linked to a Marfa. It isn’t running. Version \(release) is available.")
        case (.notLinked, true, .checkedToday(let time)):
            text(
                "host.line.notLinkedNotRunningCheckedToday",
                "Not linked to a Marfa. It isn’t running. Up to date, checked today at \(time).")
        case (.notLinked, true, .checked(let date)):
            text(
                "host.line.notLinkedNotRunningChecked",
                "Not linked to a Marfa. It isn’t running. Up to date, checked \(date).")
        case (.linked, false, .notChecked): hostLinked.string
        case (.linked, false, .available(let release)):
            text("host.line.linkedAvailable", "Linked to your Marfa. Version \(release) is available.")
        case (.linked, false, .checkedToday(let time)):
            text("host.line.linkedCheckedToday", "Linked to your Marfa. Up to date, checked today at \(time).")
        case (.linked, false, .checked(let date)):
            text("host.line.linkedChecked", "Linked to your Marfa. Up to date, checked \(date).")
        case (.linked, true, .notChecked): text("host.line.linkedNotRunning", "Linked to your Marfa. It isn’t running.")
        case (.linked, true, .available(let release)):
            text(
                "host.line.linkedNotRunningAvailable",
                "Linked to your Marfa. It isn’t running. Version \(release) is available.")
        case (.linked, true, .checkedToday(let time)):
            text(
                "host.line.linkedNotRunningCheckedToday",
                "Linked to your Marfa. It isn’t running. Up to date, checked today at \(time).")
        case (.linked, true, .checked(let date)):
            text(
                "host.line.linkedNotRunningChecked",
                "Linked to your Marfa. It isn’t running. Up to date, checked \(date).")
        case (.linkedTo(let address), false, .notChecked): hostLinkedTo(address)
        case (.linkedTo(let address), false, .available(let release)):
            text("host.line.linkedToAvailable", "Linked to \(address). Version \(release) is available.")
        case (.linkedTo(let address), false, .checkedToday(let time)):
            text("host.line.linkedToCheckedToday", "Linked to \(address). Up to date, checked today at \(time).")
        case (.linkedTo(let address), false, .checked(let date)):
            text("host.line.linkedToChecked", "Linked to \(address). Up to date, checked \(date).")
        case (.linkedTo(let address), true, .notChecked):
            text("host.line.linkedToNotRunning", "Linked to \(address). It isn’t running.")
        case (.linkedTo(let address), true, .available(let release)):
            text(
                "host.line.linkedToNotRunningAvailable",
                "Linked to \(address). It isn’t running. Version \(release) is available.")
        case (.linkedTo(let address), true, .checkedToday(let time)):
            text(
                "host.line.linkedToNotRunningCheckedToday",
                "Linked to \(address). It isn’t running. Up to date, checked today at \(time).")
        case (.linkedTo(let address), true, .checked(let date)):
            text(
                "host.line.linkedToNotRunningChecked",
                "Linked to \(address). It isn’t running. Up to date, checked \(date).")
        }
    }
}

/// A Marfa that is on this Mac, and a release this app is too old to check.
extension Words {
    static func foundSay(_ app: String) -> String {
        text(
            "found.say",
            "\(app) can use it. Sign in to it in your browser.")
    }

    static func foundNoOwnerSay(_ app: String) -> String {
        text(
            "found.noOwnerSay",
            "It has no owner yet. Choose one in your browser, and \(app) can use it.")
    }

    static func foundStoppedSay(_ app: String) -> String {
        text(
            "found.stoppedSay",
            "It’s stopped. \(app) starts it, and then you continue in your browser.")
    }

    static func foundNoProgramSay(_ app: String) -> String {
        text(
            "found.noProgramSay",
            "The program that runs it is missing. \(app) can install the newest version and start it. Your Marfa keeps everything it holds."
        )
    }

    static func thisMacSayKept(_ app: String) -> String {
        text(
            "thisMac.sayKept",
            "\(app) installs Marfa and starts it, with everything your Marfa held before. To start with an empty one, move its folder to the Trash first."
        )
    }

    static func proofOutdatedSay(_ app: String) -> String {
        text(
            "proofOutdated.say",
            "\(app) can’t check this release, so nothing was changed on this Mac. Update \(app), then set up Marfa again."
        )
    }

    static func hostProofOutdated(_ app: String) -> String {
        text(
            "host.proofOutdated",
            "Not installed, because \(app) can’t check this release. Update \(app), then install it again.")
    }

    static func pluginHostProofOutdated(_ app: String) -> String {
        text(
            "pluginHost.proofOutdated",
            "The connector host wasn’t installed, because \(app) can’t check this release. Update \(app), then try again."
        )
    }

    static func foundOlderSay(_ app: String) -> String {
        text(
            "found.olderSay",
            "\(app) needs Marfa \(Server.oldestRelease) or later. Updating installs the newest version and restarts your Marfa. It keeps everything it holds."
        )
    }

    static func foundOlderHomebrewSay(_ app: String) -> String {
        text(
            "found.olderHomebrewSay",
            "\(app) needs Marfa \(Server.oldestRelease) or later. Run this command in Terminal to update it, and then come back here."
        )
    }
}

extension Words {
    static func actionOpenApp(_ app: String) -> String { text("action.openApp", "Open \(app)") }

    /// A port is a number to type, so it takes no grouping separator.
    static func bridgeRunning(_ port: Int) -> String {
        text("bridge.running", "Running on port \(String(port)). It starts when you log in.")
    }

    static func bridgePortInUse(_ port: Int, byBridge: Bool) -> String {
        byBridge
            ? text("bridge.portInUseByBridge", "Port \(String(port)) is in use by another Apple bridge.")
            : text("bridge.portInUse", "Port \(String(port)) is in use by another program.")
    }

    static func bridgeRemoved(_ bridge: String) -> String {
        text("bridge.removed", "If System Settings still lists \(bridge) in Full Disk Access, remove it there.")
    }

    /// The question before turning off a bridge that serves `approved` plugins, one or more.
    static func turnOffBridgeMessage(_ approved: Int) -> String {
        approved == 1
            ? turnOffBridgeOne.string
            : text(
                "turnOffBridge.many",
                "\(approved) approved plugins stop until you turn it on again. Your Marfa keeps what they brought in.")
    }

    static func revokeBridgeTitle(_ plugin: String) -> String { text("revokeBridge.title", "Revoke \(plugin)?") }

    static func permissionFullDiskAccessDetail(_ apps: String) -> String {
        text("permission.fullDiskAccessDetail", "Reads \(apps).")
    }

    static func permissionOpenToCheck(_ app: String) -> String {
        text("permission.openToCheck", "Open \(app) to check")
    }

    static func bridgePluginTitle(_ app: String) -> String { text("bridgePlugin.title", "Apple \(app)") }

    static func bridgePluginAvailable(_ app: String) -> String {
        text("bridgePlugin.available", "\(app) is available.")
    }

    static func bridgePluginUnavailable(_ app: String) -> String {
        text("bridgePlugin.unavailable", "\(app) isn’t available. Its plugin’s page says why.")
    }

    static func bridgePluginApproved(_ date: String) -> String { text("bridgePlugin.approved", "Approved \(date).") }

    static func bridgeUnrecognized(_ app: String) -> String {
        text("bridge.unrecognized", "It’s on, but this version of \(app) can’t tell how it’s doing. Update \(app).")
    }

    static func bridgeProblemHostNotUpdated(_ reason: String) -> String {
        text(
            "bridgeProblem.hostNotUpdated",
            "The connector host must be updated before it can install the Apple bridge, and the update failed. \(reason)"
        )
    }

    static func bridgeProblemRefused(_ reason: String) -> String {
        text("bridgeProblem.refused", "The connector host refused to install the Apple bridge. \(reason)")
    }

    static func bridgeProblemNotInstalled(_ reason: String) -> String {
        text("bridgeProblem.notInstalled", "The Apple bridge couldn’t be installed. \(reason)")
    }

    static func bridgeProblem(_ detail: String) -> String {
        text("bridgeProblem.other", "The Apple bridge couldn’t do that. \(detail)")
    }

    static func walkFullDiskAccessDetail(_ app: String) -> String {
        text("walk.fullDiskAccess.detail", "Lets the bridge read \(app).")
    }

    static func walkFullDiskAccessMessage(_ bridge: String) -> String {
        text(
            "walk.fullDiskAccess.message",
            "In System Settings, add \(bridge) to Full Disk Access and turn it on. When you come back, the bridge checks again."
        )
    }

    static func walkFullDiskAccessStillOff(_ bridge: String) -> String {
        text("walk.fullDiskAccess.stillOff", "Still off. Check that \(bridge) is in the list and turned on.")
    }

    static func walkShortcutMessage(_ shortcut: String) -> String {
        text(
            "walk.shortcut.message",
            "Shortcuts opens “\(shortcut)”. Choose Add Shortcut there. The bridge creates and edits notes through it.")
    }

    static func walkApproveTitle(_ plugin: String) -> String { text("walk.approve.title", "Approve \(plugin)") }

    static func walkApproveMessage(_ plugin: String, app: String) -> String {
        text(
            "walk.approve.message",
            "This makes a key that lets \(plugin) reach only \(app) through the bridge, and stores it in your Marfa. The key is never shown."
        )
    }

    static func walkApproveNotStored(_ reason: String) -> String {
        text("walk.approve.notStored", "Your Marfa couldn’t store the key, so it was thrown away. \(reason)")
    }

    static func walkReadyTitle(_ plugin: String) -> String { text("walk.ready.title", "\(plugin) Is Ready") }
}
