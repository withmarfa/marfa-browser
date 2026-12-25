import BrowserDesign
import Marfa
import SwiftUI

/// The types the Marfa holds, grouped by where each came from, and the page of one type that a row opens.
///
/// The list takes the keyboard as one, from a click on a row or from Tab, whatever the keyboard navigation setting.
/// The arrow keys then move between the rows and show or hide subtypes, and Return or Space opens the row's type.
struct TypesPage: View {
    let surface: OwnerSurface
    @State private var openID: String?
    @State private var cursor: TypeListCursor
    @State private var hoveredID: String?
    @State private var isCreating = false
    @FocusState private var listHasKeyboard: Bool

    /// - Parameters:
    ///   - surface: The owner's Marfa.
    ///   - collapsed: The types whose subtypes start hidden.
    ///   - hoveredID: The type the pointer starts over, as a picture of the page draws it.
    ///   - keyboardOn: The type the keyboard starts on, with the list holding the keyboard, as it is back from that
    ///     type's page.
    init(surface: OwnerSurface, collapsed: Set<String> = [], hoveredID: String? = nil, keyboardOn: String? = nil) {
        self.surface = surface
        _cursor = State(initialValue: TypeListCursor(current: keyboardOn, collapsed: collapsed))
        _hoveredID = State(initialValue: hoveredID)
    }

    var body: some View {
        if let openID {
            TypePage(surface: surface, id: openID, back: { self.openID = nil })
        } else {
            list
                .sheet(isPresented: $isCreating) {
                    NewTypeSheet(surface: surface, isPresented: $isCreating) { id in open(id) }
                        .presentationPreventsAppTermination(false)
                }
        }
    }

    private var list: some View {
        let types = surface.models.types
        return OwnerPageView(
            surface: surface, page: .types, hasContent: !types.rows.isEmpty,
            load: types.load, reload: types.reload
        ) {
            head
        } content: {
            ScrollViewReader { scroller in
                VStack(alignment: .leading, spacing: Spacing.section) {
                    ForEach(TypeGroup.listOrder, id: \.self) { group in
                        let rows = types.rows(in: group)
                        let lines = TypesModel.lines(of: rows, collapsed: cursor.collapsed)
                        if !lines.isEmpty {
                            SurfaceSection(group.heading) {
                                ForEach(lines) { line in
                                    typeRow(line, subtypes: TypesModel.subtypeCount(line.id, in: rows), in: types)
                                }
                            }
                        }
                    }
                }
                .focusable()
                .focusEffectDisabled()
                .focused($listHasKeyboard)
                .onKeyPress(.upArrow) { press(.up, in: types, scroller) }
                .onKeyPress(.downArrow) { press(.down, in: types, scroller) }
                .onKeyPress(.leftArrow) { press(.left, in: types, scroller) }
                .onKeyPress(.rightArrow) { press(.right, in: types, scroller) }
                .onKeyPress(keys: [.return, .space]) { _ in
                    guard let id = cursor.current else { return .ignored }
                    open(id)
                    return .handled
                }
                // Back from a type's page, the list takes the keyboard again on the type it opened.
                .onAppear { if cursor.current != nil { listHasKeyboard = true } }
            }
        }
    }

    /// Moves the keyboard or shows or hides subtypes, and scrolls to the type the keyboard moves to.
    ///
    /// The list has no system selection to announce, so VoiceOver is told the name of the type it moves to.
    private func press(_ key: TypeListCursor.Key, in types: TypesModel, _ scroller: ScrollViewProxy) -> KeyPress.Result
    {
        let was = cursor.current
        cursor.press(key, in: types.rows)
        if let id = cursor.current, id != was {
            scroller.scrollTo(id)
            if let row = types.row(id) { AccessibilityNotification.Announcement(row.title).post() }
        }
        return .handled
    }

    private func open(_ id: String) {
        cursor.current = id
        openID = id
    }

    private var head: some View {
        let types = surface.models.types
        return MarfaHead(
            Text(Words.sectionTypes.string), count: Text(verbatim: "\(types.rows.count)")
        ) {
            // Opens with the draft kept from before; Cancel and a made type empty it.
            CommandButton(symbol: .plus) {
                isCreating = true
            } label: {
                Text(Words.typeNewButton.string)
            }
            .ownerWriteControl(needs: .schemaWrite)
        }
    }

    /// One type: its icon, its name, its ID and how many items it has.
    ///
    /// A click on the row opens the type. It sits one step in, at ``Spacing/nestedStep``, for each step it is below its
    /// parent. A type with subtypes shows how many after its name; under the pointer its icon becomes a chevron that
    /// shows or hides them, and VoiceOver's actions do the same. While the list has the keyboard, the row it is on is
    /// filled as current and ringed.
    private func typeRow(_ line: TypeListLine, subtypes: Int, in types: TypesModel) -> some View {
        let row = line.row
        let isOpen = !cursor.collapsed.contains(row.id)
        let isHovered = hoveredID == row.id
        let hasKeyboard = listHasKeyboard && cursor.current == row.id
        let inset = Spacing.textEdge + CGFloat(line.depth) * Spacing.nestedStep
        return HStack(spacing: 0) {
            if subtypes > 0 {
                Button {
                    cursor.toggle(row.id, in: types.rows)
                    cursor.current = row.id
                    listHasKeyboard = true
                } label: {
                    Group {
                        if isHovered {
                            SymbolIcon(isOpen ? .chevronDown : .forward, size: PartSize.chevron, box: PartSize.icon)
                                .foregroundStyle(DesignColor.textSecondary)
                        } else {
                            typeIcon(row, in: types)
                        }
                    }
                    .padding(.leading, inset)
                    .padding(.trailing, Spacing.step12)
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .focusable(false)
                .accessibilityHidden(true)
            }
            Button {
                open(row.id)
            } label: {
                HStack(spacing: 0) {
                    if subtypes == 0 {
                        typeIcon(row, in: types)
                            .padding(.leading, inset)
                            .padding(.trailing, Spacing.step12)
                    }
                    typeWords(row, subtypes: subtypes, in: types)
                }
                .padding(.vertical, Spacing.step8)
                .padding(.trailing, Spacing.textEdge)
                .scaledFrame(minHeight: RowHeight.settings)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .focusable(false)
            .modifier(
                SubtypeDisclosure(hasSubtypes: subtypes > 0, isOpen: isOpen) { cursor.toggle(row.id, in: types.rows) })
        }
        .fixedSize(horizontal: false, vertical: true)
        .rowFill(hasKeyboard ? .current : .none, isHovered: isHovered, radius: Radius.row)
        .keyboardRing(hasKeyboard, radius: Radius.row)
        .id(row.id)
        .onHover { hoveredID = $0 ? row.id : (hoveredID == row.id ? nil : hoveredID) }
    }

    private func typeIcon(_ row: TypeRow, in types: TypesModel) -> some View {
        TypeIcon(row.type.icon, family: TypesModel.family(of: row.type, in: types.rows))
    }

    /// The type's name, with how many subtypes it has, its ID under it, and its count of items at the end.
    private func typeWords(_ row: TypeRow, subtypes: Int, in types: TypesModel) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Spacing.tight) {
                HStack(alignment: .firstTextBaseline, spacing: Spacing.step4) {
                    Text(verbatim: row.title)
                        .foregroundStyle(DesignColor.text)
                    if subtypes > 0 {
                        Text(verbatim: Words.typeSubtypeCount(subtypes))
                            .foregroundStyle(DesignColor.textSecondary)
                    }
                }
                .textStyle(.body)
                RowDetail(Text(verbatim: row.id))
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let count = types.count(of: row.id) {
                Text(verbatim: "\(count)")
                    .textStyle(.body)
                    .monospacedDigit()
                    .foregroundStyle(DesignColor.textSecondary)
                    .fixedSize()
                    .padding(.leading, Spacing.step16)
            }
        }
    }
}

/// VoiceOver's way to show or hide a type's subtypes.
///
/// The pointer does it with the row's chevron and the keyboard with the arrows. A type with no subtypes takes neither.
private struct SubtypeDisclosure: ViewModifier {
    let hasSubtypes: Bool
    let isOpen: Bool
    let toggle: () -> Void

    func body(content: Content) -> some View {
        if hasSubtypes {
            content
                .accessibilityValue(Text(isOpen ? Words.typeExpanded.string : Words.typeCollapsed.string))
                .accessibilityAction(named: Text(isOpen ? Words.typeCollapse.string : Words.typeExpand.string)) {
                    toggle()
                }
        } else {
            content
        }
    }
}
