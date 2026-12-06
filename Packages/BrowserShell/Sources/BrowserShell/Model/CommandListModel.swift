import BrowserCore
import Foundation

/// One line of the command list: a command to run or a place to go to.
struct CommandListEntry: Identifiable, Hashable {
    enum Kind: Hashable {
        case command(BrowserCommand)
        case place(Place)
    }

    var kind: Kind
    var title: String
    /// What the entry is, in a few words, shown beside the title.
    var group: String
    var shortcut: CommandShortcut?
    var isEnabled = true

    var id: String {
        switch kind {
        case .command(let command): "command:\(command.id)"
        case .place(let place): "place:\(place)"
        }
    }
}

/// What the command list offers and how it narrows by what the person types.
///
/// The list is separate from search: it runs commands and goes to places, and never reads an item's words.
struct CommandListModel {
    var commands: [CommandListEntry]
    var places: [CommandListEntry]

    /// Builds the list from the catalog, the places the Marfa offers and what can run now.
    init(
        catalog: CommandCatalog, types: [TypeEntry], views: [NamedItem], tags: [TagUse],
        isEnabled: (BrowserCommand) -> Bool, shortcut: (BrowserCommand) -> CommandShortcut?
    ) {
        commands = catalog.commands.filter { $0.id != BrowserCommand.settings.id }.map { command in
            CommandListEntry(
                kind: .command(command), title: command.title, group: Words.commandGroup,
                shortcut: shortcut(command), isEnabled: isEnabled(command))
        }
        var places: [CommandListEntry] = [
            .init(kind: .place(.home), title: Words.home, group: Words.placeGroup),
            .init(kind: .place(.allItems), title: Words.allItems, group: Words.placeGroup),
            .init(kind: .place(.library), title: Words.library, group: Words.placeGroup),
            .init(kind: .place(.feed), title: Words.feed, group: Words.placeGroup),
            .init(kind: .place(.bin), title: Words.bin, group: Words.placeGroup),
        ]
        places += types.map {
            .init(kind: .place(.type($0.id)), title: $0.plural, group: Words.typeGroup)
        }
        places += views.map { .init(kind: .place(.view($0.id)), title: $0.title, group: Words.viewGroup) }
        places += tags.map { .init(kind: .place(.tag($0.name)), title: $0.name, group: Words.tagGroup) }
        self.places = places
    }

    /// The entries that match `text`, the best first.
    ///
    /// With no text, every command and then the main places.
    func entries(matching text: String) -> [CommandListEntry] {
        let needle = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard !needle.isEmpty else {
            return commands.filter(\.isEnabled) + places.prefix(5)
        }
        let scored = (commands + places).compactMap { entry -> (CommandListEntry, Int)? in
            Self.score(entry.title.lowercased(), needle).map { (entry, $0) }
        }
        return scored.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
            if lhs.0.isEnabled != rhs.0.isEnabled { return lhs.0.isEnabled }
            return lhs.0.title.localizedStandardCompare(rhs.0.title) == .orderedAscending
        }.map(\.0)
    }

    /// How well a title matches: lower is better, `nil` is no match.
    ///
    /// A title that starts with the words ranks first, then one with a word that starts with them, then one that
    /// holds them in order.
    static func score(_ title: String, _ needle: String) -> Int? {
        if title.hasPrefix(needle) { return 0 }
        if title.split(separator: " ").contains(where: { $0.hasPrefix(needle) }) { return 1 }
        if title.contains(needle) { return 2 }
        var rest = title[...]
        for character in needle {
            guard let found = rest.firstIndex(of: character) else { return nil }
            rest = rest[rest.index(after: found)...]
        }
        return 3
    }
}
