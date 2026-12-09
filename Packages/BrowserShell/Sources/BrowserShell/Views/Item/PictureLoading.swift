import Foundation
import Observation

/// The picture a viewer shows, and the reads that keep it at the size drawn.
@MainActor
@Observable
final class PictureLoading {
    private(set) var picture: DecodedPicture?
    private(set) var failed = false
    @ObservationIgnored private var unreadable: URL?
    @ObservationIgnored private let settle: Duration
    @ObservationIgnored private let reader: @Sendable (URL, Int?) async -> DecodedPicture?

    /// - Parameters:
    ///   - settle: How long a read waits, with a picture on show, for a further change of size to cancel it.
    ///   - reader: Reads a picture; it is `PictureReading.read` unless a test says otherwise.
    init(
        settle: Duration = .milliseconds(150),
        reader: @escaping @Sendable (URL, Int?) async -> DecodedPicture? = {
            await PictureReading.read($0, longestSide: $1)
        }
    ) {
        self.settle = settle
        self.reader = reader
    }

    /// Reads the picture at the size now wanted, keeping the one on show until it is ready.
    ///
    /// A file that could not be read is not read again until `url` changes.
    func load(url: URL, viewport: CGSize, scale: CGFloat, zoom: Double?) async {
        guard viewport.width > 0, viewport.height > 0 else { return }
        if let picture, picture.url != url { self.picture = nil }
        guard unreadable != url else { return }
        unreadable = nil
        failed = false
        let side = PictureReading.longestSide(viewport: viewport, scale: scale, zoom: zoom, picture: picture)
        if let picture, picture.decodedSide == min(side ?? picture.fullSide, picture.fullSide) { return }
        if picture != nil {
            try? await Task.sleep(for: settle)
            guard !Task.isCancelled else { return }
        }
        let decoded = await reader(url, side)
        guard !Task.isCancelled else { return }
        if let decoded {
            picture = decoded
        } else {
            unreadable = url
            if picture == nil { failed = true }
        }
    }
}
