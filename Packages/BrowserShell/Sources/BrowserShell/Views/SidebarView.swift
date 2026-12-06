import BrowserCore
import BrowserDesign
import SwiftUI

/// The places of the Marfa, for a window that shows the sidebar: Home, the lists, the types, the saved views and the
/// tags.
struct SidebarView: View {
    let model: ShellModel

    var body: some View {
        List(selection: selection) {
            Label(DesignWords.home, symbol: .home).tag(Place.home)
            Label(Words.allItems, systemImage: Symbol.list.systemName).tag(Place.allItems)
            Label(DesignWords.library, symbol: .library).tag(Place.library)
            Label(DesignWords.feed, symbol: .feed).tag(Place.feed)
            Label(DesignWords.collections, symbol: .collection).tag(Place.type(BarPlace.collectionType))

            let types = model.types.filter { $0.id != BarPlace.collectionType }
            if !types.isEmpty {
                Section(Words.types) {
                    ForEach(types) { type in
                        Label {
                            Text(verbatim: type.plural)
                        } icon: {
                            ItemTypeIcon(type: type.id, names: model.typeNames)
                        }
                        .tag(Place.type(type.id))
                    }
                }
            }
            if !model.savedViews.isEmpty {
                Section(Words.views) {
                    ForEach(model.savedViews) { view in
                        Label(view.title, systemImage: Symbol.view.systemName).tag(Place.view(view.id))
                    }
                }
            }
            if !model.tags.isEmpty {
                Section(Words.tags) {
                    ForEach(model.tags) { tag in
                        Label(tag.name, systemImage: Symbol.tag.systemName).tag(Place.tag(tag.name))
                    }
                }
            }
            Section {
                Label(DesignWords.bin, symbol: .bin).tag(Place.bin)
            }
        }
        .listStyle(.sidebar)
    }

    private var selection: Binding<Place?> {
        Binding(
            get: { model.place },
            set: { if let place = $0, place != model.place { model.go(to: place) } })
    }
}
