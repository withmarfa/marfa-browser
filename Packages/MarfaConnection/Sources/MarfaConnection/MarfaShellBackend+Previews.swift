import BrowserCore
import Foundation
import Marfa
import UniformTypeIdentifiers

extension MarfaShellBackend {
    // MARK: ItemPreviewing

    public func thumbnail(of itemID: String) async throws -> ItemThumbnail? {
        try await reads.thumbnail(of: itemID).map { ItemThumbnail(bytes: $0.bytes) }
    }

    public func cardMap(of place: CardPlace, size: CGSize, scale: CGFloat, dark: Bool) async -> ItemThumbnail? {
        let key = CardPictureMaker.mapKey(place, size: size, scale: scale, dark: dark)
        if let kept = await cardPictures.kept(key) { return ItemThumbnail(bytes: kept) }
        guard let made = await CardPictureMaker.map(of: place, size: size, scale: scale, dark: dark) else { return nil }
        await cardPictures.keep(made, as: key)
        return ItemThumbnail(bytes: made)
    }

    public func cardPicture(of file: CardFile, mimeType: String, size: CGSize, scale: CGFloat, download: Bool) async
        -> CardFilePicture
    {
        let key = CardPictureMaker.fileKey(file, size: size, scale: scale)
        if let kept = await cardPictures.kept(key) { return .made(ItemThumbnail(bytes: kept)) }
        guard let type = UTType(mimeType: mimeType), let held = try? await copy.blobs.isHeld(file.hash) else {
            return .none
        }
        if !held {
            guard file.isSmallEnoughToDownload else { return .none }
            guard download else { return .needsDownload }
        }
        guard !Task.isCancelled,
            let made = try? await copy.blobs.withFile(
                file.hash,
                { url in
                    await CardPictureMaker.preview(of: url, type: type, size: size, scale: scale)
                })
        else { return .none }
        await cardPictures.keep(made, as: key)
        return .made(ItemThumbnail(bytes: made))
    }

    // MARK: ItemCounting

    public func typeCounts(for query: ItemQuery) async throws -> [String: Int] {
        let filters = try Self.statsFilters(for: query.filters)
        let groups = try await server.typeStats(filters)
        return Dictionary(
            groups.map { ($0.key, Int(clamping: $0.count)) }, uniquingKeysWith: { first, second in first + second })
    }

    public func edgeChanges() -> AsyncStream<Void> {
        Self.edgeChanges(following: copy.updates())
    }

    /// A signal for each update of `updates` that changes an edge, which ends with `updates` and stops the following of
    /// `updates` when dropped.
    ///
    /// The core reports both ends of an edge as changed items too, but an item change says nothing of which kind it is,
    /// so the edges are named here. A run of them waiting to be read is one signal.
    static func edgeChanges(following updates: some AsyncSequence<CopyUpdate, Never> & Sendable) -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let following = Task {
            for await update in updates where Self.changesEdges(update.reread) { continuation.yield() }
            continuation.finish()
        }
        continuation.onTermination = { _ in following.cancel() }
        return stream
    }

    nonisolated static func changesEdges(_ reread: Reread) -> Bool {
        switch reread {
        case .everything: true
        case .parts(let parts): !parts.rows.edges.isEmpty || !parts.rows.removedEdges.isEmpty
        }
    }

    /// The server's count filters for what a list selects, without the list's types.
    ///
    /// A list holds active items unless it names states, and the server counts every state unless it is told, so the
    /// states are always spelled out. The server's counts take no tags, so they join the filter as conditions.
    static func statsFilters(for list: ListFilters) throws(DataError) -> ItemStatsFilters {
        var filter = list.filter
        if !list.tags.isEmpty {
            let tags = list.tags.map {
                FilterNode.condition(FilterCondition(field: .tags, operator: .contains, value: .text($0)))
            }
            filter = try PlaceReading.filter(all: tags, with: list.filter)
        }
        return ItemStatsFilters(
            types: nil, states: list.allStates ? nil : list.states ?? [.active], tier: list.tier,
            occurredAfter: list.occurredAfter, occurredBefore: list.occurredBefore, source: list.source,
            updatedAfter: list.updatedAfter, updatedBefore: list.updatedBefore, filter: filter, beneath: list.beneath)
    }
}

extension WorkingCopy {
    /// What `read` gives once the copy answers for its links, which it refuses while it downloads everything again.
    func withLinks<Value: Sendable>(_ read: (WorkingCopy) async throws -> Value) async throws -> Value {
        // The first update comes at once, and a copy that downloads sends one as its links can be read again.
        for await update in updates() where MarfaShellBackend.changesEdges(update.reread) {
            do {
                return try await read(self)
            } catch let error as MarfaError where error.isHydrationNeeded {}
        }
        throw CancellationError()
    }
}
