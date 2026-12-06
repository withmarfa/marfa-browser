import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI

/// What the panel holds of an item: where it is kept, the facts its row and its file give, the properties of its type,
/// what it links to, its tags and the headings of its text.
///
/// A section is drawn only when something is behind it.
struct ItemPanelContents: View {
    let row: ItemRow
    /// The item's type and the types above it.
    let lineage: [String]
    let types: TypeNames
    /// What reading the item gave, or `nil` while it is being read or cannot be.
    let detail: ItemDetail?
    let fileFacts: [ItemFact]
    let setTier: (Tier) -> Void
    /// Opens a linked item, or `nil` where this page cannot.
    let openItem: ((String) -> Void)?

    var body: some View {
        if let choice = placeChoice {
            PanelPlace(choice) { picked in setTier(picked == .library ? .library : .feed) }
        }
        PanelFacts(Self.pairs(ItemFacts.of(row) + fileFacts))
        let properties = Self.properties(lineage: lineage, detail: detail)
        if !properties.isEmpty {
            PanelSection(DesignWords.properties, count: properties.count) { PanelFacts(Self.pairs(properties)) }
        }
        if let detail {
            let groups = Self.linkGroups(detail.links, types: types)
            if !groups.isEmpty {
                PanelSection(DesignWords.links, count: detail.links.reduce(0) { $0 + $1.items.count + $1.more }) {
                    PanelLinks(groups, onOpen: openItem.map { open in { id in open(id) } })
                }
            }
            if !detail.shownTags.isEmpty {
                PanelSection(DesignWords.tags) { Tags(detail.shownTags) }
            }
            if !detail.headings.isEmpty {
                PanelSection(DesignWords.outline) { Outline(detail.headings) }
            }
        }
    }

    private var placeChoice: PanelPlaceChoice? {
        switch row.tier {
        case .library: .library
        case .feed: .feed
        default: nil
        }
    }

    /// The facts of the type's own properties, once the item has been read.
    static func properties(lineage: [String], detail: ItemDetail?) -> [ItemFact] {
        guard let detail else { return [] }
        return ItemProperties.facts(for: lineage, properties: detail.properties)
    }

    static func pairs(_ facts: [ItemFact]) -> [(label: Text, value: Text)] {
        facts.map { fact in
            guard let note = fact.note else { return (Text(verbatim: fact.label), Text(verbatim: fact.value)) }
            var value = AttributedString(fact.value)
            var quiet = AttributedString(" \(note)")
            quiet.foregroundColor = DesignColor.textSecondary
            value.append(quiet)
            return (Text(verbatim: fact.label), Text(value))
        }
    }

    static func linkGroups(_ groups: [LinkGroup], types: TypeNames) -> [PanelLinkGroup] {
        groups.map { group in
            PanelLinkGroup(
                id: String(describing: group.kind), label: label(of: group.kind),
                links: group.items.map { item in
                    PanelLink(
                        id: item.id, name: RowText.name(title: item.title), icon: types.entry(item.type)?.icon,
                        family: ItemTypeLook(type: item.type, in: types).family)
                },
                more: group.more)
        }
    }

    static func label(of kind: LinkKind) -> Text {
        switch kind {
        case .inCollection: Text(DesignWords.inCollection)
        case .inFolder: Text(DesignWords.inFolder)
        case .attachedTo: Text(DesignWords.attachedTo)
        case .attachments: Text(DesignWords.attachments)
        case .references: Text(DesignWords.references)
        case .referencedBy: Text(DesignWords.referencedBy)
        case .about: Text(DesignWords.about)
        case .subjectOf: Text(DesignWords.subjectOf)
        case .excerpts: Text(DesignWords.excerpts)
        }
    }
}

extension RowText {
    /// A linked item's name, or `Untitled` when it has none.
    static func name(title: String?) -> String {
        guard let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return String(localized: "Untitled", bundle: .module)
        }
        return title
    }
}
