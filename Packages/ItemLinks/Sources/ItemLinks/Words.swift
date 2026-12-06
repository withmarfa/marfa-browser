import Foundation

/// Every word the links package shows, in one place so the String Catalog and the code stay in step.
enum Words {
    static var cannotOpen: String { String(localized: "Can’t open the link", bundle: .module) }
    static var notSignedIn: String {
        String(localized: "Marfa Browser isn’t signed in. Sign in, then open the link again.", bundle: .module)
    }
    static var couldNotOpen: String {
        String(
            localized: "Your Marfa can’t be opened right now. Check the connection, then open the link again.",
            bundle: .module)
    }
    static var otherMarfa: String {
        String(
            localized: "This link is to an item in another Marfa. Marfa Browser shows one Marfa at a time.",
            bundle: .module)
    }
    static var notFound: String {
        String(
            localized:
                "This item can’t be found in this Mac’s copy of your Marfa. It may have been deleted, or it may not have reached this Mac yet.",
            bundle: .module)
    }
    static var inBin: String { String(localized: "This item is in the bin.", bundle: .module) }
    static func couldNotRead(reason: String) -> String {
        String(localized: "This item couldn’t be read from this Mac’s copy of your Marfa: \(reason)", bundle: .module)
    }
    static var stillOpening: String {
        String(localized: "Your Marfa was still opening. Try the link again in a moment.", bundle: .module)
    }

    static var makeDefaultTitle: String {
        String(localized: "Open Marfa links in Marfa Browser?", bundle: .module)
    }
    static func makeDefaultMessage(otherApp: String) -> String {
        String(
            localized:
                "Links that start with marfa:// open in \(otherApp) now. You can change this at any time in Settings.",
            bundle: .module)
    }
    static var makeDefault: String { String(localized: "Make Default", bundle: .module) }
    static var notNow: String { String(localized: "Not Now", bundle: .module) }
    static var ok: String { String(localized: "OK", bundle: .module) }

    static func appInFolder(name: String, folder: String) -> String {
        String(localized: "\(name) in \(folder)", bundle: .module)
    }
    static func appVersionInFolder(name: String, version: String, folder: String) -> String {
        String(localized: "\(name) (\(version)) in \(folder)", bundle: .module)
    }
}
