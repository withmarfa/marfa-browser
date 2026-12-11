import Foundation

/// The words the editor shows, in one place so the String Catalog and the copy stay in step.
///
/// Each case is a key in the package's `Localizable.xcstrings`, which holds the words themselves. Words with a name, a
/// path or a count in them are the functions in the extension below.
enum Words: String, CaseIterable, Sendable {
    case formatBody = "format.body"
    case formatTitle = "format.title"
    case formatHeading = "format.heading"
    case formatSubheading = "format.subheading"
    case formatBold = "format.bold"
    case formatItalic = "format.italic"
    case formatStrikethrough = "format.strikethrough"
    case formatHighlight = "format.highlight"
    case formatCode = "format.code"
    case formatLink = "format.link"
    case formatBulletList = "format.bulletList"
    case formatOrderedList = "format.orderedList"
    case formatChecklist = "format.checklist"
    case formatQuote = "format.quote"
    case formatCodeBlock = "format.codeBlock"
    case formatTable = "format.table"
    case fieldTitle = "field.title"
    case fieldText = "field.text"
    case titlePlaceholder = "placeholder.title"
    case untitled = "item.untitled"
    case actionOK = "action.ok"
    case actionCancel = "action.cancel"
    case actionClose = "action.close"
    case actionCopyText = "action.copyText"
    case actionShowInFinder = "action.showInFinder"
    case actionTryAgain = "action.tryAgain"
    case actionOpenTheCopy = "action.openTheCopy"
    case actionShowItemText = "action.showItemText"
    case actionAddLink = "action.addLink"
    case barHide = "bar.hide"
    case barShow = "bar.show"
    case barParagraphStyle = "bar.paragraphStyle"
    case linkAddress = "link.address"
    case linkNotAnAddress = "link.notAnAddress"
    case emptyNotHereTitle = "empty.notHereTitle"
    case emptyNotHereDetail = "empty.notHereDetail"
    case emptyCantOpenTitle = "empty.cantOpenTitle"
    case emptyNotFoundTitle = "empty.notFoundTitle"
    case emptyNotFoundDetail = "empty.notFoundDetail"
    case emptyInBinTitle = "empty.inBinTitle"
    case emptyInBinDetail = "empty.inBinDetail"
    case chooseTitle = "choose.title"
    case chooseMessage = "choose.message"
    case closeTitle = "close.title"
    case closeMessage = "close.message"
    case adviceConnector = "advice.connector"
    case reportNotSaved = "report.notSaved"
    case reportSaved = "report.saved"
    case reportFinishedAfterClose = "report.finishedAfterClose"
    case reasonDidNotFinish = "reason.didNotFinish"
    case reasonNoChange = "reason.noChange"
    case reasonPageLost = "reason.pageLost"
    case reasonPageProblem = "reason.pageProblem"
    case reasonPageStopped = "reason.pageStopped"
    case reasonReachedLate = "reason.reachedLate"
    case noticeNotSaved = "notice.notSaved"
    case noticeFoldedText = "notice.foldedText"
    case noticeClosedBeforeSaving = "notice.closedBeforeSaving"
    case noticeHeldForCopy = "notice.heldForCopy"
    case noticeDeleted = "notice.deleted"
    case noticeNoTitleField = "notice.noTitleField"
    case noticeInBinUnsaved = "notice.inBinUnsaved"
    case noticeKeptAsCopy = "notice.keptAsCopy"
    case noticeKeptAsCopyText = "notice.keptAsCopyText"
    case noticeKeptAsCopyTitle = "notice.keptAsCopyTitle"
    case noticeChangedElsewhere = "notice.changedElsewhere"
    case noticeInBin = "notice.inBin"
    case noticeItemDeleted = "notice.itemDeleted"
    case picturesNotAPicture = "pictures.notAPicture"
    case picturesNotTaken = "pictures.notTaken"
    case picturesTooLarge = "pictures.tooLarge"
    case picturesCodeBlock = "pictures.codeBlock"
    case picturesSource = "pictures.source"
    case picturesHeldForCopy = "pictures.heldForCopy"
    case picturesInBin = "pictures.inBin"
    case picturesDeleted = "pictures.deleted"
    case picturesNotOpen = "pictures.notOpen"
    case picture = "pictures.defaultName"

    /// The words as a string.
    var string: String { String(localized: String.LocalizationValue(rawValue), bundle: .module) }
}

extension Words {
    /// The package's resource bundle, which holds the String Catalog.
    static var catalog: Bundle { .module }

    private static let bundle = LocalizedStringResource.BundleDescription.atURL(Bundle.module.bundleURL)

    /// The catalog keys of the words below.
    static let formattedKeys: Set<String> = [
        "field.inItem", "link.noItem", "report.notSavedIn", "report.savedIn", "reason.couldNotKeep",
        "notice.staysText", "notice.staysTitle", "notice.staysTextInFile", "notice.staysTitleInFile",
        "notice.keptAsCopyTextInFile", "notice.keptAsCopyTitleInFile", "notice.inBinTextInFile",
        "notice.inBinTitleInFile", "notice.copyOfText", "notice.copyOfTitle", "notice.noFile", "pictures.notPlaced",
        "pictures.closedFirst",
    ]

    /// "Title in “Tram 28”", the name a field registers with the quit's list of unsaved text.
    static func fieldInItem(_ field: String, item: String) -> String {
        String(
            localized: LocalizedStringResource(
                "field.inItem", defaultValue: "\(field) in “\(item)”", bundle: bundle))
    }

    /// "No item is called “Tram 28”.", under a link that names no item.
    static func noItemCalled(_ name: String) -> String {
        String(
            localized: LocalizedStringResource(
                "link.noItem", defaultValue: "No item is called “\(name)”.", bundle: bundle))
    }

    /// "Some Text in “Tram 28” Isn’t Saved", the title of a report about one item.
    static func reportNotSaved(item: String) -> String {
        String(
            localized: LocalizedStringResource(
                "report.notSavedIn", defaultValue: "Some Text in “\(item)” Isn’t Saved", bundle: bundle))
    }

    /// "The Text in “Tram 28” Is Saved", the title of a report once a late save kept the text.
    static func reportSaved(item: String) -> String {
        String(
            localized: LocalizedStringResource(
                "report.savedIn", defaultValue: "The Text in “\(item)” Is Saved", bundle: bundle))
    }

    /// "The text couldn’t be kept: disk full", where `error` is the error's own words.
    static func couldNotKeep(_ error: String) -> String {
        String(
            localized: LocalizedStringResource(
                "reason.couldNotKeep", defaultValue: "The text couldn’t be kept: \(error)", bundle: bundle))
    }

    /// `why` and then that the text stays in the editor, for the title or for the text.
    static func stays(_ why: String, isTitle: Bool) -> String {
        isTitle
            ? String(
                localized: LocalizedStringResource(
                    "notice.staysTitle", defaultValue: "\(why) Your title stays here.", bundle: bundle))
            : String(
                localized: LocalizedStringResource(
                    "notice.staysText", defaultValue: "\(why) Your text stays here.", bundle: bundle))
    }

    /// `why`, that the text stays in the editor, and the file that holds a copy.
    static func stays(_ why: String, isTitle: Bool, file: String) -> String {
        isTitle
            ? String(
                localized: LocalizedStringResource(
                    "notice.staysTitleInFile",
                    defaultValue: "\(why) Your title stays here. A copy of your title is in \(file).", bundle: bundle))
            : String(
                localized: LocalizedStringResource(
                    "notice.staysTextInFile",
                    defaultValue: "\(why) Your text stays here. A copy of your text is in \(file).", bundle: bundle))
    }

    /// What the Marfa did with a copy of the person's text, and what is not saved since, for the title or the text.
    static func keptAsCopy(isTitle: Bool) -> String {
        (isTitle ? Words.noticeKeptAsCopyTitle : Words.noticeKeptAsCopyText).string
    }

    /// The same, and the file that holds a copy.
    static func keptAsCopy(isTitle: Bool, file: String) -> String {
        isTitle
            ? String(
                localized: LocalizedStringResource(
                    "notice.keptAsCopyTitleInFile",
                    defaultValue:
                        "The Marfa kept its own text for this item, and saved yours as a copy. The title you typed since isn’t saved to this item. Open the copy to go on, or show the item’s text. A copy of your title is in \(file).",
                    bundle: bundle))
            : String(
                localized: LocalizedStringResource(
                    "notice.keptAsCopyTextInFile",
                    defaultValue:
                        "The Marfa kept its own text for this item, and saved yours as a copy. The text you typed since isn’t saved to this item. Open the copy to go on, or show the item’s text. A copy of your text is in \(file).",
                    bundle: bundle))
    }

    /// That the item is in the Bin and the text is kept in the file until it is restored, for the title or the text.
    static func inBin(isTitle: Bool, file: String) -> String {
        isTitle
            ? String(
                localized: LocalizedStringResource(
                    "notice.inBinTitleInFile",
                    defaultValue:
                        "This item is in the Bin. What you type here is saved to it when it’s restored. Until then, a copy of your title is in \(file).",
                    bundle: bundle))
            : String(
                localized: LocalizedStringResource(
                    "notice.inBinTextInFile",
                    defaultValue:
                        "This item is in the Bin. What you type here is saved to it when it’s restored. Until then, a copy of your text is in \(file).",
                    bundle: bundle))
    }

    /// `reason`, a whole sentence, and where a copy of the title or the text is.
    static func copyOf(isTitle: Bool, reason: String, file: String) -> String {
        isTitle
            ? String(
                localized: LocalizedStringResource(
                    "notice.copyOfTitle", defaultValue: "\(reason) A copy of your title is in \(file).", bundle: bundle)
            )
            : String(
                localized: LocalizedStringResource(
                    "notice.copyOfText", defaultValue: "\(reason) A copy of your text is in \(file).", bundle: bundle))
    }

    /// `reason`, a whole sentence, and that the text could not be written to a file.
    static func notWritten(_ reason: String) -> String {
        String(
            localized: LocalizedStringResource(
                "notice.noFile", defaultValue: "\(reason) It couldn’t be written to a file.", bundle: bundle))
    }

    /// That `count` pictures are in the item's attachments but the editor could not put them in the text.
    static func picturesNotPlaced(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "pictures.notPlaced",
                defaultValue:
                    "The pictures are in the item’s attachments, but the editor couldn’t put \(count) in the text.",
                bundle: bundle))
    }

    /// That `count` pictures are in the item's attachments but the item closed before they went in the text.
    static func picturesClosedFirst(_ count: Int) -> String {
        String(
            localized: LocalizedStringResource(
                "pictures.closedFirst",
                defaultValue:
                    "The pictures are in the item’s attachments, but the item closed before \(count) went in the text.",
                bundle: bundle))
    }
}
