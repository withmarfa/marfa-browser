import BrowserCore
import Foundation

extension ShellSheets {
    /// Add Files… (⌘O): the Mac's file chooser, which hands what is chosen to ``addFiles(_:)``.
    func chooseFilesToAdd() {
        isChoosingFiles = true
    }

    /// Whether files dropped now would be taken: not while the dialog is adding files, so a drop then is refused.
    var takesDroppedFiles: Bool { addingFiles?.isAdding != true }

    /// Takes the files among `urls` dropped on the window, or on a view in it that hands them on, such as the editor's
    /// text, and shows the dialog that adds them.
    ///
    /// - Returns: Whether the files were taken.
    func takeDroppedFiles(_ urls: [URL]) -> Bool {
        let files = urls.filter(\.isFileURL)
        guard !files.isEmpty, takesDroppedFiles else { return false }
        Task { await addFiles(files) }
        return true
    }

    /// Shows the dialog that adds `files`: chosen in the file chooser, or dropped on the window or a list.
    ///
    /// Files dropped while the dialog shows join its list, except while it is adding files.
    ///
    /// - Returns: Whether the files were taken.
    @discardableResult
    func addFiles(_ files: [URL]) async -> Bool {
        let files = files.filter(\.isFileURL)
        guard !files.isEmpty else { return false }
        if let addingFiles {
            return addingFiles.append(files)
        }
        var destination: AddFilesModel.Destination?
        if case .collection(let id) = services.navigation.place {
            destination = .init(id: id, name: page.collectionName)
        }
        addingFiles = AddFilesModel(
            files: files, destination: destination, maker: backend,
            afterTry: { [weak self] result in self?.addedFiles(result) })
        return true
    }

    /// What the file chooser gave: the files are opened for this app until the dialog is done with them.
    func filesChosen(_ files: [URL]) async {
        let scoped = files.filter { $0.startAccessingSecurityScopedResource() }
        await addFiles(files)
        if let addingFiles {
            addingFiles.holdAccess(to: scoped)
        } else {
            for file in scoped { file.stopAccessingSecurityScopedResource() }
        }
    }

    /// Cancel on the dialog: nothing more is added.
    ///
    /// While files are being added, the dialog stays until they all are. Files that were added before a try failed are
    /// still told.
    func cancelAddingFiles() {
        guard let dialog = addingFiles, !dialog.isAdding else { return }
        dialog.stop()
        addingFiles = nil
        if !dialog.result.added.isEmpty { tellFilesAdded(dialog.result) }
    }

    /// A try at adding ended: the dialog goes when no file failed, and otherwise stays and names each one.
    private func addedFiles(_ result: AddFilesResult) {
        guard result.failures.isEmpty else { return }
        addingFiles = nil
        tellFilesAdded(result)
    }

    /// One notice says how adding went, with how many files were skipped.
    private func tellFilesAdded(_ result: AddFilesResult) {
        let tried = result.added.count + result.failures.count
        let skipped = result.skipped > 0 ? " " + Words.filesSkipped(result.skipped) : ""
        if !result.failures.isEmpty {
            window.tellProblem(Words.filesNotAdded(failed: result.failures.count, of: tried) + skipped)
        } else if let destination = result.destination, result.notJoined > 0 {
            window.tellProblem(Words.filesNotJoined(result.notJoined, collection: destination.name) + skipped)
        } else if let destination = result.destination {
            window.tell(Words.filesAddedTo(result.added.count, collection: destination.name) + skipped)
        } else {
            window.tell(Words.filesAdded(result.added.count) + skipped)
        }
    }
}
