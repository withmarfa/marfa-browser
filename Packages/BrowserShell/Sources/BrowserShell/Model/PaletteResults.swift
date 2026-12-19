import BrowserCore
import BrowserDesign
import Foundation
import Marfa

/// One row of the palette.
enum PaletteEntry: Identifiable, Hashable {
    /// An item the search found or that was opened recently, drawn as a result of two lines.
    case result(FoundItem)
    /// An item named by its title alone, drawn as a command is: a recently opened item or a title match in the
    /// commands mode.
    case namedItem(ItemRow)
    case command(BrowserCommand)
    case place(Place, title: String)
    /// Adds the item to the favourites or takes it out, which no menu command does.
    case favourite(itemID: String, isOn: Bool)

    var id: String {
        switch self {
        case .result(let found): "item:\(found.id)"
        case .namedItem(let row): "item:\(row.id)"
        case .command(let command): "command:\(command.id)"
        case .place(let place, _): "place:\(place)"
        case .favourite(let id, _): "favourite:\(id)"
        }
    }

    /// The item the row stands for, which Return and ⌘↩ open and Actions acts on.
    var itemID: String? {
        switch self {
        case .result(let found): found.id
        case .namedItem(let row): row.id
        default: nil
        }
    }
}

/// A group of the palette's rows under one heading.
struct PaletteSection: Identifiable, Hashable {
    var id: String
    var heading: String
    var entries: [PaletteEntry]
}

/// What the palette works out from what is typed, with no state of its own.
enum PaletteResults {
    /// The words of `text`: its stretches between spaces.
    static func words(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    /// Whether `title` holds every one of `words`, ignoring case and accents.
    static func titleHolds(_ title: String?, _ words: [String]) -> Bool {
        guard let title, !words.isEmpty else { return false }
        return words.allSatisfy { title.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    /// Splits one page of hits into those whose title holds the words and the rest.
    ///
    /// Among the titles, one equal to the words comes first, then those that start with them, then the rest, each in
    /// Marfa's order.
    static func group(_ hits: [FoundItem], by words: [String]) -> (titles: [FoundItem], text: [FoundItem]) {
        let typed = fold(words.joined(separator: " "))
        var exact: [FoundItem] = []
        var starting: [FoundItem] = []
        var other: [FoundItem] = []
        var text: [FoundItem] = []
        for hit in hits {
            guard let title = hit.row.title, titleHolds(title, words) else {
                text.append(hit)
                continue
            }
            let folded = fold(Self.words(title).joined(separator: " "))
            if folded == typed {
                exact.append(hit)
            } else if folded.hasPrefix(typed) {
                starting.append(hit)
            } else {
                other.append(hit)
            }
        }
        return (exact + starting + other, text)
    }

    /// `text` in runs, each place one of `words` stands marked, ignoring case and accents.
    static func marked(_ text: String, _ words: [String]) -> [MarkedRun] {
        var matches: [Range<String.Index>] = []
        for word in words where !word.isEmpty {
            var start = text.startIndex
            while start < text.endIndex,
                let found = text.range(
                    of: word, options: [.caseInsensitive, .diacriticInsensitive], range: start..<text.endIndex)
            {
                matches.append(found)
                start = found.upperBound
            }
        }
        matches.sort { $0.lowerBound < $1.lowerBound }
        var runs: [MarkedRun] = []
        var cursor = text.startIndex
        for match in matches {
            let lower = max(match.lowerBound, cursor)
            guard lower < match.upperBound else { continue }
            if cursor < lower { runs.append(MarkedRun(String(text[cursor..<lower]), isMatch: false)) }
            runs.append(MarkedRun(String(text[lower..<match.upperBound]), isMatch: true))
            cursor = match.upperBound
        }
        if cursor < text.endIndex { runs.append(MarkedRun(String(text[cursor...]), isMatch: false)) }
        return Self.joined(runs)
    }

    /// An excerpt Marfa gave, in the design's runs.
    static func runs(of excerpt: SearchExcerpt) -> [MarkedRun] {
        excerpt.runs.map { MarkedRun($0.text, isMatch: $0.isMatch) }
    }

    /// Whether `excerpt` says more than `title`: Marfa gives the title itself as the excerpt when the match is there.
    ///
    /// Case, accents, spaces and the ellipses round an excerpt are not counted.
    static func excerpt(_ excerpt: SearchExcerpt, saysMoreThan title: String?) -> Bool {
        let text = plain(excerpt.runs.map(\.text).joined())
        guard !text.isEmpty else { return false }
        guard let title else { return true }
        return !plain(title).contains(text)
    }

    private static func plain(_ text: String) -> String {
        fold(text)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: "…."))
            .trimmingCharacters(in: .whitespaces)
    }

    private static func joined(_ runs: [MarkedRun]) -> [MarkedRun] {
        runs.reduce(into: []) { joined, run in
            if let last = joined.last, last.isMatch == run.isMatch {
                joined[joined.count - 1].text += run.text
            } else {
                joined.append(run)
            }
        }
    }

    /// The candidates whose title matches `text`, the best first.
    ///
    /// A title equal to it comes first, then one that starts with it, then one with a word that starts with it, then one
    /// that holds it. A title that holds only its letters, scattered, does not match. A command that can run comes
    /// before one that cannot, and otherwise the order given stays.
    static func narrow<Candidate>(
        _ candidates: [Candidate], to text: String, title: (Candidate) -> String, isEnabled: (Candidate) -> Bool
    ) -> [Candidate] {
        let needle = fold(text.trimmingCharacters(in: .whitespaces))
        guard !needle.isEmpty else { return candidates }
        let scored = candidates.enumerated().compactMap { index, candidate -> (Candidate, Int, Int, Bool)? in
            score(fold(title(candidate)), needle).map { (candidate, $0, index, isEnabled(candidate)) }
        }
        return scored.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
            if lhs.3 != rhs.3 { return lhs.3 }
            return lhs.2 < rhs.2
        }.map(\.0)
    }

    /// Whether one of the words of `title` starts with `text`, ignoring case and accents, or `text` is empty.
    ///
    /// The Actions panel narrows its few actions this way.
    static func wordStarts(_ title: String, with text: String) -> Bool {
        let needle = fold(text.trimmingCharacters(in: .whitespaces))
        guard !needle.isEmpty else { return true }
        let folded = fold(title)
        return folded.hasPrefix(needle) || folded.split(separator: " ").contains { $0.hasPrefix(needle) }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// How well a title matches: lower is better, `nil` is no match.
    static func score(_ title: String, _ needle: String) -> Int? {
        if title == needle { return 0 }
        if title.hasPrefix(needle) { return 1 }
        if title.split(separator: " ").contains(where: { $0.hasPrefix(needle) }) { return 2 }
        if title.contains(needle) { return 3 }
        return nil
    }

    /// The groups narrowed to `text`, each under its own heading, the group with the best match first.
    ///
    /// Each group keeps the order ``narrow(_:to:title:isEnabled:)`` gives it, and a group with no match is left out.
    /// `found`, the items Marfa's search found by their titles, is kept as it is and ranks by its first title, or as a
    /// title that holds the words where that title holds them apart. Groups that match as well keep the order given.
    static func sections(
        _ groups: [PaletteSection], found: PaletteSection, to text: String, title: (PaletteEntry) -> String,
        isEnabled: (PaletteEntry) -> Bool
    ) -> [PaletteSection] {
        let needle = fold(text.trimmingCharacters(in: .whitespaces))
        let held = 3
        var ranked = groups.compactMap { group -> (PaletteSection, Int)? in
            let entries = narrow(group.entries, to: text, title: title, isEnabled: isEnabled)
            guard let first = entries.first else { return nil }
            return (
                PaletteSection(id: group.id, heading: group.heading, entries: entries),
                score(fold(title(first)), needle) ?? held
            )
        }
        if let first = found.entries.first {
            ranked.append((found, score(fold(title(first)), needle) ?? held))
        }
        return ranked.enumerated().sorted { lhs, rhs in
            lhs.element.1 != rhs.element.1 ? lhs.element.1 < rhs.element.1 : lhs.offset < rhs.offset
        }.map(\.element.0)
    }
}

/// The commands the palette offers, in its groups.
enum PaletteCommands {
    /// The open item's own commands, in the order the design lists them, before any other.
    ///
    /// Add to Collection, Add Link and Show Versions are drawn on the design but not built yet, so they are not here.
    static func itemCommands(tier: Tier?, isArchived: Bool) -> [BrowserCommand] {
        [
            .copyLink, tier == .feed ? .keepInLibrary : .moveToFeed, .addTag, .openInNewWindow, .changeType,
            isArchived ? .unarchive : .archive, .moveToBin,
        ]
    }

    /// The commands of the Go group, in the order given.
    static let go: [BrowserCommand] = [.goHome, .goAllItems, .goLibrary, .goFeed, .goBin, .goViews, .goCollections]

    /// The commands of the Add group, in the order given.
    static let add: [BrowserCommand] = [.newItem, .quickAdd, .addFiles, .newCollection, .newView, .addWebAddress]

    /// Commands the palette never lists: the ones that open or switch the palette itself, and the Settings window's.
    static let unlisted: Set<String> = [
        BrowserCommand.searchItems.id, BrowserCommand.searchCommands.id, BrowserCommand.settings.id,
    ]

    /// The design's symbol, role and words for a command, where the design draws it.
    static func design(of command: BrowserCommand) -> Command? {
        switch command.id {
        case BrowserCommand.openItem.id: .open
        case BrowserCommand.openInNewWindow.id: .openInNewWindow
        case BrowserCommand.copyLink.id: .copyLink
        case BrowserCommand.keepInLibrary.id: .moveToLibrary
        case BrowserCommand.moveToFeed.id: .moveToFeed
        case BrowserCommand.addTag.id: .addTag
        case BrowserCommand.changeType.id: .changeType
        case BrowserCommand.archive.id: .archive
        case BrowserCommand.unarchive.id: .unarchive
        case BrowserCommand.moveToBin.id: .moveToBin
        case BrowserCommand.restore.id: .restore
        case BrowserCommand.emptyBin.id: .emptyBin
        case BrowserCommand.newItem.id: .newItem
        case BrowserCommand.quickAdd.id: .quickAdd
        case BrowserCommand.addFiles.id: .addFiles
        case BrowserCommand.newCollection.id: .newCollection
        case BrowserCommand.renameCollection.id: .rename
        case BrowserCommand.deleteCollection.id: .delete
        case BrowserCommand.newView.id: .newView
        case BrowserCommand.saveAsView.id: .saveAsView
        case BrowserCommand.deleteView.id: .deleteView
        case BrowserCommand.goHome.id: .home
        case BrowserCommand.goAllItems.id: .items
        case BrowserCommand.goBin.id: .bin
        case BrowserCommand.goViews.id: .views
        case BrowserCommand.goCollections.id: .collections
        default: nil
        }
    }

    /// The symbol a command's row leads with.
    static func symbol(of command: BrowserCommand) -> Symbol {
        knownSymbol(of: command) ?? .command
    }

    /// The symbol the design gives a command, or `nil` for one it gives none.
    static func knownSymbol(of command: BrowserCommand) -> Symbol? {
        if let design = design(of: command) { return design.symbol }
        switch command.id {
        case BrowserCommand.goLibrary.id: return .library
        case BrowserCommand.goFeed.id: return .feed
        case BrowserCommand.addWebAddress.id: return .globe
        case BrowserCommand.quickLook.id: return .quickLook
        case BrowserCommand.openWith.id: return .openWith
        case BrowserCommand.saveCopy.id: return .saveCopy
        case BrowserCommand.print.id: return .print
        case BrowserCommand.showAsList.id: return .list
        case BrowserCommand.showAsGallery.id: return .gallery
        case BrowserCommand.toggleArchived.id: return .archive
        case BrowserCommand.toggleInfo.id: return .info
        case BrowserCommand.back.id: return .back
        case BrowserCommand.forward.id: return .forward
        case BrowserCommand.closeItem.id: return .close
        case BrowserCommand.searchItems.id: return .search
        case BrowserCommand.searchCommands.id: return .command
        case BrowserCommand.find.id: return .search
        case BrowserCommand.findNext.id: return .chevronDown
        case BrowserCommand.findPrevious.id: return .chevronUp
        default: return nil
        }
    }

    /// Whether a command's row takes the destructive role.
    ///
    /// Going to the Bin is not destructive; moving to it is.
    static func isDestructive(_ command: BrowserCommand) -> Bool {
        command.id != BrowserCommand.goBin.id && (design(of: command)?.isDestructive ?? false)
    }
}

extension CommandShortcut {
    /// The shortcut as the design's parts draw it.
    var keys: ShortcutKeys {
        var modifiers: ShortcutKeys.Modifiers = []
        if self.modifiers.contains(.command) { modifiers.insert(.command) }
        if self.modifiers.contains(.shift) { modifiers.insert(.shift) }
        if self.modifiers.contains(.option) { modifiers.insert(.option) }
        if self.modifiers.contains(.control) { modifiers.insert(.control) }
        return ShortcutKeys(key, modifiers)
    }
}
