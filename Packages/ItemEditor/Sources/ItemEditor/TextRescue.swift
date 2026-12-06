import Foundation

/// Keeps text the Marfa did not take in a file on this Mac, so the person can get it back if the window or the app goes
/// before the text is saved.
public struct TextRescue: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// The folder the app keeps unsaved text in, inside its Application Support folder.
    public static func standard(fileManager: FileManager = .default) -> TextRescue {
        let base =
            fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return TextRescue(
            directory: base.appending(path: "Marfa Browser", directoryHint: .isDirectory).appending(
                path: "Unsaved Text", directoryHint: .isDirectory))
    }

    /// Writes `text`, and gives the file's place, or `nil` when it could not be written.
    ///
    /// A later call for the same item and part replaces the earlier file, so one file holds the latest text.
    @discardableResult
    public func keep(_ text: String, itemID: String, part: String) -> URL? {
        let file = file(itemID: itemID, part: part)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file, options: .atomic)
            return file
        } catch {
            return nil
        }
    }

    /// Removes the file for `itemID` and `part`, once its text is saved.
    ///
    /// Nothing happens when there is none.
    public func release(itemID: String, part: String) {
        try? FileManager.default.removeItem(at: file(itemID: itemID, part: part))
    }

    /// The text kept for `itemID` and `part`, if any.
    public func kept(itemID: String, part: String) -> String? {
        try? String(contentsOf: file(itemID: itemID, part: part), encoding: .utf8)
    }

    private func file(itemID: String, part: String) -> URL {
        let name = "\(itemID) \(part)".replacing("/", with: "_").replacing(":", with: "_")
        return directory.appending(path: "\(name).md", directoryHint: .notDirectory)
    }
}
