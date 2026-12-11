import BrowserCore
import Foundation
import Observation
import UniformTypeIdentifiers

/// The files a person chose or dropped, before they are added: each with its size at once, and whether the Marfa holds
/// its bytes already as the Marfa answers.
///
/// With Skip on, a file the Marfa holds already is not added again. Once the Marfa cannot be reached, nothing more can be
/// checked, so every file is added, even one it said it holds before. In a collection, each file added joins it. While
/// files are being added, the list takes no more and the dialog cannot be cancelled. A file that could not be added stays
/// in the list with its reason, and Add tries it again.
@MainActor
@Observable
final class AddFilesModel: Identifiable {
    struct Row: Identifiable, Equatable {
        var id: URL { file }
        let file: URL
        var name: String { file.lastPathComponent }
        /// The file's size in bytes, or `nil` where it could not be read.
        let size: Int64?
        /// The type a file of its kind becomes, for its icon.
        let type: String
        /// Whether the Marfa holds its bytes, or `nil` until it answers.
        var copies: FileCopies?
        /// Why the last try to add it failed, in words to show.
        var failure: String?

        var isHeld: Bool { if case .held = copies { true } else { false } }
    }

    /// Where the check of the Marfa's copies stands.
    enum Check: Equatable {
        case checking
        case done
        /// The Marfa could not be reached, so no file could be checked.
        case unavailable
    }

    /// The collection the files join, with its name.
    struct Destination: Equatable {
        var id: String
        var name: String
    }

    /// How many files one request to the Marfa checks, so the answers arrive as the files are read.
    static let checkedTogether = 8

    private(set) var rows: [Row] = []
    private(set) var check = Check.checking
    var skipHeld = true
    private(set) var isAdding = false
    /// What adding has done so far, over every try, with the files that could not be added.
    private(set) var result: AddFilesResult
    let destination: Destination?

    @ObservationIgnored private let maker: any ItemMaking
    @ObservationIgnored private let afterTry: @MainActor (AddFilesResult) -> Void
    @ObservationIgnored private var checking: Task<Void, Never>?
    @ObservationIgnored private var started = false
    /// Files the file chooser opened for this app, given back once the dialog is done with them.
    @ObservationIgnored private var scoped: [URL] = []

    init(
        files: [URL], destination: Destination?, maker: any ItemMaking,
        afterTry: @escaping @MainActor (AddFilesResult) -> Void
    ) {
        self.destination = destination
        self.result = AddFilesResult(destination: destination)
        self.maker = maker
        self.afterTry = afterTry
        append(files)
    }

    /// The files Add adds: every one, less those the Marfa holds when Skip is on and the check could be made.
    var toAdd: [Row] { skipsHeld ? rows.filter { !$0.isHeld } : rows }

    /// Whether files the Marfa holds are skipped: never once the check cannot be made, as the dialog then says.
    private var skipsHeld: Bool { skipHeld && check != .unavailable }

    /// How many files the Marfa holds already, as far as it has answered.
    var heldCount: Int { rows.filter(\.isHeld).count }

    /// Whether the row is drawn as skipped.
    func isSkipped(_ row: Row) -> Bool { skipsHeld && row.isHeld }

    /// Adds more files to the list, such as files dropped on the dialog, each once, and checks them.
    ///
    /// - Returns: Whether the list took them: it takes none while files are being added.
    @discardableResult
    func append(_ files: [URL]) -> Bool {
        guard !isAdding else { return false }
        var seen = Set(rows.map(\.file.standardizedFileURL))
        let new = files.filter { $0.isFileURL && seen.insert($0.standardizedFileURL).inserted }
        guard !new.isEmpty else { return true }
        rows += new.map { Row(file: $0, size: Self.size(of: $0), type: Self.type(of: $0)) }
        if started { startChecking(new) }
        return true
    }

    /// The dialog appeared: the Marfa is asked about each file.
    func start() {
        guard !started else { return }
        started = true
        startChecking(rows.map(\.file))
    }

    /// The dialog went without Add: nothing is added.
    ///
    /// While files are being added it does nothing, so they all are.
    func stop() {
        guard !isAdding else { return }
        checking?.cancel()
        releaseScoped()
    }

    /// Waits for files being added, and says whether every file the dialog would add is added.
    func finished() async -> FlushOutcome {
        for await adding in Observations({ @MainActor [self] in isAdding }) where !adding { break }
        return toAdd.isEmpty ? .kept : .failed(reason: Words.filesNotAddedYet(toAdd.count))
    }

    /// Holds the file chooser's access to `files` until the dialog is done with them.
    func holdAccess(to files: [URL]) {
        scoped += files
    }

    private func releaseScoped() {
        for file in scoped { file.stopAccessingSecurityScopedResource() }
        scoped = []
    }

    private func startChecking(_ files: [URL]) {
        guard check != .unavailable else { return }
        check = .checking
        let previous = checking
        checking = Task { [weak self, maker] in
            await previous?.value
            for start in stride(from: 0, to: files.count, by: Self.checkedTogether) {
                guard !Task.isCancelled else { return }
                let chunk = Array(files[start..<min(start + Self.checkedTogether, files.count)])
                do {
                    let answers = try await maker.copies(of: chunk)
                    guard let self, !Task.isCancelled else { return }
                    for (file, answer) in zip(chunk, answers) {
                        if let index = self.rows.firstIndex(where: { $0.file == file }) {
                            self.rows[index].copies = answer
                        }
                    }
                } catch {
                    self?.check = .unavailable
                    return
                }
            }
            self?.check = .done
        }
    }

    /// Adds the files, each in its own writes, and says how it went.
    ///
    /// A file that fails never stops the others. It stays in the list with its reason, so Add can try it again, and
    /// the files added leave the list. Once none has failed, the dialog is done with the files.
    func add() async {
        let adding = toAdd
        guard !isAdding, !adding.isEmpty else { return }
        isAdding = true
        checking?.cancel()
        result.skipped = rows.count - adding.count
        var failures: [URL: String] = [:]
        var added: Set<URL> = []
        for row in adding {
            do {
                let file = try await maker.addFile(row.file, to: destination?.id)
                result.added.append(file.id)
                added.insert(row.file)
                if file.collectionRefusal != nil { result.notJoined += 1 }
            } catch {
                failures[row.file] = Self.reason(for: row, error)
            }
        }
        rows.removeAll { added.contains($0.file) }
        for index in rows.indices { rows[index].failure = failures[rows[index].file] }
        result.failures = rows.compactMap { row in row.failure.map { .init(file: row.file, reason: $0) } }
        isAdding = false
        if result.failures.isEmpty { releaseScoped() }
        afterTry(result)
    }

    private static func reason(for row: Row, _ error: any Error) -> String {
        if (try? row.file.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            return Words.fileIsFolder.string
        }
        if row.copies == .unreadable { return Words.fileUnreadable.string }
        return Words.makingProblem(error)
    }

    private static func size(of file: URL) -> Int64? {
        (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init)
    }

    /// The type a file becomes in Marfa, by what the file is.
    static func type(of file: URL) -> String {
        guard let kind = UTType(filenameExtension: file.pathExtension) else { return "core.file" }
        if kind.conforms(to: .image) { return "core.image" }
        if kind.conforms(to: .audio) { return "core.audio" }
        if kind.conforms(to: .movie) { return "core.video" }
        if kind.conforms(to: .pdf) { return "core.pdf" }
        return "core.file"
    }
}

/// What adding files did, for the notice after it.
struct AddFilesResult: Equatable {
    /// A file that could not be added, and why, in words to show.
    struct Failure: Equatable {
        let file: URL
        let reason: String
        var name: String { file.lastPathComponent }
    }

    var destination: AddFilesModel.Destination?
    var added: [String] = []
    /// The files that could not be added at the last try.
    var failures: [Failure] = []
    var skipped = 0
    /// How many added files could not join the collection.
    var notJoined = 0
}
