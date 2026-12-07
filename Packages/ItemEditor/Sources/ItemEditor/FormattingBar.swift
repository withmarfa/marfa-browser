import BrowserCore
import SwiftUI

/// The bar at the bottom of an item while it is edited: the paragraph style, marks, lists and blocks.
struct FormattingBar: View {
    let controller: EditorPageController
    let preferences: AppPreferences

    @State private var askingForAddress = false
    @State private var address = ""
    @State private var addressWasRefused = false

    private var caret: CaretState { controller.caret.state }

    var body: some View {
        HStack(spacing: 4) {
            styleMenu
            Divider().frame(height: 16)
            ForEach(Format.marks, id: \.self) { format in
                if format == .link { linkButton } else { toggle(format) }
            }
            Divider().frame(height: 16)
            ForEach(Format.lists, id: \.self) { toggle($0) }
            Divider().frame(height: 16)
            ForEach(Format.blocks, id: \.self) { toggle($0) }
            Divider().frame(height: 16)
            Button {
                preferences.showsFormattingBar = false
            } label: {
                Label(String(localized: "Hide Formatting Bar", bundle: .module), systemImage: "chevron.down")
                    .labelStyle(.iconOnly)
            }
            .help(String(localized: "Hide Formatting Bar", bundle: .module))
        }
        .buttonStyle(.borderless)
        .toggleStyle(.button)
        .controlSize(.regular)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar, in: Capsule())
        .padding(.bottom, 12)
    }

    private var currentStyle: String {
        Format.styles.first { $0.isActive(in: caret) }?.title ?? Format.body.title
    }

    private var styleMenu: some View {
        Menu {
            ForEach(Format.styles, id: \.self) { format in
                Button {
                    controller.format(format)
                } label: {
                    if format.isActive(in: caret) {
                        Label(format.title, systemImage: "checkmark")
                    } else {
                        Text(format.title)
                    }
                }
            }
        } label: {
            Text(currentStyle)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(String(localized: "Paragraph Style", bundle: .module))
    }

    private func toggle(_ format: Format) -> some View {
        Toggle(
            isOn: Binding(get: { format.isActive(in: caret) }, set: { _ in controller.format(format) })
        ) {
            Label(format.title, systemImage: format.symbol).labelStyle(.iconOnly)
        }
        .disabled(!format.isEnabled(in: caret))
        .help(format.title)
    }

    private var linkButton: some View {
        Toggle(
            isOn: Binding(
                get: { Format.link.isActive(in: caret) },
                set: { _ in
                    if Format.link.isActive(in: caret) {
                        controller.link(nil)
                    } else {
                        address = ""
                        addressWasRefused = false
                        askingForAddress = true
                    }
                })
        ) {
            Label(Format.link.title, systemImage: Format.link.symbol).labelStyle(.iconOnly)
        }
        .help(Format.link.title)
        .popover(isPresented: $askingForAddress) {
            VStack(alignment: .leading, spacing: 8) {
                TextField(String(localized: "Address", bundle: .module), text: $address)
                    .frame(width: 260)
                    .onSubmit(addLink)
                if addressWasRefused {
                    Text("That isn’t an address the editor can link to.", bundle: .module)
                        .font(.callout).foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button(String(localized: "Add Link", bundle: .module), action: addLink)
                        .keyboardShortcut(.defaultAction)
                        .disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(12)
        }
    }

    private func addLink() {
        Task {
            if let normalized = await controller.normalizedAddress(address) {
                controller.link(normalized)
                askingForAddress = false
            } else {
                addressWasRefused = true
            }
        }
    }
}
