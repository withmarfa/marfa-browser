import SwiftUI

/// The icon at the start of a row in a ``SectionList``.
public enum SectionIcon: Hashable, Sendable {
    /// An SF Symbol, by its name.
    case symbol(String)
    /// The Marfa mark.
    case mark
}

/// How a ``SectionList`` shows the row it is on.
public enum SectionListLook: Sendable {
    /// The system's selection: in the accent while the list has focus and in grey when it does not. The arrow keys move
    /// it.
    case selection
    /// The current place, as the window bar shows its own: a grey fill, never the accent. A click or the Up and Down
    /// Arrows go to a row, and while the list has the keyboard the fill takes a focus ring in the accent.
    case currentPlace
}

/// A list of sections in groups, on the system's sidebar list: each row an icon, a name and, where it has one, a count
/// at its end.
///
/// The list shows the row it is on in its ``SectionListLook``. The list sets its own font and row height, so at a text
/// size other than the base one the rows and the group headings take the interface's text size, and the rows its
/// height. The list takes the width its
/// container gives it.
public struct SectionList<Selection: Hashable>: View {
    /// A row: the value it selects, its name, its icon and, where there is one, its count.
    public struct Row: Hashable {
        public let value: Selection
        public let title: String
        public let icon: SectionIcon
        public let count: Int?

        /// Creates a row.
        ///
        /// - Parameters:
        ///   - value: What the row selects.
        ///   - title: The row's name.
        ///   - icon: The row's icon.
        ///   - count: How many the row holds, shown at its end in the secondary grey, or `nil` for none.
        public init(value: Selection, title: String, icon: SectionIcon, count: Int? = nil) {
            self.value = value
            self.title = title
            self.icon = icon
            self.count = count
        }
    }

    /// A group of rows, under an optional heading.
    public struct Group: Hashable {
        public let heading: String?
        public let rows: [Row]

        /// Creates a group.
        ///
        /// - Parameters:
        ///   - heading: The group's heading, or `nil` for a group with none.
        ///   - rows: The group's rows, in order.
        public init(heading: String?, rows: [Row]) {
            self.heading = heading
            self.rows = rows
        }
    }

    @Environment(\.interfaceTextSize) private var textSize
    @FocusState private var isFocused: Bool
    private let groups: [Group]
    @Binding private var selection: Selection
    private let look: SectionListLook

    /// Creates the list.
    ///
    /// - Parameters:
    ///   - groups: The groups, in the order they show.
    ///   - selection: The value of the row the list is on. A row's click and the Up and Down Arrows set it.
    ///   - look: How the list shows the row it is on.
    public init(groups: [Group], selection: Binding<Selection>, look: SectionListLook = .selection) {
        self.groups = groups
        _selection = selection
        self.look = look
    }

    public var body: some View {
        switch look {
        case .selection: List(selection: optionalSelection) { sections }.listStyle(.sidebar)
        case .currentPlace:
            List { sections }
                .listStyle(.sidebar)
                .focused($isFocused)
                .onKeyPress(.upArrow) { move(by: -1) }
                .onKeyPress(.downArrow) { move(by: 1) }
        }
    }

    private var sections: some View {
        ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
            if let heading = group.heading {
                Section {
                    rows(of: group)
                } header: {
                    // The system's list keeps its headings at its own size, so another text size sets theirs.
                    Text(verbatim: heading)
                        .font(textSize == TextStyle.baseSize ? nil : TextStyle.subheadline.font(textSize: textSize))
                }
            } else {
                Section {
                    rows(of: group)
                }
            }
        }
    }

    private var optionalSelection: Binding<Selection?> {
        Binding(get: { selection }, set: { if let value = $0 { selection = value } })
    }

    @ViewBuilder private func rows(of group: Group) -> some View {
        ForEach(group.rows, id: \.value) { row in
            switch look {
            case .selection:
                SectionRowView(row: row, textSize: textSize)
                    .tag(row.value)
            case .currentPlace:
                let isCurrent = row.value == selection
                Button {
                    selection = row.value
                    isFocused = true
                } label: {
                    SectionRowView(row: row, textSize: textSize)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .listRowBackground(currentFill(isCurrent))
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
            }
        }
    }

    /// Goes to the row `step` rows away, across the groups, and stays put at either end.
    ///
    /// The list has no system selection to announce, so VoiceOver is told the name of the row it goes to.
    private func move(by step: Int) -> KeyPress.Result {
        let rows = groups.flatMap(\.rows)
        if let index = rows.firstIndex(where: { $0.value == selection }), rows.indices.contains(index + step) {
            selection = rows[index + step].value
            AccessibilityNotification.Announcement(rows[index + step].title).post()
        }
        return .handled
    }

    @ViewBuilder private func currentFill(_ isCurrent: Bool) -> some View {
        if isCurrent {
            RoundedRectangle(cornerRadius: Radius.field)
                .fill(DesignColor.current)
                .keyboardRing(isFocused, radius: Radius.field)
                .padding(.horizontal, Spacing.step8)
        }
    }
}

/// One row of a ``SectionList``.
///
/// At the base size the name and icon are the system's label. Another size sets its own gap and row height, since the
/// system's list does not follow the interface's text size.
private struct SectionRowView<Selection: Hashable>: View {
    let row: SectionList<Selection>.Row
    let textSize: CGFloat

    var body: some View {
        HStack {
            lead
            if let count = row.count {
                Spacer(minLength: Spacing.step8)
                Text(verbatim: "\(count)")
                    .monospacedDigit()
                    .textStyle(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        // The system's list sets its own font and row height, so a size other than the base one sets both.
        .controlFont()
        .frame(minHeight: rowMinHeight)
        // The icons are quiet, as the design draws them, where the system would tint each in the accent.
        .listItemTint(.monochrome)
    }

    private var rowMinHeight: CGFloat? {
        textSize == TextStyle.baseSize ? nil : TextScale.points(RowHeight.sidebar, textSize: textSize)
    }

    @ViewBuilder private var lead: some View {
        if textSize == TextStyle.baseSize {
            Label {
                Text(verbatim: row.title)
            } icon: {
                icon
            }
        } else {
            HStack(spacing: TextScale.points(Spacing.step8, textSize: textSize)) {
                icon.frame(width: TextScale.points(PartSize.icon, textSize: textSize))
                Text(verbatim: row.title)
            }
        }
    }

    @ViewBuilder private var icon: some View {
        switch row.icon {
        case .symbol(let name): Image(systemName: name)
        case .mark: MarfaMark(height: PartSize.smallIcon)
        }
    }
}

#if DEBUG
struct SectionListGallery: View {
    var body: some View {
        SectionList(
            groups: [
                .init(heading: nil, rows: [.init(value: "overview", title: "Overview", icon: .mark)]),
                .init(
                    heading: "What it holds",
                    rows: [
                        .init(value: "types", title: "Types", icon: .symbol("cube"), count: 31),
                        .init(value: "tags", title: "Tags", icon: .symbol("tag"), count: 58),
                    ]),
                .init(
                    heading: "How it runs",
                    rows: [
                        .init(value: "backups", title: "Backups", icon: .symbol("externaldrive.badge.timemachine")),
                        .init(value: "settings", title: "Settings", icon: .symbol("gearshape")),
                    ]),
            ],
            selection: .constant("types")
        )
        .scaledFrame(width: PartSize.sectionList, height: 300)
        .padding(Spacing.step16)
    }
}

#Preview("Light") {
    SectionListGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    SectionListGallery().preferredColorScheme(.dark)
}
#endif
