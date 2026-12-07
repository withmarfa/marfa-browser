import BrowserCore
import BrowserDesign
import SwiftUI

/// The places of the Marfa, for a window that shows the sidebar: the favourites, the types in use, the saved views and
/// the collections, with the tags folded and the Bin last.
///
/// Home, All Items, Views and Collections are on the bar, so the sidebar lists what is inside them.
struct SidebarView: View {
    let model: ShellModel
    @State private var unfolded: Set<String> = []
    @State private var tagsShown = false

    /// The most favourites and collections the sidebar lists before it sends the person to the whole list.
    static let mostFavourites = 5
    static let mostCollections = 10

    var body: some View {
        List(selection: selection) {
            favouritesSection
            itemsSection
            viewsSection
            collectionsSection
            tagsSection
            Section {
                Label(DesignWords.bin, symbol: .bin).tag(Place.bin)
            }
        }
        .listStyle(.sidebar)
    }

    // MARK: Favorites

    @ViewBuilder private var favouritesSection: some View {
        if let favourites = model.favourites, favourites.count > 0 {
            let shown = min(favourites.count, Self.mostFavourites)
            Section {
                ForEach(0..<shown, id: \.self) { index in
                    if let row = favourites.row(at: index) {
                        Button {
                            model.open(row.id)
                        } label: {
                            Label {
                                Text(verbatim: RowText.name(row))
                            } icon: {
                                ItemTypeIcon(type: row.type, names: model.typeNames, size: PartSize.smallIcon)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                    }
                }
                if favourites.count > shown {
                    Label(Words.allFavourites, systemImage: Symbol.list.systemName)
                        .tag(Place.tag(ShellModel.favouriteTag))
                }
            } header: {
                Text(DesignWords.favourites)
            }
            .onAppear { favourites.prefetch(0..<shown) }
        }
    }

    // MARK: Items

    private var itemsSection: some View {
        let counts = model.sidebarCounts.byType(in: model.types)
        let tree = SidebarType.tree(of: model.types, counts: counts, leaving: BarPlace.collectionType)
        return Section {
            CountedRow(count: model.sidebarCounts.total) {
                Label(DesignWords.allTab.string, systemImage: Symbol.list.systemName)
            }
            .tag(Place.allItems)
            ForEach(tree) { node in
                SidebarTypeRow(node: node, model: model, unfolded: $unfolded)
            }
        } header: {
            Text(DesignWords.items)
        }
    }

    // MARK: Views, collections and tags

    @ViewBuilder private var viewsSection: some View {
        if !model.savedViews.isEmpty {
            Section {
                ForEach(model.savedViews) { view in
                    Label(view.title, systemImage: Symbol.view.systemName).tag(Place.view(view.id))
                }
            } header: {
                Text(DesignWords.views)
            }
        }
    }

    @ViewBuilder private var collectionsSection: some View {
        if let collections = model.collections, collections.count > 0 {
            let shown = min(collections.count, Self.mostCollections)
            Section {
                ForEach(0..<shown, id: \.self) { index in
                    if let row = collections.row(at: index) {
                        Label {
                            Text(verbatim: RowText.name(row))
                        } icon: {
                            ItemTypeIcon(type: row.type, names: model.typeNames, size: PartSize.smallIcon)
                        }
                        .tag(Place.collection(row.id))
                    }
                }
                if collections.count > shown {
                    Label(Words.allCollections, systemImage: Symbol.list.systemName)
                        .tag(Place.type(BarPlace.collectionType))
                }
            } header: {
                Text(DesignWords.collections)
            }
            .onAppear { collections.prefetch(0..<shown) }
        }
    }

    @ViewBuilder private var tagsSection: some View {
        if !model.tags.isEmpty {
            Section(isExpanded: $tagsShown) {
                ForEach(model.tags) { tag in
                    CountedRow(count: tag.count) {
                        Label(tag.name, systemImage: Symbol.tag.systemName)
                    }
                    .tag(Place.tag(tag.name))
                }
            } header: {
                Text(Words.tags)
            }
        }
    }

    /// The row that shows as selected: on All Items with a type tab chosen, the type's row, not All.
    static func highlighted(place: Place, narrowedTo type: String?) -> Place {
        if place == .allItems, let type { return .type(type) }
        return place
    }

    private var selection: Binding<Place?> {
        let shown = Self.highlighted(place: model.place, narrowedTo: model.narrowing.types.first)
        return Binding(
            get: { shown },
            set: { place in
                guard let place, place != shown else { return }
                if place == model.place {
                    // All, chosen while a type tab narrows All Items, is the same place with the tab cleared.
                    var changed = model.narrowing
                    changed.choose(type: nil)
                    model.setNarrowing(changed)
                } else {
                    model.go(to: place)
                }
            })
    }
}

/// A row with a count at its end, in the secondary color and tabular figures.
private struct CountedRow<Title: View>: View {
    let count: Int?
    @ViewBuilder let title: Title

    var body: some View {
        HStack(spacing: Spacing.step8) {
            title
            Spacer(minLength: 0)
            if let count {
                Text(count.formatted())
                    .monospacedDigit()
                    .foregroundStyle(DesignColor.textSecondary)
            }
        }
    }
}

/// A type in the sidebar, which unfolds to the types beneath it.
private struct SidebarTypeRow: View {
    let node: SidebarType
    let model: ShellModel
    @Binding var unfolded: Set<String>

    var body: some View {
        if node.isParent {
            DisclosureGroup(isExpanded: isUnfolded) {
                ForEach(node.children) { child in
                    SidebarTypeRow(node: child, model: model, unfolded: $unfolded)
                }
            } label: {
                row
            }
        } else {
            row
        }
    }

    private var row: some View {
        CountedRow(count: node.count) {
            Label {
                Text(verbatim: node.type.plural)
            } icon: {
                ItemTypeIcon(type: node.id, names: model.typeNames, size: PartSize.smallIcon)
            }
        }
        .tag(Place.type(node.id))
    }

    private var isUnfolded: Binding<Bool> {
        Binding(
            get: { unfolded.contains(node.id) },
            set: { if $0 { unfolded.insert(node.id) } else { unfolded.remove(node.id) } })
    }
}
