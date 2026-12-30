import BrowserCore
import Foundation
import Marfa
import Observation

/// The download of everything the open copy holds that Download Again starts.
///
/// The connection holds it, so it outlives the view that asked for it, and every window shows the same one.
@MainActor
@Observable
final class CopyDownload {
    private(set) var state = DownloadAgain.idle
    @ObservationIgnored private var task: Task<Void, Never>?

    isolated deinit {
        task?.cancel()
    }

    /// Runs `download`, which fills `copy` in place, unless one is under way, and `startOver` when only a fill that
    /// empties the copy first will do.
    ///
    /// Until both have ended they are work a quit waits for, and that wait cancels them.
    func start(
        of copy: WorkingCopy, registering text: UnsavedText, download: @escaping @Sendable () async throws -> Void,
        startOver: @escaping @Sendable () async throws -> Void
    ) {
        guard !state.isUnderWay else { return }
        task?.cancel()
        state = .running
        let work = text.registerWork(Words.downloadWork.string, outOfTime: Words.downloadOutOfTime.string) {
            [weak self] in
            await self?.cancel()
            return .nothingToSave
        }
        task = Task { [weak self] in
            var ended = DownloadAgain.idle
            do {
                do {
                    try await download()
                } catch let error as MarfaError where error.isHydrationNeeded && !error.isKeyRefusal {
                    self?.state = .startsOver
                    try await startOver()
                }
            } catch {
                ended = Self.state(after: error)
            }
            text.unregister(work)
            guard !Task.isCancelled else { return }
            self?.state = ended
            guard ended != .idle else { return }
            // The driver goes on by itself, and may be refused again, so the words hold until it gets somewhere.
            var listed: UInt64?
            var followed = true
            for await update in copy.updates() {
                guard !Task.isCancelled else { return }
                let follows = update.connection == .following
                let isMore = if let now = update.fill?.listed, let listed { now > listed } else { false }
                if isMore || (follows && !followed) {
                    self?.state = .idle
                    return
                }
                listed = update.fill?.listed ?? listed
                followed = follows
            }
        }
    }

    /// Cancels the download and waits for it to end.
    ///
    /// The driver finishes a download that stopped part way by itself, so nothing is left to say.
    func cancel() async {
        let ending = task
        ending?.cancel()
        await ending?.value
        if task == ending { state = .idle }
    }

    /// What `error` leaves to say, in words with what to do next.
    private static func state(after error: any Error) -> DownloadAgain {
        guard let error = error as? MarfaError else {
            return error is CancellationError ? .idle : .failed(Connection.reason(for: error))
        }
        // A refused sign-in can also need the copy filled again, and only signing in helps then.
        if error.isKeyRefusal { return .failed(Words.downloadSignInRefused.string) }
        if error.isOffline { return .failed(Words.downloadCantReach.string) }
        return switch error {
        case .canceled: .idle
        case .forbidden: .failed(Words.downloadNotAllowed.string)
        case .storageFull: .failed(Words.downloadStorageFull.string)
        case _ where error.isTransient || error.isHydrationNeeded: .failed(Words.downloadStopped.string)
        default: .failed(Connection.reason(for: error))
        }
    }
}
