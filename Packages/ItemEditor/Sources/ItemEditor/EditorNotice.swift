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
                switch (isTitle, file?.path) {
                case (false, nil): return String(localized: "\(why) Your text stays here.", bundle: .module)
                case (true, nil): return String(localized: "\(why) Your title stays here.", bundle: .module)
                case (false, let path?):
                    return String(
                        localized: "\(why) Your text stays here. A copy of your text is in \(path).", bundle: .module)
                case (true, let path?):
                    return String(
                        localized: "\(why) Your title stays here. A copy of your title is in \(path).", bundle: .module)
                }
            case .keptAsCopy:
                guard unsent != nil else {
                    return String(
                        localized: "The Marfa kept its own text for this item, and saved yours as a copy.",
                        bundle: .module)
                }
                switch (isTitle, file?.path) {
                case (false, nil):
                    return String(
                        localized:
                            "The Marfa kept its own text for this item, and saved yours as a copy. The text you typed since isn’t saved to this item. Open the copy to go on, or show the item’s text.",
                        bundle: .module)
                case (true, nil):
                    return String(
                        localized:
                            "The Marfa kept its own text for this item, and saved yours as a copy. The title you typed since isn’t saved to this item. Open the copy to go on, or show the item’s text.",
                        bundle: .module)
                case (false, let path?):
                    return String(
                        localized:
                            "The Marfa kept its own text for this item, and saved yours as a copy. The text you typed since isn’t saved to this item. Open the copy to go on, or show the item’s text. A copy of your text is in \(path).",
                        bundle: .module)
                case (true, let path?):
                    return String(
                        localized:
                            "The Marfa kept its own text for this item, and saved yours as a copy. The title you typed since isn’t saved to this item. Open the copy to go on, or show the item’s text. A copy of your title is in \(path).",
                        bundle: .module)
                }
            case .changedElsewhere:
                return String(
                    localized:
                        "This item changed on your Marfa while you were editing. Your text is kept, and your changes merge when they save.",
                    bundle: .module)
            case .inBin:
                guard unsent != nil, let path = file?.path else {
                    return String(
                        localized: "This item is in the Bin. What you type here is saved to it when it’s restored.",
                        bundle: .module)
                }
                if isTitle {
                    return String(
                        localized:
                            "This item is in the Bin. What you type here is saved to it when it’s restored. Until then, a copy of your title is in \(path).",
                        bundle: .module)
                }
                return String(
                    localized:
                        "This item is in the Bin. What you type here is saved to it when it’s restored. Until then, a copy of your text is in \(path).",
                    bundle: .module)
            case .deleted:
                return String(
                    localized:
                        "This item was deleted, so what you type can’t be saved to it. When it closes, any text you haven’t saved is kept in a file, and you’re told where.",
                    bundle: .module)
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
        case .failed(let error): String(localized: "The text couldn’t be kept: \(error)", bundle: .module)
        case .reachedLate:
            String(
                localized: "Some of what you typed reached the editor after it showed newer text, so it wasn’t saved.",
                bundle: .module)
        }
    }
}

/// The sentences the session says of text it does not keep, built from the String Catalog.
enum NoticeWords {
    static var notSaved: String { String(localized: "The text wasn’t saved.", bundle: .module) }

    static var foldedText: String {
        String(
            localized:
                "Some of what you typed reached a folded section, so the editor opened it and didn’t take the text.",
            bundle: .module)
    }

    static var closedBeforeSaving: String {
        String(localized: "The editor closed before this text was saved.", bundle: .module)
    }

    static var heldForCopy: String {
        String(
            localized: "The Marfa saved your earlier text as a copy, so this text wasn’t saved to the item.",
            bundle: .module)
    }

    static var deleted: String {
        String(localized: "This item was deleted, so this text wasn’t saved.", bundle: .module)
    }

    static var noTitleField: String {
        String(localized: "This item’s type has no title, so the title you typed wasn’t saved.", bundle: .module)
    }

    static var inBin: String {
        String(
            localized:
                "This item is in the Bin, so this text isn’t saved yet. It’s saved to the item when it’s restored.",
            bundle: .module)
    }

    /// `reason`, a whole sentence, and where the text of `part` is: the file at `place`, or the reason alone with no
    /// file.
    static func kept(_ reason: String, in place: URL?, of part: EditorPart) -> String {
        guard let path = place?.path else { return reason }
        switch part {
        case .title: return String(localized: "\(reason) A copy of your title is in \(path).", bundle: .module)
        case .body: return String(localized: "\(reason) A copy of your text is in \(path).", bundle: .module)
        }
    }

    /// `reason`, a whole sentence, and that the text could not be written to a file.
    static func inNoFile(_ reason: String) -> String {
        String(localized: "\(reason) It couldn’t be written to a file.", bundle: .module)
    }
}
