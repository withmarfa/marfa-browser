import SwiftUI

/// The item's own properties in the panel: their name with their count, a switch for the ones with no value, then a
/// ``PanelPropertyRow`` for each.
///
/// It sits above a hairline as ``PanelSection`` does.
public struct PanelProperties<Content: View>: View {
    private let count: Int
    private let showsEmpty: Binding<Bool>?
    private let content: Content

    /// Creates the properties.
    ///
    /// - Parameters:
    ///   - count: How many properties are shown.
    ///   - showsEmpty: Whether the properties with no value are shown. With `nil`, the switch is not drawn.
    ///   - content: The rows.
    public init(count: Int, showsEmpty: Binding<Bool>? = nil, @ViewBuilder content: () -> Content) {
        self.count = count
        self.showsEmpty = showsEmpty
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step16) {
            Divider()
            VStack(alignment: .leading, spacing: Spacing.step6) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.step6) {
                    Text(Words.properties).textStyle(.headline)
                    Text(count, format: .number)
                        .monospacedDigit()
                        .foregroundStyle(DesignColor.textSecondary)
                    Spacer(minLength: 0)
                    if let showsEmpty {
                        Toggle(isOn: showsEmpty) { Text(Words.showEmptyProperties) }
                            .toggleStyle(.button)
                            .buttonStyle(.borderless)
                            .controlSize(.small)
                            .textStyle(.callout)
                            .foregroundStyle(DesignColor.textSecondary)
                    }
                }
                .scaledFrame(height: PartSize.label)
                VStack(alignment: .leading, spacing: Spacing.related) {
                    content
                }
            }
        }
    }
}

/// One property in the panel: its name, then its value or the control that changes it, full width after the name.
///
/// While the value is being changed, pass `onClear` for the Clear button at the control's end, and `problem` for what
/// Marfa or the copy said, which sits under the control.
public struct PanelPropertyRow<Value: View>: View {
    private let label: Text
    private let problem: Text?
    private let onClear: (@MainActor () -> Void)?
    private let canClear: Bool
    private let value: Value

    /// Creates a row.
    ///
    /// - Parameters:
    ///   - label: The property's name.
    ///   - problem: Why the change was not kept, under the control.
    ///   - onClear: Clears the value. With `nil`, the row has no Clear button.
    ///   - canClear: Whether Clear is available. A property its type requires cannot be cleared.
    ///   - value: The value, or the control.
    public init(
        _ label: Text, problem: Text? = nil, onClear: (@MainActor () -> Void)? = nil, canClear: Bool = true,
        @ViewBuilder value: () -> Value
    ) {
        self.label = label
        self.problem = problem
        self.onClear = onClear
        self.canClear = canClear
        self.value = value()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.step8) {
                label
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.textSecondary)
                    .scaledFrame(width: PartSize.propertyLabel, alignment: .leading)
                value
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let onClear {
                    CommandButton(.clear, .plain, isSmall: true, minimumWidth: 0, action: onClear)
                        .disabled(!canClear)
                }
            }
            if let problem {
                problem
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.destructive)
                    .padding(.leading, PartSize.propertyLabel + Spacing.step8)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A property's value as the person reads it, which a click turns into its control.
///
/// A value that is an address is a link. Where the value can also be changed, the click changes it and a small button
/// after it opens the address. VoiceOver names the button for the property: "Add Description" where it holds nothing,
/// and the property's name with its value where it does.
public struct PanelPropertyValue: View {
    private let text: Text
    private let name: String
    private let isEmpty: Bool
    private let link: URL?
    private let onEdit: (@MainActor () -> Void)?

    /// Creates a value.
    ///
    /// - Parameters:
    ///   - text: What the property holds, or a quiet word where it holds nothing.
    ///   - name: The property's name, which the button's accessibility label uses.
    ///   - isEmpty: Whether the property holds nothing, so its button adds a value.
    ///   - link: The address the value opens or composes a message to, or `nil` where it is not an address.
    ///   - onEdit: Starts changing the value. With `nil`, the value is only read.
    public init(
        _ text: Text, name: String, isEmpty: Bool = false, link: URL? = nil, onEdit: (@MainActor () -> Void)? = nil
    ) {
        self.text = text
        self.name = name
        self.isEmpty = isEmpty
        self.link = link
        self.onEdit = onEdit
    }

    public var body: some View {
        if let onEdit {
            HStack(alignment: .firstTextBaseline, spacing: Spacing.step8) {
                Button(action: onEdit) {
                    text.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isEmpty ? Text(Words.addProperty(name)) : Text(verbatim: name))
                .accessibilityValue(isEmpty ? Text(verbatim: "") : text)
                if let link {
                    Link(destination: link) { SymbolIcon(.external, size: IconSize.smallButton) }
                        .buttonStyle(.plain)
                        .foregroundStyle(.accentText)
                        .help(Text(Words.open))
                        .accessibilityLabel(Text(Words.open))
                }
            }
        } else if let link {
            Link(destination: link) {
                text.frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.accentText)
            .help(Text(verbatim: link.absoluteString))
        } else {
            text
        }
    }
}

#if DEBUG
// periphery:ignore - its @State is read only through its `$` binding, which Periphery does not count
struct PanelPropertiesGallery: View {
    @State private var showsEmpty = false
    @State private var text = "Monstera deliciosa"
    @State private var light = "part"
    @State private var on = true

    var body: some View {
        Panel {
            PanelProperties(count: 6, showsEmpty: $showsEmpty) {
                PanelPropertyRow(Text(verbatim: "Species"), onClear: {}, canClear: false) {
                    BoxedTextField(Text(verbatim: "Species"), text: $text)
                }
                PanelPropertyRow(Text(verbatim: "Light"), onClear: {}) {
                    PopUp(Text(verbatim: "Light"), selection: $light, width: .full) {
                        Text(verbatim: "Part sun").tag("part")
                        Text(verbatim: "Full sun").tag("full")
                    }
                }
                PanelPropertyRow(Text(verbatim: "Pot size")) {
                    PanelPropertyValue(Text(verbatim: "24 cm"), name: "Pot size", onEdit: {})
                }
                PanelPropertyRow(Text(verbatim: "Notes")) {
                    PanelPropertyValue(
                        Text(Words.add).foregroundStyle(DesignColor.textSecondary), name: "Notes", isEmpty: true,
                        onEdit: {})
                }
                PanelPropertyRow(Text(verbatim: "Watered")) {
                    PanelPropertyValue(Text(verbatim: "6 December"), name: "Watered")
                }
                PanelPropertyRow(
                    Text(verbatim: "Species"), problem: Text(verbatim: "Not accepted: Species is required."),
                    onClear: {}, canClear: false
                ) {
                    BoxedTextField(Text(verbatim: "Species"), text: .constant(""))
                }
                PanelPropertyRow(Text(verbatim: "Indoors"), onClear: {}) {
                    Toggle(isOn: $on) { Text(verbatim: "Indoors") }.labelsHidden().toggleStyle(.switch)
                }
            }
        }
        .padding(Spacing.step32)
        .background(DesignColor.sheet)
    }
}

#Preview("Light") { PanelPropertiesGallery().preferredColorScheme(.light) }
#Preview("Dark") { PanelPropertiesGallery().preferredColorScheme(.dark) }
#endif
