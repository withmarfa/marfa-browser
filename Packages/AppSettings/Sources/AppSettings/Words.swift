import BrowserCore
import BrowserDesign
import Foundation

typealias DesignWords = BrowserDesign.Words

/// Every word the settings window shows, in one place so the String Catalog and the code stay in step.
enum Words {
    static var appName: String { String(localized: "Marfa Browser", bundle: .module) }
    static var general: String { String(localized: "General", bundle: .module) }
    static var appearance: String { String(localized: "Appearance", bundle: .module) }
    static var editor: String { String(localized: "Editor", bundle: .module) }
    static var shortcuts: String { String(localized: "Shortcuts", bundle: .module) }
    static var menuFile: String { String(localized: "File", bundle: .module) }
    static var menuEdit: String { String(localized: "Edit", bundle: .module) }
    static var menuView: String { String(localized: "View", bundle: .module) }
    static var menuGo: String { String(localized: "Go", bundle: .module) }
    static var menuWindow: String { String(localized: "Window", bundle: .module) }
    static var menuOther: String { String(localized: "Other", bundle: .module) }
    static var purposeQuit: String { String(localized: "quit an app", bundle: .module) }
    static var purposeHide: String { String(localized: "hide an app", bundle: .module) }
    static var purposeHideOthers: String { String(localized: "hide other apps", bundle: .module) }
    static var purposeMinimise: String { String(localized: "minimise a window", bundle: .module) }
    static var purposeCloseWindow: String { String(localized: "close a window", bundle: .module) }
    static var purposeSettings: String { String(localized: "open an app’s settings", bundle: .module) }
    static var purposeUndo: String { String(localized: "undo", bundle: .module) }
    static var purposeRedo: String { String(localized: "redo", bundle: .module) }
    static var purposeCut: String { String(localized: "cut", bundle: .module) }
    static var purposeCopy: String { String(localized: "copy", bundle: .module) }
    static var purposePaste: String { String(localized: "paste", bundle: .module) }
    static var purposeSelectAll: String { String(localized: "select all", bundle: .module) }
    static var spaceKey: String { String(localized: "Space", bundle: .module) }
    static var iconSky: String { String(localized: "Sky", bundle: .module) }
    static var iconCobalt: String { String(localized: "Cobalt", bundle: .module) }
    static var iconSea: String { String(localized: "Sea", bundle: .module) }
    static var iconLeaf: String { String(localized: "Leaf", bundle: .module) }
    static var iconMarigold: String { String(localized: "Marigold", bundle: .module) }
    static var iconAdobe: String { String(localized: "Adobe", bundle: .module) }
    static var replaceTitle: String { String(localized: "Replace the shortcut?", bundle: .module) }
    static var recordShortcut: String { String(localized: "Record Shortcut", bundle: .module) }
    static var typeShortcut: String { String(localized: "Type Shortcut", bundle: .module) }
    static var clearShortcut: String { String(localized: "Clear Shortcut", bundle: .module) }
    static var replace: String { String(localized: "Replace", bundle: .module) }
    static var cancel: String { String(localized: "Cancel", bundle: .module) }
    static var ok: String { String(localized: "OK", bundle: .module) }
    static var restoreDefaults: String { String(localized: "Restore Defaults", bundle: .module) }
    static var restoreTitle: String { String(localized: "Restore the default shortcuts?", bundle: .module) }
    static var restoreMessage: String {
        String(localized: "Every command goes back to its own shortcut.", bundle: .module)
    }
    static var cacheReadFailed: String {
        String(localized: "The size of the opened files can’t be read.", bundle: .module)
    }
    static var cacheChangeFailed: String {
        String(localized: "The opened files couldn’t be changed. Try again.", bundle: .module)
    }
    static var checkForUpdates: String { String(localized: "Check for Updates", bundle: .module) }
    static var update: String { String(localized: "Update", bundle: .module) }
    static var updateAutomatically: String { String(localized: "Update automatically", bundle: .module) }
    static var betaVersions: String { String(localized: "Beta Versions", bundle: .module) }
    static var betaVersionsNote: String {
        String(localized: "Offers test versions before they are released. They may have more faults.", bundle: .module)
    }
    static var opening: String { String(localized: "Opening", bundle: .module) }
    static var openAnItem: String { String(localized: "Open an item", bundle: .module) }
    static var openLinksIn: String { String(localized: "Open Marfa links in", bundle: .module) }
    static var openLinksNote: String {
        String(localized: "Links that start with marfa:// open in the app you choose here.", bundle: .module)
    }
    static var noLinkApps: String { String(localized: "No app on this Mac opens Marfa links yet.", bundle: .module) }
    static var noApp: String { String(localized: "None", bundle: .module) }
    static var couldNotChange: String { String(localized: "Couldn’t change it.", bundle: .module) }
    static var storage: String { String(localized: "Storage", bundle: .module) }
    static var openedFiles: String { String(localized: "Opened files", bundle: .module) }
    static var openedFilesNote: String {
        String(localized: "Kept on this Mac, so they open again at once.", bundle: .module)
    }
    static var openedFilesClosed: String { String(localized: "Open a Marfa to see its opened files.", bundle: .module) }
    static var clear: String { String(localized: "Clear", bundle: .module) }
    static var keepUpTo: String { String(localized: "Keep up to", bundle: .module) }
    static var theme: String { String(localized: "Theme", bundle: .module) }
    static var colourScheme: String { String(localized: "Colour scheme", bundle: .module) }
    static var themeAuto: String { String(localized: "Auto", bundle: .module) }
    static var themeLight: String { String(localized: "Light", bundle: .module) }
    static var themeDark: String { String(localized: "Dark", bundle: .module) }
    static var appIcon: String { String(localized: "App icon", bundle: .module) }
    static var startWith: String { String(localized: "Start with", bundle: .module) }
    static var whereYouLeftOff: String { String(localized: "Where You Left Off", bundle: .module) }
    static var typeIcons: String { String(localized: "Type icons", bundle: .module) }
    static var iconsGrey: String { String(localized: "Grey", bundle: .module) }
    static var accentSystem: String { String(localized: "The Mac’s", bundle: .module) }
    static var accentPurple: String { String(localized: "Purple", bundle: .module) }
    static var accentPink: String { String(localized: "Pink", bundle: .module) }
    static var accentRed: String { String(localized: "Red", bundle: .module) }
    static var accentOrange: String { String(localized: "Orange", bundle: .module) }
    static var accentYellow: String { String(localized: "Yellow", bundle: .module) }
    static var accentGreen: String { String(localized: "Green", bundle: .module) }
    static var accentGraphite: String { String(localized: "Graphite", bundle: .module) }
    static var yourOwnColour: String { String(localized: "Your own", bundle: .module) }
    static var chooseYourOwn: String { String(localized: "Choose a colour of your own", bundle: .module) }
    static var inTheDock: String { String(localized: "In the Dock", bundle: .module) }
    static var tintSystemTip: String { String(localized: "System: the Mac’s own grey", bundle: .module) }
    static var formatting: String { String(localized: "Formatting", bundle: .module) }
    static var showFormattingBar: String { String(localized: "Show the formatting bar", bundle: .module) }
    static var showFormattingBarNote: String {
        String(localized: "While you edit an item’s text. You can hide it at any time.", bundle: .module)
    }
    static var besideList: String { String(localized: "Beside the List", bundle: .module) }
    static var fullPane: String { String(localized: "Full Pane", bundle: .module) }
    static var newWindow: String { String(localized: "New Window", bundle: .module) }
    static var noLimit: String { String(localized: "No Limit", bundle: .module) }

    static func versionReady(_ version: String) -> String {
        String(localized: "Version \(version) is ready to install.", bundle: .module)
    }
    static func reservedTitle(keys: String) -> String {
        String(localized: "\(keys) can’t be used", bundle: .module)
    }
    static func reservedMessage(keys: String, purpose: String) -> String {
        String(localized: "The Mac uses \(keys) to \(purpose). Choose another shortcut.", bundle: .module)
    }
    static func replaceMessage(holder: String, keys: String) -> String {
        String(
            localized: "\(holder) already uses \(keys). If you replace it, \(holder) has no shortcut.",
            bundle: .module)
    }
    static func changeRefused(keeping kept: String) -> String {
        String(localized: "Couldn’t change it. Links still open in \(kept).", bundle: .module)
    }
    static func gigabytes(_ count: Int) -> String {
        String(localized: "\(count) GB", bundle: .module)
    }

    static func menuTitle(_ menu: MenuName) -> String {
        switch menu {
        case .file: menuFile
        case .edit: menuEdit
        case .view: menuView
        case .go: menuGo
        case .window: menuWindow
        default: menuOther
        }
    }
}
