import BrowserDesign
import SwiftUI

/// The field of a plain connector setting that spans several lines, such as a list of notes.
///
/// Return adds a line and a paste keeps its line breaks. The text is held byte for byte as typed, with no smart quotes,
/// dashes, text replacement or spelling marks, since a setting's value is read by a program. It is the draft of the
/// connector's model, which registers with the app's list of text fields to save, and it is sent when the field loses the
/// keyboard. A secret that spans lines never comes here: it is not drawn at all.
struct MultilineSettingField: View {
    let label: String
    @Binding var text: String
    let onLeave: () -> Void
    @Environment(\.interfaceTextSize) private var textSize

    var body: some View {
        PlainTextArea(
            text: $text, label: label, fontSize: TextStyle.body.pointSize(textSize: textSize), usesSmartQuotes: false,
            checksSpelling: false, offersWritingTools: false,
            onEndEditing: onLeave
        )
        .padding(.horizontal, Spacing.step8)
        .padding(.vertical, Spacing.step4)
        .background(DesignColor.sheet, in: .rect(cornerRadius: Radius.input))
        .overlay { RoundedRectangle(cornerRadius: Radius.input).strokeBorder(DesignColor.line) }
        .scaledFrame(width: ControlWidth.text, height: RowHeight.settings * 2)
    }
}
