import BrowserDesign
import SwiftUI

/// The settings window's own sizes.
enum Metrics {
    static let windowWidth: CGFloat = 780
    static let windowHeight: CGFloat = 700
    /// A choice of the app's icon, drawn at the size of a small icon in the Dock.
    static let iconTile: CGFloat = 32
    /// A colour scheme's tile.
    static let schemeTile = CGSize(width: 68, height: 46)
    /// A swatch of colour, and the white mark in the one chosen.
    static let swatch: CGFloat = 18
    static let swatchMark: CGFloat = 6
}

/// A pane of the settings window: its groups on the window's ground, which scroll when they are longer than the window.
///
/// The first group starts ``Spacing/step16`` under the bar. The window never changes size between panes.
struct SettingsPage<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.step24) {
                content()
            }
            .padding(.horizontal, Spacing.pageMargin)
            .padding(.top, Spacing.step16)
            .padding(.bottom, Spacing.step24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A heading, a group of rows with a hairline between them, and at most one quiet line under the group.
///
/// The heading's words and the caption start ``Spacing/textEdge`` in from the group's edge, where a row's words start.
struct SettingsSection<Content: View>: View {
    var title: String?
    var caption: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step8) {
            if let title {
                Text(title)
                    .textStyle(.headline)
                    .foregroundStyle(DesignColor.text)
                    .padding(.horizontal, Spacing.textEdge)
                    .accessibilityAddTraits(.isHeader)
            }
            Group(subviews: content()) { rows in
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                        if index > 0 {
                            Rectangle().fill(DesignColor.line).frame(height: Spacing.hairline)
                        }
                        row
                    }
                }
            }
            .background(DesignColor.sheet, in: .rect(cornerRadius: Radius.surface))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.surface)
                    .strokeBorder(DesignColor.line, lineWidth: Spacing.hairline)
            }
            if let caption {
                Text(caption)
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Spacing.textEdge)
            }
        }
    }
}

extension View {
    /// Makes this view a row of a group: at least a row high, with its content ``Spacing/textEdge`` in from both edges.
    func settingsRow() -> some View {
        padding(.horizontal, Spacing.textEdge)
            .frame(maxWidth: .infinity, minHeight: RowHeight.settings, alignment: .leading)
    }
}

/// A row with a name, an optional line under it that wraps, and its control ending ``Spacing/textEdge`` in from the
/// group's edge.
///
/// A line that names a file or folder is cut in the middle instead of wrapping, with `cutsNoteInMiddle`.
struct SettingsRow<Control: View>: View {
    let title: String
    var note: String?
    var isError = false
    var cutsNoteInMiddle = false
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack(alignment: .center, spacing: Spacing.step16) {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                Text(title)
                    .textStyle(.body)
                    .foregroundStyle(DesignColor.text)
                if let note {
                    Text(note)
                        .textStyle(.callout)
                        .foregroundStyle(isError ? DesignColor.needsYou : DesignColor.textSecondary)
                        .lineLimit(cutsNoteInMiddle ? 1 : nil)
                        .truncationMode(.middle)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            control()
                .fixedSize()
        }
        .padding(.vertical, Spacing.step8)
        .settingsRow()
    }
}

/// A value at a row's end, such as `640 MB`: quiet, in digits of one width, on the edge the controls end on.
struct SettingsValue: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .textStyle(.body)
            .monospacedDigit()
            .foregroundStyle(DesignColor.textSecondary)
    }
}

/// A row with a switch.
struct SettingsToggleRow: View {
    let title: String
    var note: String?
    @Binding var isOn: Bool

    var body: some View {
        SettingsRow(title: title, note: note) {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }
}

/// A row with a pop-up of a short list.
struct SettingsPopUpRow<Value: Hashable>: View {
    let title: String
    var note: String?
    @Binding var selection: Value
    let choices: [Value]
    let name: (Value) -> String

    var body: some View {
        SettingsRow(title: title, note: note) {
            SettingsPopUp(title: title, selection: $selection) {
                ForEach(choices, id: \.self) { Text(name($0)).tag($0) }
            }
        }
    }
}

/// A pop-up at a row's end, ``ControlWidth/choice`` wide.
struct SettingsPopUp<Value: Hashable, Choices: View>: View {
    let title: String
    @Binding var selection: Value
    @ViewBuilder let choices: () -> Choices

    var body: some View {
        Picker(title, selection: $selection, content: choices)
            .labelsHidden()
            .pickerStyle(.menu)
            .tint(nil)
            .buttonSizing(.flexible)
            .frame(width: ControlWidth.choice)
    }
}
