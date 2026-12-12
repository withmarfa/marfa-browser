import SwiftUI

/// Where a new item lands, as the quiet line under its title: its tier, its collections and Add Tag.
///
/// Each is a quiet control in the secondary grey, 6 apart: the tier opens its menu; the collections, or Add to
/// Collection with none, open the ``CollectionPicker`` in a popover; Add Tag opens the tag picker in a popover. Several
/// collections are joined in one control and cut with an ellipsis.
public struct NewItemPlace<TierMenu: View, Collections: View, TagPicking: View>: View {
    private let tier: Text
    private let tierSymbol: Symbol
    private let tierMenu: TierMenu
    private let collections: Text
    private let hasCollections: Bool
    private let collectionsShown: Binding<Bool>
    private let collectionPicker: Collections
    private let addTag: Text
    private let tagPickerShown: Binding<Bool>
    private let tagPicker: TagPicking

    /// Creates the line.
    ///
    /// - Parameters:
    ///   - tier: Library or Feed.
    ///   - tierSymbol: The tier's symbol.
    ///   - tierMenu: The tiers to choose from.
    ///   - collections: The collections' names, joined, or Add to Collection.
    ///   - hasCollections: Whether any collection is chosen, which shows the control's menu mark.
    ///   - collectionsShown: Whether the collection picker shows.
    ///   - collectionPicker: The ``CollectionPicker``.
    ///   - addTag: Add Tag.
    ///   - tagPickerShown: Whether the tag picker shows.
    ///   - tagPicker: The ``TagPicker``.
    public init(
        tier: Text, tierSymbol: Symbol, @ViewBuilder tierMenu: () -> TierMenu, collections: Text,
        hasCollections: Bool, collectionsShown: Binding<Bool>, @ViewBuilder collectionPicker: () -> Collections,
        addTag: Text, tagPickerShown: Binding<Bool>, @ViewBuilder tagPicker: () -> TagPicking
    ) {
        self.tier = tier
        self.tierSymbol = tierSymbol
        self.tierMenu = tierMenu()
        self.collections = collections
        self.hasCollections = hasCollections
        self.collectionsShown = collectionsShown
        self.collectionPicker = collectionPicker()
        self.addTag = addTag
        self.tagPickerShown = tagPickerShown
        self.tagPicker = tagPicker()
    }

    public var body: some View {
        HStack(spacing: Spacing.step6) {
            Menu {
                tierMenu.menuItemIcons()
            } label: {
                QuietPlace(icon: SymbolIcon(tierSymbol, size: IconSize.smallButton), words: tier, menu: true)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .menuName(tier)
            Button {
                collectionsShown.wrappedValue.toggle()
            } label: {
                QuietPlace(
                    icon: MarfaIconImage(CollectionPicker<[NamedChoice]>.icon, size: IconSize.glyph)
                        .foregroundStyle(TypeFamily.sky.color),
                    words: collections, menu: hasCollections, isOn: collectionsShown.wrappedValue)
            }
            .buttonStyle(.plain)
            .popover(isPresented: collectionsShown, arrowEdge: .bottom) { collectionPicker }
            Button {
                tagPickerShown.wrappedValue.toggle()
            } label: {
                QuietPlace(
                    icon: SymbolIcon(.tag, size: IconSize.smallButton), words: addTag, menu: false,
                    isOn: tagPickerShown.wrappedValue)
            }
            .buttonStyle(.plain)
            .popover(isPresented: tagPickerShown, arrowEdge: .bottom) { tagPicker }
        }
        .textStyle(.callout)
    }
}

/// One quiet control in ``NewItemPlace``: an icon, its words, and a menu mark where it opens a menu.
private struct QuietPlace<Icon: View>: View {
    let icon: Icon
    let words: Text
    let menu: Bool
    var isOn = false
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: Spacing.step4) {
            icon
            words.lineLimit(1).truncationMode(.tail)
            if menu {
                SymbolIcon(.chevronDown, size: IconSize.tokenRemove)
            }
        }
        .foregroundStyle(isOn ? DesignColor.text : DesignColor.textSecondary)
        .padding(.horizontal, Spacing.step6)
        .scaledFrame(height: PartSize.smallControl)
        .background(
            isOn ? DesignColor.current : isHovered ? DesignColor.hover : .clear,
            in: .rect(cornerRadius: Radius.input)
        )
        .contentShape(.rect(cornerRadius: Radius.input))
        .onHover { isHovered = $0 }
    }
}

/// A collection to choose, by name.
public struct NamedChoice: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// The collections a new item joins: a search field over them, each with a tick when chosen, and New Collection at the
/// foot.
///
/// It holds no collections of its own and is drawn in a popover, which stays open while the person chooses.
public struct CollectionPicker<Rows: RandomAccessCollection>: View where Rows.Element == NamedChoice {
    static var icon: String { "lucide:layers" }

    private let placeholder: Text
    private let query: Binding<String>
    private let rows: Rows
    private let chosen: Set<String>
    private let newCollection: Text
    private let onToggle: @MainActor (NamedChoice) -> Void
    private let onNew: @MainActor () -> Void

    /// Creates the picker.
    ///
    /// - Parameters:
    ///   - placeholder: Search.
    ///   - query: The words typed, which the caller narrows the rows by.
    ///   - rows: The collections, by name.
    ///   - chosen: The IDs of the collections chosen.
    ///   - newCollection: New Collection….
    ///   - onToggle: Chooses a collection, or takes it off.
    ///   - onNew: Makes a new collection.
    public init(
        placeholder: Text, query: Binding<String>, rows: Rows, chosen: Set<String>, newCollection: Text,
        onToggle: @escaping @MainActor (NamedChoice) -> Void, onNew: @escaping @MainActor () -> Void
    ) {
        self.placeholder = placeholder
        self.query = query
        self.rows = rows
        self.chosen = chosen
        self.newCollection = newCollection
        self.onToggle = onToggle
        self.onNew = onNew
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step6) {
            TextField(text: query) { placeholder }
                .textFieldStyle(.roundedBorder)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        Button {
                            onToggle(row)
                        } label: {
                            line(
                                icon: CollectionPicker.icon, words: Text(verbatim: row.name),
                                isChosen: chosen.contains(row.id))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .scaledFrame(maxHeight: PartSize.tagPickerRows)
            Divider()
            Button(action: onNew) {
                line(icon: CollectionPicker.icon, words: newCollection, isChosen: false)
            }
            .buttonStyle(.plain)
        }
        .padding(Spacing.step6)
        .scaledFrame(width: PartSize.tagPicker)
    }

    private func line(icon: String, words: Text, isChosen: Bool) -> some View {
        HStack(spacing: Spacing.related) {
            MarfaIconImage(icon, size: PartSize.icon).foregroundStyle(TypeFamily.sky.color)
            words.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            if isChosen {
                SymbolIcon(.check, size: IconSize.smallButton).foregroundStyle(Color.accentColor)
            }
        }
        .padding(.horizontal, Spacing.step8)
        .scaledFrame(height: RowHeight.small)
        .contentShape(.rect)
    }
}

#if DEBUG
// periphery:ignore - its @State is read only through its `$` binding, which Periphery does not count
struct NewItemPlaceGallery: View {
    @State private var collectionsShown = false
    @State private var tagsShown = false
    @State private var query = ""
    @State private var species = ""
    @State private var height = "40"

    private let collections = [
        NamedChoice(id: "a", name: "Balcony"), NamedChoice(id: "b", name: "Films to watch"),
        NamedChoice(id: "c", name: "Kitchen refit"), NamedChoice(id: "d", name: "Lisbon, May 2027"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step24) {
            place(Text(verbatim: "Add to Collection"), has: false)
            place(Text(verbatim: "Balcony, Kitchen refit"), has: true)
            CollectionPicker(
                placeholder: Text(verbatim: "Search"), query: $query, rows: collections, chosen: ["a", "c"],
                newCollection: Text(verbatim: "New Collection…"), onToggle: { _ in }, onNew: nothing
            )
            .background(DesignColor.menuBackground, in: .rect(cornerRadius: Radius.float))
            VStack(alignment: .leading, spacing: Spacing.step8) {
                RequiredFieldRow(Text(verbatim: "Species")) {
                    BoxedTextField(Text(verbatim: "Required"), text: $species)
                }
                RequiredFieldRow(Text(verbatim: "Height")) {
                    BoxedTextField(Text(verbatim: "Required"), text: $height)
                }
            }
        }
        .padding(Spacing.step24)
        .frame(width: 640, alignment: .leading)
        .background(DesignColor.sheet)
    }

    private func place(_ collections: Text, has: Bool) -> some View {
        NewItemPlace(
            tier: Text(verbatim: "Library"), tierSymbol: .library, tierMenu: { EmptyView() },
            collections: collections, hasCollections: has, collectionsShown: $collectionsShown,
            collectionPicker: { EmptyView() }, addTag: Text(verbatim: "Add Tag"), tagPickerShown: $tagsShown,
            tagPicker: { EmptyView() })
    }
}

#Preview("Light") {
    NewItemPlaceGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    NewItemPlaceGallery().preferredColorScheme(.dark)
}
#endif
