import BrowserCore
import Foundation

extension EditorSession {
    /// Something the person is told about, until it is settled or dismissed.
    ///
    /// A notice holds what happened as data: its kind, why, the text it is about and the file that holds that text.
    /// Its words are built each time they are read (``message``), from one sentence of the String Catalog for each
    /// case, so a language can put the reason and the file's place where its grammar needs them. A notice that follows
    /// its text to a new file changes only ``file``.
    public struct Notice: Identifiable, Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            /// A save was held back: it stays, and goes again on the next change or Try Again.
            case held
            case refused
            case couldNotKeep
            /// The Marfa kept its own text and wrote the person's to this item.
            case keptAsCopy(String)
            case changedElsewhere
            /// The item is in the Bin: what is typed is kept, and saved to the item once it is restored.
            case inBin
            /// The item was deleted for good.
            case deleted
            case pageTrouble
            /// The page did not take text typed into a folded section. Each such text has a notice of its own.
            case foldedText
            /// Text that cannot go to the item is in a file.
            case keptInFile
        }

        /// Why text was not kept, or what went wrong.
        public enum Reason: Hashable, Sendable {
            /// A whole sentence the data layer or the page gave.
            case stated(String)
            /// A save failed with an error, in the error's own words.
            case failed(String)
            /// Text typed into a showing the page had replaced reached the editor after it.
            case reachedLate
        }

        public let id: UUID
        public var kind: Kind
        public var reason: Reason?
        /// The part the notice is about, when it is about one.
        public var part: EditorPart?
        /// The text a save did not keep, for the person to copy.
        public var unsent: DocumentEdit?
        /// The file that holds the text, for the person to find.
        public var file: URL?

        public init(
            id: UUID = UUID(), kind: Kind, reason: Reason? = nil, part: EditorPart? = nil, unsent: DocumentEdit? = nil,
            file: URL? = nil
        ) {
            self.id = id
            self.kind = kind
            self.reason = reason
            self.part = part
            self.unsent = unsent
            self.file = file
        }

        /// An edit of `part` alone, holding `text`.
        static func edit(_ part: EditorPart, _ text: String) -> DocumentEdit {
            DocumentEdit(title: part == .title ? text : nil, body: part == .body ? text : nil)
        }

        /// The text of `part` the notice is about, if any.
        func unsent(of part: EditorPart) -> String? {
            part == .title ? unsent?.title : unsent?.body
        }

        /// Whether Try Again does anything for this notice.
        public var canTryAgain: Bool {
            switch kind {
            case .held, .refused, .couldNotKeep: true
            default: false
            }
        }

        /// What the notice says, built from its data now.
        ///
        /// A notice about the title says so, so two notices of one kind tell their parts apart.
        public var message: String {
            let isTitle = part == .title
            switch kind {
            case .held, .refused, .couldNotKeep:
                let why = reason?.words ?? NoticeWords.notSaved
                guard let path = file?.path else { return Words.stays(why, isTitle: isTitle) }
                return Words.stays(why, isTitle: isTitle, file: path)
            case .keptAsCopy:
                guard unsent != nil else { return Words.noticeKeptAsCopy.string }
                guard let path = file?.path else { return Words.keptAsCopy(isTitle: isTitle) }
                return Words.keptAsCopy(isTitle: isTitle, file: path)
            case .changedElsewhere:
                return Words.noticeChangedElsewhere.string
            case .inBin:
                guard unsent != nil, let path = file?.path else { return Words.noticeInBin.string }
                return Words.inBin(isTitle: isTitle, file: path)
            case .deleted:
                return Words.noticeItemDeleted.string
            case .pageTrouble:
                return reason?.words ?? ""
            case .foldedText:
                return NoticeWords.kept(NoticeWords.foldedText, in: file, of: .body)
            case .keptInFile:
                let why = reason?.words ?? NoticeWords.notSaved
                return NoticeWords.kept(why, in: file, of: unsent?.title != nil ? .title : .body)
            }
        }
    }
}

extension EditorSession.Notice.Reason {
    /// The reason as a whole sentence.
    var words: String {
        switch self {
        case .stated(let words):
            words.hasSuffix(".") || words.hasSuffix("?") || words.hasSuffix("!") ? words : words + "."
        case .failed(let error): Words.couldNotKeep(error)
        case .reachedLate: Words.reasonReachedLate.string
        }
    }
}

/// The sentences the session says of text it does not keep, built from the String Catalog.
enum NoticeWords {
    static var notSaved: String { Words.noticeNotSaved.string }
    static var foldedText: String { Words.noticeFoldedText.string }
    static var closedBeforeSaving: String { Words.noticeClosedBeforeSaving.string }
    static var heldForCopy: String { Words.noticeHeldForCopy.string }
    static var deleted: String { Words.noticeDeleted.string }
    static var noTitleField: String { Words.noticeNoTitleField.string }
    static var inBin: String { Words.noticeInBinUnsaved.string }

    /// `reason`, a whole sentence, and where the text of `part` is: the file at `place`, or the reason alone with no
    /// file.
    static func kept(_ reason: String, in place: URL?, of part: EditorPart) -> String {
        guard let path = place?.path else { return reason }
        return Words.copyOf(isTitle: part == .title, reason: reason, file: path)
    }

    /// `reason`, a whole sentence, and that the text could not be written to a file.
    static func inNoFile(_ reason: String) -> String { Words.notWritten(reason) }
}
