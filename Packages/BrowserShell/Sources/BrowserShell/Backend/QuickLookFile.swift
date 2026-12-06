import AppKit
import Foundation
import UniformTypeIdentifiers

/// A copy of an item's file under a name Quick Look, a drag and the Share menu can use.
///
/// These choose a previewer from the file's name, and a Marfa copy keeps a file's bytes under their hash with no
/// extension, so the app hands them a copy named after the item. Rewritten from Marfa for Mac's `QuickLookFile`.
public struct QuickLookFile: Sendable {
    public let folder: URL
    public let url: URL

    /// The longest a file name can be, in UTF-8 bytes.
    static let longestName = 255

    /// The folder every copy is made in, inside this app's temporary folder.
    public static var temporaryRoot: URL {
        FileManager.default.temporaryDirectory
            .appending(path: Bundle.main.bundleIdentifier ?? "MarfaBrowser", directoryHint: .isDirectory)
            .appending(path: "Quick Look", directoryHint: .isDirectory)
    }

    /// The item's title, made safe as a file name, ending in an extension that fits `type`, and cut to fit the
    /// longest name a file can have without splitting a character.
    static func name(for title: String, type: UTType) -> String {
        let unsafe = CharacterSet(charactersIn: "/:").union(.controlCharacters)
        var name = title.components(separatedBy: unsafe).joined(separator: "-").trimmingCharacters(in: .whitespaces)
        while name.hasPrefix(".") { name.removeFirst() }
        if name.isEmpty { name = String(localized: "File", bundle: .module) }
        var ending = ""
        if type != .data, let preferred = type.preferredFilenameExtension {
            let held = (name as NSString).pathExtension
            if !held.isEmpty, UTType(filenameExtension: held)?.conforms(to: type) == true {
                ending = "." + held
                name = String(name.dropLast(ending.count))
            } else {
                ending = "." + preferred
            }
        }
        var size = ending.utf8.count
        var kept = name.prefix { character in
            size += String(character).utf8.count
            return size <= longestName
        }
        while kept.last?.isWhitespace == true { kept.removeLast() }
        return String(kept) + ending
    }

    /// The folder that holds this process's copies.
    ///
    /// Another process of this app, such as a test run beside a build a person is using, has a folder of its own, so
    /// neither clears the other's files.
    static func processFolder(in root: URL, process: Int32) -> URL {
        root.appending(path: String(process), directoryHint: .isDirectory)
    }

    /// A copy of `file` in a folder of its own, or `nil` where it cannot be made.
    ///
    /// On APFS the copy is a clone, so it costs no space, and an app that changes it cannot change the kept bytes.
    /// With `key`, the folder is named by it and an earlier copy under that key is replaced, so asking again for the
    /// same item leaves one copy.
    public static func copy(
        of file: URL, titled title: String, as type: UTType, key: String? = nil,
        in root: URL = temporaryRoot, process: Int32 = ProcessInfo.processInfo.processIdentifier
    ) -> QuickLookFile? {
        let folder = processFolder(in: root, process: process)
            .appending(path: key.map { name(for: $0, type: .data) } ?? UUID().uuidString, directoryHint: .isDirectory)
        let url = folder.appending(path: name(for: title, type: type), directoryHint: .notDirectory)
        do {
            if key != nil { try? FileManager.default.removeItem(at: folder) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: file, to: url)
            return QuickLookFile(folder: folder, url: url)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            return nil
        }
    }

    /// Removes what earlier runs left in the temporary folder.
    ///
    /// Copies may be read by the receiving app for as long as it likes, so nothing else can say when they are done
    /// with. Only the folders of processes that are no longer running go.
    public static func removeLeftovers(in root: URL = temporaryRoot, isRunning: (Int32) -> Bool = isRunningCopy) {
        let entries = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for entry in entries {
            if let process = Int32(entry.lastPathComponent), isRunning(process) { continue }
            try? FileManager.default.removeItem(at: entry)
        }
    }

    /// Whether `process` is a running copy of this app: the same bundle identifier, and still running.
    public static func isRunningCopy(_ process: Int32) -> Bool {
        guard let running = NSRunningApplication(processIdentifier: process) else { return false }
        return !running.isTerminated && running.bundleIdentifier == Bundle.main.bundleIdentifier
    }

    public func remove() {
        try? FileManager.default.removeItem(at: folder)
    }
}
