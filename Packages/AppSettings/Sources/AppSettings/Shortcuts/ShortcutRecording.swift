import BrowserCore
import Observation

/// The Shortcuts pane's state: which command is recording, and the question a recorded shortcut raises.
///
/// The recorder field feeds it key presses already turned into shortcuts. It never reads the keyboard, so a test can run
/// the whole flow.
@MainActor
@Observable
final class ShortcutRecording {
    /// What the person must answer or read before recording goes on.
    enum Notice: Equatable {
        /// The shortcut is another command's: replacing takes it from that command.
        case replace(CommandShortcut, on: BrowserCommand, holder: BrowserCommand)
        /// The Mac keeps the shortcut for itself.
        case reserved(CommandShortcut, purpose: String)

        var title: String {
            switch self {
            case .replace: Words.replaceTitle
            case .reserved(let shortcut, _): Words.reservedTitle(keys: ShortcutRules.display(shortcut))
            }
        }

        var message: String {
            switch self {
            case .replace(let shortcut, _, let holder):
                Words.replaceMessage(holder: holder.title, keys: ShortcutRules.display(shortcut))
            case .reserved(let shortcut, let purpose):
                Words.reservedMessage(keys: ShortcutRules.display(shortcut), purpose: purpose)
            }
        }
    }

    let store: ShortcutStore
    /// The identifier of the command whose field is taking keys.
    private(set) var recording: String?
    private(set) var notice: Notice?

    init(store: ShortcutStore) {
        self.store = store
    }

    func isRecording(_ command: BrowserCommand) -> Bool {
        recording == command.id
    }

    func start(_ command: BrowserCommand) {
        guard notice == nil else { return }
        recording = command.id
    }

    func stop() {
        recording = nil
    }

    /// Takes the shortcut a recorded key press made for `command`.
    ///
    /// A free one is kept at once. One another command holds, or one the Mac keeps, is put to the person first.
    func record(_ shortcut: CommandShortcut, for command: BrowserCommand) {
        recording = nil
        switch store.verdict(of: shortcut, for: command) {
        case .free:
            store.set(shortcut, for: command)
        case .reserved(let purpose):
            notice = .reserved(shortcut, purpose: purpose)
        case .taken(let holder):
            notice = .replace(shortcut, on: command, holder: holder)
        }
    }

    /// Takes the shortcut from the other command, after the person agreed.
    func confirmReplace() {
        guard case .replace(let shortcut, let command, let holder) = notice else { return }
        notice = nil
        store.replace(shortcut, on: command, takingFrom: holder)
    }

    /// Drops the question or the note, leaving every shortcut as it was.
    func dismissNotice() {
        notice = nil
    }

    func clear(_ command: BrowserCommand) {
        recording = nil
        store.set(nil, for: command)
    }
}
