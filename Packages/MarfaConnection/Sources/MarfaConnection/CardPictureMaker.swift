import AppKit
import BrowserCore
import CryptoKit
import Foundation
import ImageIO
import MapKit
import QuickLookThumbnailing
import Synchronization
import UniformTypeIdentifiers

/// Makes the pictures a card shows that the copy does not hold, a map of a place and the first page or frame of a file,
/// and keeps each in a folder, so a card asks for it once.
///
/// A map is drawn by Apple Maps, which is sent the place's coordinates. A file's picture is drawn on this Mac by Quick
/// Look, which loads nothing from the web for a web page.
final class CardPictureMaker: Sendable {
    /// Where the pictures are kept, or `nil` to keep none.
    let folder: URL?
    /// The most the kept pictures may take on disk, in bytes; past it, those used longest ago go until they take
    /// three quarters of it.
    let limit: Int
    /// What the kept pictures take on disk, as last counted plus what was kept since, or `nil` until they are first
    /// counted.
    private let held = Mutex<Int?>(nil)

    init(folder: URL?, limit: Int = 200 * 1024 * 1024) {
        self.folder = folder
        self.limit = limit
    }
    /// The height of the ground a map shows, in meters: a few streets.
    static let mapMeters = 500.0

    /// The folder in this user's Caches that holds the pictures of the instance `instanceID`, or `nil` where the ID
    /// cannot name a folder.
    static func cachesFolder(forInstance instanceID: String) -> URL? {
        guard StoreLocation.isInstanceID(instanceID) else { return nil }
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appending(path: Bundle.main.bundleIdentifier ?? "MarfaBrowser", directoryHint: .isDirectory)
            .appending(path: "Card Pictures", directoryHint: .isDirectory)
            .appending(path: instanceID, directoryHint: .isDirectory)
    }

    static func mapKey(_ place: CardPlace, size: CGSize, scale: CGFloat, dark: Bool) -> String {
        "map \(place.latitude) \(place.longitude) \(size.width)x\(size.height)@\(scale) \(dark ? "dark" : "light")"
    }

    static func fileKey(_ file: CardFile, size: CGSize, scale: CGFloat) -> String {
        "file \(file.hash) \(size.width)x\(size.height)@\(scale)"
    }

    /// The picture kept under `key`, or `nil` where none is.
    func kept(_ key: String) async -> Data? {
        guard let folder else { return nil }
        return await Self.read(Self.place(of: key, in: folder))
    }

    /// Keeps `bytes` under `key`, and lets the oldest pictures go once they take more than ``limit``.
    ///
    /// The folder is counted only on the first keep and once the pictures kept since take it past the limit.
    func keep(_ bytes: Data, as key: String) async {
        guard let folder else { return }
        let total = held.withLock { held -> Int? in
            held = held.map { $0 + bytes.count }
            return held
        }
        let counts = total.map { $0 > limit } ?? true
        let counted = await Self.write(
            bytes, to: Self.place(of: key, in: folder), counting: counts ? folder : nil, limit: limit)
        if let counted { held.withLock { $0 = counted } }
    }

    /// A map of `place`, `size` points across, with its streets named and no shops or sights, or `nil` where Apple
    /// Maps cannot draw it, as when this Mac is offline.
    @concurrent static func map(of place: CardPlace, size: CGSize, scale: CGFloat, dark: Bool) async -> Data? {
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: place.latitude, longitude: place.longitude),
            latitudinalMeters: mapMeters, longitudinalMeters: mapMeters * size.width / max(size.height, 1))
        options.size = size
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .default)
        configuration.pointOfInterestFilter = .excludingAll
        options.preferredConfiguration = configuration
        options.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        // The snapshotter is used only to start and to cancel, which it allows from any thread.
        nonisolated(unsafe) let snapshotter = MKMapSnapshotter(options: options)
        return await firstAnswer { answer in
            snapshotter.start(with: .global(qos: .utility)) { snapshot, _ in
                // The snapshot is drawn at the main screen's scale; this draws it again at the card's.
                var pixels = CGRect(origin: .zero, size: CGSize(width: size.width * scale, height: size.height * scale))
                answer(snapshot?.image.cgImage(forProposedRect: &pixels, context: nil, hints: nil).flatMap(encoded))
            }
        } stop: {
            snapshotter.cancel()
        }
    }

    /// The answer of work that `start` begins and that answers once, or `nil` as soon as the caller's task is
    /// cancelled, when `stop` is told to end the work.
    ///
    /// A cancelled `MKMapSnapshotter` never calls its completion, so the caller cannot wait for one.
    static func firstAnswer<Answer: Sendable>(
        _ start: (@escaping @Sendable (Answer?) -> Void) -> Void, stop: @escaping @Sendable () -> Void
    ) async -> Answer? {
        let waiter = OneAnswer<Answer>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard waiter.wait(continuation) else { return }
                start { waiter.give($0) }
            }
        } onCancel: {
            waiter.give(nil)
            stop()
        }
    }

    /// The first page or frame of the file at `file`, fitted in `size` points, or `nil` where Quick Look cannot draw
    /// it.
    @concurrent static func preview(of file: URL, type: UTType, size: CGSize, scale: CGFloat) async -> Data? {
        let request = QLThumbnailGenerator.Request(
            fileAt: file, size: size, scale: scale, representationTypes: .thumbnail)
        request.contentType = type
        // The request is only handed back to cancel it.
        nonisolated(unsafe) let asked = request
        let thumbnail = await withTaskCancellationHandler {
            try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: asked)
        } onCancel: {
            QLThumbnailGenerator.shared.cancel(asked)
        }
        return thumbnail.flatMap { encoded($0.cgImage) }
    }

    private static func encoded(_ image: CGImage) -> Data? {
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(bytes, UTType.heic.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? bytes as Data : nil
    }

    private static func place(of key: String, in folder: URL) -> URL {
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appending(path: name + ".heic", directoryHint: .notDirectory)
    }

    /// The bytes at `file`, marked as just used, so the oldest pictures are the ones let go.
    @concurrent private static func read(_ file: URL) async -> Data? {
        guard let bytes = try? Data(contentsOf: file) else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date.now], ofItemAtPath: file.path)
        return bytes
    }

    /// Writes `bytes` to `file`, then, where `folder` is given, counts what it holds, lets those used longest ago go
    /// while it holds more than `limit`, and returns what it holds then.
    @concurrent private static func write(_ bytes: Data, to file: URL, counting folder: URL?, limit: Int) async
        -> Int?
    {
        let files = FileManager.default
        try? files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? bytes.write(to: file, options: .atomic)
        guard let folder,
            let kept = try? files.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey])
        else { return nil }
        let sized = kept.compactMap { url -> (url: URL, size: Int, used: Date)? in
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else {
                return nil
            }
            return (url, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
        var total = sized.reduce(0) { $0 + $1.size }
        guard total > limit else { return total }
        for old in sized.sorted(by: { $0.used < $1.used }) where total > limit / 4 * 3 {
            try? files.removeItem(at: old.url)
            total -= old.size
        }
        return total
    }
}

/// Hands a waiting task the first answer it is given and drops any later one, whichever comes first: the work's own
/// answer or the `nil` of a cancelled task.
private final class OneAnswer<Answer: Sendable>: Sendable {
    private enum State {
        case before
        case waiting(CheckedContinuation<Answer?, Never>)
        case answered
    }

    private let state = Mutex(State.before)

    /// Holds the task's continuation until an answer comes, and returns `false`, having resumed it with `nil`, where
    /// the task was cancelled first.
    func wait(_ continuation: CheckedContinuation<Answer?, Never>) -> Bool {
        let waits = state.withLock { state in
            guard case .before = state else { return false }
            state = .waiting(continuation)
            return true
        }
        if !waits { continuation.resume(returning: nil) }
        return waits
    }

    func give(_ answer: Answer?) {
        let waiting = state.withLock { state -> CheckedContinuation<Answer?, Never>? in
            defer { state = .answered }
            guard case .waiting(let continuation) = state else { return nil }
            return continuation
        }
        waiting?.resume(returning: answer)
    }
}
