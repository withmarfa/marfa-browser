import Foundation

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
    case actionDone = "action.done"
    case actionDontQuit = "action.dontQuit"
    case actionInstall = "action.install"
    case actionKeepInstalling = "action.keepInstalling"
    case actionOpenPageAgain = "action.openPageAgain"
    case actionQuit = "action.quit"
    case actionSetUpOne = "action.setUpOne"
    case actionShowLog = "action.showLog"
    case actionSignIn = "action.signIn"
    case actionStopInstalling = "action.stopInstalling"
    case actionTryAgain = "action.tryAgain"
    case actionUseDifferentMarfa = "action.useDifferentMarfa"

    // MARK: the address
    case addressLabel = "address.label"
    case addressChecking = "address.checking"

    // MARK: claiming elsewhere (S16, S17)
    case claimSay = "claim.say"
    case claimTitle = "claim.title"

    // MARK: installing (S12, S13)
    case installingSay = "installing.say"
    case installingTitle = "installing.title"
    case notInstalledSay = "notInstalled.say"
    case notInstalledTitle = "notInstalled.title"
    case notStartedSay = "notStarted.say"
    case notStartedTitle = "notStarted.title"
    case stepDownload = "step.download"
    case stepInstall = "step.install"
    case stepStart = "step.start"
    case stopTitle = "stop.title"
    case stopMessage = "stop.message"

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
    case marfaReachLogin = "marfa.reachLogin"
    case marfaReachNoLogin = "marfa.reachNoLogin"
    case marfaFiles = "marfa.files"
    case marfaRemoveRow = "marfa.removeRow"
    case marfaCaption = "marfa.caption"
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
    case hostName = "host.name"
    case hostNotInstalled = "host.notInstalled"
    case hostNotThisBuild = "host.notThisBuild"
    case hostWhat = "host.what"
    case hostFailed = "host.failed"
    case hostLinked = "host.linked"
    case hostNotLinked = "host.notLinked"
    case hostNotRunning = "host.notRunning"
    case hostStillListed = "host.stillListed"
    case hostRemovedListingUnknown = "host.removedListingUnknown"
    case hostMayBeListed = "host.mayBeListed"
    case hostPersonsHostRuns = "host.personsHostRuns"
    case hostDailyUpdates = "host.dailyUpdates"
    case hostDailyUpdatesDetail = "host.dailyUpdatesDetail"
    case hostRemoveRow = "host.removeRow"
    case hostCaption = "host.caption"
    case removeHostTitle = "removeHost.title"

    /// The words as a string.
    var string: String { String(localized: String.LocalizationValue(rawValue), bundle: .module) }
}

extension Words {
    /// The package's resource bundle, which holds the String Catalog.
    static var catalog: Bundle { .module }

    private static let bundle = LocalizedStringResource.BundleDescription.atURL(Bundle.module.bundleURL)

    /// The catalog keys of the words below.
    static let formattedKeys: Set<String> = [
        "allow.say",
        "allow.sayOwned",
        "allow.title",
        "host.checked",
        "host.checkedToday",
        "host.linkRefused",
        "host.linkedTo",
        "host.mayBeListedElsewhere",
        "host.lineThree",
        "host.lineTwo",
        "host.named",
        "host.stillListedElsewhere",
        "marfa.filesAt",
        "marfa.filesInHome",
        "marfa.line",
        "marfa.named",
        "marfa.reachOtherLogin",
        "marfa.reachOtherNoLogin",
        "owner.say",
        "owner.sayElsewhere",
        "page.lead",
        "problem.dailyNotChanged",
        "problem.notChecked",
        "problem.notRemoved",
        "problem.notStarted",
        "problem.notStopped",
        "problem.notUpdated",
        "problem.rolledBack",
        "problem.unreadable",
        "problem.updateFailed",
        "ready.say",
        "refusal.noMarfa",
        "refusal.notAllowed",
        "refusal.notInApplications",
        "refusal.otherAddress",
        "refusal.tooNew",
        "refusal.tooOld",
        "removeMarfa.messageOpen",
        "signIn.say",
        "stopMarfa.messageOpen",
        "thisMac.say",
        "update.available",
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
                    "Programs \(app) installed on this Mac. It keeps them up to date, and removes them when you ask.",
                bundle: bundle))
    }

    static func marfaNamed(_ release: String) -> String {
        String(localized: LocalizedStringResource("marfa.named", defaultValue: "Marfa \(release)", bundle: bundle))
    }

    static func marfaReachOtherLogin(_ address: String) -> String {
        String(
            localized: LocalizedStringResource(
                "marfa.reachOtherLogin",
                defaultValue: "It starts when you log in, and other devices reach it at \(address).", bundle: bundle))
    }

    static func marfaReachOtherNoLogin(_ address: String) -> String {
        String(
            localized: LocalizedStringResource(
                "marfa.reachOtherNoLogin",
                defaultValue: "It doesn’t start when you log in. Other devices reach it at \(address).", bundle: bundle)
        )
    }

    static func filesInHome(_ folder: String) -> String {
        String(
            localized: LocalizedStringResource(
                "marfa.filesInHome", defaultValue: "In \(folder), in your home folder.", bundle: bundle))
    }

    static func filesAt(_ folder: String) -> String {
        String(localized: LocalizedStringResource("marfa.filesAt", defaultValue: "In \(folder).", bundle: bundle))
    }

    static func available(_ release: String) -> String {
        String(
            localized: LocalizedStringResource(
                "update.available", defaultValue: "Version \(release) is available.", bundle: bundle))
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

    static func hostCheckedToday(_ time: String) -> String {
        String(
            localized: LocalizedStringResource(
                "host.checkedToday", defaultValue: "Up to date, checked today at \(time).", bundle: bundle))
    }

    static func hostChecked(_ date: String) -> String {
        String(
            localized: LocalizedStringResource(
                "host.checked", defaultValue: "Up to date, checked \(date).", bundle: bundle))
    }

    static func hostStillListedElsewhere(_ address: String) -> String {
        String(
            localized: LocalizedStringResource(
                "host.stillListedElsewhere", defaultValue: "Removed from this Mac. \(address) still lists it.",
                bundle: bundle))
    }

    static func hostMayBeListedElsewhere(_ address: String) -> String {
        String(
            localized: LocalizedStringResource(
                "host.mayBeListedElsewhere",
                defaultValue: "The install didn’t finish. \(address) may still list the connector host.",
                bundle: bundle))
    }

    static func hostLinkRefused(_ reason: String) -> String {
        String(
            localized: LocalizedStringResource(
                "host.linkRefused", defaultValue: "Your Marfa didn’t make a host for this Mac: \(reason)",
                bundle: bundle))
    }
}

extension Words {
    /// A Marfa row's two sentences, its state then what it can do next.
    static func marfaLine(_ state: String, _ next: String) -> String {
        String(
            localized: LocalizedStringResource("marfa.line", defaultValue: "\(state) \(next)", bundle: bundle))
    }

    /// A host row's sentences, one to three, in the order given.
    static func hostLine(_ parts: [String]) -> String {
        switch parts.count {
        case 2:
            String(
                localized: LocalizedStringResource(
                    "host.lineTwo", defaultValue: "\(parts[0]) \(parts[1])", bundle: bundle))
        case 3:
            String(
                localized: LocalizedStringResource(
                    "host.lineThree", defaultValue: "\(parts[0]) \(parts[1]) \(parts[2])", bundle: bundle))
        default: parts.first ?? ""
        }
    }
}
