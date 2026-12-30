import BrowserCore
import BrowserDesign
import Foundation

typealias DesignWords = BrowserDesign.Words

/// Every word the settings window shows, in one place so the String Catalog and the code stay in step.
///
/// Each case is a key in the package's `Localizable.xcstrings`, which holds the words themselves. Words with a name,
/// a count or another value in them are the functions in the extension below.
enum Words: String, CaseIterable, Sendable {
    case appName = "app.name"
    case general = "pane.general"
    case appearance = "pane.appearance"
    case editor = "pane.editor"
    case shortcuts = "pane.shortcuts"
    case menuFile = "menu.file"
    case menuEdit = "menu.edit"
    case menuView = "menu.view"
    case menuGo = "menu.go"
    case menuWindow = "menu.window"
    case menuOther = "menu.other"
    case purposeQuit = "purpose.quit"
    case purposeHide = "purpose.hide"
    case purposeHideOthers = "purpose.hideOthers"
    case purposeMinimise = "purpose.minimize"
    case purposeCloseWindow = "purpose.closeWindow"
    case purposeSettings = "purpose.settings"
    case purposeUndo = "purpose.undo"
    case purposeRedo = "purpose.redo"
    case purposeCut = "purpose.cut"
    case purposeCopy = "purpose.copy"
    case purposePaste = "purpose.paste"
    case purposeSelectAll = "purpose.selectAll"
    case spaceKey = "key.spaceKey"
    case iconSky = "icon.sky"
    case iconCobalt = "icon.cobalt"
    case iconSea = "icon.sea"
    case iconLeaf = "icon.leaf"
    case iconMarigold = "icon.marigold"
    case iconAdobe = "icon.adobe"
    case replaceTitle = "shortcuts.replaceTitle"
    case recordShortcut = "shortcuts.recordShortcut"
    case typeShortcut = "shortcuts.typeShortcut"
    case clearShortcut = "shortcuts.clearShortcut"
    case anywhereTitle = "anywhere.title"
    case anywhereNote = "anywhere.note"
    case anywhereShowApp = "anywhere.showApp"
    case anywhereSearchItems = "anywhere.searchItems"
    case anywhereQuickAdd = "anywhere.quickAdd"
    case search = "search.title"
    case results = "search.results"
    case orderResultsBy = "search.orderResultsBy"
    case bestMatch = "search.bestMatch"
    case newestFirst = "search.newestFirst"
    case oldestFirst = "search.oldestFirst"
    case orderByDateLater = "search.orderByDateLater"
    case searchIn = "search.in"
    case libraryAndFeed = "search.libraryAndFeed"
    case library = "search.library"
    case showMatchingText = "search.showMatchingText"
    case showMatchingTextNote = "search.showMatchingTextNote"
    case beforeYouType = "search.beforeYouType"
    case showRecentlyOpened = "search.showRecentlyOpened"
    case recentlyOpened = "search.recentlyOpened"
    case keptOnThisMac = "search.keptOnThisMac"
    case anotherAppUses = "shortcuts.heldByAnotherApp"
    case noResults = "search.noResults"
    case replace = "action.replace"
    case cancel = "action.cancel"
    case restoreDefaults = "shortcuts.restoreDefaults"
    case restoreTitle = "shortcuts.restoreTitle"
    case restoreMessage = "shortcuts.restoreMessage"
    case checkForUpdates = "update.checkForUpdates"
    case update = "update.title"
    case updateAutomatically = "update.automatically"
    case updateAutomaticallyNote = "update.automaticallyNote"
    case betaVersions = "update.betaVersions"
    case betaVersionsNote = "update.betaVersionsNote"
    case opening = "links.opening"
    case openAnItem = "links.openAnItem"
    case openLinksIn = "links.openLinksIn"
    case openLinksNote = "links.openLinksNote"
    case noLinkApps = "links.noLinkApps"
    case noApp = "links.noApp"
    case couldNotChange = "links.couldNotChange"
    case account = "account.title"
    case marfa = "account.marfa"
    case address = "account.address"
    case signOut = "account.signOut"
    case cantReach = "account.cantReach"
    case connecting = "account.connecting"
    case notOpen = "account.notOpen"
    case permissions = "account.permissions"
    case everyPermission = "account.everyPermission"
    case allowMore = "account.allowMore"
    case unsentChanges = "account.unsentChanges"
    case noChanges = "account.noChanges"
    case downloadedFiles = "files.downloadedFiles"
    case downloadedFilesNote = "files.downloadedFilesNote"
    case keepOpenedFiles = "files.keepOpenedFiles"
    case automatic = "files.automatic"
    case noLimit = "files.noLimit"
    case attachments = "files.attachments"
    case openedFiles = "files.openedFiles"
    case clear = "files.clear"
    case measuring = "files.measuring"
    case exporting = "files.exporting"
    case loading = "files.loading"
    case clearTitle = "files.clearTitle"
    case clearOfflineMessage = "files.clearOfflineMessage"
    case thisMacsCopy = "copy.thisMacsCopy"
    case thisMacsCopyNote = "copy.thisMacsCopyNote"
    case spaceUsed = "copy.spaceUsed"
    case downloadAgain = "copy.downloadAgain"
    case download = "copy.download"
    case downloadNote = "copy.downloadNote"
    case downloading = "copy.downloading"
    case downloadStartsOver = "copy.downloadStartsOver"
    case exportEverything = "copy.exportEverything"
    case export = "copy.export"
    case whenReachable = "copy.whenReachable"
    case whenSignInAccepted = "copy.whenSignInAccepted"
    case signInRefused = "copy.signInRefused"
    case signInLacksItemAccess = "copy.signInLacksItemAccess"
    case notTakenAll = "copy.notTakenAll"
    case folderMissing = "copy.folderMissing"
    case exportWaits = "copy.exportWaits"
    case showInFinder = "copy.showInFinder"
    case exportAutomatically = "copy.exportAutomatically"
    case never = "copy.never"
    case everyDay = "copy.everyDay"
    case everyWeek = "copy.everyWeek"
    case chooseFolder = "copy.chooseFolder"
    case choose = "copy.choose"
    case theme = "appearance.theme"
    case colourScheme = "appearance.colorScheme"
    case themeAuto = "appearance.themeAuto"
    case themeLight = "appearance.themeLight"
    case themeDark = "appearance.themeDark"
    case appIcon = "appearance.appIcon"
    case startWith = "appearance.startWith"
    case whereYouLeftOff = "appearance.whereYouLeftOff"
    case typeIcons = "appearance.typeIcons"
    case toolbar = "appearance.toolbar"
    case toolbarNative = "appearance.toolbarNative"
    case iconsGrey = "appearance.iconsGray"
    case accentSystem = "accent.system"
    case accentPurple = "accent.purple"
    case accentPink = "accent.pink"
    case accentRed = "accent.red"
    case accentOrange = "accent.orange"
    case accentYellow = "accent.yellow"
    case accentGreen = "accent.green"
    case accentGraphite = "accent.graphite"
    case yourOwnColour = "accent.yourOwnColor"
    case chooseYourOwn = "accent.chooseYourOwn"
    case inTheDock = "appearance.inTheDock"
    case highlightColour = "highlight.color"
    case highlightBlue = "highlight.blue"
    case highlightAccent = "highlight.accent"
    case menusAndText = "appearance.menusAndText"
    case menuStyle = "appearance.menuStyle"
    case menuStyleWithIcons = "appearance.menuStyleWithIcons"
    case menuStyleWithIconsNote = "appearance.menuStyleWithIconsNote"
    case menuStyleMacNote = "appearance.menuStyleMacNote"
    case privacy = "privacy.title"
    case loadPictures = "privacy.loadPictures"
    case loadPicturesNote = "privacy.loadPicturesNote"
    case ask = "privacy.ask"
    case always = "privacy.always"
    case tintSystemTip = "appearance.tintSystemTip"
    case formatting = "editor.formatting"
    case showFormattingBar = "editor.showFormattingBar"
    case showFormattingBarNote = "editor.showFormattingBarNote"
    case text = "editor.text"
    case textNote = "editor.textNote"
    case font = "editor.font"
    case codeFont = "editor.codeFont"
    case textSize = "editor.textSize"
    case pageWidth = "editor.pageWidth"
    case system = "editor.system"
    case sfMono = "editor.sfMono"
    case narrow = "editor.narrow"
    case standard = "editor.standard"
    case wide = "editor.wide"
    case typing = "editor.typing"
    case checkSpelling = "editor.checkSpelling"
    case smartQuotes = "editor.smartQuotes"
    case continueLists = "editor.continueLists"
    case sample = "editor.sample"
    case sampleHeading = "editor.sampleHeading"
    case sampleSentence = "editor.sampleSentence"
    case sampleCode = "editor.sampleCode"
    case besideList = "opening.besideList"
    case fullPane = "opening.fullPane"
    case newWindow = "opening.newWindow"
    case refusalKeptByTheMac = "shortcuts.keptByTheMac"
    case refusalUnavailable = "shortcuts.unavailable"
    case refusalHeldByACommand = "shortcuts.heldByACommand"

    /// The words as a string.
    var string: String { String(localized: String.LocalizationValue(rawValue), bundle: .module) }
}

extension Words {
    /// The package's resource bundle, which holds the String Catalog.
    static var catalog: Bundle { .module }

    private static let bundle = LocalizedStringResource.BundleDescription.atURL(Bundle.module.bundleURL)

    /// The catalog keys of the words below.
    static let formattedKeys: Set<String> = [
        "account.allPermissions",
        "account.changes",
        "account.keyDoesNotAllow",
        "account.marfaVersion",
        "account.keyDoesNotAllowNorItems",
        "account.notTaken",
        "account.notTakenOthersSend",
        "account.sendWhenReachable",
        "account.signInDoesNotAllow",
        "account.signInDoesNotAllowNorItems",
        "account.signedInAs",
        "account.signedInAsCantReach",
        "account.signedInAsConnecting",
        "account.signedInAsRefused",
        "account.signedInAsVersion",
        "account.somePermissions",
        "appearance.points",
        "copy.exportedTo",
        "copy.lastExported",
        "copy.spaceUsedNote",
        "links.changeRefused",
        "search.itemCount",
        "shortcuts.replaceMessage",
        "shortcuts.reservedLine",
        "shortcuts.systemKeptLine",
        "update.versionReady",
    ]

    private static func text(_ key: StaticString, _ value: String.LocalizationValue) -> String {
        String(localized: LocalizedStringResource(key, defaultValue: value, bundle: bundle))
    }

    static func itemCount(_ count: Int) -> String {
        text("search.itemCount", "\(count) items")
    }
    static func spaceUsedNote(items: Int) -> String {
        text("copy.spaceUsedNote", "\(items) items, with their text and properties.")
    }
    static func versionReady(_ version: String) -> String {
        text("update.versionReady", "Version \(version) is ready to install.")
    }
    static func reservedLine(keys: String, purpose: String) -> String {
        text("shortcuts.reservedLine", "The Mac uses \(keys) to \(purpose).")
    }
    static func systemKeptLine(keys: String) -> String {
        text("shortcuts.systemKeptLine", "The Mac uses \(keys) for a shortcut of its own.")
    }
    static func refusalText(_ refusal: HotKeyRefusal) -> String {
        switch refusal {
        case .heldByAnotherApp: anotherAppUses.string
        case .keptByTheMac: refusalKeptByTheMac.string
        case .unavailable: refusalUnavailable.string
        case .heldByACommand: refusalHeldByACommand.string
        }
    }
    static func replaceMessage(holder: String, keys: String) -> String {
        text(
            "shortcuts.replaceMessage", "\(holder) already uses \(keys). If you replace it, \(holder) has no shortcut.")
    }
    static func changeRefused(keeping kept: String) -> String {
        text("links.changeRefused", "Couldn’t change it. Links still open in \(kept).")
    }
    /// A cache limit in gigabytes, as the system writes a size.
    static func gigabytes(_ count: Int) -> String {
        (Int64(count) * 1_000_000_000).formatted(.byteCount(style: .file, allowedUnits: .gb))
    }
    static func signedInAs(_ name: String) -> String {
        text("account.signedInAs", "Signed in as \(name).")
    }
    static func signedInAs(_ name: String, version: String) -> String {
        text("account.signedInAsVersion", "Signed in as \(name). Marfa \(version).")
    }
    static func signedInAsConnecting(_ name: String) -> String {
        text("account.signedInAsConnecting", "Signed in as \(name). Connecting…")
    }
    static func signedInAsCantReach(_ name: String) -> String {
        text("account.signedInAsCantReach", "Signed in as \(name). Can’t reach it now.")
    }
    static func signedInAsRefused(_ name: String) -> String {
        text("account.signedInAsRefused", "Signed in as \(name). Your Marfa refused the sign-in.")
    }
    static func marfaVersion(_ version: String) -> String {
        text("account.marfaVersion", "Marfa \(version).")
    }
    static func allPermissions(_ total: Int) -> String {
        text("account.allPermissions", "All \(total)")
    }
    static func somePermissions(_ held: Int, of total: Int) -> String {
        text("account.somePermissions", "\(held) of \(total)")
    }
    static func signInDoesNotAllow(_ list: String) -> String {
        text("account.signInDoesNotAllow", "This sign-in doesn’t allow \(list).")
    }
    static func keyDoesNotAllow(_ list: String) -> String {
        text("account.keyDoesNotAllow", "This key doesn’t allow \(list).")
    }
    static func signInDoesNotAllowNorItems(_ list: String) -> String {
        text(
            "account.signInDoesNotAllowNorItems",
            "This sign-in doesn’t allow \(list). This sign-in doesn’t allow access to some of your items and settings.")
    }
    static func keyDoesNotAllowNorItems(_ list: String) -> String {
        text(
            "account.keyDoesNotAllowNorItems",
            "This key doesn’t allow \(list). This sign-in doesn’t allow access to some of your items and settings.")
    }
    static func changes(_ count: Int) -> String {
        text("account.changes", "\(count) changes")
    }
    static func sendWhenReachable(_ host: String) -> String {
        text("account.sendWhenReachable", "They send when \(host) can be reached.")
    }
    static func notTaken(_ count: Int) -> String {
        text("account.notTaken", "Your Marfa didn’t take \(count) of them.")
    }
    static func notTaken(_ count: Int, othersSendWhenReachable host: String) -> String {
        text(
            "account.notTakenOthersSend",
            "Your Marfa didn’t take \(count) of them. The others send when \(host) can be reached.")
    }
    /// "Last exported Dec 10, 2026 at 9:14 AM", the date as the system writes it.
    static func lastExported(_ when: Date) -> String {
        text("copy.lastExported", "Last exported \(when.formatted(date: .abbreviated, time: .shortened)).")
    }
    static func exportedTo(_ name: String) -> String {
        text("copy.exportedTo", "Exported to \(name).")
    }
    static func points(_ size: Int) -> String {
        text("appearance.points", "\(size) pt")
    }

    static func menuTitle(_ menu: MenuName) -> String {
        switch menu {
        case .file: menuFile.string
        case .edit: menuEdit.string
        case .view: menuView.string
        case .go: menuGo.string
        case .window: menuWindow.string
        default: menuOther.string
        }
    }
}
