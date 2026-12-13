import BrowserCore
import BrowserDesign
import SwiftUI
import UniformTypeIdentifiers

/// The dialog that adds files, drawn from its model.
struct AddFilesSheet: View {
    let model: AddFilesModel
    let names: TypeNames
    let onCancel: @MainActor () -> Void
    @State private var isTargeted = false

    var body: some View {
        @Bindable var model = model
        AddFilesDialog(
            title: Text(verbatim: Words.addFilesTitle(model.toAdd.count, to: model.destination?.name)),
            detail: detail, rows: model.rows,
            face: { row in
                .init(
                    name: row.name,
                    size: row.size.map { Text($0, format: .byteCount(style: .file)) },
                    icon: names.entry(row.type)?.icon, family: names.family(row.type), isHeld: row.isHeld,
                    isSkipped: model.isSkipped(row), problem: row.problem.map { Text(verbatim: $0) })
            }, heldWords: Text(verbatim: Words.alreadyInMarfa.string),
            skip: model.check == .unavailable ? nil : (Text(verbatim: Words.skipFilesInMarfa.string), $model.skipHeld),
            cancel: Text(DesignWords.cancel), action: Text(DesignWords.addFiles(count: model.toAdd.count)),
            canAdd: !model.toAdd.isEmpty && !model.isAdding, canCancel: !model.isAdding, isTargeted: isTargeted,
            onCancel: onCancel, onAdd: { Task { await model.add() } }
        )
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty else { return false }
            return model.append(files)
        } isTargeted: {
            isTargeted = $0 && !model.isAdding
        }
        .interactiveDismissDisabled(model.isAdding)
        .onAppear { model.start() }
    }

    private var detail: Text? {
        if !model.result.failures.isEmpty {
            let added = model.result.added.count
            return Text(
                verbatim: (added > 0 ? Words.filesAdded(added) + " " : "")
                    + Words.filesFailed(model.result.failures.count))
        }
        switch model.check {
        case .unavailable: return Text(verbatim: Words.copiesUnchecked.string)
        case .checking, .done:
            return model.heldCount > 0
                ? Text(verbatim: Words.filesHeld(model.heldCount, of: model.addableCount)) : nil
        }
    }
}

extension View {
    /// Hosts Add Files in the window.
    ///
    /// The file chooser shows while `sheets.isChoosingFiles` is set, and the dialog in the system sheet while
    /// `sheets.addingFiles` is set. Escape on the dialog cancels it, adding nothing, except while files are being added.
    func addFiles(_ sheets: ShellSheets) -> some View {
        modifier(AddFilesHost(sheets: sheets))
    }
}

private struct AddFilesHost: ViewModifier {
    @Bindable var sheets: ShellSheets

    func body(content: Content) -> some View {
        content
            .fileImporter(
                isPresented: $sheets.isChoosingFiles, allowedContentTypes: [.item], allowsMultipleSelection: true
            ) { result in
                guard case .success(let files) = result else { return }
                Task { await sheets.filesChosen(files) }
            }
            .sheet(item: dialog) { dialog in
                AddFilesSheet(
                    model: dialog, names: sheets.marfa.catalog.typeNames, onCancel: sheets.cancelAddingFiles
                )
                .presentationPreventsAppTermination(false)
            }
    }

    /// Presents the dialog, and cancels it when the system dismisses it, as on Escape.
    private var dialog: Binding<AddFilesModel?> {
        Binding(
            get: { sheets.addingFiles },
            set: { value in if value == nil, sheets.addingFiles != nil { sheets.cancelAddingFiles() } })
    }
}
