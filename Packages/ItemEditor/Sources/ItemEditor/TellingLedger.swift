import Foundation

/// A piece of unkept text as the person saw it: its text and the file that held it.
struct Seen: Hashable, Sendable {
    var text: String
    var file: URL

    /// How `piece` stands now, when a file holds it: text in no file is never told of or acknowledged.
    init?(_ piece: UnkeptText) {
        guard let file = piece.file else { return nil }
        self.init(text: piece.text, file: file)
    }

    init(text: String, file: URL) {
        self.text = text
        self.file = file
    }

    func matches(_ other: Seen) -> Bool {
        same(text, other.text) && file == other.file
    }
}

/// Text that never went to the item, kept in a file the session never removes.
struct Filed: Hashable, Sendable {
    let id: UUID
    /// The part the text was typed in.
    let part: EditorPart
    let text: String
    let reason: String
    /// `nil` while writing the file fails.
    var file: URL?
}

/// What the person has been told of the text the Marfa does not hold, and what they answered.
///
/// A piece is acknowledged only when the person answered something that named it and its file, and stays so while it
/// is unchanged. A flush tells of a piece only once `UnsavedText` says its answer reached the report the person sees.
/// The record touches no page, document or file.
struct TellingLedger: Hashable, Sendable {
    /// Text that never went to the item, in the order it was filed, until the person acknowledges it.
    private(set) var filed: [Filed] = []
    /// The pieces the person acknowledged, as they were then.
    private var acknowledged: [UnkeptText.Source: Seen] = [:]
    /// The pieces a flush whose report the person sees named with their file, as they were then.
    ///
    /// A stopped session tells of each such piece once; a session whose editor shows tells of it until it is
    /// acknowledged, and Quit Anyway acknowledges what the quit's flush named.
    private var reported: [UnkeptText.Source: Seen] = [:]
    /// What the latest flush of a part named, until `UnsavedText` says its answer reached the report the person sees.
    private var telling: [EditorPart: Telling] = [:]
    /// Why a flush no one reported could not keep a part's text, for the next flush the person sees.
    private(set) var untold: [EditorPart: String] = [:]

    private struct Telling: Hashable, Sendable {
        var pieces: [UnkeptText.Source: Seen] = [:]
        var untold: String?
    }

    // MARK: Filed text

    /// Text of `part` that is not the item's went to `file`, or to none when writing it failed.
    mutating func file(_ text: String, of part: EditorPart, reason: String, at file: URL?, id: UUID = UUID()) {
        filed.append(Filed(id: id, part: part, text: text, reason: reason, file: file))
    }

    /// Filed text whose file was missing went to `file`.
    mutating func refiled(_ id: UUID, at file: URL) {
        guard let index = filed.firstIndex(where: { $0.id == id }) else { return }
        filed[index].file = file
    }

    // MARK: Answers

    func isAcknowledged(_ piece: UnkeptText) -> Bool {
        guard let seen = Seen(piece), let answered = acknowledged[piece.source] else { return false }
        return answered.matches(seen)
    }

    func wasReported(_ piece: UnkeptText) -> Bool {
        guard let seen = Seen(piece), let told = reported[piece.source] else { return false }
        return told.matches(seen)
    }

    /// The person answered something that named `piece` and its file.
    ///
    /// Filed text they answered for is let go.
    mutating func acknowledge(_ piece: UnkeptText) {
        guard let seen = Seen(piece) else { return }
        acknowledged[piece.source] = seen
        if case .filed(let id) = piece.source { filed.removeAll { $0.id == id } }
    }

    /// The person chose Quit Anyway after a quit's flush named some of `pieces`, which it acknowledges while unchanged.
    mutating func wentAhead(over pieces: [UnkeptText]) {
        for piece in pieces where wasReported(piece) { acknowledge(piece) }
    }

    // MARK: Flushes

    /// A flush of `part` started while `pieces` were the part's unkept text.
    ///
    /// While the editor shows, only this flush's report counts for Quit Anyway, not an earlier one's.
    mutating func flushStarted(_ part: EditorPart, with pieces: [UnkeptText], editorShows: Bool) {
        telling[part] = Telling()
        if editorShows { for piece in pieces { reported[piece.source] = nil } }
    }

    /// The flush of `part` names `pieces`, which count as told once its answer reaches the report.
    mutating func named(_ pieces: [UnkeptText], of part: EditorPart) {
        for piece in pieces {
            if let seen = Seen(piece) { telling[part, default: Telling()].pieces[piece.source] = seen }
        }
    }

    /// A flush no one sees could not take `part` from the page, for `reason`.
    mutating func pageFailedUnseen(_ part: EditorPart, reason: String) {
        untold[part] = reason
    }

    /// Gives why an earlier flush no one saw could not keep `part`, which this flush tells of.
    mutating func retell(_ part: EditorPart) -> String? {
        guard let earlier = untold[part] else { return nil }
        telling[part, default: Telling()].untold = earlier
        return earlier
    }

    /// The latest flush's failure of `part` reached the report the person sees.
    mutating func told(_ part: EditorPart) {
        guard let told = telling.removeValue(forKey: part) else { return }
        reported.merge(told.pieces) { _, new in new }
        if let earlier = told.untold, untold[part] == earlier { untold[part] = nil }
    }

    /// The session stopped.
    ///
    /// A report seen while the editor showed, followed by Don't Quit, acknowledged nothing, so the report after the
    /// close names each file again. An answer still on its way from before the close tells nothing.
    mutating func stopped() {
        reported = [:]
        telling = [:]
    }
}
