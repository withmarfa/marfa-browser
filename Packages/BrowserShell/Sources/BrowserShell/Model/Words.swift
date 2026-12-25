import Foundation

/// Every word the shell shows, in one place so the String Catalog and the code stay in step.
///
/// Each case is a key in the package's `Localizable.xcstrings`, which holds the words themselves. Words with a name,
/// a count or another value in them are the functions in the extensions of this type.
enum Words: String, CaseIterable, Sendable {
    // MARK: Places
    case home = "places.home"
    case allItems = "places.allItems"
    case library = "places.library"
    case feed = "places.feed"
    case bin = "places.bin"
    case tags = "places.tags"
    case places = "places.places"
    case items = "places.items"
    case item = "places.item"
    case yourMarfa = "places.yourMarfa"
    case goMenu = "places.goMenu"
    /// The Edit menu's submenu that holds the find commands.
    case findMenu = "places.findMenu"

    // MARK: Toolbar and menus
    case back = "toolbar.back"
    case forward = "toolbar.forward"
    case created = "toolbar.created"
    case edited = "toolbar.edited"
    case date = "toolbar.date"
    case newItem = "toolbar.newItem"
    case share = "toolbar.share"
    case cancel = "toolbar.cancel"

    // MARK: Narrowing
    case tier = "narrowing.tier"
    case nothingMatches = "narrowing.nothingMatches"
    case nothingMatchesHint = "narrowing.nothingMatchesHint"
    case clearNarrowing = "narrowing.clearNarrowing"

    // MARK: Selection and actions
    case addTag = "selection.addTag"
    case nothingSelected = "selection.nothingSelected"

    // MARK: Small sheets
    case save = "sheets.save"
    case create = "sheets.create"
    case name = "sheets.name"
    case webAddress = "sheets.webAddress"
    case newCollection = "sheets.newCollection"
    case newView = "sheets.newView"
    case renameCollection = "sheets.renameCollection"
    case addWebAddress = "sheets.addWebAddress"
    case saveAsViewMessage = "sheets.saveAsViewMessage"
    case newViewMessage = "sheets.newViewMessage"
    case addWebAddressMessage = "sheets.addWebAddressMessage"
    case notAWebAddress = "sheets.notAWebAddress"
    case openBookmark = "sheets.openBookmark"
    case addAnother = "sheets.addAnother"
    case changeType = "sheets.changeType"
    case type = "sheets.type"
    case changeTypeMessage = "sheets.changeTypeMessage"
    case nothingToSaveAsView = "sheets.nothingToSaveAsView"
    case viewDeleted = "sheets.viewDeleted"
    case undo = "sheets.undo"
    case redo = "sheets.redo"
    /// What VoiceOver says of the row or card of the item that is open.
    case rowIsOpen = "sheets.rowIsOpen"
    /// The name of the accessibility action that selects a row or card.
    case selectRow = "sheets.selectRow"
    case binEmptied = "sheets.binEmptied"
    /// Why an item the Bin's list no longer shows, such as one a read pushed past the pages read, is not deleted.
    case notShownInBin = "sheets.notShownInBin"
    /// Why nothing goes to the Bin when the window that asked has gone, so nothing there can be saved first.
    case windowGoneBeforeSaving = "sheets.windowGoneBeforeSaving"

    // MARK: Lists
    case today = "lists.today"
    case yesterday = "lists.yesterday"
    case earlier = "lists.earlier"
    case source = "lists.source"
    case collections = "lists.collections"
    case allCollections = "lists.allCollections"
    case couldNotReadNested = "lists.couldNotReadNested"
    /// What VoiceOver adds to an open task's card once its due date has passed.
    case cardOverdue = "lists.cardOverdue"
    case filterValue = "lists.filterValue"

    // MARK: Sync status
    case offline = "sync.offline"
    case notSyncing = "sync.notSyncing"
    case signInAgain = "sync.signInAgain"

    // MARK: States
    case reading = "states.reading"
    case couldNotReadList = "states.couldNotReadList"
    case stillFilling = "states.stillFilling"
    case wayAddFiles = "states.wayAddFiles"
    case noViews = "states.noViews"
    case noViewsHint = "states.noViewsHint"
    case noArchivedCollections = "states.noArchivedCollections"
    case noCollections = "states.noCollections"
    case noCollectionsHint = "states.noCollectionsHint"

    // MARK: One item
    case itemGone = "item.gone"
    case itemGoneHint = "item.goneHint"
    case itemGoneTextKept = "item.goneTextKept"
    case itemInBin = "item.inBin"
    case closeMarfa = "item.closeMarfa"
    case closeItem = "item.closeItem"
    case otherMarfa = "item.otherMarfa"

    // MARK: Search, columns and views
    case searchFailed = "search.failed"
    case typeGroup = "search.typeGroup"
    case viewOrderNotApplied = "search.viewOrderNotApplied"
    case viewMissing = "search.viewMissing"
    case paletteTypes = "search.paletteTypes"
    case kindCommand = "search.kindCommand"
    case kindPage = "search.kindPage"
    case kindTag = "search.kindTag"
    case kindType = "search.kindType"
    case kindView = "search.kindView"

    // MARK: Files and links
    case noFile = "files.noFile"
    case couldNotShowFile = "files.couldNotShowFile"
    case noLink = "files.noLink"
    case linkCopied = "files.linkCopied"

    // MARK: Changes the Marfa has not taken
    case untitled = "unsent.untitled"
    case openItem = "unsent.openItem"
    case copyText = "unsent.copyText"
    case notSentReason = "unsent.notSentReason"
    case refusedDetail = "unsent.refusedDetail"
    case waitingDetail = "unsent.waitingDetail"

    // MARK: Changing a property and picking a tag
    case searchOrAddTag = "property.searchOrAddTag"
    case showAllTags = "property.showAllTags"
    case noValue = "property.noValue"
    /// An empty property that cannot be changed here.
    case noValueReadOnly = "property.noValueReadOnly"
    /// Under the heading of changes not taken, when they are only values set aside.
    case setAsideDetail = "property.setAsideDetail"
    case copyValue = "property.copyValue"
    /// Why a value is set aside when its page went before its save answered.
    case didNotFinishInTime = "property.didNotFinishInTime"
    /// Why a tag write changed no item, when Marfa gave no reason.
    case tagNotChanged = "property.tagNotChanged"
    case discard = "property.discard"
    case addTime = "property.addTime"
    case removeTime = "property.removeTime"

    // MARK: A window whose Marfa is not open
    case signIn = "closed.signIn"
    case useDifferentMarfa = "closed.useDifferentMarfa"
    case cantReachDetail = "closed.cantReachDetail"
    case noMarfaToOpen = "closed.noMarfaToOpen"

    // MARK: Quick Add
    case quickAdd = "quickAdd.quickAdd"
    case quickAddType = "quickAdd.type"
    case quickAddTag = "quickAdd.tag"
    case quickAddParent = "quickAdd.parent"
    case quickAddCollection = "quickAdd.collection"
    case quickAddProperty = "quickAdd.property"
    case quickAddIn = "quickAdd.in"
    case quickAddTierTip = "quickAdd.tierTip"
    case quickAddAdd = "quickAdd.add"
    case quickAddAddAndOpen = "quickAdd.addAndOpen"
    case quickAddAddText = "quickAdd.addText"
    case quickAddNotAdded = "quickAdd.notAdded"
    case noticeOpen = "quickAdd.noticeOpen"

    // MARK: A new item's page
    case newItemTitle = "newItem.title"
    case newItemText = "newItem.text"
    case newItemNotAdded = "newItem.notAdded"
    case newItemLeaveTitle = "newItem.leaveTitle"
    case newItemLeaveMessage = "newItem.leaveMessage"
    case keepEditing = "newItem.keepEditing"
    case yes = "newItem.yes"
    case no = "newItem.no"

    // MARK: The New menu
    case newMenuRecent = "newMenu.recent"
    case newMenuAllTypes = "newMenu.allTypes"

    // MARK: Adding files
    case alreadyInMarfa = "addFiles.alreadyInMarfa"
    case skipFilesInMarfa = "addFiles.skipFilesInMarfa"
    case copiesUnchecked = "addFiles.copiesUnchecked"
    case fileNotAFile = "addFiles.fileNotAFile"
    case fileUnreadable = "addFiles.fileUnreadable"
    /// Names the Add Files dialog where a quit says what it holds.
    case addFilesWork = "addFiles.work"
    /// Why a quit stops when files being added have not finished in time, and what quitting then leaves.
    case filesStillAdding = "addFiles.filesStillAdding"

    // MARK: Item files
    case notOnThisMacYet = "itemFile.notOnThisMacYet"
    case opensWhenItArrives = "itemFile.opensWhenItArrives"
    case openOriginal = "itemFile.openOriginal"
    case openOriginalFromMainWindow = "itemFile.openOriginalFromMainWindow"
    case originalInBin = "itemFile.originalInBin"
    case originalNotOnThisMac = "itemFile.originalNotOnThisMac"
    case readingFile = "itemFile.readingFile"
    case cantShowFile = "itemFile.cantShowFile"
    case cantShowFileHint = "itemFile.cantShowFileHint"
    case file = "itemFile.file"
    case openWith = "itemFile.openWith"
    case openWithPrompt = "itemFile.openWithPrompt"
    case openWithMessage = "itemFile.openWithMessage"
    /// The submenu of the apps that open a file.
    case openWithMenu = "itemFile.openWithMenu"
    case otherApp = "itemFile.otherApp"
    case saveCopy = "itemFile.saveCopy"
    case print = "itemFile.print"
    case fileNotOnThisMac = "itemFile.fileNotOnThisMac"
    case cantReadFile = "itemFile.cantReadFile"
    case cantSaveCopy = "itemFile.cantSaveCopy"
    case cantPrintFile = "itemFile.cantPrintFile"
    case fileText = "itemFile.fileText"
    case fileShowsWhenRestored = "itemFile.fileShowsWhenRestored"
    case textShowsWhenRestored = "itemFile.textShowsWhenRestored"
    case cantReadText = "itemFile.cantReadText"
    case playbackProblem = "itemFile.playbackProblem"
    case webPicturesNotLoaded = "itemFile.webPicturesNotLoaded"
    case loadPictures = "itemFile.loadPictures"

    // MARK: itemPage
    case size = "itemPage.size"
    case pages = "itemPage.pages"
    case dimensions = "itemPage.dimensions"
    case length = "itemPage.length"
    case transcript = "itemPage.transcript"
    case low = "itemPage.low"
    case medium = "itemPage.medium"
    case high = "itemPage.high"
    case urgent = "itemPage.urgent"
    case showMoreMessages = "itemPage.showMoreMessages"
    case noMessages = "itemPage.noMessages"
    case noMessagesHint = "itemPage.noMessagesHint"
    case cantReadMessages = "itemPage.cantReadMessages"
    case cantReadMessagesHint = "itemPage.cantReadMessagesHint"
    case readingMessages = "itemPage.readingMessages"
    case readingRows = "itemPage.readingRows"
    case noRows = "itemPage.noRows"
    case noRowsHint = "itemPage.noRowsHint"
    case noColumns = "itemPage.noColumns"
    case noColumnsHint = "itemPage.noColumnsHint"
    case cantReadRows = "itemPage.cantReadRows"
    case cantReadRowsHint = "itemPage.cantReadRowsHint"
    case rowsShowWhenRestored = "itemPage.rowsShowWhenRestored"
    case showMoreRows = "itemPage.showMoreRows"

    // MARK: Deleting
    case deleteProgressReading = "delete.progressReading"
    case deleteProgressDeleting = "delete.progressDeleting"
    case deleteProgressWaiting = "delete.progressWaiting"
    /// Names a delete under way where a quit says it did not finish.
    case deleteWorkMoveToBin = "delete.workMoveToBin"
    case deleteWorkPurge = "delete.workPurge"
    case deleteWorkEmptyBin = "delete.workEmptyBin"
    case deleteWorkDeleteView = "delete.workDeleteView"
    case deleteWorkDeleteCollection = "delete.workDeleteCollection"
    /// Why a quit stops when a delete has not finished in time, and what quitting then leaves.
    case outOfTimeMoveToBin = "delete.outOfTimeMoveToBin"
    case outOfTimePurge = "delete.outOfTimePurge"
    case outOfTimeEmptyBin = "delete.outOfTimeEmptyBin"
    case outOfTimeDeleteView = "delete.outOfTimeDeleteView"
    case outOfTimeDeleteCollection = "delete.outOfTimeDeleteCollection"

    // MARK: Confirmations
    case confirmDeleteViewUnnamed = "confirm.deleteViewUnnamed"
    case confirmDeleteCollectionUnnamed = "confirm.deleteCollectionUnnamed"
    case confirmEmptyBin = "confirm.emptyBin"
    case confirmDelete = "confirm.delete"
    case confirmEmptyBinButton = "confirm.emptyBinButton"
    case confirmDeleteViewButton = "confirm.deleteViewButton"
    case confirmDeleteCollectionButton = "confirm.deleteCollectionButton"
    case confirmViewMessage = "confirm.viewMessage"
    case collectionUnreachable = "confirm.collectionUnreachable"
    case collectionNothingElse = "confirm.collectionNothingElse"
    case itemsNothingElse = "confirm.itemsNothingElse"

    // MARK: States
    case emptyBin = "states.emptyBin"
    case emptyFeed = "states.emptyFeed"
    case emptyLibrary = "states.emptyLibrary"
    case emptyElsewhere = "states.emptyElsewhere"
    case linkConnecting = "states.linkConnecting"
    case linkOffline = "states.linkOffline"
    case linkStopped = "states.linkStopped"
    case linkSignInRefused = "states.linkSignInRefused"
    case stateInBin = "states.stateInBin"
    case stateRevoked = "states.stateRevoked"

    // MARK: Changing a property and picking a tag
    case keptChangingTyped = "property.keptChangingTyped"
    case keptChangingChosen = "property.keptChangingChosen"
    case keptChangingSetAside = "property.keptChangingSetAside"
    case changedTypedNone = "property.changedTypedNone"
    case changedChosenNone = "property.changedChosenNone"
    case changedSetAsideNone = "property.changedSetAsideNone"
    case tagDotSegment = "property.tagDotSegment"
    case tagFavorite = "property.tagFavorite"
    case entryNotANumber = "property.entryNotANumber"
    case entryNotWhole = "property.entryNotWhole"
    case entryNotAnAddress = "property.entryNotAnAddress"
    case entryNotAnEmail = "property.entryNotAnEmail"
    case entryUnusable = "property.entryUnusable"

    // MARK: A new item's page
    case newItemNeedsTitle = "newItem.needsTitle"
    case newItemNeedsText = "newItem.needsText"
    case newItemNoTitleField = "newItem.noTitleField"

    // MARK: Lists
    /// The name of a field in the filter editor.
    case filterTag = "lists.filterTag"
    /// The name of the filter that shows attached items and comments in a list that leaves them out.
    case filterParts = "lists.filterParts"
    /// The value of that filter.
    case partsShown = "lists.partsShown"

    // MARK: Commands
    case commandSearchCommands = "commands.searchCommands"
    case commandAsList = "commands.asList"
    case commandAsGallery = "commands.asGallery"
    case commandShowArchivedItems = "commands.showArchivedItems"
    case commandOpen = "commands.open"
    case commandQuickLook = "commands.quickLook"
    case commandMoveToLibrary = "commands.moveToLibrary"
    case commandMoveToFeed = "commands.moveToFeed"
    case commandArchive = "commands.archive"
    case commandUnarchive = "commands.unarchive"
    case commandShowProperties = "commands.showProperties"
    case commandEmptyBin = "commands.emptyBin"
    case commandRenameCollection = "commands.renameCollection"
    case commandDeleteCollection = "commands.deleteCollection"
    case commandAddWebAddress = "commands.addWebAddress"
    case commandCloseItem = "commands.closeItem"
    case commandFind = "commands.find"
    case commandFindNext = "commands.findNext"
    case commandFindPrevious = "commands.findPrevious"

    // MARK: Deleting
    case inBinCantChangeOne = "delete.inBinCantChangeOne"
    case inBinCantChangeMany = "delete.inBinCantChangeMany"

    // MARK: Confirmations
    case itemsUnreachableOne = "confirm.itemsUnreachableOne"
    case itemsUnreachableMany = "confirm.itemsUnreachableMany"

    // MARK: Adding files
    case filesHeldOne = "addFiles.heldOne"
    case filesHeldAll = "addFiles.heldAll"

    /// The words as a string.
    var string: String { String(localized: String.LocalizationValue(rawValue), bundle: .module) }
}

extension Words {
    /// The package's resource bundle, which holds the String Catalog.
    static var catalog: Bundle { .module }

    private static let bundle = LocalizedStringResource.BundleDescription.atURL(Bundle.module.bundleURL)

    /// Words with values in them: the catalog's entry for `key` takes the values of `defaultValue`, in order.
    ///
    /// The default is only what shows where the catalog has no entry, which `formattedKeys` and the tests keep from
    /// happening.
    static func text(_ key: StaticString, _ defaultValue: String.LocalizationValue) -> String {
        String(localized: LocalizedStringResource(key, defaultValue: defaultValue, bundle: bundle))
    }

    /// The catalog keys of the words that take values.
    static let formattedKeys: Set<String> = [
        "addFiles.addedTo",
        "addFiles.failed",
        "addFiles.heldSome",
        "addFiles.notAddedYet",
        "addFiles.notJoined",
        "addFiles.skipped",
        "addFiles.title",
        "addFiles.titleTo",
        "closed.cantReach",
        "closed.opening",
        "confirm.binEmptyAll",
        "confirm.binEmptyShown",
        "confirm.collectionListedMany",
        "confirm.collectionListedOne",
        "confirm.collectionOthers",
        "confirm.collectionUpTo",
        "confirm.deleteCollectionNamed",
        "confirm.deleteShown",
        "confirm.deleteViewNamed",
        "confirm.itemsListedMany",
        "confirm.itemsListedOne",
        "confirm.itemsOthers",
        "confirm.itemsUpTo",
        "confirm.messageBin",
        "confirm.messageBinRefused",
        "confirm.messageEmptyBin",
        "confirm.messagePurge",
        "confirm.messagePurgeRefused",
        "confirm.moveToBin",
        "confirm.otherItems",
        "confirm.purge",
        "confirm.purgeNamed",
        "confirm.refusedPurge",
        "confirm.refusedToBin",
        "confirm.typeCount",
        "delete.couldNotRead",
        "delete.failure",
        "delete.notBinnedUnsaved",
        "delete.progressCount",
        "done.addTag",
        "done.alreadyArchive",
        "done.alreadyBin",
        "done.alreadyFeed",
        "done.alreadyLibrary",
        "done.alreadyUnarchive",
        "done.archive",
        "done.bin",
        "done.feed",
        "done.library",
        "done.purged",
        "done.removeTag",
        "done.restore",
        "done.unarchive",
        "files.added",
        "files.notAdded",
        "home.showAllIn",
        "itemFile.cantOpenFile",
        "itemFile.dayAndTime",
        "itemFile.defaultApp",
        "itemFile.typeAndSize",
        "itemPage.pictureDimensions",
        "lists.cardDue",
        "lists.itemCount",
        "lists.todayWithTime",
        "newItem.cannotSet",
        "newItem.needs",
        "newItem.needsEmail",
        "newItem.needsNumber",
        "newItem.needsWebAddress",
        "newItem.needsWholeNumber",
        "newItem.notAField",
        "newMenu.newType",
        "playback.speed",
        "property.addAsNewTag",
        "property.addingTag",
        "property.changedChosenNow",
        "property.changedSetAsideNow",
        "property.changedTypedNow",
        "property.notAccepted",
        "property.propertyNotSaved",
        "property.propertyOfItem",
        "property.removingTag",
        "property.requiredProperty",
        "property.tagTooLong",
        "property.tagsNotMarked",
        "quickAdd.added",
        "quickAdd.addedWithoutParent",
        "quickAdd.cannotMake",
        "quickAdd.newTag",
        "quickAdd.placeholder",
        "selection.addTagTitle",
        "sheets.bookmarkHeld",
        "sheets.couldNotDeleteView",
        "sheets.fieldNeeded",
        "sheets.required",
        "sheets.savesAs",
        "sheets.typeChanged",
    ]
}
