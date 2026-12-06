import BrowserCore
import MarfaIcons
import SwiftUI

/// The places of the Marfa: Home, the lists, the types, the saved views and the tags.
struct SidebarView: View {
    let model: ShellModel

    var body: some View {
        List(selection: selection) {
            Label(Words.home, systemImage: "house").tag(Place.home)
            Label(Words.allItems, systemImage: "tray.full").tag(Place.allItems)
            Label(Words.library, systemImage: "books.vertical").tag(Place.library)
            Label(Words.feed, systemImage: "dot.radiowaves.left.and.right").tag(Place.feed)

            if !model.types.isEmpty {
                Section(Words.types) {
                    ForEach(model.types) { type in
                        Label {
                            Text(verbatim: type.plural)
                        } icon: {
                            TypeIcon(id: type.icon)
                        }
                        .tag(Place.type(type.id))
                    }
                }
            }
            if !model.savedViews.isEmpty {
                Section(Words.views) {
                    ForEach(model.savedViews) { view in
                        Label(view.title, systemImage: "line.3.horizontal.decrease.circle").tag(Place.view(view.id))
                    }
                }
            }
            if !model.tags.isEmpty {
                Section(Words.tags) {
                    ForEach(model.tags) { tag in
                        Label(tag.name, systemImage: "tag").tag(Place.tag(tag.name))
                    }
                }
            }
            Section {
                Label(Words.bin, systemImage: "trash").tag(Place.bin)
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
