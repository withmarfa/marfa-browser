import BrowserDesign
import Marfa
import SwiftUI

/// The types the Marfa holds, grouped by where each came from, and the page of one type that a row opens.
struct TypesPage: View {
    let surface: OwnerSurface
    @State private var openID: String?
    @State private var collapsed: Set<String> = []
    @State private var isCreating = false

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
                let lines = TypesModel.lines(of: types.rows(in: group), collapsed: collapsed)
                if !lines.isEmpty {
                    SurfaceSection(group.heading) {
                        ForEach(lines) { line in
                            typeRow(line, in: types)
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
            CommandButton(.standard) {
                surface.models.types.newType = NewTypeDraft()
                isCreating = true
            } label: {
                Text(Words.typeNewButton.string)
            }
            .ownerWriteControl(tip: Text(verbatim: Words.permissionNotAllowedTo(Words.allowedTo(.schemaWrite))))
        }
    }

    /// One type.
    ///
    /// It sits one step in, at ``Spacing/nestedStep``, for each step it is below its parent.
    private func typeRow(_ line: TypeListLine, in types: TypesModel) -> some View {
        let row = line.row
        let hasSubtypes = TypesModel.hasSubtypes(row.id, in: types.rows)
        return HStack(spacing: 0) {
            if hasSubtypes {
                Button {
                    if collapsed.contains(row.id) { collapsed.remove(row.id) } else { collapsed.insert(row.id) }
                } label: {
                    SymbolIcon(collapsed.contains(row.id) ? .forward : .chevronDown, size: IconSize.rowChevron)
                        .foregroundStyle(DesignColor.textTertiary)
                        .frame(width: Spacing.step24)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    Text(verbatim: collapsed.contains(row.id) ? Words.typeExpand.string : Words.typeCollapse.string))
            }
            Button {
                openID = row.id
            } label: {
                SurfaceRow(
                    Text(verbatim: row.title), detail: Text(verbatim: row.id),
                    lead: {
                        TypeIcon(row.type.icon, family: TypesModel.family(of: row.type, in: types.rows))
                    },
                    trailing: {
                        if let count = types.count(of: row.id) {
                            Text(verbatim: "\(count)")
                                .textStyle(.body)
                                .monospacedDigit()
                                .foregroundStyle(DesignColor.textSecondary)
                        }
                    }
                )
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, CGFloat(line.depth) * Spacing.nestedStep)
    }
}
