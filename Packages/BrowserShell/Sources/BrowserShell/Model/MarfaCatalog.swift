import BrowserCore
import Foundation
import Observation

/// What the open Marfa offers to narrow by and go to: its types, saved views and tags, which every window reads.
///
/// A part that cannot be read keeps what was last read of it, so a failed read never empties a window's tabs.
@MainActor
@Observable
final class MarfaCatalog {
    private(set) var types: [TypeEntry] = []
    /// The names of ``types``, made once for each read of them.
    private(set) var typeNames = TypeNames([])
    private(set) var savedViews: [NamedItem] = []
    private(set) var tags: [TagUse] = []
    /// Whether the first read of all three parts has finished, whether or not it worked.
    private(set) var hasRead = false
    /// Whether the last read of the views that worked found the copy whole, so ``savedViews`` holds every view.
    private(set) var viewsAreWhole = false
    /// Why the views could not be read, while no read of them has worked.
    private(set) var viewsFailure: (any Error)?
    /// The views a read of a whole copy, or a delete in this app, found gone, which no window shows again.
    private(set) var goneViews: Set<String> = []

    @ObservationIgnored private let backend: any ItemCatalog
    @ObservationIgnored private let gatherFor: Duration
    @ObservationIgnored private let pause: Pause
    @ObservationIgnored private var pending: CatalogChange = []
    /// How many changes have been gathered into a run, for a test to see that a run has all it was given.
    @ObservationIgnored private(set) var changesGathered = 0
    @ObservationIgnored private var gathering: Task<Void, Never>?
    @ObservationIgnored private let now: @MainActor () -> ContinuousClock.Instant
    @ObservationIgnored private var gatheringTags: Task<Void, Never>?
    /// Whether a tag may have changed since the read of the tags that is waiting or under way began.
    @ObservationIgnored private var tagsChanged = false
    @ObservationIgnored private var tagsRestUntil: ContinuousClock.Instant?
    @ObservationIgnored private var attempted: CatalogChange = []
    @ObservationIgnored private var isStopped = false
    @ObservationIgnored private var waiting: [UUID: CheckedContinuation<Void, Never>] = [:]
    /// How many reads have started, and the number of the newest read that asked for each part.
    @ObservationIgnored private var readsStarted = 0
    @ObservationIgnored private var newestRead: [CatalogChange: Int] = [:]

    /// How a run of changes waits for its end: for the duration it is given, on the main actor.
    typealias Pause = @MainActor @Sendable (Duration) async -> Void

    /// - Parameters:
    ///   - gather: How long a run of changes is gathered before the parts they name are read.
    ///   - pause: Waits that long. A test gives one that ends the run when it chooses.
    ///   - now: The time, which a test gives to say how long a read of the tags took.
    init(
        backend: any ItemCatalog, gather: Duration = .milliseconds(250),
        pause: @escaping Pause = { try? await Task.sleep(for: $0) },
        now: @escaping @MainActor () -> ContinuousClock.Instant = { .now }
    ) {
        self.backend = backend
        gatherFor = gather
        self.pause = pause
        self.now = now
    }

    /// How many times as long as a read of the tags took they rest before they are read again, up to ``longestRest``.
    ///
    /// The copy counts every tag on every item for it, and applies no change meanwhile, so reading them back to back
    /// would hold up a sync that changes items for minutes.
    static let restPerRead = 10
    static let longestRest = Duration.seconds(2)

    /// Reads the parts named, and keeps the last good value of a part whose read fails.
    ///
    /// Reads can overlap. A part read after a newer read of that part has started is dropped, so an older answer that
    /// arrives last never replaces a newer one.
    func read(_ parts: CatalogChange = .all) async {
        readsStarted += 1
        let number = readsStarted
        for part in Self.eachPart where parts.contains(part) { newestRead[part] = number }
        async let types = parts.contains(.types) ? try? await backend.types() : nil
        async let views = parts.contains(.views) ? await Self.attempt { try await self.backend.views() } : nil
        async let tags = parts.contains(.tags) ? try? await backend.tags() : nil
        let (readTypes, readViews, readTags) = await (types, views, tags)
        guard !isStopped else { return }
        var current: CatalogChange = []
        for part in Self.eachPart where parts.contains(part) && newestRead[part] == number { current.insert(part) }
        if current.contains(.types), let readTypes, readTypes != self.types {
            self.types = readTypes
            typeNames = TypeNames(readTypes)
        }
        if current.contains(.views), let readViews { take(readViews) }
        if current.contains(.tags), let readTags, readTags != self.tags { self.tags = readTags }
        attempted.formUnion(current)
        if attempted == .all { settle() }
    }

    private static let eachPart: [CatalogChange] = [.types, .views, .tags]

    private static func attempt<Value>(_ read: () async throws -> Value) async -> Result<Value, any Error> {
        do { return .success(try await read()) } catch { return .failure(error) }
    }

    private func take(_ read: Result<SavedViews, any Error>) {
        switch read {
        case .success(let found):
            if found.isWhole {
                let now = Set(found.views.map(\.id))
                goneViews.formUnion(savedViews.map(\.id).filter { !now.contains($0) })
                goneViews.subtract(now)
            }
            if found.views != savedViews { savedViews = found.views }
            viewsAreWhole = found.isWhole
            viewsFailure = nil
        case .failure(let error):
            if !viewsAreWhole { viewsFailure = error }
        }
    }

    /// Takes a view this app deleted off the list at once, so no window shows it while the next read is under way.
    func viewDeleted(_ id: String) {
        goneViews.insert(id)
        savedViews.removeAll { $0.id == id }
    }

    /// Waits for the first read of all three parts, for the catalog to stop, or for the waiting task to be cancelled.
    func firstRead() async {
        guard !hasRead, !isStopped, !Task.isCancelled else { return }
        let key = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                waiting[key] = continuation
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.stopWaiting(key) }
        }
    }

    /// How many tasks wait for the first read.
    var waiters: Int { waiting.count }

    private func stopWaiting(_ key: UUID) {
        waiting.removeValue(forKey: key)?.resume()
    }

    /// Reads as the copy says the catalog changed, until the task ends: at once for the first change, which is
    /// everything, and after a short wait for a run of changes after that, so a busy copy is asked once.
    func follow() async {
        defer {
            gathering?.cancel()
            gatheringTags?.cancel()
        }
        for await change in backend.catalogChanges() {
            if !hasRead, gathering == nil {
                await read(change)
            } else {
                gather(change)
            }
        }
    }

    private func gather(_ change: CatalogChange) {
        changesGathered += 1
        if change.contains(.tags) {
            tagsChanged = true
            gatherTags()
        }
        pending.formUnion(change.subtracting(.tags))
        guard gathering == nil, !pending.isEmpty else { return }
        gathering = Task { [weak self, wait = gatherFor, pause] in
            await pause(wait)
            guard !Task.isCancelled, let self else { return }
            let parts = pending
            pending = []
            gathering = nil
            await read(parts)
        }
    }

    private func gatherTags() {
        guard gatheringTags == nil else { return }
        let wait = max(gatherFor, tagsRestUntil.map { now().duration(to: $0) } ?? .zero)
        gatheringTags = Task { [weak self, pause] in
            await pause(wait)
            guard !Task.isCancelled, let self else { return }
            tagsChanged = false
            let began = now()
            await read(.tags)
            guard !Task.isCancelled else { return }
            tagsRestUntil = now() + min(began.duration(to: now()) * Self.restPerRead, Self.longestRest)
            gatheringTags = nil
            if tagsChanged { gatherTags() }
        }
    }

    /// Ends the catalog's reads, and lets whoever waits for the first read go.
    func stop() {
        isStopped = true
        gathering?.cancel()
        gatheringTags?.cancel()
        settle()
    }

    private func settle() {
        hasRead = true
        let waiting = waiting.values
        self.waiting = [:]
        for waiter in waiting { waiter.resume() }
    }
}
