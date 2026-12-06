import BrowserCore
import SwiftUI

/// The window's toolbar.
///
/// Every button is also a menu command.
struct ShellToolbar: ToolbarContent {
    let model: ShellModel

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button(Words.back, systemImage: "chevron.backward") { model.back() }
                .disabled(!model.navigation.canGoBack)
                .help(Words.back)
            Button(Words.forward, systemImage: "chevron.forward") { model.forward() }
                .disabled(!model.navigation.canGoForward)
                .help(Words.forward)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if model.listing != nil, !model.isItemBesideList, model.navigation.openItemID == nil {
                DisplayPicker(model: model)
                ListOptionsMenu(model: model)
            }
            if model.navigation.openItemID != nil {
                ItemShareButtons(model: model)
                Button(Words.properties, systemImage: "info.circle") { model.perform(.toggleInfo) }
                    .help(Words.properties)
            }
            NewItemMenu(model: model)
            Button(Words.commandList, systemImage: "command") { model.perform(.commandList) }
                .help(Words.commandList)
        }
    }
}

/// Switches between List and Gallery.
struct DisplayPicker: View {
    let model: ShellModel

    var body: some View {
        Picker(Words.display, selection: Bindable(model).display) {
            Label(Words.list, systemImage: "list.bullet").tag(ListDisplay.list)
            Label(Words.gallery, systemImage: "square.grid.2x2").tag(ListDisplay.gallery)
        }
        .pickerStyle(.segmented)
        .help(Words.display)
    }
}

/// Sort order and archived items.
struct ListOptionsMenu: View {
    let model: ShellModel

    var body: some View {
        Menu {
            Picker(Words.sortBy, selection: sort) {
                Text(Words.created).tag(SortChoice.created)
                Text(Words.edited).tag(SortChoice.edited)
                Text(Words.date).tag(SortChoice.date)
            }
            Picker(Words.order, selection: ascending) {
                Text(Words.newestFirst).tag(false)
                Text(Words.oldestFirst).tag(true)
            }
            Divider()
            Toggle(Words.showArchived, isOn: archived)
        } label: {
            Label(Words.sort, systemImage: "arrow.up.arrow.down")
        }
        .help(Words.sort)
    }

    private var sort: Binding<SortChoice> {
        Binding(
            get: { model.narrowing.sort },
            set: {
                var changed = model.narrowing
                changed.sort = $0
                model.setNarrowing(changed)
            })
    }

    private var ascending: Binding<Bool> {
        Binding(
            get: { model.narrowing.ascending },
            set: {
                var changed = model.narrowing
                changed.ascending = $0
                model.setNarrowing(changed)
            })
    }

    private var archived: Binding<Bool> {
        Binding(
            get: { model.narrowing.showArchived },
            set: {
                var changed = model.narrowing
                changed.showArchived = $0
                model.setNarrowing(changed)
            })
    }
}

/// Makes a new item of a type the person may make.
struct NewItemMenu: View {
    let model: ShellModel

    var body: some View {
        Menu {
            ForEach(model.types.filter(\.creatable)) { type in
                Button(type.label) { Task { await model.newItem(type: type.id) } }
            }
        } label: {
            Label(Words.newItem, systemImage: "plus")
        } primaryAction: {
            Task { await model.newItem() }
        }
        .help(Words.newItem)
    }
}

/// Shares the open item's link, and its file when it holds one.
struct ItemShareButtons: View {
    let model: ShellModel

    var body: some View {
        if let id = model.navigation.openItemID, let link = model.shareLink(of: id) {
            ShareLink(item: link) { Label(Words.share, systemImage: "square.and.arrow.up") }
                .help(Words.share)
        }
    }
}
