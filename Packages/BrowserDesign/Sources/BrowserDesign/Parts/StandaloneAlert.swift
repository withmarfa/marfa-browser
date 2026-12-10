import AppKit

/// Shows an alert of the app's own, with no window to hold it, and waits for the person's answer while the app's other
/// main-actor work goes on.
///
/// `NSAlert.runModal()` called inside a main-actor job holds the main queue, so no other job runs until the alert goes:
/// a sync, a send or an install under way waits for the person. Run from a timer instead, the alert's modal loop serves
/// the main queue. Every alert shown outside a window goes through ``show(_:presenter:handle:)``, and nothing else calls
/// `runModal()`.
@MainActor
public enum StandaloneAlert {
    /// Shows an alert and returns the person's answer.
    ///
    /// A test stands in for it, so no test shows an alert on screen.
    public typealias Presenter = @MainActor (NSAlert) async -> NSApplication.ModalResponse

    /// Ends one alert from code, such as when a quit answers the question it shows.
    ///
    /// One handle ends one alert.
    @MainActor
    public final class Handle {
        fileprivate var finish: (@MainActor (NSApplication.ModalResponse) -> Void)?
        fileprivate var alert: NSAlert?
        /// Whether the alert has ended, by an answer or by ``end(with:)``.
        public fileprivate(set) var ended = false

        public init() {}

        /// Ends the alert with `response` as its answer, at once.
        ///
        /// Does nothing once the alert has ended.
        ///
        /// An alert on screen is stopped and closed. One not yet on screen never shows. One under another app modal stays
        /// on screen for the person, since only the top modal session can be stopped; its answer is ignored.
        public func end(with response: NSApplication.ModalResponse) {
            guard !ended else { return }
            ended = true
            let alert = alert
            finish?(response)
            if let window = alert?.window, NSApplication.shared.modalWindow === window {
                NSApplication.shared.stopModal(withCode: response)
                window.orderOut(nil)
            }
        }
    }

    /// Shows `alert` in front, and returns the person's answer once they give it, or the answer `handle` ends it with.
    ///
    /// - Parameters:
    ///   - presenter: What shows the alert; a test passes its own. The app's own shows it from a timer.
    ///   - handle: Lets the caller end the alert with an answer of its own.
    public static func show(
        _ alert: NSAlert, presenter: Presenter? = nil, handle: Handle? = nil
    ) async -> NSApplication.ModalResponse {
        let handle = handle ?? Handle()
        let present = presenter ?? { await fromTimer($0, handle: handle) }
        return await withCheckedContinuation { answered in
            var resumed = false
            let finish: @MainActor (NSApplication.ModalResponse) -> Void = { response in
                guard !resumed else { return }
                resumed = true
                handle.ended = true
                handle.finish = nil
                handle.alert = nil
                answered.resume(returning: response)
            }
            handle.finish = finish
            handle.alert = alert
            Task { finish(await present(alert)) }
        }
    }

    /// Activates the app and runs `alert` from a zero-delay timer, unless `handle` has ended it by then.
    private static func fromTimer(_ alert: NSAlert, handle: Handle) async -> NSApplication.ModalResponse {
        await withCheckedContinuation { answered in
            let show = Timer(timeInterval: 0, repeats: false) { _ in
                MainActor.assumeIsolated {
                    guard !handle.ended else {
                        answered.resume(returning: .stop)
                        return
                    }
                    NSApplication.shared.activate()
                    answered.resume(returning: alert.runModal())
                }
            }
            RunLoop.main.add(show, forMode: .common)
        }
    }
}
