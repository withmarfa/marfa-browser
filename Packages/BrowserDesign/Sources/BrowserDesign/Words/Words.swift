import SwiftUI

/// The app's standard words.
///
/// Each case is a key in the package's String Catalog, which holds the words themselves, so a screen takes its text
/// from here and types none into a view. Words with a number or a name in them are the functions in the extension
/// below.
public enum Words: String, CaseIterable, Sendable {
    // MARK: Buttons

    case add = "button.add"
    case addCondition = "button.addCondition"
    case addFiles = "button.addFiles"
    case cancel = "button.cancel"
    case choose = "button.choose"
    case clear = "button.clear"
    case customizePanel = "button.customizePanel"
    case delete = "button.delete"
    case deselectAll = "button.deselectAll"
    case dismiss = "button.dismiss"
    case done = "button.done"
    case emptyBin = "button.emptyBin"
    case extend = "button.extend"
    case moveToBin = "button.moveToBin"
    case new = "button.new"
    case newItem = "button.newItem"
    case pause = "button.pause"
    case remove = "button.remove"
    case removeFilter = "button.removeFilter"
    case rename = "button.rename"
    case restore = "button.restore"
    case run = "button.run"
    case actions = "button.actions"
    case saveAsView = "button.saveAsView"
    case sendAgain = "button.sendAgain"
    case showAll = "button.showAll"
    case showEmptyProperties = "button.showEmptyProperties"
    case tryAgain = "button.tryAgain"

    // MARK: Menu commands. A name that ends in Command carries an ellipsis, because the command asks for more.

    case addFilesCommand = "menu.addFiles"
    case addLinkCommand = "menu.addLink"
    case addTagCommand = "menu.addTag"
    case addToCollection = "menu.addToCollection"
    case addToFavorites = "menu.addToFavorites"
    case archive = "menu.archive"
    case archivedHide = "menu.archivedHide"
    case archivedItems = "menu.archivedItems"
    case archivedOnly = "menu.archivedOnly"
    case archivedShow = "menu.archivedShow"
    case changeTypeCommand = "menu.changeType"
    case columns = "menu.columns"
    case copyLink = "menu.copyLink"
    case deleteViewCommand = "menu.deleteView"
    case editHome = "menu.editHome"
    case editViewCommand = "menu.editView"
    case groupByDay = "menu.groupByDay"
    case hidePanel = "menu.hidePanel"
    case moveToFeed = "menu.moveToFeed"
    case moveToLibrary = "menu.moveToLibrary"
    case newCollectionCommand = "menu.newCollection"
    case newViewCommand = "menu.newView"
    case open = "menu.open"
    case openBesideTheList = "menu.openBesideTheList"
    case openInNewWindow = "menu.openInNewWindow"
    case quickAdd = "menu.quickAdd"
    case searchItems = "menu.searchItems"
    case searchCommands = "menu.searchCommands"
    case removeFromFavorites = "menu.removeFromFavorites"
    case renameCommand = "menu.rename"
    case saveAsViewCommand = "menu.saveAsView"
    case showColumnLabels = "menu.showColumnLabels"
    case showPanel = "menu.showPanel"
    case showVersions = "menu.showVersions"
    case sortBy = "menu.sortBy"
    case syncNow = "menu.syncNow"
    case unarchive = "menu.unarchive"

    // MARK: Menu headings and the Display menu

    case display = "heading.display"
    case go = "heading.go"
    case addHeading = "heading.add"
    case commands = "heading.commands"
    case inTheText = "heading.inTheText"
    case titles = "heading.titles"
    case openItems = "heading.openItems"
    case recent = "heading.recent"
    case recentlyOpened = "heading.recentlyOpened"
    case showAs = "heading.showAs"

    case besideTheList = "choice.besideTheList"
    case fullPane = "choice.fullPane"
    case gallery = "choice.gallery"
    case list = "choice.list"

    case sortCreated = "sort.created"
    case sortDate = "sort.date"
    case sortEdited = "sort.edited"
    case sortLastActivity = "sort.lastActivity"
    case sortViewOrder = "sort.viewOrder"

    case groupSource = "group.source"
    case groupStatus = "group.status"
    case groupTag = "group.tag"
    case groupType = "group.type"

    // MARK: The filter editor

    case filterMatch = "filter.match"
    case filterField = "filter.field"
    case filterCondition = "filter.condition"
    case filterTagged = "filter.tagged"
    case filterSource = "filter.source"
    case filterOfThese = "filter.ofThese"
    case filterAll = "filter.all"
    case filterAny = "filter.any"
    case filterIs = "filter.is"
    case filterIsNot = "filter.isNot"
    case filterContains = "filter.contains"
    case filterIsBefore = "filter.isBefore"
    case filterIsAfter = "filter.isAfter"
    case filterIsEmpty = "filter.isEmpty"

    // MARK: Places

    case bin = "place.bin"
    case collections = "place.collections"
    case favorite = "place.favorite"
    case favorites = "place.favorites"
    case feed = "place.feed"
    case home = "place.home"
    case items = "place.items"
    case library = "place.library"
    case place = "place.place"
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
    case cantUndo = "message.cantUndo"
    case andMoreUncounted = "message.andMoreUncounted"
    case emptyListDetail = "message.emptyListDetail"
    case emptyListTitle = "message.emptyListTitle"
    case emptyMarfaAgent = "message.emptyMarfaAgent"
    case emptyMarfaDetail = "message.emptyMarfaDetail"
    case emptyMarfaPlugin = "message.emptyMarfaPlugin"
    case emptyMarfaTitle = "message.emptyMarfaTitle"
    case noResults = "message.noResults"
    case gettingYourMarfa = "message.gettingYourMarfa"
    case gettingYourMarfaDetail = "message.gettingYourMarfaDetail"
    case keptOnThisMac = "message.keptOnThisMac"
    case changedElsewhere = "message.changedElsewhere"
    /// The find bar's reading when the page holds no match of the words.
    case noMatches = "message.noMatches"
    /// The find bar's reading when the page holds no text to search, as a scanned PDF does.
    case noTextToFind = "message.noTextToFind"

    // MARK: Statuses

    case statusCanceled = "status.canceled"
    case statusCompleted = "status.completed"
    case statusInProgress = "status.inProgress"
    case statusNotStarted = "status.notStarted"

    // MARK: Tips

    case addFilter = "tip.addFilter"
    case back = "tip.back"
    case close = "tip.close"
    case enterFullScreen = "tip.enterFullScreen"
    case filter = "tip.filter"
    case forward = "tip.forward"
    case hideControls = "tip.hideControls"
    case more = "tip.more"
    case moreTypes = "tip.moreTypes"
    case moreViews = "tip.moreViews"
    case showControls = "tip.showControls"
    case skipBack = "tip.skipBack"
    case skipForward = "tip.skipForward"
    case findNext = "tip.findNext"
    case findPrevious = "tip.findPrevious"

    /// What every search field says before anything is typed, wherever it is.
    case search = "placeholder.search"
    /// The find bar's field.
    case find = "placeholder.find"
    /// The palette's field while it finds items.
    case searchItemsPrompt = "placeholder.searchItems"
    /// The palette's field while it finds commands.
    case searchCommandsPrompt = "placeholder.searchCommands"
    /// The Actions panel's field.
    case searchActionsPrompt = "placeholder.searchActions"

    // MARK: Keys

    /// The Space bar, as a shortcut writes it.
    case spaceKey = "key.space"

    // MARK: The bottom bar's controls

    case fit = "bar.fit"
    case nextPage = "bar.nextPage"
    case page = "bar.page"
    case play = "bar.play"
    case position = "bar.position"
    case previousPage = "bar.previousPage"
    case speed = "bar.speed"
    case zoom = "bar.zoom"
    case zoomIn = "bar.zoomIn"
    case zoomOut = "bar.zoomOut"

    // MARK: Settings

    case accentColor = "settings.accentColor"
    case allTab = "tab.all"
    case classic = "settings.classic"
    case color = "settings.color"
    case glass = "settings.glass"
    case interfaceStyle = "settings.interfaceStyle"
    case windowTint = "settings.windowTint"

    case tintNavy = "tint.navy"
    case tintRose = "tint.rose"
    case tintSage = "tint.sage"
    case tintSand = "tint.sand"
    case tintSky = "tint.sky"
    case tintSystem = "tint.system"

    // MARK: Marfa's own words

    case about = "marfa.about"
    case archived = "marfa.archived"
    case attachedTo = "marfa.attachedTo"
    case attachments = "marfa.attachments"
    case children = "marfa.children"
    case conflictedCopy = "marfa.conflictedCopy"
    case contents = "marfa.contents"
    case excerpts = "marfa.excerpts"
    case file = "marfa.file"
    case inCollection = "marfa.inCollection"
    case inFolder = "marfa.inFolder"
    case inThread = "marfa.inThread"
    case links = "marfa.links"
    case outline = "marfa.outline"
    case parent = "marfa.parent"
    case properties = "marfa.properties"
    case referencedBy = "marfa.referencedBy"
    case references = "marfa.references"
    case required = "marfa.required"
    case subjectOf = "marfa.subjectOf"
    case tags = "marfa.tags"

    // MARK: Where a step stands, as VoiceOver says it

    case stepDone = "step.done"
    case stepStopped = "step.stopped"
    case stepUnderWay = "step.underWay"
    case stepWaiting = "step.waiting"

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

    /// "3 Selected", the selection bar's count when the bar is narrow.
    public static func selectedCount(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("message.selectedCount", defaultValue: "\(count) Selected", bundle: bundle)
    }

    /// "3 changes waiting to send".
    public static func changesWaiting(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "message.changesWaiting", defaultValue: "\(count) changes waiting to send", bundle: bundle)
    }

    /// "Marfa didn’t take 2 changes", the head of the popover that lists the changes Marfa refused.
    public static func changesNotTaken(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "message.changesNotTaken", defaultValue: "Marfa didn’t take \(count) changes", bundle: bundle)
    }

    /// "2 changes not accepted", the heading over the refused changes.
    public static func changesNotAccepted(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "message.changesNotAccepted", defaultValue: "\(count) changes not accepted", bundle: bundle)
    }

    /// "1,240 of 4,812 items", under the bar that shows the first catch-up.
    public static func catchUp(_ have: Int, of total: Int) -> LocalizedStringResource {
        LocalizedStringResource("message.catchUp", defaultValue: "\(have) of \(total) items", bundle: bundle)
    }

    /// "Started at 09:14", with the time as the system formats it.
    public static func startedAt(_ when: Date) -> LocalizedStringResource {
        let time = when.formatted(date: .omitted, time: .shortened)
        return LocalizedStringResource("message.startedAt", defaultValue: "Started at \(time)", bundle: bundle)
    }

    /// "More for Lisbon in May", the name VoiceOver reads for a row's More menu.
    public static func moreFor(_ name: String) -> LocalizedStringResource {
        LocalizedStringResource("tip.moreFor", defaultValue: "More for \(name)", bundle: bundle)
    }

    /// "2 more", the quiet row that closes a list cut short.
    public static func andMore(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("message.andMore", defaultValue: "\(count) more", bundle: bundle)
    }

    /// "23 items", beside a collection's name.
    public static func itemCount(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("message.itemCount", defaultValue: "\(count) items", bundle: bundle)
    }

    /// "Updated 11 Dec 2026 at 09:16", with the date and time as the system formats them.
    public static func updated(_ when: Date) -> LocalizedStringResource {
        let moment = when.formatted(date: .abbreviated, time: .shortened)
        return LocalizedStringResource("message.updated", defaultValue: "Updated \(moment)", bundle: bundle)
    }

    /// "Edited today at 09:14", with the moment as ``moment(_:now:calendar:locale:)`` says it.
    public static func edited(_ when: Date) -> LocalizedStringResource {
        let moment = moment(when)
        return LocalizedStringResource("message.edited", defaultValue: "Edited \(moment)", bundle: bundle)
    }

    /// "Saved yesterday at 18:52", with the moment as ``moment(_:now:calendar:locale:)`` says it.
    public static func saved(_ when: Date) -> LocalizedStringResource {
        let moment = moment(when)
        return LocalizedStringResource("message.saved", defaultValue: "Saved \(moment)", bundle: bundle)
    }

    /// "Recorded 5 December at 11:48", with the moment as ``moment(_:now:calendar:locale:)`` says it.
    public static func recorded(_ when: Date) -> LocalizedStringResource {
        let moment = moment(when)
        return LocalizedStringResource("message.recorded", defaultValue: "Recorded \(moment)", bundle: bundle)
    }

    /// A moment inside a sentence, as the system words it: "today at 09:14" and "yesterday at 18:52", else the day,
    /// month and time, with the year only for a day of another year.
    static func moment(
        _ date: Date, now: Date = .now, calendar: Calendar = .current, locale: Locale = .current
    ) -> String {
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now) ?? now
        if calendar.isDate(date, inSameDayAs: now) || calendar.isDate(date, inSameDayAs: yesterday) {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.dateStyle = .long
            formatter.timeStyle = .short
            formatter.doesRelativeDateFormatting = true
            formatter.formattingContext = .middleOfSentence
            return formatter.string(from: date)
        }
        let style = Date.FormatStyle(
            locale: locale, calendar: calendar, timeZone: calendar.timeZone, capitalizationContext: .middleOfSentence
        ).day().month(.wide).hour().minute()
        return date.formatted(calendar.isDate(date, equalTo: now, toGranularity: .year) ? style : style.year())
    }

    /// "Moves to the bin in 26 days".
    public static func movesToBin(inDays days: Int) -> LocalizedStringResource {
        LocalizedStringResource("message.movesToBin", defaultValue: "Moves to the bin in \(days) days", bundle: bundle)
    }

    /// "Items are deleted permanently after 60 days.", under the bin's title.
    public static func binKeeps(days: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "message.binKeeps", defaultValue: "Items are deleted permanently after \(days) days.", bundle: bundle)
    }

    /// "Not accepted: Species is required", under a change the server refused for a missing property.
    public static func notAcceptedRequired(_ property: String) -> LocalizedStringResource {
        LocalizedStringResource(
            "message.notAcceptedRequired", defaultValue: "Not accepted: \(property) is required", bundle: bundle)
    }

    /// "In 60 days", in the bin's Expires column, where one day is ``binExpiresTomorrow``.
    public static func binExpires(inDays days: Int) -> LocalizedStringResource {
        LocalizedStringResource("message.binExpiresInDays", defaultValue: "In \(days) days", bundle: bundle)
    }

    /// "Tagged travel", a filter's label and its value, which a translation may put in either order.
    static func filterToken(label: String, value: String) -> LocalizedStringResource {
        LocalizedStringResource("filter.token", defaultValue: "\(label) \(value)", bundle: bundle)
    }

    /// "Add Description", the name of an empty property's button, where `property` is the property's name.
    public static func addProperty(_ property: String) -> LocalizedStringResource {
        LocalizedStringResource("button.addProperty", defaultValue: "Add \(property)", bundle: bundle)
    }

    /// "1 of 3", the page in a PDF's bottom bar.
    public static func page(_ page: Int, of count: Int) -> LocalizedStringResource {
        LocalizedStringResource("bar.pageOf", defaultValue: "\(page) of \(count)", bundle: bundle)
    }

    /// "3 of 12", the selected match in the find bar.
    static func match(_ match: Int, of count: Int) -> LocalizedStringResource {
        LocalizedStringResource("bar.matchOf", defaultValue: "\(match) of \(count)", bundle: bundle)
    }

    /// "3 of 10,000+", the selected match in the find bar when the page stopped counting.
    static func match(_ match: Int, ofAtLeast count: Int) -> LocalizedStringResource {
        LocalizedStringResource("bar.matchOfAtLeast", defaultValue: "\(match) of \(count)+", bundle: bundle)
    }

    /// "12 matches", the find bar's reading when no match is selected.
    static func matchCount(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("message.matchCount", defaultValue: "\(count) matches", bundle: bundle)
    }

    /// "10,000+ matches", the find bar's reading when no match is selected and the page stopped counting.
    static func matchCountAtLeast(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("message.matchCountAtLeast", defaultValue: "\(count)+ matches", bundle: bundle)
    }

    /// "New Note “azulejo workshop booking”", the palette's offer when nothing is found: Return makes the item.
    public static func newItemNamed(type: String, title: String) -> LocalizedStringResource {
        LocalizedStringResource("message.newItemNamed", defaultValue: "New \(type) “\(title)”", bundle: bundle)
    }

    /// "9 results", which VoiceOver says when the palette's results change.
    public static func resultCount(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("message.resultCount", defaultValue: "\(count) results", bundle: bundle)
    }

    /// "100+", the palette's count when the search gave a full page, so more may match.
    public static func resultCountAtLeast(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource("message.resultCountAtLeast", defaultValue: "\(count)+", bundle: bundle)
    }

    /// "100 or more results", which VoiceOver says when the search gave a full page.
    public static func resultCountAtLeastSpoken(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "message.resultCountAtLeastSpoken", defaultValue: "\(count) or more results", bundle: bundle)
    }

    /// "Heading level 2", which VoiceOver says of a heading in the panel's outline.
    static func headingLevel(_ level: Int) -> LocalizedStringResource {
        LocalizedStringResource("message.headingLevel", defaultValue: "Heading level \(level)", bundle: bundle)
    }

    /// The catalog keys of the words above.
    static let formattedKeys: Set<String> = [
        "button.addFilesCount", "button.addProperty", "filter.token", "message.itemsSelected", "message.selectedCount",
        "message.changesWaiting",
        "message.updated", "message.edited", "message.saved", "message.recorded", "message.movesToBin",
        "message.headingLevel",
        "message.changesNotTaken", "message.changesNotAccepted",
        "message.catchUp", "message.startedAt", "message.andMore", "message.itemCount", "message.binKeeps",
        "message.binExpiresInDays", "message.notAcceptedRequired",
        "bar.pageOf", "bar.matchOf", "bar.matchOfAtLeast",
        "message.matchCount", "message.matchCountAtLeast",
        "message.newItemNamed", "message.resultCount",
        "message.resultCountAtLeast", "message.resultCountAtLeastSpoken", "tip.moreFor",
    ]
}

extension Text {
    /// Creates a text view that shows one of the app's standard words.
    public init(_ words: Words) {
        self.init(words.text)
    }
}
