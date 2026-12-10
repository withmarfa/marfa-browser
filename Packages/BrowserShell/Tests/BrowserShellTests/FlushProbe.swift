import BrowserCore

/// A field that only counts how many flushes have asked it.
///
/// A flush asks every field in one step, so a flush that has asked the probe has asked every other field too, and
/// those wait on what they wait on before the test's next step runs. A test that must open a gate only after a flush
/// is waiting on a held write waits for the probe's count first, instead of pausing.
@MainActor
final class FlushProbe {
    private(set) var asked = 0
    private let unsaved: UnsavedText
    private var registration: UnsavedText.Registration?

    init(_ unsaved: UnsavedText) {
        self.unsaved = unsaved
        registration = unsaved.register("Probe") { [self] in
            asked += 1
            return .nothingToSave
        }
    }

    /// Takes the probe off the list, so `unsaved.count` counts only the fields under test.
    func remove() {
        guard let registration else { return }
        unsaved.unregister(registration)
        self.registration = nil
    }
}
