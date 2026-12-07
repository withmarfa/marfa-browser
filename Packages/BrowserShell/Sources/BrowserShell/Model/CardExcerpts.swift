import BrowserCore
import Foundation

/// The first words of the text of the cards on screen, read in batches for the cards that asked and kept in a small
/// cache.
///
/// A card asks when it appears and gives up when it leaves, so a card scrolled past reads nothing. Cards that appear
/// together are read together, in one read of the copy, and only the cut excerpt is kept, never the item's text.
@MainActor
final class CardExcerpts {
    /// The most excerpts kept, those of items with no text included.
    nonisolated static let mostKept = 600
    /// The most items one read names.
    nonisolated static let batch = 40

    private let cache = NSCache<NSString, NSString>()
    private let settle: Duration
    private let gather: Duration
    private var wanted: [String: String] = [:]
    private var reading: Task<Void, Never>?

    /// - Parameters:
    ///   - settle: How long a card must stay before its text is asked for.
    ///   - gather: How long the cards that asked wait for others to join their read.
    init(settle: Duration = .milliseconds(120), gather: Duration = .milliseconds(30)) {
        self.settle = settle
        self.gather = gather
        cache.countLimit = Self.mostKept
    }

    func cached(for row: ItemRow) -> String? {
        cache.object(forKey: Self.key(row) as NSString).map { $0 as String }.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Whether the card's text has been read, whether or not it held any.
    func isKnown(_ row: ItemRow) -> Bool { cache.object(forKey: Self.key(row) as NSString) != nil }

    /// The first words of an item's text, from the cache or the next batch read, or `nil` where it has no text, cannot
    /// be read or the caller's task was cancelled first.
    func excerpt(for row: ItemRow, from previews: any ItemPreviewing) async -> String? {
        if isKnown(row) { return cached(for: row) }
        if settle > .zero { try? await Task.sleep(for: settle) }
        guard !Task.isCancelled else { return nil }
        if isKnown(row) { return cached(for: row) }
        wanted[row.id] = Self.key(row)
        let read = reading ?? start(previews)
        await read.value
        guard !Task.isCancelled else { return nil }
        return cached(for: row)
    }

    private func start(_ previews: any ItemPreviewing) -> Task<Void, Never> {
        let task = Task { [weak self, gather] in
            try? await Task.sleep(for: gather)
            guard let self else { return }
            await self.readWanted(previews)
            self.reading = nil
        }
        reading = task
        return task
    }

    private func readWanted(_ previews: any ItemPreviewing) async {
        while !wanted.isEmpty {
            let asked = Array(wanted.prefix(Self.batch))
            for (id, _) in asked { wanted[id] = nil }
            guard let found = try? await previews.excerpts(of: asked.map(\.key)) else { continue }
            for (id, key) in asked {
                cache.setObject((found[id] ?? "") as NSString, forKey: key as NSString)
            }
        }
    }

    private static func key(_ row: ItemRow) -> String {
        "\(row.id)@\(row.updated.timeIntervalSinceReferenceDate)"
    }
}
