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
    static var anywhereTitle: String { String(localized: "Anywhere on This Mac", bundle: .module) }
    static var anywhereNote: String {
        String(
            localized: "Off until you set one. They work in any app while Marfa Browser is open.", bundle: .module)
    }
    static var anywhereShowApp: String { String(localized: "Show Marfa Browser", bundle: .module) }
    static var anywhereSearchItems: String { String(localized: "Search Items", bundle: .module) }
    static var anywhereQuickAdd: String { String(localized: "Quick Add", bundle: .module) }
    static var search: String { String(localized: "Search", bundle: .module) }
    static var results: String { String(localized: "Results", bundle: .module) }
    static var orderResultsBy: String { String(localized: "Order results by", bundle: .module) }
    static var bestMatch: String { String(localized: "Best Match", bundle: .module) }
    static var newestFirst: String { String(localized: "Newest First", bundle: .module) }
    static var oldestFirst: String { String(localized: "Oldest First", bundle: .module) }
    static var orderByDateLater: String {
        String(localized: "Newest First and Oldest First aren’t available yet.", bundle: .module)
    }
    static var searchIn: String { String(localized: "Search in", bundle: .module) }
    static var libraryAndFeed: String { String(localized: "Library and Feed", bundle: .module) }
    static var library: String { String(localized: "Library", bundle: .module) }
    static var showMatchingText: String { String(localized: "Show the matching text", bundle: .module) }
    static var showMatchingTextNote: String {
        String(localized: "A line under each result, with the words you searched for.", bundle: .module)
    }
    static var beforeYouType: String { String(localized: "Before You Type", bundle: .module) }
    static var showRecentlyOpened: String { String(localized: "Show recently opened", bundle: .module) }
    static var recentlyOpened: String { String(localized: "Recently opened", bundle: .module) }
    static var keptOnThisMac: String { String(localized: "Kept on this Mac only", bundle: .module) }
    static func itemCount(_ count: Int) -> String {
        String(localized: "\(count) items", bundle: .module)
    }
    static var anotherAppUses: String { String(localized: "Another app uses this shortcut.", bundle: .module) }
    static var noResults: String { String(localized: "No Results", bundle: .module) }
    static var replace: String { String(localized: "Replace", bundle: .module) }
    static var cancel: String { String(localized: "Cancel", bundle: .module) }
    static var ok: String { String(localized: "OK", bundle: .module) }
    static var restoreDefaults: String { String(localized: "Restore Defaults", bundle: .module) }
    static var restoreTitle: String { String(localized: "Restore the default shortcuts?", bundle: .module) }
    static var restoreMessage: String {
        String(
            localized: "Every command goes back to its own shortcut, and the shortcuts for use in any app are cleared.",
            bundle: .module)
    }
    static var checkForUpdates: String { String(localized: "Check for Updates", bundle: .module) }
    static var update: String { String(localized: "Update", bundle: .module) }
    static var updateAutomatically: String { String(localized: "Update automatically", bundle: .module) }
    static var updateAutomaticallyNote: String {
        String(
            localized: "Marfa Browser looks for new versions each day, downloads them and installs them when you quit.",
            bundle: .module)
    }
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
    static var account: String { String(localized: "Account", bundle: .module) }
    static var marfa: String { String(localized: "Marfa", bundle: .module) }
    static var address: String { String(localized: "Address", bundle: .module) }
    static var signOut: String { String(localized: "Sign Out", bundle: .module) }
    static var cantReach: String { String(localized: "Can’t reach it now.", bundle: .module) }
    static var connecting: String { String(localized: "Connecting…", bundle: .module) }
    static var notOpen: String { String(localized: "Your Marfa isn’t open.", bundle: .module) }
    static var permissions: String { String(localized: "Permissions", bundle: .module) }
    static var everyPermission: String { String(localized: "Every permission is allowed.", bundle: .module) }
    static var allowMore: String { String(localized: "Allow More", bundle: .module) }
    static var unsentChanges: String { String(localized: "Unsent changes", bundle: .module) }
    static var noChanges: String { String(localized: "None", bundle: .module) }
    static var downloadedFiles: String { String(localized: "Downloaded Files", bundle: .module) }
    static var downloadedFilesNote: String {
        String(
            localized:
                "Attachments are always kept, so they open offline. Opened files are fetched again when you open them, and the least used go first when there’s no room.",
            bundle: .module)
    }
    static var keepOpenedFiles: String { String(localized: "Keep opened files", bundle: .module) }
    static var automatic: String { String(localized: "Automatic", bundle: .module) }
    static var noLimit: String { String(localized: "No Limit", bundle: .module) }
    static var attachments: String { String(localized: "Attachments", bundle: .module) }
    static var openedFiles: String { String(localized: "Opened files", bundle: .module) }
    static var clear: String { String(localized: "Clear", bundle: .module) }
    static var measuring: String { String(localized: "Measuring", bundle: .module) }
    static var exporting: String { String(localized: "Exporting", bundle: .module) }
    static var loading: String { String(localized: "Loading", bundle: .module) }
    static var clearTitle: String { String(localized: "Clear opened files?", bundle: .module) }
    static var clearOfflineMessage: String {
        String(localized: "They can’t be fetched again until your Marfa can be reached.", bundle: .module)
    }
    static var thisMacsCopy: String { String(localized: "This Mac’s Copy", bundle: .module) }
    static var thisMacsCopyNote: String {
        String(localized: "An export is an archive that any Marfa can restore.", bundle: .module)
    }
    static var spaceUsed: String { String(localized: "Space used", bundle: .module) }
    static func spaceUsedNote(items: Int) -> String {
        String(localized: "\(items) items, with their text and properties.", bundle: .module)
    }
    static var exportEverything: String { String(localized: "Export everything", bundle: .module) }
    static var export: String { String(localized: "Export", bundle: .module) }
    static var whenReachable: String { String(localized: "Available when your Marfa can be reached.", bundle: .module) }
    static var whenSignInAccepted: String {
        String(localized: "Available when your Marfa accepts the sign-in.", bundle: .module)
    }
    static var signInRefused: String { String(localized: "Your Marfa refused the sign-in.", bundle: .module) }
    static var signInLacksItemAccess: String {
        String(localized: "This sign-in doesn’t allow access to some of your items and settings.", bundle: .module)
    }
    static var notTakenAll: String { String(localized: "Your Marfa didn’t take them.", bundle: .module) }
    static var folderMissing: String { String(localized: "The folder for exports can’t be found.", bundle: .module) }
    static var exportWaits: String {
        String(localized: "Your export starts when the automatic one ends.", bundle: .module)
    }
    static var showInFinder: String { String(localized: "Show in Finder", bundle: .module) }
    static var exportAutomatically: String { String(localized: "Export automatically", bundle: .module) }
    static var never: String { String(localized: "Never", bundle: .module) }
    static var everyDay: String { String(localized: "Every Day", bundle: .module) }
    static var everyWeek: String { String(localized: "Every Week", bundle: .module) }
    static var chooseFolder: String { String(localized: "Choose a folder for exports", bundle: .module) }
    static var choose: String { String(localized: "Choose", bundle: .module) }
    static var theme: String { String(localized: "Theme", bundle: .module) }
    static var colourScheme: String { String(localized: "Colour scheme", bundle: .module) }
    static var themeAuto: String { String(localized: "Auto", bundle: .module) }
    static var themeLight: String { String(localized: "Light", bundle: .module) }
    static var themeDark: String { String(localized: "Dark", bundle: .module) }
    static var appIcon: String { String(localized: "App icon", bundle: .module) }
    static var startWith: String { String(localized: "Start with", bundle: .module) }
    static var whereYouLeftOff: String { String(localized: "Where You Left Off", bundle: .module) }
    static var typeIcons: String { String(localized: "Type icons", bundle: .module) }
    static var toolbar: String { String(localized: "Toolbar", bundle: .module) }
    static var toolbarNative: String { String(localized: "Native", bundle: .module) }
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
    static var highlightColour: String { String(localized: "Highlight colour", bundle: .module) }
    static var highlightBlue: String { String(localized: "Blue", bundle: .module) }
    static var highlightAccent: String { String(localized: "Accent Colour", bundle: .module) }
    static var menusAndText: String { String(localized: "Menus and Text", bundle: .module) }
    static var menuStyle: String { String(localized: "Menu style", bundle: .module) }
    static var menuStyleWithIcons: String { String(localized: "With Icons", bundle: .module) }
    static var menuStyleWithIconsNote: String {
        String(localized: "Menus show an icon beside each command.", bundle: .module)
    }
    static var menuStyleMacNote: String {
        String(localized: "Menus show each command’s name only, as the Mac does.", bundle: .module)
    }
    static var privacy: String { String(localized: "Privacy", bundle: .module) }
    static var loadPictures: String { String(localized: "Load pictures from websites", bundle: .module) }
    static var loadPicturesNote: String { String(localized: "In saved web pages.", bundle: .module) }
    static var ask: String { String(localized: "Ask", bundle: .module) }
    static var always: String { String(localized: "Always", bundle: .module) }
    static var tintSystemTip: String { String(localized: "System: the Mac’s own grey", bundle: .module) }
    static var formatting: String { String(localized: "Formatting", bundle: .module) }
    static var showFormattingBar: String { String(localized: "Show the formatting bar", bundle: .module) }
    static var showFormattingBarNote: String {
        String(localized: "While you edit an item’s text. You can hide it at any time.", bundle: .module)
    }
    static var text: String { String(localized: "Text", bundle: .module) }
    static var textNote: String {
        String(localized: "For an item’s text, while you read it and while you edit it.", bundle: .module)
    }
    static var font: String { String(localized: "Font", bundle: .module) }
    static var codeFont: String { String(localized: "Code font", bundle: .module) }
    static var textSize: String { String(localized: "Text size", bundle: .module) }
    static var pageWidth: String { String(localized: "Page width", bundle: .module) }
    static var system: String { String(localized: "System", bundle: .module) }
    static var sfMono: String { String(localized: "SF Mono", bundle: .module) }
    static var narrow: String { String(localized: "Narrow", bundle: .module) }
    static var standard: String { String(localized: "Standard", bundle: .module) }
    static var wide: String { String(localized: "Wide", bundle: .module) }
    static var typing: String { String(localized: "Typing", bundle: .module) }
    static var checkSpelling: String { String(localized: "Check spelling while typing", bundle: .module) }
    static var smartQuotes: String { String(localized: "Use smart quotes and dashes", bundle: .module) }
    static var continueLists: String { String(localized: "Continue lists on Return", bundle: .module) }
    static var sample: String { String(localized: "Sample", bundle: .module) }
    static var sampleHeading: String { String(localized: "A heading", bundle: .module) }
    static var sampleSentence: String {
        String(
            localized: "This is how a sentence of your text reads, with the font, size and width you choose.",
            bundle: .module)
    }
    static var sampleCode: String { String(localized: "let code = \"in a code font\"", bundle: .module) }
    static func points(_ size: Int) -> String { String(localized: "\(size) pt", bundle: .module) }
    static var besideList: String { String(localized: "Beside the List", bundle: .module) }
    static var fullPane: String { String(localized: "Full Pane", bundle: .module) }
    static var newWindow: String { String(localized: "New Window", bundle: .module) }

    static func versionReady(_ version: String) -> String {
        String(localized: "Version \(version) is ready to install.", bundle: .module)
    }
    static func reservedLine(keys: String, purpose: String) -> String {
        String(localized: "The Mac uses \(keys) to \(purpose).", bundle: .module)
    }
    static func systemKeptLine(keys: String) -> String {
        String(localized: "The Mac uses \(keys) for a shortcut of its own.", bundle: .module)
    }
    static func refusalText(_ refusal: HotKeyRefusal) -> String {
        switch refusal {
        case .heldByAnotherApp: anotherAppUses
        case .keptByTheMac: String(localized: "The Mac keeps this shortcut for itself.", bundle: .module)
        case .unavailable: String(localized: "This shortcut can’t be used in other apps.", bundle: .module)
        case .heldByACommand: String(localized: "A menu command uses this shortcut.", bundle: .module)
        }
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
    static func signedInAs(_ name: String) -> String {
        String(localized: "Signed in as \(name).", bundle: .module)
    }
    static func marfaVersion(_ version: String) -> String {
        String(localized: "Marfa \(version).", bundle: .module)
    }
    static func allPermissions(_ total: Int) -> String {
        String(localized: "All \(total)", bundle: .module)
    }
    static func somePermissions(_ held: Int, of total: Int) -> String {
        String(localized: "\(held) of \(total)", bundle: .module)
    }
    static func signInDoesNotAllow(_ list: String) -> String {
        String(localized: "This sign-in doesn’t allow \(list).", bundle: .module)
    }
    static func keyDoesNotAllow(_ list: String) -> String {
        String(localized: "This key doesn’t allow \(list).", bundle: .module)
    }
    static func changes(_ count: Int) -> String {
        String(localized: "\(count) changes", bundle: .module)
    }
    static func sendWhenReachable(_ host: String) -> String {
        String(localized: "They send when \(host) can be reached.", bundle: .module)
    }
    static func notTaken(_ count: Int) -> String {
        String(localized: "Your Marfa didn’t take \(count) of them.", bundle: .module)
    }
    static func othersSendWhenReachable(_ host: String) -> String {
        String(localized: "The others send when \(host) can be reached.", bundle: .module)
    }
    static func lastExported(_ when: String) -> String {
        String(localized: "Last exported \(when).", bundle: .module)
    }
    static func exportedTo(_ name: String) -> String {
        String(localized: "Exported to \(name).", bundle: .module)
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
