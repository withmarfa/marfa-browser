import BrowserCore
import Observation

/// The Shortcuts pane's state: which slot is recording, the question a recorded shortcut raises, and the line under a
/// row.
///
/// The recorder field feeds it key presses already turned into shortcuts. It never reads the keyboard, so a test can run
/// the whole flow.
@MainActor
@Observable
final class ShortcutRecording {
    typealias Slot = ShortcutStore.Slot

    /// What the person must answer before recording goes on.
    enum Notice: Equatable {
        /// The shortcut is another slot's: replacing takes it from that slot.
        case replace(CommandShortcut, on: Slot, holder: Slot)

        var title: String { Words.replaceTitle.string }

        var message: String {
            switch self {
            case .replace(let shortcut, _, let holder):
                Words.replaceMessage(holder: holder.title, keys: ShortcutRules.display(shortcut))
            }
        }
    }

    /// A quiet line under a row, or one in the needs-you colour.
    struct Line: Equatable {
        let text: String
        let isError: Bool
    }

    let store: ShortcutStore
    /// The identifier of the slot whose field is taking keys.
    private(set) var recording: String? {
        didSet {
            // The Mac acts on a press of an anywhere shortcut before any field reads it, so none is live while a field
            // records.
            if oldValue == nil, recording != nil { store.anywhere.suspend() }
            if oldValue != nil, recording == nil { store.anywhere.resume() }
        }
    }
    private(set) var notice: Notice?
    /// The line under each row, by the slot's identifier.
    private(set) var lines: [String: Line] = [:]

    init(store: ShortcutStore) {
        self.store = store
    }

    func isRecording(_ slot: Slot) -> Bool {
        recording == slot.id
    }

    func isRecording(_ command: BrowserCommand) -> Bool { isRecording(.command(command)) }

    /// The line for a slot: what stopped its last recording, or why the Mac refused the shortcut of an action that
    /// works in any app.
    func line(for slot: Slot) -> Line? {
        if let line = lines[slot.id] { return line }
        if case .anywhere(let action) = slot, let refusal = store.anywhere.refusals[action] {
            return Line(text: Words.refusalText(refusal), isError: refusal != .keptByTheMac)
        }
        return nil
    }

    func start(_ slot: Slot) {
        guard notice == nil else { return }
        lines[slot.id] = nil
        recording = slot.id
    }

    func start(_ command: BrowserCommand) { start(.command(command)) }

    func stop() {
        recording = nil
        lines = [:]
    }

    /// Takes the shortcut a recorded key press made for `slot`.
    ///
    /// A free one is kept at once. One another slot holds is put to the person first. One the Mac keeps is not: the field
    /// goes on recording and a line says what the Mac uses it for.
    func record(_ shortcut: CommandShortcut, for slot: Slot) {
        lines[slot.id] = nil
        switch store.verdict(of: shortcut, for: slot) {
        case .free:
            recording = nil
            apply(shortcut, to: slot)
        case .reserved(let purpose):
            recording = slot.id
            lines[slot.id] = Line(
                text: Words.reservedLine(keys: ShortcutRules.display(shortcut), purpose: purpose), isError: false)
        case .taken(let holder):
            recording = nil
            notice = .replace(shortcut, on: slot, holder: holder)
        }
    }

    func record(_ shortcut: CommandShortcut, for command: BrowserCommand) { record(shortcut, for: .command(command)) }

    /// Takes the shortcut from the other slot, after the person agreed.
    func confirmReplace() {
        guard case .replace(let shortcut, let slot, let holder) = notice else { return }
        notice = nil
        if let refusal = store.replace(shortcut, on: slot, takingFrom: holder) { report(refusal, shortcut, for: slot) }
    }

    /// Drops the question, leaving every shortcut as it was.
    func dismissNotice() {
        notice = nil
    }

    func clear(_ slot: Slot) {
        recording = nil
        lines[slot.id] = nil
        store.assign(nil, to: slot)
    }

    func clear(_ command: BrowserCommand) { clear(.command(command)) }

    private func apply(_ shortcut: CommandShortcut, to slot: Slot) {
        if let refusal = store.assign(shortcut, to: slot) { report(refusal, shortcut, for: slot) }
    }

    /// Says why the Mac refused.
    ///
    /// A shortcut the Mac keeps leaves the field recording. One another app holds shows under the row until the Mac
    /// accepts another.
    private func report(_ refusal: HotKeyRefusal, _ shortcut: CommandShortcut, for slot: Slot) {
        switch refusal {
        case .keptByTheMac:
            recording = slot.id
            lines[slot.id] = Line(
                text: Words.systemKeptLine(keys: ShortcutRules.display(shortcut)), isError: false)
        case .heldByAnotherApp, .unavailable, .heldByACommand:
            lines[slot.id] = Line(text: Words.refusalText(refusal), isError: true)
        }
    }
}
