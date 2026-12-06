import SwiftUI

/// The app's standard words.
///
/// Each case is a key in the package's String Catalog, which holds the words themselves, so a screen takes its text
/// from here and types none into a view. Words with a number or a name in them are the functions in the extension
/// below.
public enum Words: String, CaseIterable, Sendable {
    // MARK: Buttons

    case add = "button.add"
    case addField = "button.addField"
    case addFiles = "button.addFiles"
    case addHost = "button.addHost"
    case addPasskey = "button.addPasskey"
    case addRow = "button.addRow"
    case addSection = "button.addSection"
    case backUpNow = "button.backUpNow"
    case cancel = "button.cancel"
    case change = "button.change"
    case checkForUpdates = "button.checkForUpdates"
    case choose = "button.choose"
    case clear = "button.clear"
    case compare = "button.compare"
    case `continue` = "button.continue"
    case customisePanel = "button.customisePanel"
    case delete = "button.delete"
    case deleteCopy = "button.deleteCopy"
    case deleteType = "button.deleteType"
    case deselectAll = "button.deselectAll"
    case dismiss = "button.dismiss"
    case done = "button.done"
    case emptyBin = "button.emptyBin"
    case end = "button.end"
    case export = "button.export"
    case extend = "button.extend"
    case install = "button.install"
    case moveOnlyThisItem = "button.moveOnlyThisItem"
    case moveToBin = "button.moveToBin"
    case new = "button.new"
    case newItem = "button.newItem"
    case newKey = "button.newKey"
    case newType = "button.newType"
    case newWebhook = "button.newWebhook"
    case ok = "button.ok"
    case pause = "button.pause"
    case preview = "button.preview"
    case redeliver = "button.redeliver"
    case remove = "button.remove"
    case rename = "button.rename"
    case replace = "button.replace"
    case restore = "button.restore"
    case restoreDefaults = "button.restoreDefaults"
    case restoreThisVersion = "button.restoreThisVersion"
    case runNow = "button.runNow"
    case saveAsView = "button.saveAsView"
    case showAll = "button.showAll"
    case showEmptyProperties = "button.showEmptyProperties"
    case signIn = "button.signIn"
    case signOut = "button.signOut"
    case tryAgain = "button.tryAgain"
    case update = "button.update"

    // MARK: Menu commands. A name that ends in Command carries an ellipsis, because the command asks for more.

    case addFilesCommand = "menu.addFiles"
    case addLinkCommand = "menu.addLink"
    case addTagCommand = "menu.addTag"
    case addToCollection = "menu.addToCollection"
    case addToCollectionCommand = "menu.addToCollectionCommand"
    case addToFavourites = "menu.addToFavourites"
    case archive = "menu.archive"
    case changeTypeCommand = "menu.changeType"
    case columns = "menu.columns"
    case copyLink = "menu.copyLink"
    case deleteViewCommand = "menu.deleteView"
    case editHome = "menu.editHome"
    case editViewCommand = "menu.editView"
    case groupBy = "menu.groupBy"
    case groupByDay = "menu.groupByDay"
    case hidePanel = "menu.hidePanel"
    case hideSidebar = "menu.hideSidebar"
    case moveToFeed = "menu.moveToFeed"
    case moveToLibrary = "menu.moveToLibrary"
    case newCollectionCommand = "menu.newCollection"
    case open = "menu.open"
    case openBesideTheList = "menu.openBesideTheList"
    case openInNewWindow = "menu.openInNewWindow"
    case removeFromFavourites = "menu.removeFromFavourites"
    case renameCommand = "menu.rename"
    case saveAsViewCommand = "menu.saveAsView"
    case settingsCommand = "menu.settings"
    case showArchived = "menu.showArchived"
    case showColumnLabels = "menu.showColumnLabels"
    case showPanel = "menu.showPanel"
    case showSidebar = "menu.showSidebar"
    case showVersions = "menu.showVersions"
    case sortBy = "menu.sortBy"
    case syncNow = "menu.syncNow"

    // MARK: Menu headings and the Display menu

    case display = "heading.display"
    case go = "heading.go"
    case openItems = "heading.openItems"
    case recent = "heading.recent"
    case recentlyOpened = "heading.recentlyOpened"
    case showAs = "heading.showAs"
    case thisView = "heading.thisView"

    case besideTheList = "choice.besideTheList"
    case fullPane = "choice.fullPane"
    case gallery = "choice.gallery"
    case list = "choice.list"

    case sortCreated = "sort.created"
    case sortDate = "sort.date"
    case sortEdited = "sort.edited"

    case groupCollection = "group.collection"
    case groupDue = "group.due"
    case groupNone = "group.none"
    case groupParent = "group.parent"
    case groupSource = "group.source"
    case groupStatus = "group.status"
    case groupTag = "group.tag"
    case groupType = "group.type"

    // MARK: Places

    case bin = "place.bin"
    case collections = "place.collections"
    case favourites = "place.favourites"
    case feed = "place.feed"
    case home = "place.home"
    case items = "place.items"
    case library = "place.library"
    case needsYou = "place.needsYou"
    case views = "place.views"
    case yourMarfa = "place.yourMarfa"

    // MARK: Column headings

    case columnDeleted = "column.deleted"
    case columnExpires = "column.expires"
    case columnName = "column.name"
    case columnTier = "column.tier"

    // MARK: Messages, notices and states

    case binExpiresTomorrow = "message.binExpiresTomorrow"
    case cantConnect = "message.cantConnect"
    case cantConnectDetail = "message.cantConnectDetail"
    case cantDownload = "message.cantDownload"
    case cantUndo = "message.cantUndo"
    case dontAskAgain = "message.dontAskAgain"
    case downloading = "message.downloading"
    case emptyListDetail = "message.emptyListDetail"
    case emptyListTitle = "message.emptyListTitle"
    case emptyMarfaAgent = "message.emptyMarfaAgent"
    case emptyMarfaDetail = "message.emptyMarfaDetail"
    case emptyMarfaPlugin = "message.emptyMarfaPlugin"
    case emptyMarfaTitle = "message.emptyMarfaTitle"
    case keptInLibrary = "message.keptInLibrary"

    // MARK: Statuses

    case statusCancelled = "status.cancelled"
    case statusCompleted = "status.completed"
    case statusFailed = "status.failed"
    case statusInProgress = "status.inProgress"
    case statusLinked = "status.linked"
    case statusNotStarted = "status.notStarted"
    case statusPaused = "status.paused"
    case statusRetrying = "status.retrying"
    case statusRunningAsScheduled = "status.runningAsScheduled"
    case statusSignInRequired = "status.signInRequired"
    case statusUpToDate = "status.upToDate"

    // MARK: Tips

    case addFilter = "tip.addFilter"
    case back = "tip.back"
    case close = "tip.close"
    case copy = "tip.copy"
    case enterFullScreen = "tip.enterFullScreen"
    case exitFullScreen = "tip.exitFullScreen"
    case filter = "tip.filter"
    case forward = "tip.forward"
    case hideControls = "tip.hideControls"
    case more = "tip.more"
    case moreTypes = "tip.moreTypes"
    case moreViews = "tip.moreViews"
    case showControls = "tip.showControls"
    case skipBack = "tip.skipBack"
    case skipForward = "tip.skipForward"

    // MARK: The bottom bar's controls

    case blockQuote = "bar.blockQuote"
    case bold = "bar.bold"
    case bulletedList = "bar.bulletedList"
    case checklist = "bar.checklist"
    case code = "bar.code"
    case codeBlock = "bar.codeBlock"
    case fit = "bar.fit"
    case formatting = "bar.formatting"
    case highlight = "bar.highlight"
    case italic = "bar.italic"
    case link = "bar.link"
    case nextPage = "bar.nextPage"
    case numberedList = "bar.numberedList"
    case page = "bar.page"
    case paragraphStyle = "bar.paragraphStyle"
    case play = "bar.play"
    case previousPage = "bar.previousPage"
    case speed = "bar.speed"
    case strikethrough = "bar.strikethrough"
    case styleBody = "bar.body"
    case styleHeading = "bar.heading"
    case styleSubheading = "bar.subheading"
    case styleTitle = "bar.title"
    case table = "bar.table"
    case zoom = "bar.zoom"
    case zoomIn = "bar.zoomIn"
    case zoomOut = "bar.zoomOut"

    // MARK: Settings

    case accentColour = "settings.accentColour"
    case allTypes = "settings.allTypes"
    case always = "settings.always"
    case anywhereOnThisMac = "settings.anywhereOnThisMac"
    case appearance = "settings.appearance"
    case ask = "settings.ask"
    case classic = "settings.classic"
    case colour = "settings.colour"
    case colourScheme = "settings.colourScheme"
    case editor = "settings.editor"
    case everyHour = "settings.everyHour"
    case general = "settings.general"
    case glass = "settings.glass"
    case interfaceStyle = "settings.interfaceStyle"
    case keepDeletedItemsFor = "settings.keepDeletedItemsFor"
    case never = "settings.never"
    case openMarfaLinksIn = "settings.openMarfaLinksIn"
    case opening = "settings.opening"
    case readTextFromFiles = "settings.readTextFromFiles"
    case recordShortcut = "settings.recordShortcut"
    case searchSettings = "settings.search"
    case shortcuts = "settings.shortcuts"
    case showTheFormattingBar = "settings.showTheFormattingBar"
    case textSize = "settings.textSize"
    case theme = "settings.theme"
    case typeShortcut = "settings.typeShortcut"
    case windowTint = "settings.windowTint"

    case tintNavy = "tint.navy"
    case tintRose = "tint.rose"
    case tintSage = "tint.sage"
    case tintSand = "tint.sand"
    case tintSky = "tint.sky"
    case tintSystem = "tint.system"

    // MARK: Marfa's own words

    case about = "marfa.about"
    case access = "marfa.access"
    case activity = "marfa.activity"
    case apps = "marfa.apps"
    case archived = "marfa.archived"
    case attachedTo = "marfa.attachedTo"
    case attachments = "marfa.attachments"
    case backups = "marfa.backups"
    case children = "marfa.children"
    case comments = "marfa.comments"
    case conflictedCopy = "marfa.conflictedCopy"
    case createdBy = "marfa.createdBy"
    case excerpts = "marfa.excerpts"
    case folders = "marfa.folders"
    case inCollection = "marfa.inCollection"
    case inFolder = "marfa.inFolder"
    case jobs = "marfa.jobs"
    case keys = "marfa.keys"
    case kind = "marfa.kind"
    case links = "marfa.links"
    case marfasOwn = "marfa.marfasOwn"
    case ownData = "marfa.ownData"
    case ownerTasks = "marfa.ownerTasks"
    case passkey = "marfa.passkey"
    case plugins = "marfa.plugins"
    case properties = "marfa.properties"
    case referencedBy = "marfa.referencedBy"
    case references = "marfa.references"
    case required = "marfa.required"
    case settings = "marfa.settings"
    case signIns = "marfa.signIns"
    case storage = "marfa.storage"
    case subjectOf = "marfa.subjectOf"
    case tags = "marfa.tags"
    case types = "marfa.types"
    case version = "marfa.version"
    case versions = "marfa.versions"
    case webhook = "marfa.webhook"
    case whereRecordsLand = "marfa.whereRecordsLand"

    /// The words, for a control or a text view.
    public var text: LocalizedStringResource {
        LocalizedStringResource(String.LocalizationValue(rawValue), bundle: Words.bundle)
    }

    /// The words as a string, for a tip or a name that assistive apps read.
    public var string: String { String(localized: text) }

    static let bundle = LocalizedStringResource.BundleDescription.atURL(DesignResources.bundle.bundleURL)
}

extension Words {
    /// "Add 2 Files", on the button that adds the files a person chose.
    public static func addFiles(count: Int) -> LocalizedStringResource {
        LocalizedStringResource("button.addFilesCount", defaultValue: "Add \(count) Files", bundle: bundle)
    }

    /// "3 Items Selected", in the selection bar.
    public static func itemsSelected(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("message.itemsSelected", defaultValue: "\(count) Items Selected", bundle: bundle)
    }

    /// "3 changes waiting to send".
    public static func changesWaiting(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "message.changesWaiting", defaultValue: "\(count) changes waiting to send", bundle: bundle)
    }

    /// "Updated today at 09:16", where `when` is the time as the screen formats it.
    public static func updated(_ when: String) -> LocalizedStringResource {
        LocalizedStringResource("message.updated", defaultValue: "Updated \(when)", bundle: bundle)
    }

    /// "Edited today at 09:14", where `when` is the time as the screen formats it.
    public static func edited(_ when: String) -> LocalizedStringResource {
        LocalizedStringResource("message.edited", defaultValue: "Edited \(when)", bundle: bundle)
    }

    /// "Saved yesterday at 18:52", where `when` is the time as the screen formats it.
    public static func saved(_ when: String) -> LocalizedStringResource {
        LocalizedStringResource("message.saved", defaultValue: "Saved \(when)", bundle: bundle)
    }

    /// "Recorded yesterday at 11:48", where `when` is the time as the screen formats it.
    public static func recorded(_ when: String) -> LocalizedStringResource {
        LocalizedStringResource("message.recorded", defaultValue: "Recorded \(when)", bundle: bundle)
    }

    /// "Moves to the bin in 26 days".
    public static func movesToBin(inDays days: Int) -> LocalizedStringResource {
        LocalizedStringResource("message.movesToBin", defaultValue: "Moves to the bin in \(days) days", bundle: bundle)
    }

    /// "12 items go with it.", in the alert before an item that holds others is binned.
    public static func goWithIt(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("message.goWithIt", defaultValue: "\(count) items go with it.", bundle: bundle)
    }

    /// "You can restore them for 60 days.", after ``goWithIt(_:)``.
    public static func restoreFor(days: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "message.restoreFor", defaultValue: "You can restore them for \(days) days.", bundle: bundle)
    }

    /// "Items are deleted permanently after 60 days.", under the bin's title.
    public static func binKeeps(days: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "message.binKeeps", defaultValue: "Items are deleted permanently after \(days) days.", bundle: bundle)
    }

    /// "In 60 days", in the bin's Expires column, where one day is ``binExpiresTomorrow``.
    public static func binExpires(inDays days: Int) -> LocalizedStringResource {
        LocalizedStringResource("message.binExpiresInDays", defaultValue: "In \(days) days", bundle: bundle)
    }

    /// "Delete 3 items permanently?", the title of the alert before items are deleted for good.
    public static func deleteAlertTitle(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "message.deleteAlertTitle", defaultValue: "Delete \(count) items permanently?", bundle: bundle)
    }

    /// "Move “Kitchen refit plan” to the bin?", the title of the alert before an item that holds others is binned.
    public static func binAlertTitle(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("message.binAlertTitle", defaultValue: "Move “\(name)” to the bin?", bundle: bundle)
    }

    /// "Raindrop.io will overwrite changes made here.", the advice on an item a connector writes.
    public static func willOverwrite(_ connector: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "message.willOverwrite", defaultValue: "\(connector) will overwrite changes made here.", bundle: bundle)
    }

    /// "1 of 3", the page in a PDF's bottom bar.
    public static func page(_ page: Int, of count: Int) -> LocalizedStringResource {
        LocalizedStringResource("bar.pageOf", defaultValue: "\(page) of \(count)", bundle: bundle)
    }

    /// The catalog keys of the words above.
    static let formattedKeys: Set<String> = [
        "button.addFilesCount", "message.itemsSelected", "message.changesWaiting", "message.updated",
        "message.edited", "message.saved", "message.recorded", "message.movesToBin", "message.goWithIt",
        "message.restoreFor", "message.binKeeps", "message.binExpiresInDays", "message.deleteAlertTitle",
        "message.binAlertTitle", "message.willOverwrite", "bar.pageOf",
    ]
}

extension Text {
    /// Creates a text view that shows one of the app's standard words.
    public init(_ words: Words) {
        self.init(words.text)
    }
}
