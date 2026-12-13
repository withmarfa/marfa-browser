import Foundation

/// The words the app target and this package show, in one place so the String Catalog and the copy stay in step.
///
/// Each case is a key in the package's `Localizable.xcstrings`, which holds the words themselves. Words with a name in
/// them are the functions in the extension below.
public enum Words: String, CaseIterable, Sendable {
    // MARK: actions
    case actionOK = "action.ok"
    case menuCheckForUpdates = "menu.checkForUpdates"
    case quitDontQuit = "quit.dontQuit"
    case quitQuitAnyway = "quit.quitAnyway"

    // MARK: text that could not be kept
    case unsavedDidNotFinish = "unsaved.didNotFinish"
    case unsavedTextAndWork = "unsaved.textAndWork"
    case unsavedTextNotSaved = "unsaved.textNotSaved"
    case unsavedWorkNotFinished = "unsaved.workNotFinished"

    // MARK: windows
    case windowNoMarfaOpen = "window.noMarfaOpen"

    // MARK: failures
    case errorCopyClosed = "error.copyClosed"
    case errorCopyUpdating = "error.copyUpdating"
    case errorNetworkUnreachable = "error.networkUnreachable"
    case errorStopped = "error.stopped"

    // MARK: Your Marfa's groups
    case yourMarfaGroupWhatItHolds = "yourMarfa.group.whatItHolds"
    case yourMarfaGroupWhatConnects = "yourMarfa.group.whatConnects"
    case yourMarfaGroupWhoGetsIn = "yourMarfa.group.whoGetsIn"
    case yourMarfaGroupHowItRuns = "yourMarfa.group.howItRuns"

    /// The words as a string.
    public var string: String { String(localized: String.LocalizationValue(rawValue), bundle: .module) }
}

extension Words {
    /// The package's resource bundle, which holds the String Catalog.
    static var catalog: Bundle { .module }

    private static let bundle = LocalizedStringResource.BundleDescription.atURL(Bundle.module.bundleURL)

    /// The catalog keys of the words below.
    static let formattedKeys: Set<String> = ["menu.quit"]

    /// "Quit Marfa Browser", the app menu's command.
    public static func menuQuit(_ app: String) -> String {
        String(localized: LocalizedStringResource("menu.quit", defaultValue: "Quit \(app)", bundle: bundle))
    }
}

extension FlushReport {
    /// The title of the alert that asks whether to quit anyway: which of the text and the work could not be kept.
    public var quitAlertTitle: String {
        switch (failures.isEmpty, unfinished.isEmpty) {
        case (false, true): Words.unsavedTextNotSaved.string
        case (true, false): Words.unsavedWorkNotFinished.string
        default: Words.unsavedTextAndWork.string
        }
    }
}
