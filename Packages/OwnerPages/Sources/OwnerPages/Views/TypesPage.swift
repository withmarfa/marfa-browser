import BrowserDesign
import Marfa
import SwiftUI

/// The types the Marfa holds, grouped by where each came from, and the page of one type that a row opens.
struct TypesPage: View {
    let surface: OwnerSurface
    @State private var openID: String?
    @State private var collapsed: Set<String>
    @State private var hoveredID: String?
    @State private var isCreating = false

    /// - Parameters:
    ///   - surface: The owner's Marfa.
    ///   - collapsed: The types whose subtypes start hidden.
    ///   - hoveredID: The type the pointer starts over, as a picture of the page draws it.
    init(surface: OwnerSurface, collapsed: Set<String> = [], hoveredID: String? = nil) {
        self.surface = surface
        _collapsed = State(initialValue: collapsed)
        _hoveredID = State(initialValue: hoveredID)
    }

    var body: some View {
        if let openID {
            TypePage(surface: surface, id: openID, back: { self.openID = nil })
        } else {
            list
                .sheet(isPresented: $isCreating) {
                    NewTypeSheet(surface: surface, isPresented: $isCreating) { id in openID = id }
                }
        }
    }

    private var list: some View {
        let types = surface.models.types
        return OwnerPageView(
            surface: surface, page: .types, width: .yourMarfa, hasContent: !types.rows.isEmpty,
            load: types.load, reload: types.reload
        ) {
            head
        } content: {
            ForEach(TypeGroup.listOrder, id: \.self) { group in
                let rows = types.rows(in: group)
                let lines = TypesModel.lines(of: rows, collapsed: collapsed)
                if !lines.isEmpty {
                    SurfaceSection(group.heading) {
                        ForEach(lines) { line in
                            typeRow(line, subtypes: TypesModel.subtypeCount(line.id, in: rows), in: types)
                        }
                    }
                }
            }
        }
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
    /// shows or hides them. The arrow keys and VoiceOver's actions do the same.
    private func typeRow(_ line: TypeListLine, subtypes: Int, in types: TypesModel) -> some View {
        let row = line.row
        let isOpen = !collapsed.contains(row.id)
        let isHovered = hoveredID == row.id
        let inset = Spacing.textEdge + CGFloat(line.depth) * Spacing.nestedStep
        return HStack(spacing: 0) {
            if subtypes > 0 {
                Button {
                    collapsed.formSymmetricDifference([row.id])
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
                openID = row.id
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
            .modifier(SubtypeDisclosure(id: row.id, hasSubtypes: subtypes > 0, collapsed: $collapsed))
        }
        .fixedSize(horizontal: false, vertical: true)
        .rowFill(.none, isHovered: isHovered, radius: Radius.row)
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

/// The keyboard's and VoiceOver's way to show or hide a type's subtypes, which the pointer does with the row's chevron.
///
/// The Right Arrow shows them and the Left Arrow hides them, as in a sidebar. A type with no subtypes takes neither.
private struct SubtypeDisclosure: ViewModifier {
    let id: String
    let hasSubtypes: Bool
    @Binding var collapsed: Set<String>

    func body(content: Content) -> some View {
        let isOpen = !collapsed.contains(id)
        if hasSubtypes {
            content
                .onKeyPress(isOpen ? .leftArrow : .rightArrow) {
                    collapsed.formSymmetricDifference([id])
                    return .handled
                }
                .accessibilityValue(Text(isOpen ? Words.typeExpanded.string : Words.typeCollapsed.string))
                .accessibilityAction(named: Text(isOpen ? Words.typeCollapse.string : Words.typeExpand.string)) {
                    collapsed.formSymmetricDifference([id])
                }
        } else {
            content
        }
    }
}
