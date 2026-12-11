import AppKit
import BrowserCore
import Foundation
import ImageIO
import Marfa
import Observation
import PDFKit
import UniformTypeIdentifiers

/// The file an item's page shows, which Open With, Save a Copy and Print act on.
struct ShownFile: Equatable {
    let itemID: String
    /// The page's own copy, read here only for the file's name and the apps that open it.
    let url: URL
    let kind: ItemPageKind

    var name: String { url.lastPathComponent }

    /// Whether Print can print it: a PDF or a picture.
    var prints: Bool { kind == .pdf || kind == .picture }
}

/// An app that opens a file, as the Open With menu lists it.
struct FileApp: Identifiable, Equatable {
    let url: URL
    let name: String
    /// Whether the Mac opens the file with this app by default.
    let isDefault: Bool

    var id: URL { url }

    /// The app's icon at the size of a menu item's.
    @MainActor var icon: NSImage {
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        icon.size = NSSize(width: 16, height: 16)
        return icon
    }
}

/// Opens, saves a copy of and prints the file of the open item, for the menu bar, the page's More menu and the palette.
///
/// Each acts on a copy of its own, never the page's copy or the file the Marfa's copy keeps. The commands are dimmed
/// until the item's page shows its file, so none waits for a file that is not on this Mac.
@MainActor
@Observable
final class ItemFileCommands {
    /// What the commands need from the window they act in.
    struct Window {
        /// The item the window shows, whose file the commands act on.
        var openItemID: @MainActor () -> String? = { nil }
        /// A copy of the item's file at a temporary location, which the caller may hand to another app.
        var fileCopy: @MainActor (String) async throws -> URL? = { _ in nil }
        /// Says something went wrong.
        var tellProblem: @MainActor (String) -> Void = { _ in }
    }

    /// The file the window's item page shows, whatever item the window has moved to since.
    private(set) var shown: ShownFile?
    @ObservationIgnored private let window: Window
    @ObservationIgnored private var appsFound: (url: URL, apps: [FileApp])?
    /// The print operations running, each held until it ends so its copy can be removed.
    @ObservationIgnored private var printing: [ObjectIdentifier: PrintEnd] = [:]
    /// The folder the last copy was saved in, where the next save panel opens.
    @ObservationIgnored private var saveFolder: URL?

    init(window: Window = Window()) {
        self.window = window
    }

    /// Notes the file an item's page shows, or that it shows none.
    func show(_ file: ShownFile?) {
        shown = file
    }

    /// Notes that the page of `itemID` has gone, unless a page for another item has reported since.
    func stopShowing(_ itemID: String) {
        if shown?.itemID == itemID { shown = nil }
    }

    /// The file of the window's open item, while its page shows it.
    var openFile: ShownFile? {
        guard let shown, shown.itemID == window.openItemID() else { return nil }
        return shown
    }

    /// The file commands.
    static let commands: Set<BrowserCommand> = [.openWith, .saveCopy, .print]

    /// Whether the file command `command` can run now, or `nil` when it is not a file command.
    func isEnabled(_ command: BrowserCommand) -> Bool? {
        switch command {
        case .openWith, .saveCopy: openFile != nil
        case .print: openFile?.prints == true
        default: nil
        }
    }

    /// Runs the file command `command` on the open item's file, and returns whether it was one.
    ///
    /// Open With run from the palette or a shortcut asks which app, as the menu's Other… does.
    func perform(_ command: BrowserCommand) -> Bool {
        guard Self.commands.contains(command) else { return false }
        guard isEnabled(command) == true, let file = openFile else { return true }
        switch command {
        case .openWith: chooseApp(for: file)
        case .saveCopy: saveCopy(of: file)
        case .print: print(file)
        default: break
        }
        return true
    }

    // MARK: Open With

    /// The apps that open `file`: the Mac's default first, then the others by name.
    func apps(for file: ShownFile) -> [FileApp] {
        if let found = appsFound, found.url == file.url { return found.apps }
        let workspace = NSWorkspace.shared
        let preferred = workspace.urlForApplication(toOpen: file.url)?.standardizedFileURL
        var seen = Set<URL>()
        let others = workspace.urlsForApplications(toOpen: file.url)
            .map(\.standardizedFileURL)
            .filter { $0 != preferred && seen.insert($0).inserted }
            .map { FileApp(url: $0, name: Self.name(of: $0), isDefault: false) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let apps = (preferred.map { [FileApp(url: $0, name: Self.name(of: $0), isDefault: true)] } ?? []) + others
        appsFound = (file.url, apps)
        return apps
    }

    private static func name(of app: URL) -> String {
        FileManager.default.displayName(atPath: app.path)
    }

    /// Opens a copy of `file` in `app`, so the app's changes never reach the page or the Marfa's copy.
    func open(_ file: ShownFile, with app: URL) {
        Task {
            guard let copy = await copy(of: file) else { return }
            do {
                _ = try await NSWorkspace.shared.open(
                    [copy], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            } catch {
                ItemFileLoad.remove(copy)
                window.tellProblem(Words.cantOpenFile(in: Self.name(of: app)))
            }
        }
    }

    /// Asks which app to open `file` with, then opens a copy of it there.
    func chooseApp(for file: ShownFile) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications")
        panel.prompt = Words.openWithPrompt.string
        panel.message = Words.openWithMessage.string
        Self.present(panel) { [weak self, panel] response in
            guard response == .OK, let app = panel.url else { return }
            self?.open(file, with: app)
        }
    }

    // MARK: Save a Copy

    /// Asks where to save a copy of `file`, under its name, then puts the file's bytes there unchanged.
    ///
    /// The save panel says when the name is taken and asks before it replaces anything. It opens in the folder of the
    /// last copy saved, or Downloads, as Mail's Save Attachment does; never in the folder the app chooser last showed,
    /// which the panels share.
    func saveCopy(of file: ShownFile) {
        let panel = NSSavePanel()
        panel.directoryURL = saveFolder ?? URL.downloadsDirectory
        panel.nameFieldStringValue = file.name
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        Self.present(panel) { [weak self, panel] response in
            guard response == .OK, let destination = panel.url else { return }
            self?.save(file, to: destination)
        }
    }

    private func save(_ file: ShownFile, to destination: URL) {
        Task {
            guard let copy = await copy(of: file) else { return }
            do {
                try await FilePlacing.place(copy, at: destination)
                saveFolder = destination.deletingLastPathComponent()
            } catch {
                window.tellProblem(Words.cantSaveCopy.string)
            }
            ItemFileLoad.remove(copy)
        }
    }

    // MARK: Print

    /// Shows the print panel for `file`, a PDF or a picture, scaled to fit the paper.
    func print(_ file: ShownFile) {
        let host = NSApp.keyWindow
        Task {
            guard let copy = await copy(of: file) else { return }
            guard let operation = await Self.printOperation(for: copy, kind: file.kind) else {
                ItemFileLoad.remove(copy)
                window.tellProblem(Words.cantPrintFile.string)
                return
            }
            operation.jobTitle = (file.name as NSString).deletingPathExtension
            // Held until the panel closes, which lets it go.
            let end = PrintEnd { [self] ended in
                ItemFileLoad.remove(copy)
                printing[ObjectIdentifier(ended)] = nil
            }
            printing[ObjectIdentifier(end)] = end
            if let host {
                operation.runModal(
                    for: host, delegate: end, didRun: #selector(PrintEnd.printOperationDidRun(_:success:contextInfo:)),
                    contextInfo: nil)
            } else {
                operation.run()
                end.finish()
            }
        }
    }

    /// The system's print operation for a PDF, or for a picture as a page of its own, or `nil` when the file cannot be
    /// read as one.
    private static func printOperation(for url: URL, kind: ItemPageKind) async -> NSPrintOperation? {
        let document: PDFDocument
        switch kind {
        case .pdf:
            guard let read = PDFDocument(url: url), read.allowsPrinting else { return nil }
            document = read
        case .picture:
            guard let picture = await decodePicture(at: url),
                let page = PDFPage(image: NSImage(cgImage: picture.image, size: picture.size))
            else { return nil }
            document = PDFDocument()
            document.insert(page, at: 0)
        default:
            return nil
        }
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        return document.printOperation(for: info, scalingMode: .pageScaleToFit, autoRotate: true)
    }

    /// A picture decoded, upright, at the size it prints at on a page of its own.
    private struct DecodedPicture: Sendable {
        let image: CGImage
        let size: CGSize
    }

    /// Decodes the picture at `url` off the main actor, as a large picture takes a good part of a second.
    @concurrent private static func decodePicture(at url: URL) async -> DecodedPicture? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let width = properties[kCGImagePropertyPixelWidth] as? Double,
            let height = properties[kCGImagePropertyPixelHeight] as? Double
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        // The picture's own resolution sets its size in points, as `NSImage` reads it.
        let dpi = (properties[kCGImagePropertyDPIWidth] as? Double).flatMap { $0 > 0 ? $0 : nil } ?? 72
        let scale = 72 / dpi
        let size = CGSize(width: Double(image.width) * scale, height: Double(image.height) * scale)
        return DecodedPicture(image: image, size: size)
    }

    // MARK: Helpers

    /// A copy of `file` of the commands' own, or `nil` after saying why it could not be made.
    private func copy(of file: ShownFile) async -> URL? {
        do {
            if let copy = try await window.fileCopy(file.itemID) { return copy }
        } catch MarfaError.bytesAbsent {
            // Falls through to say the file is not here.
        } catch {
            window.tellProblem(Words.cantReadFile.string)
            return nil
        }
        window.tellProblem(Words.fileNotOnThisMac.string)
        return nil
    }

    /// Shows `panel` over the key window, or on its own when there is none.
    private static func present(
        _ panel: NSSavePanel, then done: @escaping @MainActor (NSApplication.ModalResponse) -> Void
    ) {
        if let host = NSApp.keyWindow {
            panel.beginSheetModal(for: host, completionHandler: done)
        } else {
            panel.begin(completionHandler: done)
        }
    }
}

/// Removes a print operation's copy once the print panel closes, printed or not.
private final class PrintEnd: NSObject {
    private let ended: @MainActor (PrintEnd) -> Void

    init(ended: @escaping @MainActor (PrintEnd) -> Void) {
        self.ended = ended
    }

    @MainActor func finish() { ended(self) }

    /// The selector `runModal(for:delegate:didRun:contextInfo:)` calls, which only needs to know the panel closed.
    @MainActor @objc func printOperationDidRun(
        _: NSPrintOperation, success _: Bool, contextInfo _: UnsafeMutableRawPointer?
    ) {
        finish()
    }
}

/// Puts a file where the person chose, without reading it into memory.
enum FilePlacing {
    /// Moves the file at `source` to `destination`, replacing a file already there, with its bytes unchanged.
    ///
    /// On one volume the move renames the file; across volumes it copies the bytes in pieces. A file it replaces is
    /// swapped for the new one only once the new one is whole beside it.
    @concurrent static func place(_ source: URL, at destination: URL) async throws {
        let manager = FileManager.default
        // The temporary copy only its owner can read; a saved file opens to others as a newly saved one does.
        try manager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: source.path)
        guard manager.fileExists(atPath: destination.path) else {
            try manager.moveItem(at: source, to: destination)
            return
        }
        let beside = destination.deletingLastPathComponent()
            .appending(path: ".\(UUID().uuidString)", directoryHint: .notDirectory)
        do {
            try manager.moveItem(at: source, to: beside)
            _ = try manager.replaceItemAt(destination, withItemAt: beside)
        } catch {
            try? manager.removeItem(at: beside)
            throw error
        }
    }
}
