import SwiftUI

/// The widths a row's control takes, one small set in every pane.
enum ControlWidth {
    /// A pop-up, a shortcut's field or a short value.
    static let popUp: CGFloat = 160
    /// A field for text typed at length, such as a name.
    static let text: CGFloat = 208
    /// A line that is a sentence.
    static let sentence: CGFloat = 320
    /// A number with a stepper.
    static let number: CGFloat = 64
}

enum Metrics {
    /// The height of a row.
    static let rowHeight: CGFloat = 44
    /// The settings window.
    static let windowWidth: CGFloat = 780
    static let windowHeight: CGFloat = 700
}

extension View {
    /// A row of the form: at least a row high.
    func settingsRow() -> some View {
        frame(minHeight: Metrics.rowHeight)
    }
}

/// A row with a title, an optional line of explanation under it, and its control at the right.
struct SettingsRow<Control: View>: View {
    let title: String
    var note: String?
    var isError = false
    @ViewBuilder let control: () -> Control

    var body: some View {
        LabeledContent {
            control()
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let note {
                    Text(note).font(.callout).foregroundStyle(isError ? Color.red : Color.secondary)
                }
            }
        }
        .settingsRow()
    }
}
