import SwiftUI

/// The floating panel: ``PartSize/panel`` wide, it says where the item is, then shows the item's facts and sections.
///
/// It floats over the page, 8 in from the sheet's edges: place it with `floatingPanel(isShown:_:)`. Its body is 16 in with its
/// parts 16 apart, and scrolls when it is taller than the window. Put what says where the item is first
/// (``PanelPlace``), then the item's facts, then a ``PanelSection`` for each of the rest. It is solid or Liquid
/// Glass, as the `interfaceStyle` environment value says.
///
/// In a wide window the panel sits fixed beside the page instead, in the system's inspector: use `fixedPanel(isPresented:onCustomise:content:)`.
public struct Panel<Content: View>: View {
    private let onCustomise: (@MainActor () -> Void)?
    private let content: Content

    /// Creates a panel.
    ///
    /// - Parameters:
    ///   - onCustomise: Opens the choice of what the panel shows. With `nil`, the panel has no foot.
    ///   - content: The panel's parts.
    public init(onCustomise: (@MainActor () -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.onCustomise = onCustomise
        self.content = content()
    }

    public var body: some View {
        PanelBody(onCustomise: onCustomise) { content }
            .scaledFrame(width: PartSize.panel)
            .clipShape(.rect(cornerRadius: Radius.float))
            .floatingSurface(in: RoundedRectangle(cornerRadius: Radius.float), shadow: .float)
    }
}

/// What the floating and the fixed panel share: the scrolling body and the foot.
struct PanelBody<Content: View>: View {
    let onCustomise: (@MainActor () -> Void)?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.step16) {
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.step16)
            }
            .scrollBounceBehavior(.basedOnSize)
            if let onCustomise {
                Divider()
                HStack {
                    CommandButton(.plain, isSmall: true, minimumWidth: 0, action: onCustomise) {
                        Label(.customizePanel, symbol: .checklist)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Spacing.step12)
                .scaledFrame(height: PartSize.panelFoot)
            }
        }
        .textStyle(.body)
        .foregroundStyle(DesignColor.text)
    }
}

private struct FloatingPanelPlacement<Panel: View>: ViewModifier {
    @Environment(\.interfaceTextSize) private var textSize
    let isShown: Bool
    let panel: Panel

    func body(content: Content) -> some View {
        content
            .environment(
                \.floatingPanelRoom, isShown ? TextScale.points(PartSize.panel, textSize: textSize) + Spacing.step8 : 0
            )
            .overlay(alignment: .topTrailing) {
                panel
                    .padding([.trailing, .bottom], Spacing.step8)
                    .padding(.top, TextScale.points(PartSize.bar, textSize: textSize) + Spacing.step4)
            }
    }
}

private struct FloatingPanelClearance: ViewModifier {
    @Environment(\.floatingPanelRoom) private var panelRoom

    func body(content: Content) -> some View {
        // The room is taken here, so a bottom bar inside has no panel left to keep clear of.
        content
            .environment(\.floatingPanelRoom, 0)
            .padding(.trailing, panelRoom)
    }
}

extension View {
    /// Floats a panel over this page, at its trailing side: 8 in from the page's side and foot, and from its top just
    /// under an item's bar.
    ///
    /// - Parameters:
    ///   - isShown: Whether `panel` draws a panel now. A folded bottom bar on the page then sits clear of it.
    ///   - panel: The panel, or nothing while it is hidden.
    public func floatingPanel(isShown: Bool, @ViewBuilder _ panel: () -> some View) -> some View {
        modifier(FloatingPanelPlacement(isShown: isShown, panel: panel()))
    }

    /// Lays this part of the page out in the room a floating panel over the page leaves, such as an editor and its
    /// formatting bar, so the panel covers none of it.
    public func clearOfFloatingPanel() -> some View {
        modifier(FloatingPanelClearance())
    }

    /// Shows the panel fixed beside this page, in the system's own inspector, ``PartSize/panel`` wide.
    ///
    /// The system draws the inspector's animation, and the window's toolbar button and the Mac's Show Inspector
    /// command can drive `isPresented`. The panel draws its own ground, ``DesignColor/panel`` for every window tint,
    /// with a hairline at its leading edge. The page takes the window's height, so it lays out its own overflow. Use
    /// `floatingPanel(isShown:_:)` with ``Panel`` for the panel that floats.
    ///
    /// - Parameters:
    ///   - isPresented: Whether the panel shows.
    ///   - onCustomise: Opens the choice of what the panel shows. With `nil`, the panel has no foot.
    ///   - content: The panel's parts.
    public func fixedPanel(
        isPresented: Binding<Bool>, onCustomise: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: @escaping () -> some View
    ) -> some View {
        // Beside the inspector's split view, a page at a large text size asks for more height than the window has and
        // pushes its bar out of the top; it takes the height it is given instead.
        frame(minHeight: 0, maxHeight: .infinity, alignment: .top).inspector(isPresented: isPresented) {
            PanelBody(onCustomise: onCustomise) { content() }
                .background(DesignColor.panel, ignoresSafeAreaEdges: .all)
                .overlay(alignment: .leading) {
                    Rectangle().fill(DesignColor.line).frame(width: Spacing.hairline).ignoresSafeArea()
                }
                .modifier(PanelColumnWidth())
        }
    }
}

/// The fixed panel's one width, ``PartSize/panel`` at the interface's text size.
private struct PanelColumnWidth: ViewModifier {
    @Environment(\.interfaceTextSize) private var textSize

    func body(content: Content) -> some View {
        let width = TextScale.points(PartSize.panel, textSize: textSize)
        content.inspectorColumnWidth(min: width, ideal: width, max: width)
    }
}

/// Where the panel says an item is.
public enum PanelPlaceChoice: Sendable, CaseIterable {
    case library, feed

    /// The place's name.
    public var name: Words { self == .library ? .library : .feed }

    /// The place's icon.
    public var symbol: Symbol { self == .library ? .library : .feed }
}

/// Where the item is: Library or Feed, as a pop-up the width of the panel, with one quiet line under it when there is
/// something to say, such as "Moves to the bin in 26 days".
public struct PanelPlace: View {
    private let place: PanelPlaceChoice
    private let note: Text?
    private let onChoose: @MainActor (PanelPlaceChoice) -> Void

    /// Creates the place.
    ///
    /// - Parameters:
    ///   - place: Where the item is.
    ///   - note: The quiet line.
    ///   - onChoose: Moves the item to the place the person chose.
    public init(
        _ place: PanelPlaceChoice, note: Text? = nil, onChoose: @escaping @MainActor (PanelPlaceChoice) -> Void
    ) {
        self.place = place
        self.note = note
        self.onChoose = onChoose
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step8) {
            Menu {
                Picker(selection: Binding(get: { place }, set: { onChoose($0) })) {
                    ForEach(PanelPlaceChoice.allCases, id: \.self) { choice in
                        Label(choice.name, symbol: choice.symbol).tag(choice)
                    }
                } label: {
                    Text(Words.items)
                }
                .pickerStyle(.inline)
                .menuItemIcons()
                .labelsHidden()
            } label: {
                QuietPopUpFace(Label(place.name, symbol: place.symbol))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .menuName(Text(Words.place), value: Text(place.name))
            if let note {
                note
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.textSecondary)
            }
        }
    }
}

/// The face of the panel's pop-up: the quiet control fill, 26 high with 6-point corners, the choice and a chevron pair.
///
/// The system's pop-up draws a mid gray in light and a white bar in a dark render, so the panel draws its own face and
/// lets the system draw the menu.
struct QuietPopUpFace<Choice: View>: View {
    private let choice: Choice

    init(_ choice: Choice) {
        self.choice = choice
    }

    var body: some View {
        HStack(spacing: Spacing.step8) {
            choice
                .lineLimit(1)
            Spacer(minLength: 0)
            SymbolIcon(.chevronUpDown, size: PartSize.chevron)
                .foregroundStyle(DesignColor.textSecondary)
        }
        .textStyle(.body)
        .foregroundStyle(DesignColor.text)
        .padding(.horizontal, Spacing.step8)
        .frame(maxWidth: .infinity)
        .scaledFrame(height: PartSize.value)
        .background(DesignColor.controlFill, in: .rect(cornerRadius: Radius.input))
        .contentShape(.rect(cornerRadius: Radius.input))
    }
}

/// A section of the panel: its name with its count, a button to add to it, then its body.
///
/// A section sits above a hairline, with 16 above its name and its count 8 after it, in 13 point on the name's
/// baseline. A section with nothing in it is not drawn, unless what is missing is worth saying in one quiet line.
public struct PanelSection<Content: View, AddPopover: View>: View {
    private let title: Words
    private let count: Int?
    private let showsRule: Bool
    private let onAdd: (@MainActor () -> Void)?
    private let isAddShown: Binding<Bool>?
    private let addPopover: AddPopover
    private let content: Content

    /// Creates a section whose add button opens a popover under it.
    ///
    /// - Parameters:
    ///   - title: The section's name.
    ///   - count: How many the section holds, shown after its name.
    ///   - showsRule: Whether a hairline is above the section. Pass `false` when nothing is above it in the panel.
    ///   - onAdd: Adds to the section. With `nil`, the section has no button.
    ///   - isAddShown: Whether the popover shows. It opens below the add button, which the section does not set.
    ///   - addPopover: The popover's content.
    ///   - content: The section's body.
    public init(
        _ title: Words, count: Int? = nil, showsRule: Bool = true, onAdd: (@MainActor () -> Void)? = nil,
        isAddShown: Binding<Bool>, @ViewBuilder addPopover: () -> AddPopover, @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.count = count
        self.showsRule = showsRule
        self.onAdd = onAdd
        self.isAddShown = isAddShown
        self.addPopover = addPopover()
        self.content = content()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.step16) {
            if showsRule {
                Divider()
            }
            VStack(alignment: .leading, spacing: Spacing.step6) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.step8) {
                    Text(title).textStyle(.headline)
                    if let count {
                        Text(count, format: .number)
                            .textStyle(.body)
                            .monospacedDigit()
                            .foregroundStyle(DesignColor.textSecondary)
                    }
                    Spacer(minLength: 0)
                    if let onAdd {
                        addButton(onAdd)
                    }
                }
                .scaledFrame(height: PartSize.label)
                content
            }
        }
    }
}

extension PanelSection {
    @ViewBuilder fileprivate func addButton(_ onAdd: @escaping @MainActor () -> Void) -> some View {
        if let isAddShown {
            IconButton(.plus, .add, size: .small, action: onAdd)
                .accessibilityLabel(Text(Words.addProperty(title.string)))
                .popover(isPresented: isAddShown, arrowEdge: .bottom) { addPopover }
        } else {
            IconButton(.plus, .add, size: .small, action: onAdd)
                .accessibilityLabel(Text(Words.addProperty(title.string)))
        }
    }
}

extension PanelSection where AddPopover == EmptyView {
    /// Creates a section: its name with its count, a button to add to it, then its body.
    ///
    /// - Parameters:
    ///   - title: The section's name.
    ///   - count: How many the section holds, shown after its name.
    ///   - showsRule: Whether a hairline is above the section. Pass `false` when nothing is above it in the panel.
    ///   - onAdd: Adds to the section. With `nil`, the section has no button.
    ///   - content: The section's body.
    public init(
        _ title: Words, count: Int? = nil, showsRule: Bool = true, onAdd: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.count = count
        self.showsRule = showsRule
        self.onAdd = onAdd
        self.isAddShown = nil
        self.addPopover = EmptyView()
        self.content = content()
    }
}

/// The item's facts in the panel, two to a line: a quiet label over its value.
public struct PanelFacts: View {
    private let facts: [Fact]

    private struct Fact: Identifiable {
        var id: Int
        var label: Text
        var value: Text
    }

    /// Creates the facts from each one's label and value, in the order they are shown.
    ///
    /// A long value wraps within its half of the panel.
    public init(_ facts: [(label: Text, value: Text)]) {
        self.facts = facts.enumerated().map { Fact(id: $0.offset, label: $0.element.label, value: $0.element.value) }
    }

    public var body: some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: Spacing.step12, alignment: .topLeading),
                GridItem(.flexible(), alignment: .topLeading),
            ],
            alignment: .leading, spacing: Spacing.related
        ) {
            ForEach(facts) { fact in
                VStack(alignment: .leading, spacing: Spacing.tight) {
                    fact.label
                        .textStyle(.callout)
                        .foregroundStyle(DesignColor.textSecondary)
                    fact.value
                }
            }
        }
    }
}

/// One item that a link names, as a row in ``PanelLinks``.
public struct PanelLink: Identifiable, Sendable {
    public var id: String
    public var name: String
    /// The item type's icon ID, such as `lucide:sticky-note`.
    public var icon: String?
    public var family: TypeFamily

    public init(id: String, name: String, icon: String?, family: TypeFamily) {
        self.id = id
        self.name = name
        self.icon = icon
        self.family = family
    }
}

/// The links of one kind, such as In Collection or Referenced By.
public struct PanelLinkGroup: Identifiable {
    public var id: String
    /// How the items link, in the quiet callout style.
    public var label: Text
    public var links: [PanelLink]
    /// How many more there are than `links` holds.
    ///
    /// A quiet "N more" row closes the group. Zero for none.
    public var more: Int
    /// Whether `more` is every item left.
    ///
    /// Where it is not, the row says "And more" and gives no number.
    public var moreIsCounted: Bool

    public init(id: String, label: Text, links: [PanelLink], more: Int = 0, moreIsCounted: Bool = true) {
        self.id = id
        self.label = label
        self.links = links
        self.more = more
        self.moreIsCounted = moreIsCounted
    }
}

/// An item's links in the panel, grouped by how they link.
///
/// Each group's label is in the callout style, above its rows; each item is a row ``RowHeight/small`` high with its
/// type's icon before its name, which is cut with an ellipsis. A long group shows its first items and ends in "N more". With
/// `onOpen`, a row opens its item.
public struct PanelLinks: View {
    private let groups: [PanelLinkGroup]
    private let onOpen: (@MainActor (PanelLink.ID) -> Void)?

    public init(_ groups: [PanelLinkGroup], onOpen: (@MainActor (PanelLink.ID) -> Void)? = nil) {
        self.groups = groups
        self.onOpen = onOpen
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(groups) { group in
                group.label
                    .textStyle(.callout)
                    .foregroundStyle(DesignColor.textSecondary)
                    .padding(.top, Spacing.step6)
                    .padding(.bottom, Spacing.tight)
                ForEach(group.links) { link in
                    if let onOpen {
                        Button {
                            onOpen(link.id)
                        } label: {
                            row(link)
                        }
                        .buttonStyle(.plain)
                    } else {
                        row(link)
                    }
                }
                if group.more > 0 || !group.moreIsCounted {
                    Text(group.moreIsCounted ? Words.andMore(group.more) : Words.andMoreUncounted.text)
                        .foregroundStyle(DesignColor.textSecondary)
                        .scaledFrame(height: RowHeight.small)
                }
            }
        }
    }

    private func row(_ link: PanelLink) -> some View {
        HStack(spacing: Spacing.step8) {
            TypeIcon(link.icon, family: link.family, size: PartSize.icon)
            Text(verbatim: link.name)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .scaledFrame(height: RowHeight.small)
        .contentShape(.rect)
    }
}

/// The headings of an item's text, in the panel: 6 apart, 10 in behind a hairline, with the one in view in primary
/// words and the rest quiet.
///
/// Each heading steps in by its level below the shallowest heading the text holds, so in a text with no level-1
/// heading, the level-2 headings sit at the hairline. With `onSelect`, each heading is a button that goes to it.
public struct Outline: View {
    /// A heading of the text.
    public struct Heading: Hashable, Sendable {
        /// 1 to 6.
        public var level: Int
        public var text: String

        public init(level: Int, text: String) {
            self.level = level
            self.text = text
        }
    }

    private let headings: [Heading]
    private let current: Int?
    private let onSelect: (@MainActor (Int) -> Void)?

    /// Creates the outline.
    ///
    /// - Parameters:
    ///   - headings: The headings, in order.
    ///   - current: The index of the heading in view.
    ///   - onSelect: Goes to the heading at an index, or `nil` where nothing shows the text to go to.
    public init(_ headings: [Heading], current: Int? = nil, onSelect: (@MainActor (Int) -> Void)? = nil) {
        self.headings = headings
        self.current = current
        self.onSelect = onSelect
    }

    public var body: some View {
        let shallowest = headings.map(\.level).min() ?? 1
        VStack(alignment: .leading, spacing: Spacing.step6) {
            ForEach(headings.indices, id: \.self) { index in
                let heading = headings[index]
                row(heading, index: index)
                    .foregroundStyle(index == current ? DesignColor.text : DesignColor.textSecondary)
                    .padding(.leading, CGFloat(heading.level - shallowest) * Spacing.nestedStep)
                    .accessibilityValue(Text(Words.headingLevel(heading.level)))
                    .accessibilityAddTraits(index == current ? .isSelected : [])
            }
        }
        .padding(.top, Spacing.tight)
        .padding(.leading, Spacing.related)
        .overlay(alignment: .leading) {
            Rectangle().fill(DesignColor.line).frame(width: Spacing.hairline)
        }
    }

    @ViewBuilder private func row(_ heading: Heading, index: Int) -> some View {
        if let onSelect {
            Button {
                onSelect(index)
            } label: {
                Text(verbatim: heading.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        } else {
            Text(verbatim: heading.text)
        }
    }
}

/// A tag, as a small label: 20 high on the gray control fill.
struct TagLabel: View {
    private let name: Text

    init(_ name: Text) {
        self.name = name
    }

    var body: some View {
        name
            .textStyle(.callout)
            .foregroundStyle(DesignColor.text)
            .lineLimit(1)
            .padding(.horizontal, Spacing.tagInset)
            .scaledFrame(height: PartSize.label)
            .background(DesignColor.controlFill, in: .rect(cornerRadius: Radius.label))
    }
}

/// An item's tags, side by side, wrapping onto the next line 6 below.
public struct Tags: View {
    private let tags: [String]

    public init(_ tags: [String]) {
        self.tags = tags
    }

    public var body: some View {
        FlowLayout(spacing: Spacing.step6) {
            ForEach(tags, id: \.self) { tag in
                TagLabel(Text(verbatim: tag))
            }
        }
    }
}

/// Lays its views out in lines, left to right, starting a new line when the next one does not fit.
///
/// Each line sits at the leading or trailing edge, as `alignment` says. A view wider than the width given is offered
/// that width, so it never reaches past the layout.
public struct FlowLayout: Layout {
    var spacing: CGFloat
    var alignment: HorizontalAlignment = .leading

    /// Creates the layout.
    ///
    /// - Parameters:
    ///   - spacing: The space between views, across and down.
    ///   - alignment: Which edge each line sits at.
    public init(spacing: CGFloat, alignment: HorizontalAlignment = .leading) {
        self.spacing = spacing
        self.alignment = alignment
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let arrangement = arrange(width: bounds.width, subviews: subviews)
        for (index, subview) in subviews.enumerated() {
            let frame = arrangement.frames[index]
            let slack = alignment == .trailing ? bounds.width - arrangement.lineWidths[arrangement.lines[index]] : 0
            subview.place(
                at: CGPoint(x: bounds.minX + slack + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(
        width: CGFloat, subviews: Subviews
    ) -> (size: CGSize, frames: [CGRect], lines: [Int], lineWidths: [CGFloat]) {
        var frames: [CGRect] = []
        var lines: [Int] = []
        var lineWidths: [CGFloat] = [0]
        var x: CGFloat = 0
        var y: CGFloat = 0
        var lineHeight: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width {
                size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            }
            if x > 0, x + size.width > width {
                x = 0
                y += lineHeight + spacing
                lineHeight = 0
                lineWidths.append(0)
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            lines.append(lineWidths.count - 1)
            lineWidths[lineWidths.count - 1] = x + size.width
            x += size.width + spacing
            lineHeight = max(lineHeight, size.height)
        }
        let widest = lineWidths.max() ?? 0
        return (CGSize(width: widest, height: y + lineHeight), frames, lines, lineWidths)
    }
}

#if DEBUG
// periphery:ignore - its @State is read only through its `$` binding, which Periphery does not count
struct PanelGallery: View {
    @State private var showsFixed = true

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.step32) {
            Panel(onCustomise: nothing) { sample }
            Panel {
                PanelSection(.tags, showsRule: false) {
                    Text(verbatim: "Marfa found no text.")
                        .foregroundStyle(DesignColor.textSecondary)
                }
            }
            .frame(height: 120)
            Panel {
                PanelPlace(.feed, onChoose: { _ in })
                Outline(
                    [
                        .init(level: 2, text: "Where to stay"), .init(level: 2, text: "Getting about"),
                        .init(level: 3, text: "Trams"), .init(level: 2, text: "What to eat"),
                    ], current: 1, onSelect: { _ in })
                Tags(["travel", "lisbon", "2027", "food", "a tag long enough to start the next line", "trains"])
            }
            Color.clear
                .frame(width: 320, height: 420)
                .fixedPanel(isPresented: $showsFixed, onCustomise: nothing) { sample }
                .frame(width: 620)
        }
        .frame(height: 560)
        .padding(Spacing.step32)
        .background(DesignColor.sheet)
    }

    @ViewBuilder private var sample: some View {
        PanelPlace(.library, note: Text(Words.movesToBin(inDays: 26)), onChoose: { _ in })
        PanelFacts([
            (Text(Words.sortCreated), Text(verbatim: "2 Dec, 09:14")),
            (Text(Words.sortEdited), Text(verbatim: "Today, 09:14")),
            (Text(Words.groupSource), Text(verbatim: "Marfa Browser")),
            (Text(Words.groupType), Text(verbatim: "A value long enough to wrap within its half of the panel")),
        ])
        PanelSection(.links, count: 4, onAdd: nothing) {
            PanelLinks([
                PanelLinkGroup(
                    id: "collection", label: Text(Words.inCollection),
                    links: [
                        PanelLink(
                            id: "1", name: "Lisbon, May 2027", icon: "lucide:layers",
                            family: .of(type: "core.collection"))
                    ]),
                PanelLinkGroup(
                    id: "about", label: Text(Words.about),
                    links: [
                        PanelLink(
                            id: "2", name: "Flights, with a name too long to fit in the panel's width",
                            icon: "lucide:bookmark", family: .of(type: "core.bookmark")),
                        PanelLink(
                            id: "3", name: "Inês", icon: "lucide:user", family: .of(type: "core.entity.person")),
                    ], more: 1),
            ])
        }
        PanelSection(.tags, count: 3, onAdd: nothing) {
            Tags(["travel", "lisbon", "2027"])
        }
    }
}

#Preview("Light") {
    PanelGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    PanelGallery().preferredColorScheme(.dark)
}

#Preview("Glass") {
    PanelGallery().environment(\.interfaceStyle, .glass)
}
#endif
