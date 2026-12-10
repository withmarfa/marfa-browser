import AppKit

/// Shows an alert of the app's own, with no window to hold it, and waits for the person's answer while the app's other
/// main-actor work goes on.
///
/// `NSAlert.runModal()` called inside a main-actor job holds the main queue, so no other job runs until the alert goes:
/// a sync, a send or an install under way waits for the person. Run from a timer instead, the alert's modal loop serves
/// the main queue. Every alert shown outside a window goes through ``show(_:presenter:)``, and nothing else calls
/// `runModal()`.
@MainActor
public enum StandaloneAlert {
    /// Shows an alert and returns the person's answer.
    ///
    /// A test stands in for it, so no test shows an alert on screen.
    public typealias Presenter = @MainActor (NSAlert) async -> NSApplication.ModalResponse

    /// Shows `alert` in front, and returns the person's answer once they give it.
    public static func show(
        _ alert: NSAlert, presenter: Presenter = StandaloneAlert.fromTimer
    ) async -> NSApplication.ModalResponse {
        await presenter(alert)
    }

    /// Activates the app and runs `alert` from a zero-delay timer.
    public static let fromTimer: Presenter = { alert in
        await withCheckedContinuation { answered in
            let show = Timer(timeInterval: 0, repeats: false) { _ in
                MainActor.assumeIsolated {
                    NSApplication.shared.activate()
                    answered.resume(returning: alert.runModal())
                }
            }
            RunLoop.main.add(show, forMode: .common)
        }
    }
}
