import SwiftUI

/// Rows in one hairline group: a rounded rectangle on the sheet's color with a hairline edge, and a hairline between
/// each row and the next.
///
/// Home's notices, the ways things arrive in an empty Marfa and the settings rows are drawn in it. Each view in
/// `content` is one row; the group adds no inset, so each row keeps its own height and edges. With no rows, draw no
/// group.
public struct SurfaceGroup<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        Group(subviews: content) { rows in
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 {
                        Rectangle()
                            .fill(DesignColor.line)
                            .frame(height: Spacing.hairline)
                    }
                    row
                }
            }
        }
        .background(DesignColor.sheet)
        .clipShape(.rect(cornerRadius: Radius.surface))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.surface)
                .strokeBorder(DesignColor.line, lineWidth: Spacing.hairline)
                .allowsHitTesting(false)
        }
    }
}

/// A heading, a ``SurfaceGroup`` of rows, and at most one quiet line under the group: a section of a settings page.
///
/// The heading's words and the caption start ``Spacing/textEdge`` in from the group's edge, where a row's words start.
/// A section that is not grouped draws its content bare under the heading, as a usage meter or a table is drawn. The
/// heading can carry a count after its title, and a control at its end.
public struct SurfaceSection<Content: View, Accessory: View>: View {
    private let title: Text?
    private let count: Text?
    private let caption: Text?
    private let grouped: Bool
    private let accessory: Accessory
    private let content: Content

    /// - Parameters:
    ///   - title: The section's name, in the headline style.
    ///   - count: How many the section holds, in the quiet gray after the title.
    ///   - caption: One quiet line under the group, which wraps.
    ///   - grouped: Whether the content sits in a ``SurfaceGroup``. With `false`, it is drawn bare.
    ///   - content: The group's rows, or the bare content.
    ///   - accessory: A control at the heading's end, drawn only with a title. A button is quiet words in Callout; a
    ///     ``CommandButton`` keeps its own look.
    public init(
        _ title: Text? = nil, count: Text? = nil, caption: Text? = nil, grouped: Bool = true,
        @ViewBuilder content: () -> Content, @ViewBuilder accessory: () -> Accessory
    ) {
        self.title = title
        self.count = count
        self.caption = caption
        self.grouped = grouped
        self.accessory = accessory()
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step8) {
            if let title {
                HStack(alignment: .firstTextBaseline) {
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.step8) {
                        title
                            .textStyle(.headline)
                            .foregroundStyle(DesignColor.text)
                        if let count {
                            count
                                .textStyle(.callout)
                                .monospacedDigit()
                                .foregroundStyle(DesignColor.textSecondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: Spacing.step8)
                    accessory.buttonStyle(SectionActionStyle())
                }
                .padding(.horizontal, Spacing.textEdge)
            }
            if grouped {
                SurfaceGroup { content }
            } else {
                content
            }
            if let caption {
                caption
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Spacing.textEdge)
            }
        }
    }
}

extension SurfaceSection where Accessory == SurfaceSectionAction {
    /// - Parameters:
    ///   - title: The section's name, in the headline style.
    ///   - count: How many the section holds, in the quiet gray after the title.
    ///   - caption: One quiet line under the group, which wraps.
    ///   - action: A plain button at the heading's end, such as Show Storage. Drawn only with a title and `onAction`.
    ///   - onAction: What the heading's button does.
    ///   - grouped: Whether the content sits in a ``SurfaceGroup``. With `false`, it is drawn bare.
    ///   - content: The group's rows, or the bare content.
    public init(
        _ title: Text? = nil, count: Text? = nil, caption: Text? = nil, action: Text? = nil,
        onAction: (@MainActor () -> Void)? = nil, grouped: Bool = true, @ViewBuilder content: () -> Content
    ) {
        self.init(
            title, count: count, caption: caption, grouped: grouped, content: content,
            accessory: { SurfaceSectionAction(action: action, onAction: onAction) })
    }
}

/// The quiet look of a button at a section heading's end: plain words in Callout, in the secondary gray.
///
/// It is a button style, not a colour over the heading's end, so a ``CommandButton`` there keeps its own words and fill.
private struct SectionActionStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(configuration)
            .buttonStyle(.plain)
            .textStyle(.callout)
            .foregroundStyle(DesignColor.textSecondary)
    }
}

/// The plain button at the end of the heading of a ``SurfaceSection``, or nothing.
public struct SurfaceSectionAction: View {
    let action: Text?
    let onAction: (@MainActor () -> Void)?

    public var body: some View {
        if let action, let onAction {
            Button(action: onAction) { action }
        }
    }
}

/// A row of a ``SurfaceGroup`` that names a thing: its name, a line under it, and what it shows or does at its end.
///
/// A lead, such as a ``RowTile``, sits before the name; a trailing control, such as a toggle or buttons, after it, at
/// its own size. The line under the name is a ``RowDetail``, or any view such as a ``RowStatus``. The row is at least
/// a settings row high and grows with a line that wraps; the settings window's rows are drawn with it too.
public struct SurfaceRow<Lead: View, Detail: View, Trailing: View>: View {
    private let name: Text
    private let lead: Lead
    private let detail: Detail
    private let trailing: Trailing
    private var fillsTrailing = false

    /// Creates the row.
    ///
    /// - Parameters:
    ///   - name: What the row is.
    ///   - lead: What sits before the name.
    ///   - detail: What sits under the name.
    ///   - trailing: What sits at the row's end.
    public init(
        _ name: Text, @ViewBuilder lead: () -> Lead, @ViewBuilder detail: () -> Detail,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.name = name
        self.lead = lead()
        self.detail = detail()
        self.trailing = trailing()
    }

    public var body: some View {
        Group {
            if fillsTrailing {
                NameAndControls(alignment: .center, spacing: Spacing.step16) {
                    HStack(spacing: 0) {
                        lead.padding(.trailing, Spacing.step12)
                        nameAndDetail
                    }
                    HStack(spacing: Spacing.step8) { trailing }
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            } else {
                HStack(spacing: 0) {
                    lead.padding(.trailing, Spacing.step12)
                    nameAndDetail.frame(maxWidth: .infinity, alignment: .leading)
                    trailing
                        .fixedSize()
                        .padding(.leading, Spacing.step16)
                }
            }
        }
        .padding(.vertical, Spacing.step8)
        .padding(.horizontal, Spacing.textEdge)
        .scaledFrame(minHeight: RowHeight.settings)
    }

    private var nameAndDetail: some View {
        VStack(alignment: .leading, spacing: Spacing.tight) {
            name.textStyle(.body).foregroundStyle(DesignColor.text)
            detail
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

extension SurfaceRow {
    /// The row with its name at its own width and its trailing controls taking the room left, as a row of pop-ups whose
    /// first grows with the row.
    ///
    /// When the controls would leave the name too little room, as at a large text size, they go under it
    /// (``NameAndControls``).
    public func fillingTrailing() -> Self {
        var row = self
        row.fillsTrailing = true
        return row
    }
}

extension SurfaceRow where Detail == RowDetail? {
    /// Creates the row with a plain line under its name.
    ///
    /// - Parameters:
    ///   - name: What the row is.
    ///   - detail: One line under it, in the secondary color.
    ///   - lead: What sits before the name.
    ///   - trailing: What sits at the row's end.
    public init(
        _ name: Text, detail: Text? = nil, @ViewBuilder lead: () -> Lead, @ViewBuilder trailing: () -> Trailing
    ) {
        self.init(name, lead: lead, detail: { detail.map { RowDetail($0) } }, trailing: trailing)
    }
}

extension SurfaceRow where Lead == EmptyView, Detail == RowDetail?, Trailing == EmptyView {
    /// Creates a row with only its name and the line under it.
    public init(_ name: Text, detail: Text? = nil) {
        self.init(name, detail: detail, lead: { EmptyView() }, trailing: { EmptyView() })
    }
}

extension SurfaceRow where Lead == EmptyView, Detail == RowDetail? {
    /// Creates a row with a trailing control and no lead.
    public init(_ name: Text, detail: Text? = nil, @ViewBuilder trailing: () -> Trailing) {
        self.init(name, detail: detail, lead: { EmptyView() }, trailing: trailing)
    }
}

extension SurfaceRow where Lead == EmptyView {
    /// Creates a row with any view under its name, a trailing control and no lead.
    public init(_ name: Text, @ViewBuilder detail: () -> Detail, @ViewBuilder trailing: () -> Trailing) {
        self.init(name, lead: { EmptyView() }, detail: detail, trailing: trailing)
    }
}

/// The colour of a ``RowDetail``.
public enum RowDetailTone: Sendable {
    /// The secondary gray.
    case quiet
    /// Something needs the person: orange, never red.
    case needsYou
}

/// The line under the name of a ``SurfaceRow``, in the callout style.
///
/// It wraps, or with `cutsInMiddle` stays on one line cut in the middle, as a path to a file is.
public struct RowDetail: View {
    private let text: Text
    private let tone: RowDetailTone
    private let cutsInMiddle: Bool

    public init(_ text: Text, tone: RowDetailTone = .quiet, cutsInMiddle: Bool = false) {
        self.text = text
        self.tone = tone
        self.cutsInMiddle = cutsInMiddle
    }

    public var body: some View {
        text
            .textStyle(.callout)
            .foregroundStyle(tone == .needsYou ? DesignColor.needsYou : DesignColor.textSecondary)
            .lineLimit(cutsInMiddle ? 1 : nil)
            .truncationMode(.middle)
    }
}

/// The square before the name of a ``SurfaceRow`` that holds its icon: a ``Tile`` of the regular size.
public struct RowTile: View {
    private let mark: String?
    private let symbol: Symbol

    public init(_ symbol: Symbol) {
        self.init(mark: nil, fallback: symbol)
    }

    /// A tile holding `mark`, a Marfa icon ID such as a plugin's mark, or `fallback` when it names no icon.
    public init(mark: String?, fallback: Symbol) {
        self.mark = mark
        self.symbol = fallback
    }

    public var body: some View {
        Tile(mark: mark, fallback: symbol)
    }
}

/// How a ``RowStatus`` stands, which sets what sits before its words.
///
/// A dot, or a spinner, is drawn only for what is under way or needs the person. A good outcome is plain words.
public enum RowStatusTone: Sendable, Hashable {
    /// Plain words and no dot: a good outcome, such as Running or Up to date, or nothing happening at all.
    case quiet
    /// An orange dot: it needs the person, or it failed. The words are orange with `says`.
    case needsYou
    /// A small spinner in the system's accent in place of the dot: work is under way.
    case working
}

/// How something is doing, in a row: plain words for a good outcome, a dot for what needs the person, and a spinner
/// while work is under way.
///
/// The words are in the secondary gray, or orange too with `says` when the status needs the person.
public struct RowStatus: View {
    private let words: Text
    private let tone: RowStatusTone
    private let says: Bool

    /// - Parameters:
    ///   - words: What the status says, such as "Installing".
    ///   - tone: How it stands.
    ///   - says: Whether the words take the orange of ``RowStatusTone/needsYou`` too.
    public init(_ words: Text, tone: RowStatusTone = .quiet, says: Bool = false) {
        self.words = words
        self.tone = tone
        self.says = says
    }

    public var body: some View {
        HStack(spacing: Spacing.step6) {
            switch tone {
            case .quiet: EmptyView()
            case .working: ProgressView().controlSize(.mini)
            case .needsYou:
                Circle().fill(DesignColor.attention).frame(width: PartSize.statusDot, height: PartSize.statusDot)
            }
            words
                .textStyle(.callout)
                .foregroundStyle(says && tone == .needsYou ? DesignColor.needsYou : DesignColor.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }

}

#if DEBUG
struct SurfaceGroupGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step24) {
            SurfaceGroup {
                row("Show the formatting bar", value: "On")
                row("Text size", value: "15")
                row("Keep deleted items for", value: "60 days")
            }
            SurfaceGroup {
                row("One row alone", value: "640 MB")
            }
            SurfaceGroup {
                SurfaceRow(Text(verbatim: "Its files"), detail: Text(verbatim: "In marfa-server, in your home folder."))
                SurfaceRow(Text(verbatim: "Marfa 0.0.137"), detail: Text(verbatim: "Running.")) {
                    RowTile(.server)
                } trailing: {
                    CommandButton(.done, isSmall: true, action: nothing)
                }
            }
            SurfaceGroup {
                SurfaceRow(Text(verbatim: "Connector host")) {
                    RowTile(.devices)
                } detail: {
                    RowStatus(
                        Text(verbatim: "It couldn’t be installed. The log says why."), tone: .needsYou, says: true)
                } trailing: {
                    CommandButton(.done, isSmall: true, action: nothing)
                }
                SurfaceRow(Text(verbatim: "Connector host 0.4.1"), detail: Text(verbatim: "Linked to your Marfa.")) {
                    RowTile(.devices)
                } trailing: {
                    RowStatus(Text(verbatim: "Updating to 0.4.2"), tone: .working)
                }
                SurfaceRow(Text(verbatim: "A path"), detail: nil) {
                    EmptyView()
                } trailing: {
                    RowStatus(Text(verbatim: "Running"), tone: .quiet)
                }
                SurfaceRow(Text(verbatim: "A path that is cut")) {
                    RowDetail(
                        Text(verbatim: "/Users/mira/Library/Application Support/Marfa/Connector Host/logs"),
                        cutsInMiddle: true)
                } trailing: {
                    EmptyView()
                }
            }
            SurfaceGroup {
                SurfaceRow(Text(verbatim: "Bookmark")) {
                    PopUp(Text(verbatim: "Type"), selection: .constant("bookmark"), width: .full) {
                        Text(verbatim: "Bookmark").tag("bookmark")
                    }
                    .scaledFrame(maxWidth: ControlWidth.text)
                    PopUp(Text(verbatim: "Tier"), selection: .constant("feed")) {
                        Text(verbatim: "Feed").tag("feed")
                    }
                    Toggle(isOn: .constant(true)) { Text(verbatim: "Bookmark") }.toggleStyle(.switch).labelsHidden()
                }
                .fillingTrailing()
            }
            SurfaceGroup {
                ChoiceRow(
                    Text(verbatim: "On this Mac"), detail: Text(verbatim: "Install Marfa here, for this Mac only."),
                    minHeight: PartSize.setupChoice, action: nothing)
                ChoiceRow(
                    Text(verbatim: "Drop files"), detail: Text(verbatim: "Into this window."), symbol: .upload,
                    action: nothing)
            }
        }
        .frame(width: 480)
        .padding(Spacing.step24)
        .background(DesignColor.sheet)
    }

    private func row(_ name: String, value: String) -> some View {
        HStack {
            Text(verbatim: name).foregroundStyle(DesignColor.text)
            Spacer(minLength: Spacing.step12)
            Text(verbatim: value).foregroundStyle(DesignColor.textSecondary)
        }
        .textStyle(.body)
        .padding(.horizontal, Spacing.textEdge)
        .scaledFrame(minHeight: RowHeight.settings)
    }
}

#Preview("Light") {
    SurfaceGroupGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    SurfaceGroupGallery().preferredColorScheme(.dark)
}
#endif
