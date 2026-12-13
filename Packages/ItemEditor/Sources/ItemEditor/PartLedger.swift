import Foundation

/// A file the session wrote, and the text it wrote there.
struct Rescued: Hashable, Sendable {
    var url: URL
    var text: String
}

/// Text the page reported from a showing it had already replaced, to save on that showing's version.
struct LateText: Hashable, Sendable {
    var text: String
    var version: Int64
}

/// What the session knows of the saves of one part of the item: what the Marfa holds, what is on its way there and
/// what did not get there.
///
/// The fields hold at once: text can be failed, queued, held for a copy and in a file together. Each outcome of a save
/// has a method of its own, and the record touches no page, document or file.
struct PartLedger: Hashable, Sendable {
    /// What the Marfa is known to hold, and the version it was read at.
    private(set) var held: String
    private(set) var version: Int64
    /// Text in a save that has not returned yet.
    private(set) var sending: String?
    /// Text sent and kept in the queue, until the Marfa answers.
    private(set) var queued: String?
    /// Text a save did not keep, until it is saved.
    private(set) var failed: String?
    /// Why `failed` was not kept, without saying where it is.
    private(set) var reason: String?
    /// Whether `failed` is newer than every text of the part still waiting for an answer.
    private var failedIsNewest = false
    /// The latest file the session wrote the part's text to.
    private(set) var file: Rescued?
    /// The copy the part's text went to, while what is typed since is kept in a file instead of sent.
    private(set) var copy: String?
    /// Text the page reported from showings it has since replaced, to send on their versions.
    private(set) var late: [LateText] = []
    /// Late text that was sent and waits in the queue, until the Marfa answers.
    private(set) var lateQueued: [String] = []

    init(held: String = "", version: Int64 = 0) {
        self.held = held
        self.version = version
    }

    /// The text the Marfa holds or has in its queue, which the text in the editor is saved against.
    var kept: String { queued ?? held }

    func isUnsaved(_ draft: String) -> Bool {
        !same(draft, kept)
    }

    // MARK: Saving

    mutating func sent(_ text: String) {
        sending = text
    }

    /// The save of `sending` returned, whatever its answer.
    mutating func returned() {
        sending = nil
    }

    /// The save of `text` waits in the queue.
    mutating func enqueued(_ text: String) {
        queued = text
        failedIsNewest = false
    }

    /// What an accepted save ended, for the session to tell the person.
    struct Acceptance: Hashable, Sendable {
        /// The copy whose text the editor held back, which this save on the item ends.
        var copy: String?
        /// Text that failed before and was not saved, which this save ends because the editor holds newer text.
        var endedFailure: String?
    }

    /// The Marfa holds `text` at `version`, the version this write made.
    ///
    /// An answer is for older text when it is a settlement and the queue holds other text of the part: that text was
    /// sent after it, or a save sent after it was answered directly and took it out of the queue. Such an answer only
    /// raises the part's version. Otherwise the part is based on `text`. The version is not what tells the two apart:
    /// an answer with no version of its own gives the version the save was based on, which can be older than the
    /// part's. The part's version rises to `version` and never falls.
    ///
    /// - Parameters:
    ///   - draft: The text in the editor now. A failure ends unless the editor still holds exactly the text that failed.
    ///   - directly: Whether the save itself answered, rather than a settlement. Text queued before a save that the
    ///     Marfa answers directly is older than it, so it no longer waits. Text queued when a settlement comes is the
    ///     newest the part sent, so it waits on.
    /// - Returns: What the save ended, or `nil` for an answer for older text.
    mutating func accepted(_ text: String, version: Int64, draft: String, directly: Bool) -> Acceptance? {
        defer { self.version = max(self.version, version) }
        if !directly, !same(queued, text) { return nil }
        queued = nil
        let acceptance = Acceptance(
            copy: copy, endedFailure: failed.flatMap { same($0, draft) ? nil : $0 })
        copy = nil
        held = text
        if same(failed, text) || acceptance.endedFailure != nil {
            failed = nil
            reason = nil
        }
        return acceptance
    }

    /// The Marfa did not keep `text`, for `reason`: it held it or refused it, or the save failed.
    ///
    /// A settlement for other text while the part holds failed text newer than every text waiting for an answer is
    /// for older text, which the person has since changed, so it takes nothing from the failed text.
    ///
    /// - Parameter directly: Whether the save itself answered, rather than a settlement. Its text is the newest the
    ///   part sent, as is a settlement's for the part's queued text.
    /// - Returns: Whether `text` is now the part's failed text, or `false` for an answer for older text.
    @discardableResult
    mutating func notKept(_ text: String, reason: String, directly: Bool) -> Bool {
        let isQueued = same(queued, text)
        if isQueued { queued = nil }
        if !directly, failedIsNewest, let failed, !same(failed, text) { return false }
        failed = text
        self.reason = reason
        failedIsNewest = directly || isQueued
        return true
    }

    /// The cause of the failure is gone, so the failed text is sent again.
    mutating func letFailureGo() {
        failed = nil
        reason = nil
    }

    // MARK: Copies

    /// The Marfa kept its own text and wrote `text` to a copy.
    mutating func keptAsCopy(_ text: String) {
        if same(queued, text) { queued = nil }
        if same(failed, text) {
            failed = nil
            reason = nil
        }
    }

    /// What is typed since the part's text went to `copyID` is kept in a file, never sent to the item.
    mutating func holdForCopy(_ copyID: String) {
        copy = copyID
    }

    /// Nothing typed since the part's text went to a copy, so the editor shows `text`, what the item holds at
    /// `version`, and saves to the item again.
    mutating func leftForItem(_ text: String, version: Int64) {
        copy = nil
        held = text
        self.version = version
    }

    /// The item could not be read after the part's text went to a copy, so the editor goes on as it is.
    mutating func letCopyGo() {
        copy = nil
    }

    /// The person chose to show what the item holds, `text` at `version`.
    ///
    /// What they typed since the part's text went to a copy stays in its file, which the session no longer follows.
    /// Late text is still sent.
    mutating func showedItem(_ text: String, version: Int64) {
        var shown = PartLedger(held: text, version: version)
        shown.late = late
        shown.lateQueued = lateQueued
        self = shown
    }

    // MARK: Changes elsewhere

    /// Another writer changed the part to `text` at `version`, and the editor takes it.
    ///
    /// - Parameter isDraft: Whether the editor already holds `text`, which is then saved, so a failure of it ends.
    mutating func changedElsewhere(_ text: String, version: Int64, isDraft: Bool) {
        held = text
        self.version = version
        if isDraft {
            failed = nil
            reason = nil
        }
    }

    /// An update shows the item holds `text`, the part's held text, unchanged at `version`.
    ///
    /// The part rises to `version`, so it can go in one edit with the other part once both are on one version. Typing
    /// since and failed text were typed over the held text, which is still the item's at `version`, so they rise too.
    /// Queued text waits on the version it was sent on, and text held for a copy is not saved to the item, so neither
    /// part changes.
    mutating func confirmed(_ text: String, version: Int64) {
        guard same(text, held), queued == nil, copy == nil, version > self.version else { return }
        self.version = version
    }

    // MARK: Late text

    /// The page reported `text` from a showing based on `version` that it has since replaced.
    mutating func reportedLate(_ text: String, version: Int64) {
        late.append(LateText(text: text, version: version))
    }

    /// Takes the oldest late text to send.
    mutating func nextLate() -> LateText? {
        late.isEmpty ? nil : late.removeFirst()
    }

    /// Takes every late text, which a stopped session never sends.
    mutating func takeLate() -> [LateText] {
        defer { late = [] }
        return late
    }

    /// The save of late `text` waits in the queue.
    mutating func lateEnqueued(_ text: String) {
        lateQueued.append(text)
    }

    /// Says whether the settlement of `text` answers late text, which it then takes out of the queue.
    mutating func lateSettled(_ text: String) -> Bool {
        guard let index = lateQueued.firstIndex(where: { same($0, text) }) else { return false }
        lateQueued.remove(at: index)
        return true
    }

    // MARK: Files

    /// The session wrote the part's text to `file`, and gives the file it wrote before, which this one replaces.
    mutating func filed(_ file: Rescued) -> Rescued? {
        defer { self.file = file }
        return self.file
    }

    /// The session lets go of the part's file, and gives it.
    mutating func fileLetGo() -> Rescued? {
        defer { file = nil }
        return file
    }
}
