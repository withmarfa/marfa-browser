import BrowserCore
import BrowserDesign
import Marfa
import SwiftUI

/// What the panel holds of an item: where it is kept, the facts its row and its file give, the properties of its type,
/// the headings of its text, what it links to and its tags, in the order the design draws them.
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
    let openItem: (@MainActor @Sendable (String) -> Void)?
    /// The editor the outline goes to headings in, when it shows this item's text.
    let outline: OutlineTarget
    /// What changes the item's properties and tags, or `nil` where the panel only shows them, as in the Bin.
    let editing: PanelEditing?
    /// Reads the item again after a change made here.
    let reload: @MainActor () async -> Void
    /// Whether the tag picker shows, which Add Tag also sets.
    @Binding var pickerShown: Bool

    var body: some View {
        if let choice = placeChoice {
            PanelPlace(choice) { picked in setTier(picked == .library ? .library : .feed) }
        }
        PanelFacts(Self.pairs(ItemFacts.of(row) + fileFacts))
        if let editing, !editing.properties.setAside.items.isEmpty {
            SetAsideNotices(changes: editing.properties.setAside)
        }
        if let detail {
            properties(detail)
            outlineSection(detail.headings)
            links(detail)
            tags(detail)
        }
    }

    @ViewBuilder private func properties(_ detail: ItemDetail) -> some View {
        let rows = ItemProperties.rows(
            of: types.entry(row.type)?.properties ?? ItemProperties.stored(detail.properties), lineage: lineage,
            values: detail.properties)
        if !rows.isEmpty {
            PropertiesSection(
                itemID: row.id, itemType: row.type, itemName: RowText.name(row), version: detail.version,
                rows: rows, model: editing?.properties, reload: reload)
        }
    }

    /// The headings of the editor that shows this item, as it reads them, each going to its heading and the one in view
    /// marked; until it has read them, or where no editor shows the item, those `read` from the item, only shown.
    @ViewBuilder private func outlineSection(_ read: [MarkdownHeading]) -> some View {
        if let editor = outline.editor(for: row.id), let headings = editor.outline.headings {
            // An empty heading has no words to show, and keeps its place among the editor's headings.
            let shown = headings.indices.filter { !headings[$0].text.allSatisfy(\.isWhitespace) }
            if !shown.isEmpty {
                PanelSection(DesignWords.outline, count: shown.count) {
                    Outline(
                        shown.map { Outline.Heading(level: headings[$0].level, text: headings[$0].text) },
                        current: editor.outline.current.flatMap { shown.firstIndex(of: $0) },
                        onSelect: { editor.goToHeading(at: shown[$0], text: headings[shown[$0]].text) })
                }
            }
        } else if !read.isEmpty {
            PanelSection(DesignWords.outline, count: read.count) {
                Outline(read.map { Outline.Heading(level: $0.level, text: $0.text) })
            }
        }
    }

    @ViewBuilder private func links(_ detail: ItemDetail) -> some View {
        let groups = Self.linkGroups(detail.links, types: types)
        if !groups.isEmpty {
            let isCounted = detail.links.allSatisfy(\.moreIsCounted)
            let count = detail.links.reduce(0) { $0 + $1.items.count + $1.more }
            PanelSection(DesignWords.links, count: isCounted ? count : nil) {
                PanelLinks(groups, onOpen: openItem)
            }
        } else if detail.linksAreUnread {
            PanelSection(DesignWords.links) {
                LoadingSpinner(Text(verbatim: Words.reading.string))
            }
        }
    }

    /// Opens the picker, or `nil` where tags cannot be changed.
    private var addTag: (@MainActor () -> Void)? {
        guard editing != nil else { return nil }
        let picker = $pickerShown
        return { picker.wrappedValue = true }
    }

    @ViewBuilder private func picker(for detail: ItemDetail) -> some View {
        if let editing {
            TagPickerHost(itemID: row.id, editing: editing, have: detail.tags)
        }
    }

    /// Tags are drawn with none too, where they can be added, so the button that opens the picker is there.
    @ViewBuilder private func tags(_ detail: ItemDetail) -> some View {
        if !detail.shownTags.isEmpty || editing != nil {
            let add = addTag
            let shown = detail.shownTags
            PanelSection(DesignWords.tags, onAdd: add, isAddShown: $pickerShown) {
                picker(for: detail)
            } content: {
                Tags(shown)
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
                more: group.more, moreIsCounted: group.moreIsCounted)
        }
    }

    static func label(of kind: LinkKind) -> Text {
        switch kind {
        case .parent: Text(DesignWords.parent)
        case .children: Text(DesignWords.children)
        case .inCollection: Text(DesignWords.inCollection)
        case .contents: Text(DesignWords.contents)
        case .inFolder: Text(DesignWords.inFolder)
        case .inThread: Text(DesignWords.inThread)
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
