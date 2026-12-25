import BrowserDesign
import SwiftUI

/// The field of a plain connector setting on one line, which the owner sends with Return or by leaving the field.
struct LineSettingField: View {
    let label: String
    /// What an emptied field shows: the default the setting goes back to.
    let prompt: String
    @Binding var text: String
    let onSubmit: () -> Void
    let onLeave: () -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(prompt, text: $text)
            .textFieldStyle(.roundedBorder)
            .scaledFrame(width: ControlWidth.text)
            .focused($isFocused)
            .onSubmit(onSubmit)
            .onChange(of: isFocused) { _, now in if !now { onLeave() } }
            .accessibilityLabel(Text(verbatim: label))
    }
}
