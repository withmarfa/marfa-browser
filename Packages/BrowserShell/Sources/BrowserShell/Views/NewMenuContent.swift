import BrowserCore
import BrowserDesign
import SwiftUI

/// The New menu's items: New with the type shown, Recent, Add Files…, Add Web Address…, then All Types.
struct NewMenuContent: View {
    let model: ShellModel
    @Environment(\.typeIconStyle) private var iconStyle

    var body: some View {
        let menu = model.newMenu
        if let first = menu.first {
            item(first, words: Words.newType(first.name))
        }
        if !menu.recent.isEmpty {
            Divider()
            Section(Words.newMenuRecent.string) {
                ForEach(menu.recent) { entry in item(entry, words: entry.name) }
            }
        }
        Divider()
        Button {
            model.sheets.chooseFilesToAdd()
        } label: {
            Label {
                Text(verbatim: BrowserCommand.addFiles.title)
            } icon: {
                Image(symbol: .upload)
            }
        }
        Button {
            model.perform(.addWebAddress)
        } label: {
            Label {
                Text(verbatim: BrowserCommand.addWebAddress.title)
            } icon: {
                Image(symbol: .link)
            }
        }
        Divider()
        Menu(Words.newMenuAllTypes.string) {
            ForEach(menu.all) { entry in item(entry, words: entry.name) }
        }
    }

    private func item(_ entry: NewMenu.Entry, words: String) -> some View {
        Button {
            model.newItem(type: entry.id)
        } label: {
            Label {
                Text(verbatim: words)
            } icon: {
                let names = model.marfa.catalog.typeNames
                MenuTypeIcon.image(names.entry(entry.id)?.icon, family: names.family(entry.id), style: iconStyle)
            }
        }
    }
}
