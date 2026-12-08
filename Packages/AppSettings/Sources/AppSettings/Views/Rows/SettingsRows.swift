import AppKit
import BrowserDesign
import SwiftUI

/// The settings window's own sizes.
enum Metrics {
    /// The whole window, its sidebar and the pane's head included.
    static let windowWidth: CGFloat = 780
    static let windowHeight: CGFloat = 700
    /// The list of panes.
    static let sidebar: CGFloat = 190
    /// A pane's head, which carries its name, and the room the window's own buttons take beside the list.
    static let head: CGFloat = 52
    /// A pane's foot, when it has one.
    static let foot: CGFloat = 48
    /// What the system adds above a titled window's content, which the settings window's content reaches under.
    ///
    /// The system counts it on top of the height the content asks for, so the content asks for that much less.
    @MainActor static let titleBar: CGFloat = {
        let content = NSRect(x: 0, y: 0, width: 100, height: 100)
        return NSWindow.frameRect(forContentRect: content, styleMask: [.titled]).height - content.height
    }()
    /// A choice of the app's icon, drawn at the size of a small icon in the Dock.
    static let iconTile: CGFloat = 32
    /// A colour scheme's tile.
    static let schemeTile = CGSize(width: 68, height: 46)
    /// A swatch of colour, and the white mark in the one chosen.
    static let swatch: CGFloat = 18
    static let swatchMark: CGFloat = 6
}

/// A pane of the settings window: its head, its groups, and a foot when it has one.
///
/// The head is ``Metrics/head`` high from the window's top, with the pane's name in Title 3 where a row's words start
/// and what the pane puts at its trailing end, such as Shortcuts' search field. The groups scroll under the head when
/// they are longer than the window, which never changes size between panes. The foot stays under them, past a
/// hairline, for a command on the whole pane, such as Restore Defaults.
struct SettingsPage<Content: View, Accessory: View, Foot: View>: View {
    @Environment(\.settingsPaneTitle) private var title
    private let hasFoot: Bool
    private let accessory: Accessory
    private let foot: Foot
    private let content: Content

    /// - Parameters:
    ///   - accessory: What the head holds at its trailing end.
    ///   - foot: What the foot holds, from its leading end.
    ///   - content: The pane's groups.
    init(
        @ViewBuilder accessory: () -> Accessory, @ViewBuilder foot: () -> Foot, @ViewBuilder content: () -> Content
    ) {
        hasFoot = Foot.self != EmptyView.self
        self.accessory = accessory()
        self.foot = foot()
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Spacing.step8) {
                Text(title)
                    .textStyle(.title3)
                    .foregroundStyle(DesignColor.text)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: Spacing.step8)
                accessory
            }
            .padding(.leading, Spacing.pageMargin + Spacing.textEdge)
            .padding(.trailing, Spacing.pageMargin)
            .frame(height: Metrics.head)
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.step24) {
                    content
                }
                .padding(.horizontal, Spacing.pageMargin)
                .padding(.bottom, Spacing.step24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if hasFoot {
                Rectangle().fill(DesignColor.line).frame(height: Spacing.hairline)
                HStack(spacing: Spacing.step8) {
                    foot
                    Spacer(minLength: 0)
                }
                .padding(.leading, Spacing.pageMargin + Spacing.textEdge)
                .padding(.trailing, Spacing.pageMargin)
                .frame(height: Metrics.foot)
            }
        }
        // The head starts at the window's top, beside the window's own buttons over the list of panes.
        .ignoresSafeArea(.container, edges: .top)
    }
}

extension SettingsPage where Accessory == EmptyView, Foot == EmptyView {
    /// A pane with only its name in its head, and no foot.
    init(@ViewBuilder content: () -> Content) {
        self.init(accessory: { EmptyView() }, foot: { EmptyView() }, content: content)
    }
}

extension EnvironmentValues {
    /// The name of the pane shown, which its head carries.
    @Entry var settingsPaneTitle = ""
}

/// A heading, a group of rows with a hairline between them (``SurfaceGroup``), and at most one quiet line under the
/// group.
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
            SurfaceGroup(content: content)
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
