import Darwin
import Foundation

/// Keeps text the Marfa did not take in files on this Mac, so the person can get it back if the window or the app goes
/// before the text is saved.
///
/// Every rescue is a new file, named for the item and the time, and only the person's own account can read it. This type
/// never removes a file on its own: ``release(_:holding:)`` removes one when the editor asks, and only while it holds
/// what the editor wrote, so a file the person changed stays.
public struct TextRescue: Sendable {
    public let directory: URL
    /// Told each time a file is read to check what it holds, so a test can count the reads.
    private let onRead: (@Sendable (URL) -> Void)?

    public init(directory: URL) {
        self.init(directory: directory, onRead: nil)
    }

    init(directory: URL, onRead: (@Sendable (URL) -> Void)?) {
        self.directory = directory
        self.onRead = onRead
    }

    /// The folder the app keeps unsaved text in: `Unsaved Text` in a folder named for the app's display name, inside
    /// Application Support, so a Debug build's rescued text never lands beside the released app's.
    public static func standard(fileManager: FileManager = .default, bundle: Bundle = .main) -> TextRescue {
        let base =
            fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let folder = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Marfa Browser"
        return TextRescue(
            directory: base.appending(path: folder, directoryHint: .isDirectory).appending(
                path: "Unsaved Text", directoryHint: .isDirectory))
    }

    /// Writes `text` to a new file, and gives its place, or `nil` when it could not be written.
    ///
    /// - Parameters:
    ///   - title: The item's title, which starts the file's name.
    ///   - label: Which text it is, such as Title or Text.
    ///   - date: The time in the file's name.
    public func keep(_ text: String, title: String, label: String, at date: Date = .now) -> URL? {
        guard prepareFolder() else { return nil }
        let stem = "\(Self.clean(title)) (\(Self.clean(label))) \(Self.stamp(date))"
        for attempt in 1...100 {
            let name = attempt == 1 ? "\(stem).md" : "\(stem) \(attempt).md"
            let file = directory.appending(path: name, directoryHint: .notDirectory)
            switch Self.create(file, holding: Data(text.utf8)) {
            case .written: return file
            case .taken: continue
            case .failed: return nil
            }
        }
        return nil
    }

    /// Whether the file at `url` holds exactly `text`, byte for byte.
    public func holds(_ url: URL, exactly text: String) -> Bool {
        onRead?(url)
        guard let data = try? Data(contentsOf: url) else { return false }
        return data == Data(text.utf8)
    }

    /// Removes the file at `url` when it holds exactly `text`, the text written there, and says whether it did.
    ///
    /// A file the person changed, one that cannot be read and one outside the folder are never removed.
    @discardableResult
    public func release(_ url: URL, holding text: String) -> Bool {
        guard url.deletingLastPathComponent().standardizedFileURL == directory.standardizedFileURL,
            holds(url, exactly: text)
        else { return false }
        return (try? FileManager.default.removeItem(at: url)) != nil
    }

    private func prepareFolder() -> Bool {
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory) {
            return isDirectory.boolValue
        }
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            return true
        } catch {
            return false
        }
    }

    private enum Creation {
        case written
        case taken
        case failed
    }

    /// Makes a file no one else can read, never opening one that is already there.
    private static func create(_ file: URL, holding data: Data) -> Creation {
        let descriptor = open(file.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return errno == EEXIST ? .taken : .failed }
        let written = fchmod(descriptor, 0o600) == 0 && write(data, to: descriptor) && fsync(descriptor) == 0
        let closed = close(descriptor) == 0
        guard written, closed else {
            unlink(file.path)
            return .failed
        }
        return .written
    }

    private static func write(_ data: Data, to descriptor: Int32) -> Bool {
        data.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return true }
            var offset = 0
            while offset < buffer.count {
                let count = Darwin.write(descriptor, base + offset, buffer.count - offset)
                if count < 0, errno == EINTR { continue }
                guard count > 0 else { return false }
                offset += count
            }
            return true
        }
    }

    /// A name the Finder shows as typed, that cannot leave the folder or hide.
    private static func clean(_ text: String) -> String {
        var cleaned = String(
            String.UnicodeScalarView(
                text.unicodeScalars.map { scalar -> Unicode.Scalar in
                    if scalar == "/" || scalar == ":" { return "-" }
                    if scalar.properties.generalCategory == .control || scalar.properties.isWhitespace { return " " }
                    return scalar
                }))
        cleaned = cleaned.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        cleaned = String(cleaned.drop { $0 == "." || $0 == " " })
        while cleaned.utf8.count > 100 { cleaned.removeLast() }
        cleaned = cleaned.trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? String(localized: "Untitled", bundle: .module) : cleaned
    }

    private static func stamp(_ date: Date) -> String {
        let style = Date.VerbatimFormatStyle(
            format:
                "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)",
            timeZone: .current, calendar: Calendar(identifier: .gregorian))
        return date.formatted(style)
    }
}
