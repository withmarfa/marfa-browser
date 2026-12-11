import Foundation

/// Every word the links package shows, in one place so the String Catalog and the code stay in step.
///
/// Each case is a key in the package's `Localizable.xcstrings`, which holds the words themselves. Words with a name or
/// another value in them are the functions in the extension below.
enum Words: String, CaseIterable, Sendable {
    case cannotOpen = "link.cannotOpen"
    case notSignedIn = "link.notSignedIn"
    case couldNotOpen = "link.couldNotOpen"
    case otherMarfa = "link.otherMarfa"
    case notFound = "link.notFound"
    case inBin = "link.inBin"
    case stillOpening = "link.stillOpening"
    case makeDefaultTitle = "default.title"
    case makeDefault = "default.makeDefault"
    case notNow = "default.notNow"
    case ok = "action.ok"

    /// The words as a string.
    var string: String { String(localized: String.LocalizationValue(rawValue), bundle: .module) }
}

extension Words {
    /// The package's resource bundle, which holds the String Catalog.
    static var catalog: Bundle { .module }

    private static let bundle = LocalizedStringResource.BundleDescription.atURL(Bundle.module.bundleURL)

    /// The catalog keys of the words below.
    static let formattedKeys: Set<String> = [
        "app.inFolder",
        "app.versionInFolder",
        "default.message",
        "link.couldNotRead",
    ]

    private static func text(_ key: StaticString, _ value: String.LocalizationValue) -> String {
        String(localized: LocalizedStringResource(key, defaultValue: value, bundle: bundle))
    }

    static func couldNotRead(reason: String) -> String {
        text("link.couldNotRead", "This item couldn’t be read from this Mac’s copy of your Marfa: \(reason)")
    }
    static func makeDefaultMessage(otherApp: String) -> String {
        text(
            "default.message",
            "Links that start with marfa:// open in \(otherApp) now. You can change this at any time in Settings.")
    }
    static func appInFolder(name: String, folder: String) -> String {
        text("app.inFolder", "\(name) in \(folder)")
    }
    static func appVersionInFolder(name: String, version: String, folder: String) -> String {
        text("app.versionInFolder", "\(name) (\(version)) in \(folder)")
    }
}
