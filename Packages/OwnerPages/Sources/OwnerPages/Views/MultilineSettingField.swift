import BrowserDesign
import SwiftUI

/// The field of a connector setting that spans several lines, such as a private key.
///
/// It is the system's text editor, so Return adds a line and a paste keeps its line breaks. The text is the draft of the
/// connector's model, which registers with the app's list of text fields to save. A plain setting is sent when the field
/// loses focus (`onLeave`); a secret has a Save button beside it and passes `nil`.
struct MultilineSettingField: View {
    let label: String
    @Binding var text: String
    let onLeave: (() -> Void)?
    @FocusState private var focused: Bool

    var body: some View {
        TextEditor(text: $text)
            .textStyle(.body)
            .autocorrectionDisabled()
            .focused($focused)
            .onChange(of: focused) { _, now in if !now { onLeave?() } }
            .scrollContentBackground(.hidden)
            .padding(Spacing.step4)
            .background(DesignColor.sheet, in: .rect(cornerRadius: Radius.input))
            .overlay { RoundedRectangle(cornerRadius: Radius.input).strokeBorder(DesignColor.line) }
            .scaledFrame(width: ControlWidth.text, height: RowHeight.settings * 2)
            .accessibilityLabel(Text(verbatim: label))
    }
}
