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
    case readyBackupsDetail = "ready.backupsDetail"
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

    /// The words as a string.
    var string: String { String(localized: String.LocalizationValue(rawValue), bundle: .module) }
}

extension Words {
    /// The package's resource bundle, which holds the String Catalog.
    static var catalog: Bundle { .module }

    private static let bundle = LocalizedStringResource.BundleDescription.atURL(Bundle.module.bundleURL)

    /// The catalog keys of the words below.
    static let formattedKeys: Set<String> = [
        "allow.say", "allow.title", "owner.say", "owner.sayElsewhere", "ready.say", "refusal.noMarfa",
        "refusal.notAllowed", "refusal.notInApplications", "refusal.otherAddress", "refusal.tooNew",
        "refusal.tooOld", "signIn.say", "thisMac.say",
    ]

    static func allowSay(_ host: String) -> String {
        String(
            localized: LocalizedStringResource(
                "allow.say", defaultValue: "Answer on the page at \(host). This window continues when you do.",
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
}
