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

    /// Runs `download`, which fills `copy`, unless one runs.
    ///
    /// While it runs it is work a quit waits for, and that wait cancels it.
    func start(
        of copy: WorkingCopy, registering text: UnsavedText, download: @escaping @Sendable () async throws -> Void
    ) {
        guard state != .running else { return }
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
                try await download()
            } catch {
                ended = Self.state(after: error)
            }
            text.unregister(work)
            guard !Task.isCancelled else { return }
            self?.state = ended
            guard ended != .idle else { return }
            // The driver goes on by itself after a refusal, so what the state says is over once it does.
            var hasBegun = false
            for await update in copy.updates() {
                guard let self, !Task.isCancelled else { return }
                if update.fill != nil { hasBegun = true }
                if hasBegun, update.fill == nil || ended != .startsOver {
                    state = .idle
                    return
                }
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
        if error.isHydrationNeeded { return .startsOver }
        if error.isOffline { return .failed(Words.downloadCantReach.string) }
        return switch error {
        case .canceled: .idle
        case .storageFull: .failed(Words.downloadStorageFull.string)
        case _ where error.isTransient: .failed(Words.downloadStopped.string)
        default: .failed(Connection.reason(for: error))
        }
    }
}
