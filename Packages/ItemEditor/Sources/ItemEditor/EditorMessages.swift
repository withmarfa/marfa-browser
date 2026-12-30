import BrowserCore
import Foundation

/// A `[[link]]` as the page posts it.
struct PageLink: Hashable, Sendable {
    var raw: String
    var target: String

    init(raw: String, target: String) {
        self.raw = raw
        self.target = target
    }

    init?(page body: [String: Any]) {
        guard let raw = body["raw"] as? String, let target = body["target"] as? String else { return nil }
        self.raw = raw
        self.target = target
    }
}

/// What sits under the caret, for the formatting bar.
struct CaretState: Hashable, Sendable {
    enum Block: Hashable, Sendable {
        case paragraph
        case heading(Int)
        case codeBlock
        case bulletList
        case orderedList
        case taskList
        /// Markdown the page keeps as source, which has no style of its own.
        case literalMarkdown

        init?(_ value: Any?) {
            guard let dictionary = value as? [String: Any], let type = dictionary["type"] as? String else { return nil }
            switch type {
            case "paragraph": self = .paragraph
            case "heading":
                guard let level = dictionary["level"] as? Int else { return nil }
                self = .heading(level)
            case "codeBlock": self = .codeBlock
            case "bulletList": self = .bulletList
            case "orderedList": self = .orderedList
            case "taskList": self = .taskList
            case "literalMarkdown": self = .literalMarkdown
            default: return nil
            }
        }
    }

    var marks: Set<String> = []
    var block = Block.paragraph
    var quoted = false
    var inTable = false
    var sourceMode = false
    var canUndo = false
    var canRedo = false
    /// For each command the page names, whether it can run where the caret is.
    var formats: [String: Bool] = [:]
}

/// What the page tells the app, decoded from the JSON it posts to the `host` message handler.
///
/// `Page/bridge-messages.json` lists every message with a minimal valid body, and a test decodes each.
enum EditorMessage: Equatable, Sendable {
    case ready
    case error(String)
    case diagnostic(String)
    /// An input reached folded text and the page dropped it. The text is what the person typed or pasted.
    case hiddenText(String)
    /// The body's whole text, as report `sequence` of its showing.
    case changed(String, generation: Int, sequence: Int)
    /// A change to the body since the page's last report of its showing.
    case spliced(PageSplice)
    case state(CaretState)
    case openLink(String)
    case openItemLink(item: String, link: PageLink)
    case copy(String)
    /// The person changed the title in the page's field. The text is the whole title.
    case titleChanged(String)
    /// The title scrolled out of the page's view, or back into it.
    case titleVisibility(Bool)
    /// The title's field took the keyboard, or gave it up.
    case titleFocus(Bool)
    /// What find has found, after each find and after each change to the text while find is open.
    case findState(FoundText)
    /// The text's headings as InkKit reads them, in order.
    case outline([MarkdownHeading])
    /// The index in the outline of the heading at the top of the view, or `nil` when none is.
    case headingInView(Int?)
    /// The person pasted files into the text that stay out of it, and why.
    case filesLeftOut(EditorPictures.LeftOut)
    /// A paste or a drop ended with these pictures in the item's attachments but not in its text.
    case picturesNotPlaced([PlacedPicture])

    init?(body: Any) {
        guard let dictionary = body as? [String: Any], let type = dictionary["type"] as? String else { return nil }
        switch type {
        case "ready":
            self = .ready
        case "error", "diagnostic":
            guard let message = dictionary["message"] as? String else { return nil }
            self = type == "error" ? .error(message) : .diagnostic(message)
        case "hiddenText":
            guard let text = dictionary["text"] as? String else { return nil }
            self = .hiddenText(text)
        case "changed":
            guard let markdown = dictionary["markdown"] as? String, let generation = dictionary["generation"] as? Int,
                let sequence = dictionary["sequence"] as? Int
            else { return nil }
            self = .changed(markdown, generation: generation, sequence: sequence)
        case "spliced":
            guard let generation = dictionary["generation"] as? Int, let sequence = dictionary["sequence"] as? Int,
                let start = dictionary["start"] as? Int, let removed = dictionary["removed"] as? Int,
                let inserted = dictionary["inserted"] as? String, let length = dictionary["length"] as? Int
            else { return nil }
            self = .spliced(
                PageSplice(
                    generation: generation, sequence: sequence, start: start, removed: removed, inserted: inserted,
                    length: length))
        case "state":
            guard let block = CaretState.Block(dictionary["block"]) else { return nil }
            self = .state(
                CaretState(
                    marks: Set(dictionary["marks"] as? [String] ?? []), block: block,
                    quoted: dictionary["quoted"] as? Bool ?? false, inTable: dictionary["inTable"] as? Bool ?? false,
                    sourceMode: dictionary["sourceMode"] as? Bool ?? false,
                    canUndo: dictionary["canUndo"] as? Bool ?? false, canRedo: dictionary["canRedo"] as? Bool ?? false,
                    formats: dictionary["formats"] as? [String: Bool] ?? [:]))
        case "openLink":
            guard let href = dictionary["href"] as? String else { return nil }
            self = .openLink(href)
        case "openItemLink":
            guard let item = dictionary["item"] as? String, !item.isEmpty, let link = PageLink(page: dictionary)
            else { return nil }
            self = .openItemLink(item: item, link: link)
        case "copy":
            guard let text = dictionary["text"] as? String else { return nil }
            self = .copy(text)
        case "titleChanged":
            guard let text = dictionary["text"] as? String else { return nil }
            self = .titleChanged(text)
        case "titleVisibility":
            guard let visible = dictionary["visible"] as? Bool else { return nil }
            self = .titleVisibility(visible)
        case "titleFocus":
            guard let focused = dictionary["focused"] as? Bool else { return nil }
            self = .titleFocus(focused)
        case "findState":
            guard let query = dictionary["query"] as? String, let current = dictionary["current"] as? Int,
                let total = dictionary["total"] as? Int, let totalIsAtLeast = dictionary["totalIsAtLeast"] as? Bool
            else { return nil }
            self = .findState(
                FoundText(query: query, current: current, total: total, totalIsAtLeast: totalIsAtLeast))
        case "outline":
            guard let entries = dictionary["headings"] as? [[String: Any]] else { return nil }
            let headings = entries.compactMap { entry -> MarkdownHeading? in
                guard let level = entry["level"] as? Int, (1...6).contains(level), let text = entry["text"] as? String
                else { return nil }
                return MarkdownHeading(level: level, text: text)
            }
            // An index names a heading by its place, so one heading left out would move every one after it.
            guard headings.count == entries.count else { return nil }
            self = .outline(headings)
        case "headingInView":
            guard dictionary.keys.contains("index") else { return nil }
            self = .headingInView(dictionary["index"] as? Int)
        case "filesLeftOut":
            guard let reason = (dictionary["reason"] as? String).flatMap(EditorPictures.LeftOut.init(rawValue:))
            else { return nil }
            self = .filesLeftOut(reason)
        case "picturesNotPlaced":
            guard let pictures = PlacedPicture.list(dictionary["pictures"]) else { return nil }
            self = .picturesNotPlaced(pictures)
        default:
            return nil
        }
    }

    /// The text of a `changed` message that did not decode, as when its generation is missing, so it can be kept.
    static func unreadableChange(_ body: Any) -> String? {
        guard let dictionary = body as? [String: Any], dictionary["type"] as? String == "changed" else { return nil }
        return dictionary["markdown"] as? String
    }

    /// Whether `body` is a `spliced` message that did not decode, which leaves the text the app holds behind the page's.
    static func isUnreadableSplice(_ body: Any) -> Bool {
        (body as? [String: Any])?["type"] as? String == "spliced"
    }
}

/// The body's text the page hands over when asked (`flush`), with the number of the showing it was typed into.
public struct HandedOverText: Hashable, Sendable {
    public var markdown: String
    public var generation: Int

    public init(markdown: String, generation: Int) {
        self.markdown = markdown
        self.generation = generation
    }
}

/// The page's answer to `flush`: the body's text, and the number of the report it stands for.
struct FlushAnswer: Hashable, Sendable {
    var text: HandedOverText
    var sequence: Int

    init?(page value: Any?) {
        guard let dictionary = value as? [String: Any], let markdown = dictionary["markdown"] as? String,
            let generation = dictionary["generation"] as? Int, let sequence = dictionary["sequence"] as? Int
        else { return nil }
        text = HandedOverText(markdown: markdown, generation: generation)
        self.sequence = sequence
    }
}

/// What find has found in the page: the words, how many matches the text holds, and which is selected, from 1, or 0.
struct FoundText: Hashable, Sendable {
    var query: String
    var current: Int
    var total: Int
    /// Whether find stopped counting at `total`, so the text holds at least that many.
    var totalIsAtLeast = false
}

/// Which way find moves from the selected match.
enum FindDirection: String, Sendable {
    case next, previous
}

/// What the page asks of the app's items, through the `items` message handler.
enum ItemRequest: Equatable, Sendable {
    /// Titles that answer what was typed after `[[`.
    case suggest(String, item: String)
    /// What each link of an item names.
    case resolve(item: String, links: [PageLink])
    /// Adds a pasted picture to the item's attachments. `name` is the file name the paste gave, or empty. `earlier` are
    /// the pictures the same paste attached before it, which a refusal leaves out of the text.
    case importPicture(item: String, data: Data, mimeType: String, name: String, earlier: [PlacedPicture])
    /// The bytes of the picture `reference` names, for a copy that carries the picture itself.
    case exportPicture(item: String, reference: String)

    init?(body: Any) {
        guard let dictionary = body as? [String: Any], let type = dictionary["type"] as? String,
            let item = dictionary["item"] as? String
        else { return nil }
        switch type {
        case "suggest":
            guard let query = dictionary["query"] as? String else { return nil }
            self = .suggest(query, item: item)
        case "resolve":
            guard let links = dictionary["links"] as? [[String: Any]] else { return nil }
            let decoded = links.compactMap(PageLink.init(page:))
            guard decoded.count == links.count else { return nil }
            self = .resolve(item: item, links: decoded)
        case "importPicture":
            guard let encoded = dictionary["data"] as? String, let data = Data(base64Encoded: encoded),
                let mimeType = dictionary["mimeType"] as? String, let name = dictionary["name"] as? String,
                let earlier = PlacedPicture.list(dictionary["earlier"])
            else { return nil }
            self = .importPicture(item: item, data: data, mimeType: mimeType, name: name, earlier: earlier)
        case "exportPicture":
            guard let reference = dictionary["reference"] as? String else { return nil }
            self = .exportPicture(item: item, reference: reference)
        default:
            return nil
        }
    }
}

/// The functions the page defines on `window.editor`, which the app calls.
///
/// Every call the app makes is built from a case and its argument names, so a rename here or in the page fails a
/// test. `Page/bridge-messages.json` lists the same names, and both sides test against it.
enum EditorPageFunction: String, CaseIterable, Sendable {
    case load, reload, markdown, replaceSource, flush, resendText, format, focus, goToHeading, setHostActive
    case normalizeLinkAddress, undo, redo, setItem, linksChanged, setSettings, setHeading, showTitle, flushTitle
    case focusTitle, find, closeFind, setTopInset, insertPictures

    /// The page's parameter names, in order.
    ///
    /// Each is also the name its value goes into a script by.
    var arguments: [String] {
        switch self {
        case .load, .reload: ["markdown", "generation", "editable"]
        case .markdown, .focus, .linksChanged, .flushTitle, .closeFind: []
        case .replaceSource: ["text", "expected"]
        case .flush: ["expected", "sequence"]
        case .resendText, .undo, .redo: ["expected"]
        case .format: ["command", "arg", "expected"]
        case .goToHeading: ["index", "text"]
        case .setHostActive: ["active"]
        case .normalizeLinkAddress: ["input"]
        case .setItem: ["id"]
        case .setSettings: ["settings"]
        case .setHeading: ["heading"]
        case .showTitle: ["text", "expected"]
        case .focusTitle: ["from", "to"]
        case .find: ["query", "direction"]
        case .setTopInset: ["inset"]
        case .insertPictures: ["pictures", "x", "y"]
        }
    }

    /// The expression that calls the function with its arguments by name, as in `undo(expected)`.
    var expression: String { "window.editor.\(rawValue)(\(arguments.joined(separator: ", ")))" }

    /// The values for the arguments, in the order of `arguments`, by name, or `nil` when there are not exactly one
    /// for each.
    ///
    /// A call with the wrong number of values is a mistake in the app. It is not sent: a function called with
    /// missing arguments would read the page's own elements of those names, such as `heading`. A debug build stops
    /// at it, unless `asserting` is `false`, as a test that the call is refused needs.
    func named(_ values: [Any], asserting: Bool = true) -> [String: Any]? {
        guard values.count == arguments.count else {
            if asserting { assertionFailure("\(rawValue) takes \(arguments.count) arguments, not \(values.count).") }
            return nil
        }
        return Dictionary(uniqueKeysWithValues: zip(arguments, values))
    }
}
