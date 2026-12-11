import BrowserDesign
import SwiftUI

/// Open With: the apps that open the item's file, the Mac's default first, and Other… to choose another.
///
/// It is dimmed while the page does not show the file. Each app opens a copy of the file of the item the menu was
/// drawn for, even when the window moves to another item while the menu is open.
struct OpenWithMenu: View {
    let file: ShownFile?
    let commands: ItemFileCommands?
    /// The symbol beside the menu's name, or `nil` where the menu shows names only.
    let symbol: Symbol?
    /// The shortcut the person gave Open With, which runs Other…, as the palette's Open With does.
    var otherShortcut: KeyboardShortcut?

    var body: some View {
        if let file, let commands {
            menu(file, commands)
        } else {
            // A menu bar's submenu stays enabled whatever SwiftUI's `disabled` says, so a dimmed item stands in for it.
            Button {
            } label: {
                label
            }
            .disabled(true)
        }
    }

    private func menu(_ file: ShownFile, _ commands: ItemFileCommands) -> some View {
        Menu {
            let apps = commands.apps(for: file)
            ForEach(apps) { app in
                Button {
                    commands.open(file, with: app.url)
                } label: {
                    Label {
                        Text(verbatim: app.isDefault ? Words.defaultApp(app.name) : app.name)
                    } icon: {
                        Image(nsImage: app.icon)
                    }
                }
                // An app's icon names the app, as Finder's Open With shows it, whatever the menu style.
                .labelStyle(.titleAndIcon)
                if app.isDefault, apps.count > 1 { Divider() }
            }
            if !apps.isEmpty { Divider() }
            Button {
                commands.chooseApp(for: file)
            } label: {
                Text(verbatim: Words.otherApp.string)
            }
            .keyboardShortcut(otherShortcut)
        } label: {
            label
        }
    }

    @ViewBuilder private var label: some View {
        if let symbol {
            Label {
                Text(verbatim: Words.openWithMenu.string)
            } icon: {
                Image(symbol: symbol)
            }
        } else {
            Text(verbatim: Words.openWithMenu.string)
        }
    }
}
