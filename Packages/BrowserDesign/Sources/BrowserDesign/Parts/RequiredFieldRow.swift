import SwiftUI

/// A property a new item's type requires, on its page: its name, then the field kind's own control.
public struct RequiredFieldRow<Control: View>: View {
    private let label: Text
    private let control: Control

    /// Creates the row.
    ///
    /// - Parameters:
    ///   - label: The property's name.
    ///   - control: The control for the field's kind: a text field for words, a number or an address, a date field, a
    ///     pop-up for a choice, a switch for yes or no.
    public init(_ label: Text, @ViewBuilder control: () -> Control) {
        self.label = label
        self.control = control()
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.step12) {
            label
                .foregroundStyle(DesignColor.textSecondary)
                .lineLimit(1)
                .scaledFrame(width: PartSize.requiredFieldLabel, alignment: .leading)
            control
                .scaledFrame(maxWidth: ControlWidth.sentence, alignment: .leading)
            Spacer(minLength: 0)
        }
        .textStyle(.body)
        .scaledFrame(minHeight: RowHeight.compact)
    }
}
